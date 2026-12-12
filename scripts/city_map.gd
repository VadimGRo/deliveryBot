class_name CityMap
extends Node2D
## Карта реального міста (фрагмент центру Вінниці) з даних OpenStreetMap.
## Для логіки місто — сітка клітинок (дороги, будинки), для краси — справжні
## лінії вулиць, контури будинків, парки й річка. Дані готує tools/build_city.py.

signal house_clicked(house: House, mode: int)   # mode: 0 — обрати, 1 — додати/прибрати з вибору, 2 — одразу завантажити
signal house_ambiguous(candidates: Array, mode: int)   # під курсором кілька адрес — гравець обирає зі списку
signal roadworks_changed

const CELL := 16
const MAP_FILE := "res://data/vinnytsia.json"
const KIND_COLORS := {
    "apartments": Color("#c98b6b"), "residential": Color("#c98b6b"), "dormitory": Color("#c98b6b"),
    "house": Color("#d9a066"), "detached": Color("#d9a066"), "semidetached_house": Color("#d9a066"), "terrace": Color("#d9a066"),
    "retail": Color("#b97aa8"), "commercial": Color("#b97aa8"), "office": Color("#8b8fc9"),
    "hotel": Color("#7fb0c9"), "civic": Color("#9fa86b"), "public": Color("#9fa86b"),
}
const DEFAULT_HOUSE_COLOR := Color("#cf9a76")

var W := 0
var H := 0
var meters_per_cell := 20.0
var city_name := ""
var attribution := ""
var base_cell := Vector2i.ZERO
var houses: Array[House] = []
var house_cells := {}           # Vector2i -> Array[House]: усі будинки, що займають клітинку
var _pick_index := {}           # Vector2i -> Array[House]: будинки, чий контур (габарит) заходить у клітинку
var road_cells: Array[Vector2i] = []
var _road := {}                 # Vector2i -> [ранг, індекс вулиці, індекс найближчої вулиці]
var _streets: Array[String] = []
var _road_lines: Array = []     # [ранг, PackedVector2Array]
var _labels: Array = []
var _other_buildings: Array[PackedVector2Array] = []
var _base_polygon := PackedVector2Array()
var base_dock := Vector2.ZERO        # місце в гаражі бази, куди робот заїжджає між рейсами (лише показ)
var base_dir := Vector2.UP           # напрямок від дверей бази вглиб гаража
const GARAGE_SIZE := Vector2(26, 24) # гараж: глибина × ширина (пікселі карти), в'їзд — з боку дверей
var _green: Array[PackedVector2Array] = []
var _water: Array[PackedVector2Array] = []

## Дорожні роботи: клітинка -> секунд до завершення (-1 = поставив гравець, безстроково).
var roadworks := {}
var roadworks_version := 0
var yield_cell := Callable()    # Traffic.yield_cell: попросити агента звільнити клітинку
var random_roadworks := true
var max_random_roadworks := 5
var _rw_timer := 6.0

## Хто зараз займає клітинку дороги: клітинка -> id ("robot" або "a12").
var occupied := {}

## Світлофори на перехрестях реальних вулиць: клітинка -> зсув фази (с).
var lights := {}
var traffic_lights := true
const LIGHT_PERIOD := 9.0
var _light_t := 0.0

var selected_houses: Array[House] = []
var hover_cell := Vector2i(-1, -1)
var hover_pos := Vector2(-1, -1)
var hover_houses: Array = []
var robot: Node = null          # Robot, для малювання маркерів замовлень
var _flash := {}                # House.id -> секунд показувати «доставлено»
var _font: Font
var _static: Node2D
var _overlay: Node2D


func _ready() -> void:
    _font = ThemeDB.fallback_font
    # нерухомий шар (вулиці, будинки) малюється один раз
    _static = Node2D.new()
    _static.show_behind_parent = true
    add_child(_static)
    _static.draw.connect(_draw_static)
    _overlay = Node2D.new()
    _overlay.z_index = 10
    add_child(_overlay)
    _overlay.draw.connect(_draw_overlay)


# завантаження

## Завантажити карту. Повертає текст помилки або "" (гра покаже помилку замість падіння).
func load_city(path := MAP_FILE) -> String:
    if not FileAccess.file_exists(path):
        return "Файл карти не знайдено: %s" % path
    var text := FileAccess.get_file_as_string(path)
    var json := JSON.new()
    if json.parse(text) != OK:
        return "Файл карти %s пошкоджений: %s (рядок %d)" % [path, json.get_error_message(), json.get_error_line()]
    if not json.data is Dictionary:
        return "Файл карти %s має неправильний формат (очікувався об'єкт JSON)" % path
    var data: Dictionary = json.data
    for key in ["w", "h", "meters_per_cell", "streets", "road", "base", "buildings"]:
        if not data.has(key):
            return "У файлі карти %s немає поля «%s»" % [path, key]
    var err := _parse_city(data)
    if err != "":
        return "Файл карти %s: %s" % [path, err]
    if road_cells.is_empty() or houses.is_empty():
        return "Файл карти %s не містить доріг або адрес" % path
    return ""


func _parse_city(data: Dictionary) -> String:
    if not (data["base"] is Dictionary and data["base"].has("door")):
        return "немає дверей бази"
    W = data["w"]
    H = data["h"]
    meters_per_cell = data["meters_per_cell"]
    city_name = str(data.get("name", "місто"))
    attribution = str(data.get("attribution", ""))
    Economics.meters_per_cell = meters_per_cell
    _streets.assign(data["streets"])

    _load_roads(data)
    _load_terrain(data)
    var base_door: Array = data["base"]["door"]
    base_cell = Vector2i(int(base_door[0]), int(base_door[1]))
    if not _road.has(base_cell):
        return "двері бази не на дорозі"

    _load_buildings(data["buildings"])
    var inner := _find_dock()
    var door := cell_center(base_cell)
    base_dir = (inner - door).normalized() if inner.distance_to(door) > 0.5 else Vector2.UP
    base_dock = door + base_dir * (CELL * 0.5 + GARAGE_SIZE.x * 0.5 - 2.0)
    _load_traffic_lights(data.get("lights", []))
    _static.queue_redraw()
    return ""


func _load_roads(data: Dictionary) -> void:
    road_cells.clear()
    _road.clear()
    for road in data["road"]:
        var cell := Vector2i(int(road[0]), int(road[1]))
        _road[cell] = [int(road[2]), int(road[3]), int(road[4])]
        road_cells.append(cell)

    _road_lines.clear()
    for line in data.get("road_lines", []):
        _road_lines.append([int(line["rank"]), _pts(line["pts"])])


func _load_terrain(data: Dictionary) -> void:
    _labels = data.get("labels", [])
    _green.clear()
    for points in data.get("green", []):
        _green.append(_pts(points))
    _water.clear()
    for points in data.get("water", []):
        _water.append(_pts(points))


func _load_buildings(buildings: Array) -> void:
    houses.clear()
    house_cells.clear()
    _pick_index.clear()
    _other_buildings.clear()
    for building in buildings:
        var polygon := _pts(building["poly"])
        if building.get("base", false):
            _base_polygon = polygon
            continue
        if not building.has("street") or (building["cells"] as Array).is_empty():
            _other_buildings.append(polygon)
            continue
        var house := House.new()
        house.id = houses.size()
        house.polygon = polygon
        house.kind = building["kind"]
        house.title = building.get("name", "")
        house.street = building["street"]
        house.number = int(building["number"])
        house.door = Vector2i(int(building["door"][0]), int(building["door"][1]))
        for coords in building["cells"]:
            var cell := Vector2i(int(coords[0]), int(coords[1]))
            house.cells.append(cell)
            if not house_cells.has(cell):
                house_cells[cell] = []
            house_cells[cell].append(house)
        house.cell = house.cells[0]
        var center_sum := Vector2.ZERO
        for point in polygon:
            center_sum += point
        house.center = center_sum / maxf(1.0, polygon.size())
        house.color = KIND_COLORS.get(house.kind, DEFAULT_HOUSE_COLOR)
        houses.append(house)
        _index_for_pick(house)


## Кути гаража бази: [перед-ліво, перед-право, зад-право, зад-ліво] (перед — край дороги біля дверей).
func garage_corners() -> PackedVector2Array:
    var front := cell_center(base_cell) + base_dir * (CELL * 0.5 - 2.0)
    var side := base_dir.orthogonal() * GARAGE_SIZE.y * 0.5
    var back := base_dir * GARAGE_SIZE.x
    return PackedVector2Array([front - side, front + side, front + side + back, front - side + back])


## Точка всередині будівлі бази поблизу дверей, де робот поміщається (≈ 7 px до стін).
## Немає контуру бази — робот лишається на клітинці дверей, як раніше.
func _find_dock() -> Vector2:
    var door := cell_center(base_cell)
    if _base_polygon.size() < 3:
        return door
    var lo := _base_polygon[0]
    var hi := _base_polygon[0]
    for p in _base_polygon:
        lo = lo.min(p)
        hi = hi.max(p)
    var best := door
    var best_score := -INF
    var y := lo.y
    while y <= hi.y:
        var x := lo.x
        while x <= hi.x:
            var q := Vector2(x, y)
            if Geometry2D.is_point_in_polygon(q, _base_polygon):
                var edge := INF
                for i in _base_polygon.size():
                    var a := _base_polygon[i]
                    var b := _base_polygon[(i + 1) % _base_polygon.size()]
                    edge = minf(edge, q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)))
                var score := minf(edge, 7.0) * 3.0 - q.distance_to(door) * 0.1
                if score > best_score:
                    best_score = score
                    best = q
            x += 1.0
        y += 1.0
    return best


func _load_traffic_lights(light_positions: Array) -> void:
    lights.clear()
    var rng := RandomNumberGenerator.new()
    rng.seed = 12345
    for coords in light_positions:
        lights[Vector2i(int(coords[0]), int(coords[1]))] = rng.randf() * LIGHT_PERIOD


func _index_for_pick(h: House) -> void:
    var cells_set := {}
    for c in h.cells:
        cells_set[c] = true
    if h.polygon.size() >= 3:
        var lo := h.polygon[0]
        var hi := h.polygon[0]
        for p in h.polygon:
            lo = lo.min(p)
            hi = hi.max(p)
        var a := world_to_cell(lo)
        var b := world_to_cell(hi)
        for y in range(a.y, b.y + 1):
            for x in range(a.x, b.x + 1):
                cells_set[Vector2i(x, y)] = true
    for c in cells_set:
        if not _pick_index.has(c):
            _pick_index[c] = []
        _pick_index[c].append(h)


func _pts(flat: Array) -> PackedVector2Array:
    var res := PackedVector2Array()
    for i in range(0, flat.size() - 1, 2):
        res.append(Vector2(flat[i], flat[i + 1]))
    return res


# запити

func in_bounds(c: Vector2i) -> bool:
    return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H


func is_road(c: Vector2i) -> bool:
    return _road.has(c)


## Ранг дороги: 5 — магістраль ... 1 — проїзд у двір.
func road_rank(c: Vector2i) -> int:
    return _road[c][0] if _road.has(c) else 0


func has_roadworks(c: Vector2i) -> bool:
    return roadworks.has(c)


## Чи може робот/транспорт у принципі проїхати клітинкою (без урахування трафіку).
func is_drivable(c: Vector2i) -> bool:
    return _road.has(c) and not roadworks.has(c)


## Чи зелене світло для руху «вздовж осі X» на перехресті c.
func horizontal_green(c: Vector2i) -> bool:
    return fmod(_light_t + float(lights[c]), LIGHT_PERIOD) < LIGHT_PERIOD * 0.5


## Чи горить червоне для того, хто в'їжджає в клітинку c у напрямку dir.
func is_red_for(c: Vector2i, dir: Vector2i) -> bool:
    if not traffic_lights or not lights.has(c):
        return false
    return (absi(dir.x) >= absi(dir.y)) != horizontal_green(c)


## Де робот зупиняється, щоб віддати посилку: біля дверей, а якщо там ремонт —
## на сусідній вільній клітинці дороги.
func stop_cell(door: Vector2i) -> Vector2i:
    if is_drivable(door):
        return door
    for d in Pathfinder.DIRS:
        if is_drivable(door + d):
            return door + d
    return door


## Будинки під точкою p (координати карти). Спершу точне потрапляння в контур;
## якщо курсор поза всіма контурами — усі будинки цієї клітинки.
func pick_houses(p: Vector2) -> Array:
    var c := world_to_cell(p)
    var hits: Array = []
    for h in _pick_index.get(c, []):
        if h.polygon.size() >= 3 and Geometry2D.is_point_in_polygon(p, h.polygon):
            hits.append(h)
    if hits.is_empty():
        hits = (house_cells.get(c, []) as Array).duplicate()
    return hits


func near_base(c: Vector2i, r: int) -> bool:
    return absi(c.x - base_cell.x) + absi(c.y - base_cell.y) <= r


func cell_center(c: Vector2i) -> Vector2:
    return Vector2(c) * CELL + Vector2(CELL, CELL) * 0.5


func world_to_cell(p: Vector2) -> Vector2i:
    return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


## Назва вулиці для клітинки дороги (або найближчої вулиці для проїздів без назви).
func street_name(c: Vector2i) -> String:
    if not _road.has(c):
        return "?"
    var r: Array = _road[c]
    if int(r[1]) >= 0:
        return _streets[int(r[1])]
    if int(r[2]) >= 0:
        return "проїзд біля: " + _streets[int(r[2])]
    return "двір / проїзд"


# трафік / зайнятість

func reserve(c: Vector2i, who: String) -> void:
    occupied[c] = who


func release(c: Vector2i, who: String) -> void:
    if occupied.get(c, "") == who:
        occupied.erase(c)


func is_occupied_by_other(c: Vector2i, who: String) -> bool:
    return occupied.has(c) and occupied[c] != who


# дорожні роботи

func can_place_roadworks(c: Vector2i) -> bool:
    return is_road(c) and not near_base(c, 2) and not occupied.has(c) and not roadworks.has(c)


func toggle_roadworks(c: Vector2i) -> void:
    if roadworks.has(c):
        remove_roadworks(c)
    elif can_place_roadworks(c):
        roadworks[c] = -1.0
        _roadworks_changed()
        GameLog.add("[color=#ffb347]Гравець перекрив дорогу:[/color] %s (%d, %d)" % [street_name(c), c.x, c.y])
    elif is_road(c):
        GameLog.add("Тут не можна поставити перешкоду (зайнято або поруч із базою)")


func remove_roadworks(c: Vector2i) -> void:
    if roadworks.erase(c):
        _roadworks_changed()
        GameLog.add("Перешкоду прибрано: " + street_name(c))


func _roadworks_changed() -> void:
    roadworks_version += 1
    roadworks_changed.emit()


func _process(_delta: float) -> void:
    queue_redraw()
    _overlay.queue_redraw()


## Один крок симуляції (фіксований dt): світлофори, ремонти, анімація доставки.
func sim_tick(delta: float) -> void:
    _light_t += delta
    for c in roadworks.keys():
        var left: float = roadworks[c]
        if left < 0.0:
            continue
        left -= delta
        if left <= 0.0:
            roadworks.erase(c)
            _roadworks_changed()
            GameLog.add("Ремонт завершено: " + street_name(c))
        else:
            roadworks[c] = left

    if random_roadworks:
        _rw_timer -= delta
        if _rw_timer <= 0.0:
            _rw_timer = randf_range(6.0, 11.0)
            _spawn_random_roadworks()

    for id in _flash.keys():
        _flash[id] = float(_flash[id]) - delta
        if _flash[id] <= 0.0:
            _flash.erase(id)


func _spawn_random_roadworks() -> void:
    var temp := 0
    for c in roadworks:
        if roadworks[c] >= 0.0:
            temp += 1
    if temp >= max_random_roadworks:
        return
    for i in 40:
        var c := road_cells[randi() % road_cells.size()]
        if near_base(c, 4) or road_rank(c) < 2 or not can_place_roadworks(c):
            continue
        roadworks[c] = randf_range(18.0, 35.0)
        _roadworks_changed()
        GameLog.add("[color=#ffb347]Дорожні роботи:[/color] " + street_name(c))
        return


func flash_house(h: House) -> void:
    _flash[h.id] = 2.5


# ввід

func _unhandled_input(event: InputEvent) -> void:
    if not (event is InputEventMouse) or not is_visible_in_tree():
        return   # у 3D-вигляді карта схована — клік обробляє View3D
    # make_input_local враховує камеру (масштаб, зсув) і масштабування вікна
    var p: Vector2 = (make_input_local(event) as InputEventMouse).position
    if event is InputEventMouseMotion:
        hover_at(p)
    elif event is InputEventMouseButton and event.pressed:
        if click_at(p, event.button_index, event.ctrl_pressed or event.meta_pressed, event.shift_pressed):
            get_viewport().set_input_as_handled()


## Курсор над точкою p (координати карти). hits — будинки під курсором, якщо їх уже знайшов 3D-вигляд.
func hover_at(p: Vector2, hits = null) -> void:
    hover_pos = p
    hover_cell = world_to_cell(p)
    if hits != null:
        hover_houses = hits
    else:
        hover_houses = pick_houses(p) if in_bounds(hover_cell) else []


func clear_hover() -> void:
    hover_cell = Vector2i(-1, -1)
    hover_houses = []


## Клік у точці p (координати карти) — спільний для 2D і 3D. Повертає true, якщо клік оброблено.
## hits — будинки під курсором, якщо їх уже знайшов 3D-вигляд (промінь у дах чи стіну).
func click_at(p: Vector2, button: int, ctrl: bool, shift: bool, hits = null) -> bool:
    var c := world_to_cell(p)
    if not in_bounds(c):
        return false
    var list: Array = []
    if button == MOUSE_BUTTON_LEFT:
        list = hits if hits != null else pick_houses(p)
    if not list.is_empty():
        var mode := 0
        if ctrl:
            mode = 1
        elif shift:
            mode = 2
        if list.size() == 1:
            house_clicked.emit(list[0], mode)
        else:
            house_ambiguous.emit(list, mode)
        return true
    if button == MOUSE_BUTTON_RIGHT and is_road(c):
        toggle_roadworks(c)
        return true
    return false


## Текст підказки під курсором (спільний для 2D і 3D). Порожній — підказки немає.
func hover_lines() -> Array[String]:
    var lines: Array[String] = []
    if not in_bounds(hover_cell):
        return lines
    if hover_houses.size() > 1:
        lines.append("Тут %d адрес:" % hover_houses.size())
        for hh: House in hover_houses.slice(0, 5):
            lines.append("  " + hh.address())
        lines.append("Клікни — обрати адресу зі списку")
    elif hover_houses.size() == 1:
        var h: House = hover_houses[0]
        lines.append(h.address())
        lines.append("  " + (h.title if h.title != "" else h.kind_label()))
        if robot != null:
            for o: Order in robot.cargo:
                if o.house == h and o.status == Order.Status.PENDING:
                    lines.append("  чекає: " + o.product_name() + (" (терміново)" if o.urgent else ""))
        lines.append("ЛКМ — обрати,  Ctrl+ЛКМ — додати до вибору")
        lines.append("Shift+ЛКМ — одразу завантажити товар")
    elif is_road(hover_cell):
        lines.append(street_name(hover_cell))
        if hover_cell == base_cell:
            lines.append("Зарядна станція бази")
        elif lights.has(hover_cell) and traffic_lights:
            lines.append("Перехрестя зі світлофором")
        elif roadworks.has(hover_cell):
            lines.append("ПКМ — прибрати перешкоду")
        else:
            lines.append("ПКМ — перекрити дорогу")
    return lines


## Кольори світлофора: [для руху вздовж X, для руху вздовж Y] (жовтий — перед перемиканням).
func light_colors(c: Vector2i) -> Array[Color]:
    var hg := horizontal_green(c)
    var phase := fmod(_light_t + float(lights[c]), LIGHT_PERIOD * 0.5)
    var yellow := phase > LIGHT_PERIOD * 0.5 - 1.0
    var green_col := Color("#ffd166") if yellow else Color("#57e389")
    var red_col := Color("#ff4d4d")
    return [green_col if hg else red_col, red_col if hg else green_col]


## Дані для 3D-вигляду (лише читання).
func road_lines() -> Array:
    return _road_lines


func street_labels() -> Array:
    return _labels


func other_buildings() -> Array[PackedVector2Array]:
    return _other_buildings


func base_polygon() -> PackedVector2Array:
    return _base_polygon


func green_areas() -> Array[PackedVector2Array]:
    return _green


func water_areas() -> Array[PackedVector2Array]:
    return _water


func flashes() -> Dictionary:
    return _flash


func light_time() -> float:
    return _light_t


# малювання

func _draw_static() -> void:
    _static.draw_rect(Rect2(Vector2.ZERO, Vector2(W, H) * CELL), Color("#8fb573"))
    for p in _green:
        _static.draw_colored_polygon(p, Color("#6fa55a"))
    for p in _water:
        _static.draw_colored_polygon(p, Color("#5b9bd5"))

    # вулиці: спершу темна «обводка», потім полотно дороги
    var widths := {1: 5.0, 2: 9.0, 3: 11.0, 4: 13.0, 5: 15.0}
    for l in _road_lines:
        var pts: PackedVector2Array = l[1]
        if pts.size() > 1:
            _static.draw_polyline(pts, Color("#3a3e46"), float(widths[int(l[0])]) + 3.0, true)
    for l in _road_lines:
        var pts: PackedVector2Array = l[1]
        if pts.size() > 1:
            var rank: int = l[0]
            _static.draw_polyline(pts, Color("#5a5f69") if rank >= 2 else Color("#6c717a"), float(widths[rank]), true)

    for p in _other_buildings:
        _draw_poly(_static, p, Color("#b9b4aa"), Color("#8d887f"))
    for h in houses:
        _draw_poly(_static, h.polygon, h.color, h.color.darkened(0.35))

    if _base_polygon.size() >= 3:
        _draw_poly(_static, _base_polygon, Color("#2d6a8f"), Color("#9fd3f0"))

    # назви вулиць
    for lb in _labels:
        _static.draw_set_transform(Vector2(lb["x"], lb["y"]), float(lb["a"]))
        var t: String = lb["text"]
        var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
        _static.draw_string_outline(_font, Vector2(-w * 0.5, 4), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color(0.15, 0.16, 0.2, 0.85))
        _static.draw_string(_font, Vector2(-w * 0.5, 4), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.92))
    _static.draw_set_transform(Vector2.ZERO)

    # позначка бази
    # над будівлею: між рейсами робот стоїть усередині бази і не закриває напис
    var bc := _poly_center(_base_polygon) if _base_polygon.size() >= 3 else cell_center(base_cell)
    var top := bc.y
    for v in _base_polygon:
        top = minf(top, v.y)
    bc.y = top - 8.0
    _static.draw_string_outline(_font, bc + Vector2(-40, 4), "БАЗА", HORIZONTAL_ALIGNMENT_CENTER, 80, 13, 4, Color("#123047"))
    _static.draw_string(_font, bc + Vector2(-40, 4), "БАЗА", HORIZONTAL_ALIGNMENT_CENTER, 80, 13, Color.WHITE)

    # атрибуція даних (вимога ліцензії ODbL)
    var at := "© OpenStreetMap contributors · Overture Maps"
    var aw := _font.get_string_size(at, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
    var ap := Vector2(W * CELL - aw - 8, H * CELL - 5)
    _static.draw_rect(Rect2(ap + Vector2(-4, -11), Vector2(aw + 8, 15)), Color(0, 0, 0, 0.45))
    _static.draw_string(_font, ap, at, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.85))


func _draw_poly(ci: CanvasItem, p: PackedVector2Array, fill: Color, outline: Color) -> void:
    if p.size() < 3:
        return
    var tri := Geometry2D.triangulate_polygon(p)
    if tri.is_empty():
        return
    ci.draw_colored_polygon(p, fill)
    var closed := p.duplicate()
    if closed[0] != closed[closed.size() - 1]:
        closed.append(closed[0])
    ci.draw_polyline(closed, outline, 1.0)


func _poly_center(p: PackedVector2Array) -> Vector2:
    var s := Vector2.ZERO
    for v in p:
        s += v
    return s / maxf(1.0, p.size())


func _draw() -> void:
    # зарядна станція біля бази
    # гараж бази: робот заїжджає сюди між рейсами й заряджається
    var g := garage_corners()
    draw_colored_polygon(g, Color("#23384a"))
    draw_polyline(PackedVector2Array([g[0], g[3], g[2], g[1]]), Color("#9fd3f0"), 2.0, true)
    draw_line(g[0], g[1], Color("#7fe3ff", 0.6), 1.0)
    var bc := base_dock
    draw_circle(bc, 7, Color("#2d6a8f"))
    draw_circle(bc, 7, Color("#9fd3f0"), false, 1.5, true)

    for c in roadworks:
        _draw_roadworks(c, roadworks[c])

    if traffic_lights:
        for c in lights:
            _draw_light(c)

    # вибрані будинки
    for h in selected_houses:
        _outline(h, Color("#ffe066"), 2.5)
    for hh: House in hover_houses:
        if not selected_houses.has(hh):
            _outline(hh, Color(1, 1, 1, 0.9), 1.5)

    for id in _flash:
        var h := houses[id]
        var a: float = clampf(_flash[id], 0.0, 1.0)
        draw_circle(h.center, 8, Color(0.2, 0.8, 0.35, a))
        draw_polyline(PackedVector2Array([h.center + Vector2(-4, 0), h.center + Vector2(-1, 3), h.center + Vector2(4, -3)]), Color(1, 1, 1, a), 2.0)

    _draw_order_pins()


func _outline(h: House, col: Color, width: float) -> void:
    var closed := h.polygon.duplicate()
    if closed.size() > 1 and closed[0] != closed[closed.size() - 1]:
        closed.append(closed[0])
    draw_polyline(closed, col, width, true)


func _draw_light(c: Vector2i) -> void:
    var ctr := cell_center(c)
    var cols := light_colors(c)
    var h_col := cols[0]
    var v_col := cols[1]
    # стоп-лінії: ліворуч/праворуч — для руху вздовж X, згори/знизу — вздовж Y
    var e := CELL * 0.5
    var l := 5.0
    for sx in [-1.0, 1.0]:
        var x: float = ctr.x + sx * e
        draw_line(Vector2(x, ctr.y - l), Vector2(x, ctr.y + l), Color(0.05, 0.05, 0.07), 5.0)
        draw_line(Vector2(x, ctr.y - l + 1), Vector2(x, ctr.y + l - 1), h_col, 3.0)
    for sy in [-1.0, 1.0]:
        var y: float = ctr.y + sy * e
        draw_line(Vector2(ctr.x - l, y), Vector2(ctr.x + l, y), Color(0.05, 0.05, 0.07), 5.0)
        draw_line(Vector2(ctr.x - l + 1, y), Vector2(ctr.x + l - 1, y), v_col, 3.0)


func _draw_roadworks(c: Vector2i, left: float) -> void:
    var r := Rect2(Vector2(c) * CELL, Vector2(CELL, CELL)).grow(-1)
    draw_rect(r, Color("#f28c28"))
    for i in 3:
        var x := r.position.x + i * 5.0
        draw_line(Vector2(x, r.end.y), Vector2(minf(x + 6, r.end.x), r.position.y), Color("#fff4e0"), 2.0)
    draw_rect(r, Color("#7a3d00"), false, 1.5)
    if left >= 0.0:
        draw_string_outline(_font, r.position + Vector2(0, -2), "%d" % ceili(left), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color.BLACK)
        draw_string(_font, r.position + Vector2(0, -2), "%d" % ceili(left), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ffd166"))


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
        for i in list.size():
            var o: Order = list[i]
            var p := h.center + Vector2((i - (list.size() - 1) * 0.5) * 8, -2)
            draw_circle(p, 5, Color("#ff8fab") if o.urgent else Color(0, 0, 0, 0.6))
            draw_circle(p, 3.6, o.product_color() if o.status == Order.Status.PENDING else Color(0.5, 0.5, 0.5))


func _draw_overlay() -> void:
    var lines := hover_lines()
    if lines.is_empty():
        return
    var fs := 13
    var w := 0.0
    for l in lines:
        w = maxf(w, _font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
    var cam := get_viewport().get_camera_2d()
    var z := cam.zoom.x if cam else 1.0
    var p := cell_center(hover_cell) + Vector2(14, 12) / z
    var size := Vector2(w + 16, lines.size() * 17 + 8)
    _overlay.draw_set_transform(p, 0.0, Vector2.ONE / z)
    _overlay.draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.09, 0.11, 0.92))
    _overlay.draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.25), false, 1.0)
    for i in lines.size():
        _overlay.draw_string(_font, Vector2(8, 18 + i * 17), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE if i == 0 else Color(0.8, 0.84, 0.9))
    _overlay.draw_set_transform(Vector2.ZERO)
