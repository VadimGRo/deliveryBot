class_name CityMap
extends Node2D
## Місто-сітка: дороги, квартали з будинками, парки, база робота, дорожні роботи.
## Дороги проходять по кожній третій клітинці, між ними квартали 2×2.

signal house_clicked(house: House, quick: bool)

const CELL := 40
const H_STREETS: Array[String] = ["Садова", "Шевченка", "Лесі Українки", "Франка", "Соборна", "Липова", "Миру", "Козацька"]
const V_STREETS: Array[String] = ["Київська", "Квітнева", "Паркова", "Шкільна", "Зелена", "Ринкова", "Вишнева", "Лугова", "Сонячна", "Річкова", "Тиха", "Кленова"]
const ROOF_COLORS: Array[Color] = [
    Color("#c0603f"), Color("#d8a24a"), Color("#8e5a9b"), Color("#4f8a8b"),
    Color("#b5455b"), Color("#6b8e4e"), Color("#cf7b54"), Color("#5c7aa8"),
]

var blocks_x := 9
var blocks_y := 6
var W := 0
var H := 0
var base_block := Vector2i.ZERO
var base_cell := Vector2i.ZERO
var parks := {}                 # Vector2i(блок) -> true
var houses: Array[House] = []
var house_by_cell := {}         # Vector2i -> House
var road_cells: Array[Vector2i] = []

## Дорожні роботи: клітинка -> секунд до завершення (-1 = поставив гравець, безстроково).
var roadworks := {}
var random_roadworks := true
var max_random_roadworks := 3
var _rw_timer := 6.0

## Хто зараз займає клітинку дороги: клітинка -> id ("robot" або "a12").
var occupied := {}

## Світлофори на частині перехресть: клітинка -> зсув фази (с).
## Фаза: половину періоду зелене по горизонталі, половину — по вертикалі.
var lights := {}
var traffic_lights := true
const LIGHT_PERIOD := 9.0
var _light_t := 0.0

var selected_house: House = null
var hover_cell := Vector2i(-1, -1)
var robot: Node = null          # Robot, для малювання маркерів замовлень
var _flash := {}                # House.id -> секунд показувати «доставлено»
var _font: Font
var _overlay: Node2D


func _ready() -> void:
    _font = ThemeDB.fallback_font
    _overlay = Node2D.new()
    _overlay.z_index = 10
    add_child(_overlay)
    _overlay.draw.connect(_draw_overlay)


# ---------------------------------------------------------------- генерація

func generate(seed_value: int) -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = seed_value
    W = blocks_x * 3 + 1
    H = blocks_y * 3 + 1
    base_block = Vector2i(int(blocks_x * 0.5), int(blocks_y * 0.5))
    base_cell = Vector2i(base_block.x * 3 + 1, base_block.y * 3)

    road_cells.clear()
    for y in H:
        for x in W:
            if is_road(Vector2i(x, y)):
                road_cells.append(Vector2i(x, y))

    # світлофори — окремий генератор, щоб не змінювати розташування будинків
    lights.clear()
    var lrng := RandomNumberGenerator.new()
    lrng.seed = seed_value * 31 + 5
    for c in road_cells:
        if c.x % 3 == 0 and c.y % 3 == 0 and c.x > 0 and c.y > 0 and c.x < W - 1 and c.y < H - 1:
            if not near_base(c, 3) and lrng.randf() < 0.35:
                lights[c] = lrng.randf() * LIGHT_PERIOD

    parks.clear()
    houses.clear()
    house_by_cell.clear()
    var counters := {}
    for by in blocks_y:
        for bx in blocks_x:
            var b := Vector2i(bx, by)
            if b == base_block:
                continue
            if rng.randf() < 0.12 and b.distance_to(base_block) > 1.5:
                parks[b] = true
                continue
            for ly in [1, 2]:
                for lx in [1, 2]:
                    var c := Vector2i(bx * 3 + lx, by * 3 + ly)
                    var door_h := Vector2i(c.x, c.y - 1) if ly == 1 else Vector2i(c.x, c.y + 1)
                    var door_v := Vector2i(c.x - 1, c.y) if lx == 1 else Vector2i(c.x + 1, c.y)
                    var h := House.new()
                    h.id = houses.size()
                    h.cell = c
                    h.door = door_h if rng.randf() < 0.5 else door_v
                    h.street = street_name(h.door)
                    counters[h.street] = int(counters.get(h.street, 0)) + 1
                    h.number = counters[h.street]
                    h.color = ROOF_COLORS[rng.randi() % ROOF_COLORS.size()]
                    houses.append(h)
                    house_by_cell[c] = h


# ---------------------------------------------------------------- запити

func in_bounds(c: Vector2i) -> bool:
    return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H


func is_road(c: Vector2i) -> bool:
    return in_bounds(c) and (c.x % 3 == 0 or c.y % 3 == 0)


func has_roadworks(c: Vector2i) -> bool:
    return roadworks.has(c)


## Чи може робот/транспорт у принципі проїхати клітинкою (без урахування трафіку).
func is_drivable(c: Vector2i) -> bool:
    return is_road(c) and not roadworks.has(c)


## Чи зелене світло для руху по горизонталі на перехресті c.
func horizontal_green(c: Vector2i) -> bool:
    return fmod(_light_t + float(lights[c]), LIGHT_PERIOD) < LIGHT_PERIOD * 0.5


## Чи горить червоне для того, хто в'їжджає в клітинку c у напрямку dir.
func is_red_for(c: Vector2i, dir: Vector2i) -> bool:
    if not traffic_lights or not lights.has(c):
        return false
    return (dir.x != 0) != horizontal_green(c)


func near_base(c: Vector2i, r: int) -> bool:
    return absi(c.x - base_cell.x) + absi(c.y - base_cell.y) <= r


func cell_center(c: Vector2i) -> Vector2:
    return Vector2(c) * CELL + Vector2(CELL, CELL) * 0.5


func world_to_cell(p: Vector2) -> Vector2i:
    return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func street_name(c: Vector2i) -> String:
    var hs := H_STREETS[int(c.y / 3.0) % H_STREETS.size()]
    var vs := V_STREETS[int(c.x / 3.0) % V_STREETS.size()]
    if c.y % 3 == 0 and c.x % 3 == 0:
        return "%s / %s" % [hs, vs]
    if c.y % 3 == 0:
        return hs
    return vs


func houses_at_door(door: Vector2i) -> Array[House]:
    var res: Array[House] = []
    for h in houses:
        if h.door == door:
            res.append(h)
    return res


# ---------------------------------------------------------------- трафік / зайнятість

func reserve(c: Vector2i, who: String) -> void:
    occupied[c] = who


func release(c: Vector2i, who: String) -> void:
    if occupied.get(c, "") == who:
        occupied.erase(c)


func is_occupied_by_other(c: Vector2i, who: String) -> bool:
    return occupied.has(c) and occupied[c] != who


# ---------------------------------------------------------------- дорожні роботи

func can_place_roadworks(c: Vector2i) -> bool:
    return is_road(c) and not near_base(c, 1) and not occupied.has(c) and not roadworks.has(c)


func toggle_roadworks(c: Vector2i) -> void:
    if roadworks.has(c):
        roadworks.erase(c)
        GameLog.add("Перешкоду прибрано: вул. " + street_name(c))
    elif can_place_roadworks(c):
        roadworks[c] = -1.0
        GameLog.add("[color=#ffb347]Гравець перекрив дорогу:[/color] вул. " + street_name(c))
    elif is_road(c):
        GameLog.add("Тут не можна поставити перешкоду (зайнято або поруч із базою)")


func _process(delta: float) -> void:
    _light_t += delta
    for c in roadworks.keys():
        var left: float = roadworks[c]
        if left < 0.0:
            continue
        left -= delta
        if left <= 0.0:
            roadworks.erase(c)
            GameLog.add("Ремонт завершено: вул. " + street_name(c))
        else:
            roadworks[c] = left

    if random_roadworks:
        _rw_timer -= delta
        if _rw_timer <= 0.0:
            _rw_timer = randf_range(7.0, 13.0)
            _spawn_random_roadworks()

    for id in _flash.keys():
        _flash[id] = float(_flash[id]) - delta
        if _flash[id] <= 0.0:
            _flash.erase(id)

    queue_redraw()
    _overlay.queue_redraw()


func _spawn_random_roadworks() -> void:
    var temp := 0
    for c in roadworks:
        if roadworks[c] >= 0.0:
            temp += 1
    if temp >= max_random_roadworks:
        return
    for i in 40:
        var c := road_cells[randi() % road_cells.size()]
        if near_base(c, 2) or not can_place_roadworks(c):
            continue
        roadworks[c] = randf_range(18.0, 35.0)
        GameLog.add("[color=#ffb347]Дорожні роботи:[/color] вул. " + street_name(c))
        return


func flash_house(h: House) -> void:
    _flash[h.id] = 2.5


# ---------------------------------------------------------------- ввід

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion:
        hover_cell = world_to_cell(get_local_mouse_position())
    elif event is InputEventMouseButton and event.pressed:
        var c := world_to_cell(get_local_mouse_position())
        if not in_bounds(c):
            return
        if event.button_index == MOUSE_BUTTON_LEFT and house_by_cell.has(c):
            house_clicked.emit(house_by_cell[c], event.shift_pressed)
            get_viewport().set_input_as_handled()
        elif event.button_index == MOUSE_BUTTON_RIGHT and is_road(c):
            toggle_roadworks(c)
            get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- малювання

func _draw() -> void:
    var full := Rect2(Vector2.ZERO, Vector2(W, H) * CELL)
    draw_rect(full, Color("#7aa95c"))

    # дороги
    var road_col := Color("#474c56")
    var line_col := Color(0.9, 0.88, 0.7, 0.55)
    for c in road_cells:
        var r := Rect2(Vector2(c) * CELL, Vector2(CELL, CELL))
        draw_rect(r, road_col)
        var ctr := cell_center(c)
        var horiz := c.y % 3 == 0
        var vert := c.x % 3 == 0
        if horiz and not vert:
            draw_line(ctr - Vector2(9, 0), ctr + Vector2(9, 0), line_col, 2.0)
        elif vert and not horiz:
            draw_line(ctr - Vector2(0, 9), ctr + Vector2(0, 9), line_col, 2.0)

    # квартали
    for by in blocks_y:
        for bx in blocks_x:
            var b := Vector2i(bx, by)
            var br := Rect2(Vector2(bx * 3 + 1, by * 3 + 1) * CELL, Vector2(2, 2) * CELL)
            if b == base_block:
                _draw_base(br)
            elif parks.has(b):
                _draw_park(br, b)
            else:
                draw_rect(br, Color("#d8d2c2"))

    for h in houses:
        _draw_house(h)

    # клітинка бази на дорозі (зарядна станція)
    var bc := cell_center(base_cell)
    draw_circle(bc, 15, Color("#2d6a8f"))
    draw_circle(bc, 15, Color("#9fd3f0"), false, 2.0, true)
    _text("Z", bc + Vector2(0, 5), 14, Color("#9fd3f0"))

    for c in roadworks:
        _draw_roadworks(c, roadworks[c])

    if traffic_lights:
        for c in lights:
            _draw_light(c)

    _draw_order_pins()


func _draw_light(c: Vector2i) -> void:
    var ctr := cell_center(c)
    var hg := horizontal_green(c)
    var phase := fmod(_light_t + float(lights[c]), LIGHT_PERIOD * 0.5)
    var yellow := phase > LIGHT_PERIOD * 0.5 - 1.0
    var green_col := Color("#ffd166") if yellow else Color("#57e389")
    var red_col := Color("#ff4d4d")
    var h_col := green_col if hg else red_col
    var v_col := red_col if hg else green_col
    # стоп-лінії: ліворуч/праворуч — для руху по горизонталі, згори/знизу — по вертикалі
    var e := CELL * 0.5 - 3.0
    var l := 12.0
    for sx in [-1.0, 1.0]:
        var x: float = ctr.x + sx * e
        draw_line(Vector2(x, ctr.y - l), Vector2(x, ctr.y + l), Color(0.05, 0.05, 0.07), 7.0)
        draw_line(Vector2(x, ctr.y - l + 1), Vector2(x, ctr.y + l - 1), h_col, 4.0)
    for sy in [-1.0, 1.0]:
        var y: float = ctr.y + sy * e
        draw_line(Vector2(ctr.x - l, y), Vector2(ctr.x + l, y), Color(0.05, 0.05, 0.07), 7.0)
        draw_line(Vector2(ctr.x - l + 1, y), Vector2(ctr.x + l - 1, y), v_col, 4.0)


func _draw_base(r: Rect2) -> void:
    draw_rect(r.grow(-3), Color("#2d6a8f"))
    draw_rect(r.grow(-3), Color("#9fd3f0"), false, 2.0)
    _text("БАЗА", r.get_center() + Vector2(0, -2), 18, Color.WHITE)
    _text("склад", r.get_center() + Vector2(0, 16), 11, Color("#cfe7f5"))


func _draw_park(r: Rect2, b: Vector2i) -> void:
    draw_rect(r, Color("#5f9a49"))
    var rng := RandomNumberGenerator.new()
    rng.seed = b.x * 92821 + b.y * 6151
    for i in 6:
        var p := r.position + Vector2(rng.randf_range(12, r.size.x - 12), rng.randf_range(12, r.size.y - 12))
        draw_circle(p, rng.randf_range(7, 11), Color("#3f7a35"))
        draw_circle(p + Vector2(-2, -2), 4, Color("#6fb35a"))


func _draw_house(h: House) -> void:
    var r := Rect2(Vector2(h.cell) * CELL, Vector2(CELL, CELL)).grow(-5)
    draw_rect(r.grow(1), Color(0, 0, 0, 0.25))
    draw_rect(r, h.color)
    draw_rect(r, h.color.darkened(0.35), false, 2.0)
    # двері — маленька смужка з боку дороги
    var dir := Vector2(h.door - h.cell)
    var dp := cell_center(h.cell) + dir * (CELL * 0.5 - 5)
    var ds := Vector2(10, 4) if dir.y != 0 else Vector2(4, 10)
    draw_rect(Rect2(dp - ds * 0.5, ds), Color("#3a2a1a"))
    _text(str(h.number), r.get_center() + Vector2(0, 5), 14, Color(1, 1, 1, 0.9))

    if h == selected_house:
        draw_rect(r.grow(4), Color("#ffe066"), false, 3.0)
    elif h.cell == hover_cell:
        draw_rect(r.grow(3), Color(1, 1, 1, 0.8), false, 2.0)

    if _flash.has(h.id):
        var a: float = clampf(_flash[h.id], 0.0, 1.0)
        draw_circle(r.get_center(), 14, Color(0.2, 0.8, 0.35, a))
        draw_polyline(PackedVector2Array([r.get_center() + Vector2(-7, 0), r.get_center() + Vector2(-2, 6), r.get_center() + Vector2(8, -6)]), Color(1, 1, 1, a), 3.0)


func _draw_roadworks(c: Vector2i, left: float) -> void:
    var r := Rect2(Vector2(c) * CELL, Vector2(CELL, CELL)).grow(-3)
    draw_rect(r, Color("#f28c28"))
    for i in 4:
        var x := r.position.x + i * 10.0
        draw_line(Vector2(x, r.end.y), Vector2(minf(x + 12, r.end.x), r.position.y), Color("#fff4e0"), 3.0)
    draw_rect(r, Color("#7a3d00"), false, 2.0)
    var ctr := r.get_center()
    draw_colored_polygon(PackedVector2Array([ctr + Vector2(0, -12), ctr + Vector2(9, 10), ctr + Vector2(-9, 10)]), Color("#e63946"))
    draw_line(ctr + Vector2(-5, 3), ctr + Vector2(5, 3), Color.WHITE, 2.0)
    if left >= 0.0:
        _text("%d" % ceili(left), r.position + Vector2(r.size.x - 8, 11), 11, Color.BLACK)


func _draw_order_pins() -> void:
    if robot == null:
        return
    var per_house := {}
    for o: Order in robot.cargo:
        if o.status == Order.Status.DELIVERED:
            continue
        if not per_house.has(o.house.id):
            per_house[o.house.id] = []
        per_house[o.house.id].append(o)
    for hid in per_house:
        var list: Array = per_house[hid]
        var h := houses[hid]
        var base_p := Vector2(h.cell) * CELL + Vector2(CELL - 7, 7)
        for i in list.size():
            var o: Order = list[i]
            var p := base_p + Vector2(-i * 9, 0)
            draw_circle(p, 6, Color("#ff8fab") if o.urgent else Color(0, 0, 0, 0.5))
            draw_circle(p, 5, o.product_color() if o.status == Order.Status.PENDING else Color(0.5, 0.5, 0.5))


func _draw_overlay() -> void:
    if not in_bounds(hover_cell):
        return
    var lines: Array[String] = []
    if house_by_cell.has(hover_cell):
        var h: House = house_by_cell[hover_cell]
        lines.append(h.address())
        if robot != null:
            for o: Order in robot.cargo:
                if o.house == h and o.status == Order.Status.PENDING:
                    lines.append("  чекає: " + o.product_name() + (" (терміново)" if o.urgent else ""))
        lines.append("ЛКМ — обрати,  Shift+ЛКМ — завантажити")
    elif is_road(hover_cell):
        lines.append("вул. " + street_name(hover_cell))
        if hover_cell == base_cell:
            lines.append("Зарядна станція бази")
        elif lights.has(hover_cell) and traffic_lights:
            lines.append("Перехрестя зі світлофором")
        elif roadworks.has(hover_cell):
            lines.append("ПКМ — прибрати перешкоду")
        else:
            lines.append("ПКМ — перекрити дорогу")
    else:
        return
    var fs := 13
    var w := 0.0
    for l in lines:
        w = maxf(w, _font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
    var p := cell_center(hover_cell) + Vector2(18, 14)
    var size := Vector2(w + 16, lines.size() * 17 + 8)
    if p.x + size.x > W * CELL:
        p.x -= size.x + 36
    if p.y + size.y > H * CELL:
        p.y -= size.y + 28
    _overlay.draw_rect(Rect2(p, size), Color(0.08, 0.09, 0.11, 0.92))
    _overlay.draw_rect(Rect2(p, size), Color(1, 1, 1, 0.25), false, 1.0)
    for i in lines.size():
        _overlay.draw_string(_font, p + Vector2(8, 18 + i * 17), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE if i == 0 else Color(0.8, 0.84, 0.9))


func _text(s: String, center_baseline: Vector2, size: int, col: Color) -> void:
    var w := 200.0
    draw_string(_font, center_baseline - Vector2(w * 0.5, 0), s, HORIZONTAL_ALIGNMENT_CENTER, w, size, col)
