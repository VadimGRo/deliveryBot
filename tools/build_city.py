"""Будує карту гри (data/vinnytsia.json) з даних Overture Maps / OpenStreetMap.

Вхід: segments.parquet, buildings.parquet, landuse.parquet, water.parquet
(див. fetch_overture.py). Вихід: ../data/vinnytsia.json

Карта для логіки — сітка клітинок (по METERS_PER_CELL метрів). Дороги растеризуються
в клітинки, кожен житловий будинок отримує «двері» — найближчу клітинку дороги — і адресу:
назву найближчої вулиці + номер (непарні з одного боку вулиці, парні з іншого).
Дані © OpenStreetMap contributors (ODbL), через Overture Maps.
"""
import json
import math
import os
import sys
from collections import defaultdict, deque

import pyarrow.parquet as pq
from shapely import wkb
from shapely import transform as shp_transform
from shapely.geometry import LineString, MultiLineString, MultiPolygon, Point, Polygon, box

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1] if len(sys.argv) > 1 else HERE
OUT = os.path.join(HERE, "..", "data", "vinnytsia.json")

# Фрагмент центру Вінниці навколо Соборної вулиці.
CENTER_LON, CENTER_LAT = 28.4685, 49.2335
GRID_W, GRID_H = 70, 47
METERS_PER_CELL = 20.0
CELL_PX = 16
PX_PER_M = CELL_PX / METERS_PER_CELL

M_PER_DEG_LAT = 111_200.0
M_PER_DEG_LON = 111_320.0 * math.cos(math.radians(CENTER_LAT))
WIDTH_M = GRID_W * METERS_PER_CELL
HEIGHT_M = GRID_H * METERS_PER_CELL
WEST = CENTER_LON - WIDTH_M / 2 / M_PER_DEG_LON
NORTH = CENTER_LAT + HEIGHT_M / 2 / M_PER_DEG_LAT

ROAD_RANK = {
    "primary": 5, "secondary": 4, "tertiary": 3,
    "residential": 2, "living_street": 2, "unclassified": 2, "pedestrian": 2,
    "service": 1, "unknown": 1,
}
HOUSE_CLASSES = {"house", "apartments", "detached", "residential", "semidetached_house", "terrace",
                 "retail", "commercial", "office", "dormitory", "hotel", "civic", "public", None}
GREEN_CLASSES = {"park", "grass", "garden", "playground", "pitch", "recreation_ground", "cemetery",
                 "forest", "wood", "meadow", "village_green", "allotments", "scrub", "orchard"}


def to_m(lon, lat):
    return (lon - WEST) * M_PER_DEG_LON, (NORTH - lat) * M_PER_DEG_LAT


def project(geom):
    def f(a):
        a = a.copy()
        a[:, 0], a[:, 1] = (a[:, 0] - WEST) * M_PER_DEG_LON, (NORTH - a[:, 1]) * M_PER_DEG_LAT
        return a
    return shp_transform(geom, f)


WINDOW = box(0, 0, WIDTH_M, HEIGHT_M)


def parts(geom, kind):
    if geom.is_empty:
        return []
    if isinstance(geom, kind):
        return [geom]
    return [g for g in getattr(geom, "geoms", []) if isinstance(g, kind)]


def px(coords):
    out = []
    for x, y in coords:
        out += [round(x * PX_PER_M, 1), round(y * PX_PER_M, 1)]
    return out


def cell_of(x, y):
    return int(x // METERS_PER_CELL), int(y // METERS_PER_CELL)


def bresenham(a, b):
    (x0, y0), (x1, y1) = a, b
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
    err = dx + dy
    while True:
        yield x0, y0
        if (x0, y0) == (x1, y1):
            return
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x0 += sx
        if e2 <= dx:
            err += dx
            y0 += sy


def short_name(name):
    n = name.strip()
    for full, short in (("вулиця", "вул."), ("проспект", "просп."), ("площа", "пл."),
                        ("провулок", "пров."), ("бульвар", "бульв."), ("узвіз", "узв.")):
        if n.endswith(" " + full):
            return f"{short} {n[: -len(full) - 1]}"
        if n.startswith(full + " "):
            return f"{short} {n[len(full) + 1:]}"
    return n


def read_roads():
    road = {}          # (x,y) -> [rank, name]
    draw_roads = []
    junction_pts = defaultdict(set)   # точка (м, округлено) -> назви вулиць
    for r in pq.read_table(os.path.join(SRC, "segments.parquet")).to_pylist():
        if r["subtype"] != "road" or r["class"] not in ROAD_RANK:
            continue
        rank = ROAD_RANK[r["class"]]
        name = (r["names"] or {}).get("primary")
        g = project(wkb.loads(r["geometry"]))
        for ln in parts(g.intersection(WINDOW), LineString):
            coords = list(ln.coords)
            draw_roads.append({"rank": rank, "pts": px(coords), "name": name, "len": ln.length})
            if name:
                for x, y in (coords[0], coords[-1]):
                    junction_pts[(round(x), round(y))].add((name, rank))
            cells = [cell_of(x, y) for x, y in coords]
            for a, b in zip(cells, cells[1:]):
                for c in bresenham(a, b):
                    if not (0 <= c[0] < GRID_W and 0 <= c[1] < GRID_H):
                        continue
                    cur = road.get(c)
                    if cur is None or (name and (cur[1] is None or rank > cur[0])) or rank > cur[0] and not cur[1]:
                        road[c] = [max(rank, cur[0]) if cur else rank, name or (cur[1] if cur else None)]
                    elif rank > cur[0]:
                        cur[0] = rank
    return road, draw_roads, junction_pts


def largest_road_component(road):
    # найбільша зв'язна компонента (8 сусідів)
    seen, best = set(), []
    for start in road:
        if start in seen:
            continue
        comp, q = [], deque([start])
        seen.add(start)
        while q:
            c = q.popleft()
            comp.append(c)
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    n = (c[0] + dx, c[1] + dy)
                    if n in road and n not in seen:
                        seen.add(n)
                        q.append(n)
        if len(comp) > len(best):
            best = comp
    road = {c: road[c] for c in best}
    return road


def add_nearby_street_names(road):
    # клітинки без назви отримують назву найближчої названої дороги (для підказок)
    named = [(c, v[1]) for c, v in road.items() if v[1]]
    for c, v in road.items():
        if not v[1]:
            (nc, nm) = min(named, key=lambda t: (t[0][0] - c[0]) ** 2 + (t[0][1] - c[1]) ** 2)
            if (nc[0] - c[0]) ** 2 + (nc[1] - c[1]) ** 2 <= 9:
                v.append(nm)   # «біля вул. ...» — лише для підказки


def prepare_buildings(road):
    by_street = defaultdict(list)
    for c, v in road.items():
        if v[1]:
            by_street[v[1]].append(c)

    buildings = []
    for r in pq.read_table(os.path.join(SRC, "buildings.parquet")).to_pylist():
        g = project(wkb.loads(r["geometry"])).intersection(WINDOW)
        for poly in parts(g, Polygon):
            if poly.area < 25:
                continue
            poly = poly.simplify(0.8)
            deliverable = r["class"] in HOUSE_CLASSES and poly.area >= (70 if r["class"] is None else 40)
            buildings.append({"poly": poly, "cls": r["class"], "name": (r["names"] or {}).get("primary"),
                              "deliverable": deliverable})

    road_cells = list(road.keys())

    def nearest_road(x, y, max_m, pred=lambda c: True):
        best_c, best_d = None, max_m * max_m
        for c in road_cells:
            if not pred(c):
                continue
            cx, cy = (c[0] + 0.5) * METERS_PER_CELL, (c[1] + 0.5) * METERS_PER_CELL
            d = (cx - x) ** 2 + (cy - y) ** 2
            if d < best_d:
                best_c, best_d = c, d
        return best_c

    # база — будівля поблизу центру з під'їздом з нормальної дороги
    cx0, cy0 = WIDTH_M * 0.5, HEIGHT_M * 0.5
    base = None
    for b in sorted(buildings, key=lambda b: b["poly"].centroid.distance(Point(cx0, cy0))):
        if 250 <= b["poly"].area <= 2500:
            ct = b["poly"].centroid
            door = nearest_road(ct.x, ct.y, 35, lambda c: road[c][0] >= 2)
            if door:
                base = {"b": b, "door": door}
                break
    base["b"]["deliverable"] = False
    base["b"]["base"] = True

    houses = []
    for b in buildings:
        if not b["deliverable"]:
            continue
        ct = b["poly"].centroid
        door = nearest_road(ct.x, ct.y, 70)
        street_cell = nearest_road(ct.x, ct.y, 110, lambda c: road[c][1] is not None)
        if door is None or street_cell is None:
            b["deliverable"] = False
            continue
        b["door"] = door
        b["street"] = road[street_cell][1]
        houses.append(b)

    # нумерація: уздовж вулиці, непарні з одного боку, парні з іншого
    for street, cells in by_street.items():
        hs = [h for h in houses if h["street"] == street]
        if not hs:
            continue
        mx = sum(c[0] for c in cells) / len(cells)
        my = sum(c[1] for c in cells) / len(cells)
        sxx = sum((c[0] - mx) ** 2 for c in cells)
        syy = sum((c[1] - my) ** 2 for c in cells)
        sxy = sum((c[0] - mx) * (c[1] - my) for c in cells)
        ang = 0.5 * math.atan2(2 * sxy, sxx - syy)
        dx, dy = math.cos(ang), math.sin(ang)
        if dx < -1e-9 or (abs(dx) < 1e-9 and dy < 0):
            dx, dy = -dx, -dy
        for h in hs:
            ct = h["poly"].centroid
            px_, py_ = ct.x / METERS_PER_CELL - mx, ct.y / METERS_PER_CELL - my
            h["t"] = px_ * dx + py_ * dy
            h["side"] = 1 if (dx * py_ - dy * px_) > 0 else 0
        for side in (0, 1):
            seq = sorted((h for h in hs if h["side"] == side), key=lambda h: h["t"])
            for i, h in enumerate(seq):
                h["number"] = 2 * i + 1 if side == 0 else 2 * i + 2
    return buildings, houses, base


def encode_buildings(buildings, road):
    # клітинки, які займає будинок (для кліку мишею)
    def covered_cells(poly):
        x0, y0, x1, y1 = poly.bounds
        res = []
        for cy in range(int(y0 // METERS_PER_CELL), int(y1 // METERS_PER_CELL) + 1):
            for cx in range(int(x0 // METERS_PER_CELL), int(x1 // METERS_PER_CELL) + 1):
                if (cx, cy) in road or not (0 <= cx < GRID_W and 0 <= cy < GRID_H):
                    continue
                if poly.contains(Point((cx + 0.5) * METERS_PER_CELL, (cy + 0.5) * METERS_PER_CELL)):
                    res.append([cx, cy])
        if not res:
            # дрібний будинок: беремо найближчу до центру клітинку, яка не є дорогою
            ct = poly.centroid
            c0 = cell_of(ct.x, ct.y)
            best_c = None
            for r_ in range(0, 3):
                for dy in range(-r_, r_ + 1):
                    for dx in range(-r_, r_ + 1):
                        c = (c0[0] + dx, c0[1] + dy)
                        if c in road or not (0 <= c[0] < GRID_W and 0 <= c[1] < GRID_H):
                            continue
                        d = ((c[0] + 0.5) * METERS_PER_CELL - ct.x) ** 2 + ((c[1] + 0.5) * METERS_PER_CELL - ct.y) ** 2
                        if best_c is None or d < best_c[0]:
                            best_c = (d, c)
                if best_c:
                    break
            if best_c:
                res.append(list(best_c[1]))
        return res

    out_buildings = []
    for b in buildings:
        o = {"poly": px(b["poly"].exterior.coords), "kind": b["cls"] or ""}
        if b.get("name"):
            o["name"] = b["name"]
        cells = covered_cells(b["poly"]) if b["deliverable"] else []
        if b["deliverable"] and cells:
            o.update({"street": short_name(b["street"]), "number": b["number"],
                      "door": list(b["door"]), "cells": cells})
        if b.get("base"):
            o["base"] = True
        out_buildings.append(o)
    return out_buildings


def place_traffic_lights(junction_points, road, base_door):
    lights = []
    for (x, y), streets in junction_points.items():
        nm = {n for n, _ in streets}
        if len(nm) >= 2 and max(rk for _, rk in streets) >= 3:
            c = cell_of(x, y)
            if c in road and all(abs(c[0] - l[0]) + abs(c[1] - l[1]) > 6 for l in lights):
                if abs(c[0] - base_door[0]) + abs(c[1] - base_door[1]) > 4:
                    lights.append(list(c))
    return lights


def make_street_labels(draw_roads, name_idx):
    labels = []
    longest = {}
    for d in draw_roads:
        if d["name"] in name_idx and d["len"] > 60 and d["rank"] >= 2:
            if d["name"] not in longest or d["len"] > longest[d["name"]]["len"]:
                longest[d["name"]] = d
    for nm, d in longest.items():
        pts = list(zip(d["pts"][::2], d["pts"][1::2]))
        # найдовший відрізок лінії — там і підпис
        a, b = max(zip(pts, pts[1:]), key=lambda s: (s[0][0] - s[1][0]) ** 2 + (s[0][1] - s[1][1]) ** 2)
        ang = math.atan2(b[1] - a[1], b[0] - a[0])
        if ang > math.pi / 2:
            ang -= math.pi
        elif ang < -math.pi / 2:
            ang += math.pi
        labels.append({"text": short_name(nm), "x": round((a[0] + b[0]) / 2, 1), "y": round((a[1] + b[1]) / 2, 1),
                       "a": round(ang, 3)})
    return labels


def load_polygons(path, include):
    res = []
    for r in pq.read_table(os.path.join(SRC, path)).to_pylist():
        if not include(r):
            continue
        g = project(wkb.loads(r["geometry"])).intersection(WINDOW)
        for p in parts(g, Polygon):
            if p.area > 150:
                res.append(px(p.simplify(1.5).exterior.coords))
    return res


def main():
    road, draw_roads, junction_points = read_roads()
    road = largest_road_component(road)
    add_nearby_street_names(road)
    names = sorted({v[1] for v in road.values() if v[1]})
    name_idx = {n: i for i, n in enumerate(names)}

    buildings, houses, base = prepare_buildings(road)
    out_buildings = encode_buildings(buildings, road)
    lights = place_traffic_lights(junction_points, road, base["door"])
    labels = make_street_labels(draw_roads, name_idx)

    green = load_polygons("landuse.parquet", lambda r: r["class"] in GREEN_CLASSES or r["subtype"] in ("park", "recreation"))
    water = load_polygons("water.parquet", lambda r: r["subtype"] in ("river", "lake", "pond", "reservoir", "water", "canal") or r["class"] in ("river", "water", "pond", "riverbank", "basin"))

    data = {
        "name": "Вінниця, центр (Соборна вулиця)",
        "attribution": "Дані карти © OpenStreetMap contributors (ODbL), через Overture Maps",
        "meters_per_cell": METERS_PER_CELL,
        "cell_px": CELL_PX,
        "w": GRID_W, "h": GRID_H,
        "streets": names,
        "road": [[c[0], c[1], v[0], name_idx[v[1]] if v[1] else -1,
                  name_idx[v[2]] if len(v) > 2 else -1] for c, v in sorted(road.items())],
        "road_lines": [{"rank": d["rank"], "pts": d["pts"]} for d in sorted(draw_roads, key=lambda d: d["rank"])],
        "labels": labels,
        "buildings": out_buildings,
        "base": {"door": list(base["door"])},
        "lights": lights,
        "green": green,
        "water": water,
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    print(f"roads {len(road)} cells, streets {len(names)}, buildings {len(out_buildings)}, "
          f"houses {len(houses)}, lights {len(lights)}, green {len(green)}, water {len(water)}, "
          f"size {os.path.getsize(OUT) // 1024} KB")


if __name__ == "__main__":
    main()
