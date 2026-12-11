class_name Robot
extends Node2D
## Автономний робот-кур'єр. Під час рейсу гравець ним не керує:
## робот сам оптимізує порядок адрес, будує шлях (A*), чекає або об'їжджає
## перешкоди, переплановує маршрут, розвозить усі замовлення і повертається на базу.

signal cargo_changed
signal trip_finished(summary: Dictionary)

enum State { AT_BASE, PLANNING, DRIVING, WAITING, DELIVERING, CHARGING }

const ID := "robot"

@export var speed := 6.0                 # клітинок за секунду (1 клітинка ≈ 20 м)
@export var capacity_kg := 15.0
@export var max_slots := 10
@export var drain_per_cell := 0.12       # % заряду на клітинку
@export var charge_per_sec := 12.0       # % заряду за секунду на базі
@export var wait_before_detour := 1.0    # скільки чекати перешкоду перед об'їздом
@export var unreachable_timeout := 8.0   # скільки чекати, якщо адреса відрізана

var map: CityMap
var state: State = State.AT_BASE
var status := "На базі"
var battery := 100.0
var cargo: Array[Order] = []

var cell: Vector2i
var pos: Vector2
var heading := 0.0
var _target_heading := 0.0
var _from: Vector2i
var _moving := false
var _move_t := 0.0

var stops: Array[Vector2i] = []      # двері, які ще треба відвідати, у порядку об'їзду
var goal: Vector2i
var going_home := false
var path: Array[Vector2i] = []       # клітинки до поточної цілі (без поточної)
var _leg_status := ""
var _timer := 0.0
var _wait_time := 0.0
var _stuck_time := 0.0              # скільки стоїмо перед перешкодою без руху
var _blocked_time := 0.0
var _retry := 0.0
var _deferred := {}
var _order_seq := 0
var _trip_cells := 0.0      # пройдено за рейс, у клітинках (діагональ ≈ 1.4)
var _trip_delivered := 0
var _trip_time := 0.0
var _trip_replans := 0
var _trip_battery_start := 0.0
var _trip_plan := {}
var _recalled := false
var _recharge := false              # рейс перервано на підзарядку
var _charge_target := 100.0
var _at_red := false
var _sensor_cell := Vector2i(-999, -999)
var _sensor_kind := 0               # 0 — нічого, 1 — перешкода, 2 — червоне світло

var preview := {}                    # попередній план, поки робот на базі

var delivered_total := 0
var failed_total := 0
var trips := 0
var replans := 0
var cells_total := 0.0
var delivery_time_sum := 0.0
var red_stops := 0
var charge_stops := 0
var earned_trip := 0
var model_name := "Кур'єр-Міні"
var has_thermo := false
var has_safe := false
var body_color := Color("#e8f1f5")
var body_size := 0.55


func setup(m: CityMap) -> void:
    apply_stats()
    map = m
    cell = m.base_cell
    _from = cell
    pos = m.cell_center(cell)
    m.reserve(cell, ID)


## Взяти характеристики з гаража (модель + покращення).
func apply_stats() -> void:
    var s := Garage.stats()
    model_name = s["name"]
    capacity_kg = s["capacity"]
    max_slots = s["slots"]
    speed = s["speed"]
    drain_per_cell = s["drain"]
    has_thermo = s["thermo"]
    has_safe = s["safe"]
    body_color = s["color"]
    body_size = s["size"]
    if map != null:
        _cargo_updated()


func slots_used() -> int:
    var n := 0
    for o in pending():
        n += o.slots()
    return n


func has_fragile() -> bool:
    for o in pending():
        if o.product.get("fragile", false):
            return true
    return false


## Швидкість з урахуванням крихкого вантажу.
func effective_speed() -> float:
    return speed * (Catalog.FRAGILE_SPEED if has_fragile() else 1.0)


func is_home() -> bool:
    return state == State.AT_BASE


func pending() -> Array[Order]:
    var res: Array[Order] = []
    for o in cargo:
        if o.status == Order.Status.PENDING:
            res.append(o)
    return res


func load_kg() -> float:
    var s := 0.0
    for o in pending():
        s += o.weight()
    return s


# ================================================================ завантаження на базі

## Повертає текст помилки або "" при успіху.
func add_order(product: Dictionary, house: House, urgent := false) -> String:
    if not is_home():
        return "Робот зараз у рейсі — дочекайся повернення"
    if house == null:
        return "Спершу обери адресу (клікни на будинок)"
    if product.is_empty():
        return "Спершу обери товар"
    if product.get("cold", false) and not has_thermo:
        return "%s потребує термобокса — купи його в гаражі" % product["name"]
    if product.get("safe", false) and not has_safe:
        return "%s — цінний товар, потрібен сейф (гараж)" % product["name"]
    var need := int(product.get("slots", 1))
    if slots_used() + need > max_slots:
        return "Не вистачає відсіків: %s займає %d, вільно %d з %d" % [product["name"], need, max_slots - slots_used(), max_slots]
    var w: float = product["weight"]
    if load_kg() + w > capacity_kg + 0.001:
        return "Перевантаження: %.1f з %.0f кг" % [load_kg() + w, capacity_kg]
    _order_seq += 1
    var o := Order.new()
    o.id = _order_seq
    o.product = product
    o.house = house
    o.urgent = urgent
    cargo.append(o)
    _cargo_updated()
    return ""


func remove_order(o: Order) -> void:
    if not is_home():
        return
    cargo.erase(o)
    _cargo_updated()


func clear_cargo() -> void:
    if not is_home():
        return
    cargo.clear()
    _cargo_updated()


func _cargo_updated() -> void:
    _update_preview()
    cargo_changed.emit()


func _pending_doors() -> Array[Vector2i]:
    var doors: Array[Vector2i] = []
    for o in pending():
        if not doors.has(o.house.door):
            doors.append(o.house.door)
    return doors


func _urgent_doors() -> Dictionary:
    var res := {}
    for o in pending():
        if o.urgent:
            res[o.house.door] = true
    return res


func _update_preview() -> void:
    var doors := _pending_doors()
    preview = {} if doors.is_empty() else plan_route(cell, doors)


## План рейсу: оптимальний порядок дверей + довжина маршруту.
func plan_route(from: Vector2i, doors: Array[Vector2i]) -> Dictionary:
    var nodes: Array[Vector2i] = [from]
    nodes.append_array(doors)
    var n := nodes.size()
    var mat: Array = []
    for i in n:
        var field := Pathfinder.distance_field(nodes[i], map.is_drivable)
        var row: Array[int] = []
        for j in n:
            row.append(int(field.get(nodes[j], Pathfinder.INF)))
        mat.append(row)

    var urgent_doors := _urgent_doors()
    var reachable: Array[int] = []
    var urgent: Array[int] = []
    var normal: Array[int] = []
    var unreachable: Array[Vector2i] = []
    for i in range(1, n):
        if mat[0][i] < Pathfinder.INF:
            reachable.append(i)
            if urgent_doors.has(nodes[i]):
                urgent.append(i)
            else:
                normal.append(i)
        else:
            unreachable.append(nodes[i])

    var order := RouteOptimizer.plan(mat, urgent, normal)
    var ordered: Array[Vector2i] = []
    for i in order:
        ordered.append(nodes[i])

    # повна лінія маршруту для попереднього перегляду
    var line := PackedVector2Array([map.cell_center(from)])
    var cur := from
    var legs: Array[Vector2i] = ordered.duplicate()
    legs.append(map.base_cell)
    for target in legs:
        var leg := Pathfinder.find_path(cur, target, map.is_drivable)
        for k in range(1, leg.size()):
            line.append(map.cell_center(leg[k]))
        cur = target

    ordered.append_array(unreachable)   # відрізані адреси — в кінець, можливо, ремонт закінчиться
    # у таблиці відстані в десятих частках клітинки — переводимо в клітинки
    var length := roundi(RouteOptimizer.length(mat, order) / 10.0)
    return {
        "doors": ordered,
        "urgent": urgent_doors,
        "length": length,
        "naive": roundi(RouteOptimizer.length(mat, reachable) / 10.0),
        "unreachable": unreachable.size(),
        "line": line,
        "eta": length / effective_speed() + ordered.size() * 0.8,
        "first_need": 0.0 if order.is_empty() else (mat[0][order[0]] + mat[order[0]][0]) / 10.0 * drain_per_cell * 1.15,
    }


func energy_needed() -> float:
    if preview.is_empty():
        return 0.0
    return int(preview["length"]) * drain_per_cell * 1.15


func can_start() -> String:
    if not is_home():
        return "Робот уже в рейсі"
    if pending().is_empty():
        return "Завантаж хоча б один товар"
    _update_preview()
    if int(preview["unreachable"]) == _pending_doors().size():
        return "Усі адреси зараз відрізані перешкодами"
    var first_need: float = preview["first_need"]
    if battery < first_need:
        return "Мало заряду навіть до першої адреси: потрібно ~%.0f%%, є %.0f%%. Зарядка ще ~%d с." % [
            first_need, battery, ceili((first_need - battery) / charge_per_sec)]
    return ""


## Чи вистачить заряду на весь рейс без підзарядки.
func enough_for_whole_trip() -> bool:
    return battery >= energy_needed()


func can_recall() -> bool:
    return not is_home() and (not going_home or _recharge)


## Старт рейсу. Повертає текст помилки або "".
func start_trip() -> String:
    var err := can_start()
    if err != "":
        return err
    trips += 1
    _trip_cells = 0.0
    _trip_delivered = 0
    earned_trip = 0
    _trip_time = 0.0
    _trip_replans = replans
    _trip_battery_start = battery
    _trip_plan = preview.duplicate()
    _recalled = false
    _deferred.clear()
    stops.assign(preview["doors"])
    var msg := "[b]Рейс #%d[/b]: %d замовл., %d адрес. Маршрут %d кл. (без оптимізації — %d)" % [
        trips, pending().size(), stops.size(), preview["length"], preview["naive"]]
    var urgent_count := (preview["urgent"] as Dictionary).size()
    if urgent_count > 0:
        msg += ", [color=#ff8fab]термінових адрес: %d (їх першими)[/color]" % urgent_count
    if int(preview["unreachable"]) > 0:
        msg += ", [color=#ffb347]%d адрес зараз відрізано[/color]" % preview["unreachable"]
    GameLog.add(msg)
    if has_fragile():
        GameLog.add("Крихкий вантаж: їду обережно (швидкість %d%%)" % roundi(Catalog.FRAGILE_SPEED * 100))
    if not enough_for_whole_trip():
        GameLog.add("[color=#ffd166]Заряду (%.0f%%) на весь маршрут (~%.0f%%) не вистачить — робот сам заїде на підзарядку посеред рейсу.[/color]" % [battery, energy_needed()])
    state = State.PLANNING
    status = "Планую маршрут..."
    _timer = 0.7
    cargo_changed.emit()
    return ""


## Гравець відкликає робота: недоставлені замовлення повертаються на базу.
func recall() -> void:
    if not can_recall():
        return
    _recalled = true
    stops.clear()
    GameLog.add("[color=#ffb347]Робота відкликано на базу.[/color] Недоставлені посилки повернуться на склад.")
    if state != State.DELIVERING:
        _next_leg()


# ================================================================ рейс

func _process(delta: float) -> void:
    if not is_home():
        _trip_time += delta
    heading = lerp_angle(heading, _target_heading, minf(1.0, delta * 14.0))
    match state:
        State.AT_BASE:
            if cell == map.base_cell and battery < 100.0:
                battery = minf(100.0, battery + charge_per_sec * delta)
                status = "На базі · заряджаюсь"
            elif cell == map.base_cell:
                status = "На базі · готовий до рейсу"
        State.PLANNING:
            _timer -= delta
            if _timer <= 0.0:
                _next_leg()
        State.DELIVERING:
            _timer -= delta
            if _timer <= 0.0:
                _deliver_here()
                _next_leg()
        State.CHARGING:
            battery = minf(100.0, battery + charge_per_sec * delta)
            status = "Підзаряджаюсь посеред рейсу: %.0f%% → %.0f%%" % [battery, _charge_target]
            if battery >= _charge_target - 0.01:
                GameLog.add("Заряджено до %.0f%% — продовжую рейс (%d адрес)" % [battery, stops.size()])
                _next_leg()
        State.DRIVING, State.WAITING:
            _drive(delta)
    queue_redraw()


func _next_leg() -> void:
    path.clear()
    _wait_time = 0.0
    _blocked_time = 0.0
    _retry = 0.0
    _recharge = false
    _sensor_kind = 0
    if stops.is_empty():
        going_home = true
        goal = map.base_cell
        _leg_status = "Повертаюсь на базу"
    else:
        going_home = false
        goal = stops.pop_front()
        _leg_status = "Везу на " + _door_label(goal)
        # Чи вистачить заряду доїхати до адреси і потім повернутися на базу?
        if cell != map.base_cell:
            var field := Pathfinder.distance_field(goal, map.is_drivable)
            if field.has(cell) and field.has(map.base_cell):
                var need: float = (int(field[cell]) + int(field[map.base_cell])) / 10.0 * drain_per_cell * 1.1
                if battery < need:
                    stops.push_front(goal)
                    going_home = true
                    _recharge = true
                    goal = map.base_cell
                    charge_stops += 1
                    _leg_status = "Їду на підзарядку"
                    GameLog.add("[color=#ffd166]Заряду (%.0f%%) не вистачить до наступної адреси й назад (~%.0f%%) — їду на підзарядку[/color]" % [battery, need])
    status = _leg_status
    state = State.DRIVING


func _door_label(door: Vector2i) -> String:
    for o in pending():
        if o.house.door == door:
            return o.house.address()
    return map.street_name(door)


func _drive(delta: float) -> void:
    if _moving:
        var step := Pathfinder.step_cost(cell - _from) / 10.0
        _move_t += delta * effective_speed() / step * (0.4 if battery <= 0.0 else 1.0)
        pos = map.cell_center(_from).lerp(map.cell_center(cell), minf(_move_t, 1.0))
        if _move_t >= 1.0:
            _moving = false
            map.release(_from, ID)
            battery = maxf(0.0, battery - drain_per_cell * step)
            cells_total += step
            _trip_cells += step
        return

    if cell == goal:
        _arrive()
        return

    # 1) Маршрут ще не побудований або на ньому з'явився ремонт — переплановуємо.
    if path.is_empty() or _path_has_roadworks():
        if _retry > 0.0:
            _retry -= delta
            _on_blocked(delta)
            return
        var had_path := not path.is_empty()
        if _replan({}):
            _blocked_time = 0.0
            if had_path:
                replans += 1
                GameLog.add("Попереду дорожні роботи — перебудовую маршрут (%d кл. до цілі)" % path.size())
        else:
            _retry = 0.5
            _on_blocked(delta)
            return

    # 2) Світлофор: на червоне стоїмо (об'їжджати не треба — скоро буде зелене).
    var nxt := path[0]
    if map.is_red_for(nxt, nxt - cell):
        state = State.WAITING
        status = "Червоне світло — чекаю"
        _sensor_cell = nxt
        _sensor_kind = 2
        if not _at_red:
            _at_red = true
            red_stops += 1
        return
    _at_red = false

    # 3) Наступна клітинка зайнята машиною/пішоходом — чекаємо, потім об'їжджаємо.
    if map.is_occupied_by_other(nxt, ID):
        state = State.WAITING
        _wait_time += delta
        status = "Чекаю: на дорозі перешкода"
        _sensor_cell = nxt
        _sensor_kind = 1
        _stuck_time += delta
        if _wait_time >= wait_before_detour:
            var old_len := path.size()
            # спершу шукаємо короткий об'їзд; якщо стоїмо довго — погоджуємось і на довший
            var max_extra := 20 if _stuck_time < 5.0 else 400
            if _replan({nxt: true}) and path.size() <= old_len + max_extra:
                replans += 1
                GameLog.add("Об'їжджаю перешкоду: %s (+%d м)" % [map.street_name(nxt), roundi((path.size() - old_len) * map.meters_per_cell)])
                _wait_time = 0.0
            else:
                _replan({})
                _wait_time = wait_before_detour * 0.5
        return

    # 4) Їдемо на наступну клітинку.
    state = State.DRIVING
    status = _leg_status
    _sensor_kind = 0
    _wait_time = 0.0
    _stuck_time = 0.0
    map.reserve(nxt, ID)
    _from = cell
    cell = nxt
    path.pop_front()
    _target_heading = Vector2(cell - _from).angle()
    _moving = true
    _move_t = 0.0


func _on_blocked(delta: float) -> void:
    state = State.WAITING
    _blocked_time += delta
    if going_home:
        status = "Шлях на базу перекрито — чекаю"
        return
    if not _deferred.has(goal) and not stops.is_empty():
        _deferred[goal] = true
        stops.append(goal)
        GameLog.add("[color=#ffb347]%s зараз відрізана[/color] — спершу везу інші замовлення" % _door_label(goal))
        _next_leg()
        return
    if _blocked_time >= unreachable_timeout:
        _fail_here()
        _next_leg()
        return
    status = "Адреса відрізана, чекаю (%d c)" % ceili(unreachable_timeout - _blocked_time)


func _path_has_roadworks() -> bool:
    for c in path:
        if map.has_roadworks(c):
            return true
    return false


func _replan(avoid: Dictionary) -> bool:
    var passable := func(c: Vector2i) -> bool:
        return map.is_drivable(c) and not avoid.has(c)
    var p := Pathfinder.find_path(cell, goal, passable)
    if p.is_empty():
        path.clear()
        return false
    p.remove_at(0)
    path = p
    return true


func _arrive() -> void:
    if going_home and _recharge:
        state = State.CHARGING
        var rest := plan_route(cell, stops)
        _charge_target = minf(100.0, int(rest["length"]) * drain_per_cell * 1.2 + 5.0)
        _charge_target = maxf(maxf(_charge_target, 60.0), battery)
        GameLog.add("На зарядці: заряджаюсь до %.0f%%, щоб розвезти решту" % _charge_target)
    elif going_home:
        _finish_trip()
    else:
        state = State.DELIVERING
        status = "Передаю посилку: " + _door_label(goal)
        _timer = 0.8


func _deliver_here() -> void:
    for o in cargo:
        if o.status == Order.Status.PENDING and o.house.door == cell:
            o.status = Order.Status.DELIVERED
            o.delivered_at = _trip_time
            delivery_time_sum += _trip_time
            delivered_total += 1
            _trip_delivered += 1
            map.flash_house(o.house)
            var pay := o.pay()
            earned_trip += pay
            Garage.earn(pay)
            var hot := ""
            if o.product.get("hot", false):
                hot = " гарячим!" if o.hot_in_time() else " (вже охололо)"
            GameLog.add("[color=#7ee081]Доставлено%s:[/color] %s → %s (за %d с%s) [color=#ffe066]+%d грн[/color]" % [" терміново" if o.urgent else "", o.product_name(), o.house.address(), int(_trip_time), hot, pay])
    cargo_changed.emit()


func _fail_here() -> void:
    for o in cargo:
        if o.status == Order.Status.PENDING and o.house.door == goal:
            o.status = Order.Status.FAILED
            failed_total += 1
            GameLog.add("[color=#ff6b6b]Не вдалося доставити[/color] %s → %s (адреса відрізана). Повезу назад на базу." % [o.product_name(), o.house.address()])
    cargo_changed.emit()


func _finish_trip() -> void:
    var returned := 0
    for o in cargo.duplicate():
        if o.status == Order.Status.DELIVERED:
            cargo.erase(o)
        else:
            o.status = Order.Status.PENDING
            returned += 1
    state = State.AT_BASE
    going_home = false
    path.clear()
    var msg := "[b]Рейс #%d завершено.[/b] Доставлено: %d, пройдено %.1f км, заряд %.0f%%" % [trips, _trip_delivered, _trip_cells * map.meters_per_cell / 1000.0, battery]
    if returned > 0:
        msg += ". [color=#ffb347]Повернуто на базу: %d[/color] — можна відправити ще раз" % returned
    GameLog.add(msg)
    _cargo_updated()
    trip_finished.emit({
        "trip": trips,
        "delivered": _trip_delivered,
        "returned": returned,
        "cells": _trip_cells,
        "planned": int(_trip_plan.get("length", 0)),
        "naive": int(_trip_plan.get("naive", 0)),
        "time": _trip_time,
        "battery_used": _trip_cells * drain_per_cell,   # спожито енергії (з урахуванням підзарядок)
        "replans": replans - _trip_replans,
        "recalled": _recalled,
        "earned": earned_trip,
    })
    Garage.save()


# ================================================================ малювання

func _draw() -> void:
    # попередній план рейсу (на базі)
    if is_home() and not preview.is_empty():
        var line: PackedVector2Array = preview["line"]
        if line.size() > 1:
            draw_polyline(line, Color(0.25, 0.9, 1.0, 0.35), 3.0, true)

    # маршрут до поточної цілі
    if state in [State.DRIVING, State.WAITING] and not path.is_empty():
        var pts := PackedVector2Array([pos])
        for c in path:
            pts.append(map.cell_center(c))
        draw_polyline(pts, Color(0.1, 0.1, 0.15, 0.6), 5.0, true)
        draw_polyline(pts, Color(0.25, 0.9, 1.0, 0.95), 3.0, true)
        draw_circle(map.cell_center(goal), 4, Color(0.25, 0.9, 1.0))

    # номери зупинок у порядку об'їзду
    var order: Array[Vector2i] = []
    if is_home():
        if not preview.is_empty():
            order.assign(preview["doors"])
    else:
        if not going_home and state != State.PLANNING:
            order.append(goal)
        order.append_array(stops)
    var urgent := _urgent_doors()
    for i in order.size():
        var c := map.cell_center(order[i])
        var ring := Color("#ff8fab") if urgent.has(order[i]) else Color(0.25, 0.9, 1.0)
        draw_circle(c, 8, Color(0.06, 0.07, 0.09, 0.9))
        draw_circle(c, 8, ring, false, 1.5, true)
        draw_string(ThemeDB.fallback_font, c + Vector2(-20, 4), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 40, 10, Color.WHITE)

    # «сенсори»: зона огляду попереду і те, що зупинило робота
    if state in [State.DRIVING, State.WAITING]:
        var cone := PackedVector2Array([pos])
        for k in 7:
            cone.append(pos + Vector2.from_angle(heading - 0.6 + k * 0.2) * 34.0)
        draw_colored_polygon(cone, Color(0.3, 0.9, 1.0, 0.10))
    if state == State.WAITING and _sensor_kind != 0:
        var r := Rect2(Vector2(_sensor_cell) * CityMap.CELL, Vector2(CityMap.CELL, CityMap.CELL)).grow(-2)
        draw_rect(r, Color("#ff4d4d") if _sensor_kind == 1 else Color("#ffd166"), false, 3.0)

    # сам робот
    var body := body_color
    if state == State.WAITING:
        body = Color("#ffd166")
    elif state == State.CHARGING:
        body = Color("#9fd3f0")
    draw_set_transform(pos, heading, Vector2(body_size, body_size))
    draw_rect(Rect2(-12, -15, 9, 5), Color("#1e222a"))
    draw_rect(Rect2(3, -15, 9, 5), Color("#1e222a"))
    draw_rect(Rect2(-12, 10, 9, 5), Color("#1e222a"))
    draw_rect(Rect2(3, 10, 9, 5), Color("#1e222a"))
    draw_rect(Rect2(-15, -11, 30, 22), body)
    draw_rect(Rect2(-15, -11, 30, 22), Color("#2d6a8f"), false, 2.0)
    draw_circle(Vector2(10, -5), 3, Color("#2d6a8f"))
    draw_circle(Vector2(10, 5), 3, Color("#2d6a8f"))
    # відсіки з вантажем
    var p := pending()
    for i in mini(p.size(), 6):
        var cx := -11 + (i % 3) * 6
        var cy := -7 + int(i / 3.0) * 7
        draw_rect(Rect2(cx, cy, 5, 5), p[i].product_color())
    draw_set_transform(Vector2.ZERO)

    # індикатор заряду
    var bp := pos + Vector2(-9, -15)
    draw_rect(Rect2(bp, Vector2(18, 3)), Color(0, 0, 0, 0.6))
    var bc := Color("#7ee081") if battery > 50 else (Color("#ffd166") if battery > 20 else Color("#ff6b6b"))
    draw_rect(Rect2(bp, Vector2(18 * battery / 100.0, 3)), bc)

    if state == State.WAITING:
        draw_circle(pos + Vector2(11, -13), 5, Color("#ffd166"))
        draw_string(ThemeDB.fallback_font, pos + Vector2(1, -9), "!", HORIZONTAL_ALIGNMENT_CENTER, 20, 10, Color.BLACK)
