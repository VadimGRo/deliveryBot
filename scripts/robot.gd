class_name Robot
extends Node2D
## Автономний робот-кур'єр. Під час рейсу гравець ним не керує:
## робот сам оптимізує порядок адрес, будує шлях (A*), чекає або об'їжджає
## перешкоди, стежить за запасом ходу, переплановує маршрут, розвозить усі
## замовлення і повертається на базу.
## Уся логіка рухається фіксованими кроками sim_tick(dt), які викликає main.gd,
## тому результат не залежить від частоти кадрів і прискорення.

signal cargo_changed
signal trip_finished(summary: Dictionary)

enum State { AT_BASE, PLANNING, DRIVING, WAITING, DELIVERING, CHARGING, NO_ROUTE_HOME, NO_ENERGY }

const ID := "robot"
const ENERGY_MARGIN := 1.1        # запас на об'їзди
const ENERGY_RESERVE := 2.0       # % недоторканного резерву
const HOME_BLOCK_GRACE := 3.0     # стільки секунд шукаємо об'їзд, перш ніж оголосити «немає дороги на базу»
const HOME_RECHECK := 1.0         # як часто перевіряти, чи відкрилась дорога
const TRAFFIC_YIELD_AFTER := 4.0  # після стількох секунд у заторі просимо агента поступитися
const INF := Pathfinder.INF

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
var goal: Vector2i                   # клітинка, куди їдемо зараз (двері, сусідня з ними клітинка або база)
var goal_door: Vector2i              # двері поточної адреси (для доставки)
var going_home := false
var path: Array[Vector2i] = []       # клітинки до поточної цілі (без поточної)
var blockers: Array[Vector2i] = []   # перешкоди, що відрізали дорогу на базу
var stop_log: Array = []             # зупинки рейсу: {door, urgent, deferred}
var _leg_status := ""
var _timer := 0.0
var _wait_time := 0.0
var _stuck_time := 0.0              # скільки стоїмо перед перешкодою без руху
var _blocked_time := 0.0
var _home_block_time := 0.0
var _home_block_reason := ""
var _retry := 0.0
var _deferred := {}
var _was_deferred := {}             # для журналу зупинок: адреса відкладалась через перекриття
var _order_seq := 0
var _trip_cells := 0.0      # пройдено за рейс, у клітинках (діагональ ≈ 1.4)
var _trip_delivered := 0
var _trip_time := 0.0
var _trip_replans := 0
var _trip_battery_start := 0.0
var _trip_energy := 0.0
var _trip_plan := {}
var _recalled := false
var _evacuated := false
var _recharge := false              # рейс перервано на підзарядку
var _charge_target := 100.0
var _at_red := false
var _sensor_cell := Vector2i(-999, -999)
var _sensor_kind := 0               # 0 — нічого, 1 — перешкода, 2 — червоне світло
var _fields := {}                   # кеш полів відстаней: клітинка -> {клітинка: відстань}
var _fields_version := -1
var _anim_t := 0.0
var dock := 1.0                     # 0 — на дорозі біля бази, 1 — заїхав у гараж (лише показ, логіка не читає)
var _leg_switched := false          # _route_energy_ok перемкнув рейс на підзарядку

var preview := {}                    # актуальний план, поки робот на базі (карта, панель і кнопка старту беруть його)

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
    goal = cell
    goal_door = cell
    pos = m.cell_center(cell)
    m.reserve(cell, ID)
    m.roadworks_changed.connect(_on_roadworks_changed)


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


func is_stranded() -> bool:
    return state == State.NO_ROUTE_HOME or state == State.NO_ENERGY


func pending() -> Array[Order]:
    var res: Array[Order] = []
    for o in cargo:
        if o.status == Order.Status.PENDING:
            res.append(o)
    return res


## Посилки, які ще в роботі (не доставлені, включно з тими, що повезе назад на склад).
func carried() -> int:
    var n := 0
    for o in cargo:
        if o.status != Order.Status.DELIVERED:
            n += 1
    return n


func load_kg() -> float:
    var s := 0.0
    for o in pending():
        s += o.weight()
    return s


# завантаження на базі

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


## Чи підходить поточний вантаж моделі з характеристиками s (Garage.stats_for).
## Повертає пояснення або "".
func check_cargo_for(s: Dictionary) -> String:
    var why: Array[String] = []
    var kg := load_kg()
    if kg > float(s["capacity"]) + 0.001:
        why.append("вага %.1f кг > %.0f кг" % [kg, s["capacity"]])
    if slots_used() > int(s["slots"]):
        why.append("відсіків треба %d, є %d" % [slots_used(), s["slots"]])
    var cold: Array[String] = []
    var safe: Array[String] = []
    for o in pending():
        if o.product.get("cold", false) and not s["thermo"] and not cold.has(o.product_name()):
            cold.append(o.product_name())
        if o.product.get("safe", false) and not s["safe"] and not safe.has(o.product_name()):
            safe.append(o.product_name())
    if not cold.is_empty():
        why.append("немає термобокса для: " + ", ".join(cold))
    if not safe.is_empty():
        why.append("немає сейфа для: " + ", ".join(safe))
    if why.is_empty():
        return ""
    return "%s не візьме поточний вантаж: %s" % [s["name"], "; ".join(why)]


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


func _on_roadworks_changed() -> void:
    if is_home():
        _cargo_updated()   # план, статуси адрес і кнопка старту — з актуальної карти
    elif state == State.NO_ROUTE_HOME:
        _timer = 0.0       # перевірити дорогу додому вже на наступному кроці
    elif (state == State.DRIVING or state == State.WAITING) and not going_home \
            and not _is_urgent_door(goal_door) and _deferred_urgent_reachable():
        # відкладена термінова адреса відкрилась — вона важливіша за поточну звичайну
        stops.push_front(goal_door)
        _next_leg()


func _deferred_urgent_reachable() -> bool:
    for d in stops:
        if _deferred.has(d) and _is_urgent_door(d) and dist(cell, map.stop_cell(d)) < INF:
            return true
    return false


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


# відстані й енергія

## Поле відстаней від клітинки c (у десятих частках клітинки). Кеш скидається, коли змінюються ремонти.
func _field(c: Vector2i) -> Dictionary:
    if _fields_version != map.roadworks_version or _fields.size() > 64:
        _fields.clear()
        _fields_version = map.roadworks_version
    if not _fields.has(c):
        _fields[c] = Pathfinder.distance_field(c, map.is_drivable)
    return _fields[c]


func dist(a: Vector2i, b: Vector2i) -> int:
    return int(_field(a).get(b, INF))


## Заряд (%) на відстань у десятих частках клітинки.
func energy_for(tenths: int) -> float:
    return tenths / 10.0 * drain_per_cell


## Скільки заряду треба, щоб з from доїхати до зупинки stop і повернутися на базу (з запасом).
func need_trip(from: Vector2i, stop: Vector2i) -> float:
    var a := dist(from, stop)
    var b := dist(stop, map.base_cell)
    if a >= INF or b >= INF:
        return INF
    return energy_for(a + b) * ENERGY_MARGIN + ENERGY_RESERVE


## Скільки заряду потребує адреса навіть із бази (якщо > 100% — вона поза запасом ходу).
func need_from_base(stop: Vector2i) -> float:
    return need_trip(map.base_cell, stop)


## План рейсу: оптимальний порядок дверей + довжина маршруту + стан кожної адреси.
## door_state: "ok" — можна везти, "cut" — зараз відрізана перешкодами (спробуємо пізніше),
## "range" — поза запасом ходу навіть зі 100% (не їдемо взагалі).
func plan_route(from: Vector2i, doors: Array[Vector2i]) -> Dictionary:
    var urgent_doors := _urgent_doors()
    var door_state := {}
    var range_need := {}
    var ok_doors: Array[Vector2i] = []
    var cut: Array[Vector2i] = []
    var nodes: Array[Vector2i] = [from]
    var from_field := _field(from)
    for d in doors:
        var s := map.stop_cell(d)
        if not from_field.has(s) or not map.is_drivable(s):
            door_state[d] = "cut"
            cut.append(d)
            continue
        var nb := need_from_base(s)
        if nb > 100.0:
            door_state[d] = "range"
            range_need[d] = nb
            continue
        door_state[d] = "ok"
        ok_doors.append(d)
        nodes.append(s)

    var n := nodes.size()
    var mat: Array = []
    for i in n:
        var field := _field(nodes[i])
        var row: Array[int] = []
        for j in n:
            row.append(int(field.get(nodes[j], INF)))
        mat.append(row)
    var reachable: Array[int] = []
    var urgent: Array[int] = []
    var normal: Array[int] = []
    for i in range(1, n):
        reachable.append(i)
        if urgent_doors.has(ok_doors[i - 1]):
            urgent.append(i)
        else:
            normal.append(i)
    var order := RouteOptimizer.plan(mat, urgent, normal)
    var ordered: Array[Vector2i] = []
    for i in order:
        ordered.append(ok_doors[i - 1])

    # повна лінія маршруту для попереднього перегляду
    var line := PackedVector2Array([map.cell_center(from)])
    var cur := from
    var legs: Array[Vector2i] = []
    for i in order:
        legs.append(nodes[i])
    legs.append(map.base_cell)
    for target in legs:
        var leg := Pathfinder.find_path(cur, target, map.is_drivable)
        for k in range(1, leg.size()):
            line.append(map.cell_center(leg[k]))
        cur = target

    var stops_all := ordered.duplicate()
    stops_all.append_array(cut)   # відрізані адреси — в кінець: можливо, ремонт закінчиться
    # у таблиці відстані в десятих частках клітинки — переводимо в клітинки
    var length := roundi(RouteOptimizer.length(mat, order) / 10.0) if n > 1 else 0
    return {
        "doors": stops_all,
        "urgent": urgent_doors,
        "length": length,
        "naive": roundi(RouteOptimizer.length(mat, reachable) / 10.0) if n > 1 else 0,
        "unreachable": cut.size(),
        "cut": cut,
        "out_of_range": range_need,
        "door_state": door_state,
        "line": line,
        "eta": length / effective_speed() + stops_all.size() * 0.8,
        "first_need": 0.0 if order.is_empty() else need_trip(from, nodes[order[0]]),
    }


## Скільки заряду потрібно на весь план (з запасом).
func energy_needed() -> float:
    if preview.is_empty():
        return 0.0
    return int(preview["length"]) * drain_per_cell * ENERGY_MARGIN + ENERGY_RESERVE


## Причина, чому зараз не можна стартувати, або "".
func can_start() -> String:
    if not is_home():
        return "Робот уже в рейсі"
    if pending().is_empty():
        return "Завантаж хоча б один товар"
    var why := check_cargo_for(Garage.stats())
    if why != "":
        return why
    if preview.is_empty():
        _update_preview()
    var cut: Array = preview["cut"]
    var rng: Dictionary = preview["out_of_range"]
    if cut.size() + rng.size() < _pending_doors().size():
        return ""
    var parts: Array[String] = []
    if not cut.is_empty():
        parts.append("відрізано перешкодами: " + ", ".join(_door_names(cut)))
    if not rng.is_empty():
        var r: Array[String] = []
        for d in rng:
            r.append("%s (треба ~%.0f%%)" % [_door_label(d), rng[d]])
        parts.append("поза запасом ходу навіть зі 100%%: %s — покращ акумулятор або обери іншу модель" % ", ".join(r))
    return "Немає жодної доступної адреси: " + "; ".join(parts)


func _door_names(doors: Array) -> Array[String]:
    var res: Array[String] = []
    for d in doors:
        res.append(_door_label(d))
    return res


## Чи вистачить заряду на весь рейс без підзарядки.
func enough_for_whole_trip() -> bool:
    return battery >= energy_needed()


func can_recall() -> bool:
    return not is_home() and not is_stranded() and (not going_home or _recharge)


## Старт рейсу. Повертає текст помилки або "".
func start_trip() -> String:
    _update_preview()
    var err := can_start()
    if err != "":
        return err
    trips += 1
    _trip_cells = 0.0
    _trip_energy = 0.0
    _trip_delivered = 0
    earned_trip = 0
    _trip_time = 0.0
    _trip_replans = replans
    _trip_battery_start = battery
    _trip_plan = preview.duplicate()
    _recalled = false
    _evacuated = false
    _deferred.clear()
    _was_deferred.clear()
    stop_log.clear()
    stops.assign(preview["doors"])
    var msg := "[b]Рейс #%d[/b]: %d замовл., %d адрес. Маршрут %d кл. (без оптимізації — %d)" % [
        trips, pending().size(), stops.size(), preview["length"], preview["naive"]]
    var urgent_count := (preview["urgent"] as Dictionary).size()
    if urgent_count > 0:
        msg += ", [color=#ff8fab]термінових адрес: %d (їх першими)[/color]" % urgent_count
    GameLog.add(msg)
    for d in preview["cut"]:
        _deferred[d] = true   # відкладена: спробуємо пізніше (термінову — щойно відкриється)
        _was_deferred[d] = true
        GameLog.add("[color=#ffb347]%s%s зараз відрізана[/color] — спробую після інших адрес" % ["Термінова адреса " if _is_urgent_door(d) else "", _door_label(d)])
    var rng: Dictionary = preview["out_of_range"]
    for d in rng:
        GameLog.add("[color=#ff6b6b]%s поза запасом ходу[/color]: навіть зі 100%% треба ~%.0f%% — залишаю на складі" % [_door_label(d), rng[d]])
        _mark_failed(d, "поза запасом ходу")
    if has_fragile():
        GameLog.add("Крихкий вантаж: їду обережно (швидкість %d%%)" % roundi(Catalog.FRAGILE_SPEED * 100))
    if not enough_for_whole_trip() and energy_needed() <= 100.0:
        GameLog.add("[color=#ffd166]Заряду (%.0f%%) на весь маршрут (~%.0f%%) не вистачить — робот сам заїде на підзарядку.[/color]" % [battery, energy_needed()])
    elif energy_needed() > 100.0:
        GameLog.add("[color=#ffd166]Маршрут довший за один заряд (~%.0f%%) — робот заїде на підзарядку посеред рейсу.[/color]" % energy_needed())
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


## Оператор забирає робота вручну (немає дороги / розрядився): вантаж повертається на склад.
func evacuate() -> void:
    if not is_stranded():
        return
    _evacuated = true
    stops.clear()
    map.release(cell, ID)
    map.release(_from, ID)
    cell = map.base_cell
    _from = cell
    pos = map.cell_center(cell)
    _moving = false
    map.reserve(cell, ID)
    blockers.clear()
    GameLog.add("[color=#ffb347]Оператор евакуював робота на базу.[/color] Недоставлені посилки повернуться на склад.")
    _finish_trip()


# рейс

func _process(_delta: float) -> void:
    queue_redraw()


## Один крок симуляції (фіксований dt). На паузі не викликається — тож усе стоїть.
func sim_tick(delta: float) -> void:
    _anim_t += delta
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
            status = "%s: %.0f%% → %.0f%%" % ["Заряджаюсь перед виїздом" if _trip_cells == 0.0 else "Підзаряджаюсь посеред рейсу", battery, _charge_target]
            if battery >= _charge_target - 0.01:
                GameLog.add("Заряджено до %.0f%% — продовжую рейс (%d адрес)" % [battery, stops.size()])
                _next_leg()
        State.DRIVING, State.WAITING:
            _drive(delta)
        State.NO_ROUTE_HOME:
            _timer -= delta
            if _timer <= 0.0:
                _timer = HOME_RECHECK
                _try_resume_home()
    _update_dock(delta)


## Між рейсами й під час зарядки на базі робот на екрані заїжджає в гараж, а на рейс — виїжджає.
## Для логіки він і далі стоїть на клітинці дверей бази (cell, pos не змінюються).
func _update_dock(delta: float) -> void:
    var parked := cell == map.base_cell and not _moving and state in [State.AT_BASE, State.CHARGING]
    dock = move_toward(dock, 1.0 if parked else 0.0, delta * (1.0 if parked else 2.5))


func _dock_t() -> float:
    return smoothstep(0.0, 1.0, dock)


## Де малювати робота (з урахуванням заїзду в гараж).
func draw_pos() -> Vector2:
    if dock <= 0.0:
        return pos
    return pos.lerp(map.base_dock, _dock_t())


## Куди дивиться робот на екрані: у гаражі — носом від дверей усередину.
func draw_heading() -> float:
    if dock <= 0.0 or map.base_dock.distance_to(pos) < 0.5:
        return heading
    return lerp_angle(heading, (map.base_dock - map.cell_center(map.base_cell)).angle(), _dock_t())


func _next_leg() -> void:
    path.clear()
    _wait_time = 0.0
    _blocked_time = 0.0
    _home_block_time = 0.0
    _stuck_time = 0.0
    _retry = 0.0
    _recharge = false
    _sensor_kind = 0
    blockers.clear()
    if _recalled:
        stops.clear()
    _promote_deferred_urgent()
    while true:
        if stops.is_empty():
            going_home = true
            goal = map.base_cell
            goal_door = map.base_cell
            _leg_status = "Повертаюсь на базу"
            break
        var door: Vector2i = stops.pop_front()
        var stop := map.stop_cell(door)
        going_home = false
        goal_door = door
        goal = stop
        _leg_status = "Везу на " + _door_label(door)
        if dist(cell, stop) >= INF:
            break   # відрізана — _drive відкладе або позначить невдачею
        # Адреса поза запасом ходу навіть із повним акумулятором: не їдемо туди взагалі.
        var nb := need_from_base(stop)
        if nb > 100.0:
            GameLog.add("[color=#ff6b6b]%s поза запасом ходу[/color] (зараз треба ~%.0f%% навіть із бази) — не їду, посилка повернеться на склад" % [_door_label(door), nb])
            _mark_failed(door, "поза запасом ходу")
            continue
        # Чи вистачить заряду доїхати до адреси і потім повернутися на базу?
        var need := need_trip(cell, stop)
        if battery < need:
            stops.push_front(door)
            if cell == map.base_cell:
                _start_charging("перед виїздом")
                return
            going_home = true
            _recharge = true
            goal = map.base_cell
            goal_door = map.base_cell
            charge_stops += 1
            _leg_status = "Їду на підзарядку"
            GameLog.add("[color=#ffd166]Заряду (%.0f%%) не вистачить до %s і назад (~%.0f%%) — їду на підзарядку[/color]" % [battery, _door_label(door), need])
        break
    status = _leg_status
    state = State.DRIVING


func _start_charging(why: String) -> void:
    state = State.CHARGING
    var rest := plan_route(cell, stops)
    var target := int(rest["length"]) * drain_per_cell * ENERGY_MARGIN + ENERGY_RESERVE + 3.0
    target = maxf(target, float(rest["first_need"]) + 1.0)
    _charge_target = clampf(maxf(target, 60.0), battery, 100.0)
    GameLog.add("На зарядці (%s): заряджаюсь до %.0f%%, щоб розвезти решту" % [why, _charge_target])


## Термінова адреса, яку відклали через перекриття, знову доступна — веземо її позачергово.
func _promote_deferred_urgent() -> void:
    for i in stops.size():
        var d := stops[i]
        if _deferred.has(d) and _is_urgent_door(d) and dist(cell, map.stop_cell(d)) < INF:
            stops.remove_at(i)
            stops.push_front(d)
            _deferred.erase(d)
            GameLog.add("[color=#ff8fab]Термінова адреса %s знову доступна[/color] — везу її позачергово" % _door_label(d))
            return


func _is_urgent_door(door: Vector2i) -> bool:
    for o in pending():
        if o.urgent and o.house.door == door:
            return true
    return false


func _door_label(door: Vector2i) -> String:
    for o in cargo:
        if o.house.door == door:
            return o.house.address()
    return map.street_name(door)


func _drive(delta: float) -> void:
    if _moving:
        _advance_movement(delta)
        return
    if cell == goal:
        _arrive()
        return
    if not _prepare_path(delta):
        return

    var next_cell := path[0]
    if _wait_for_green_light(next_cell):
        return
    if map.is_occupied_by_other(next_cell, ID):
        _wait_for_traffic(next_cell, delta)
        return

    var step_energy := drain_per_cell * Pathfinder.step_cost(next_cell - cell) / 10.0
    if battery + 0.0001 < step_energy:
        _enter_no_energy(step_energy)
        return
    _begin_step(next_cell)


func _advance_movement(delta: float) -> void:
    var step_length := Pathfinder.step_cost(cell - _from) / 10.0
    _move_t += delta * effective_speed() / step_length
    pos = map.cell_center(_from).lerp(map.cell_center(cell), minf(_move_t, 1.0))
    if _move_t >= 1.0:
        _moving = false
        map.release(_from, ID)
        var energy := drain_per_cell * step_length
        battery = maxf(0.0, battery - energy)
        _trip_energy += energy
        cells_total += step_length
        _trip_cells += step_length


func _prepare_path(delta: float) -> bool:
    if not path.is_empty() and not _path_has_roadworks():
        return true
    if _retry > 0.0:
        _retry -= delta
        _on_blocked(delta)
        return false
    var had_path := not path.is_empty()
    if not going_home:
        goal = map.stop_cell(goal_door)   # біля дверей міг з'явитися ремонт
        if cell == goal:
            _arrive()
            return false
    _leg_switched = false
    if _replan({}) and _route_energy_ok():
        _blocked_time = 0.0
        _home_block_time = 0.0
        if had_path:
            replans += 1
            GameLog.add("Попереду дорожні роботи — перебудовую маршрут (%d кл. до цілі)" % path.size())
    else:
        if _leg_switched:
            return false   # маршрут змінився: спершу на підзарядку
        path.clear()
        _retry = 0.5
        _on_blocked(delta)
        return false
    return true


func _wait_for_green_light(next_cell: Vector2i) -> bool:
    if map.is_red_for(next_cell, next_cell - cell):
        state = State.WAITING
        status = "Червоне світло — чекаю"
        _sensor_cell = next_cell
        _sensor_kind = 2
        if not _at_red:
            _at_red = true
            red_stops += 1
        return true
    _at_red = false
    return false


func _wait_for_traffic(next_cell: Vector2i, delta: float) -> void:
    state = State.WAITING
    _wait_time += delta
    _stuck_time += delta
    status = "Чекаю: на дорозі перешкода (%d с)" % int(_stuck_time)
    _sensor_cell = next_cell
    _sensor_kind = 1
    if _wait_time >= wait_before_detour:
        var previous_length := path.size()
        # спершу шукаємо короткий об'їзд; якщо стоїмо довго — погоджуємось і на довший
        var max_extra_cells := 20 if _stuck_time < 5.0 else 400
        _leg_switched = false
        if _replan({next_cell: true}) and path.size() <= previous_length + max_extra_cells and _route_energy_ok():
            replans += 1
            GameLog.add("Об'їжджаю перешкоду: %s (+%d м)" % [map.street_name(next_cell), roundi((path.size() - previous_length) * map.meters_per_cell)])
            _wait_time = 0.0
        elif not _leg_switched:
            _replan({})
            _wait_time = wait_before_detour * 0.5
            # затор без об'їзду: просимо пішохода/машину поступитися (обмежене очікування)
            if _stuck_time >= TRAFFIC_YIELD_AFTER and map.yield_cell.is_valid() and map.yield_cell.call(next_cell):
                GameLog.add("Затор на %s: перехожий поступився дорогою" % map.street_name(next_cell))
                _stuck_time = 0.0


func _begin_step(next_cell: Vector2i) -> void:
    state = State.DRIVING
    status = _leg_status
    _sensor_kind = 0
    _wait_time = 0.0
    _stuck_time = 0.0
    map.reserve(next_cell, ID)
    _from = cell
    cell = next_cell
    path.pop_front()
    _target_heading = Vector2(cell - _from).angle()
    _moving = true
    _move_t = 0.0


## Після зміни маршруту: чи вистачить заряду на новий шлях (і повернення на базу)?
## Якщо ні — їдемо заряджатися (або, по дорозі додому, вважаємо шлях закритим).
func _route_energy_ok() -> bool:
    var full: Array[Vector2i] = [cell]
    full.append_array(path)
    var cost := energy_for(Pathfinder.path_cost(full))
    if going_home:
        if cost <= battery + 0.0001:
            return true
        _home_block_reason = "на об'їзд додому треба ~%.0f%%, є %.0f%%" % [cost, battery]
        return false
    var back := dist(goal, map.base_cell)
    var need := (cost + energy_for(back)) * ENERGY_MARGIN
    if back < INF and need <= battery:
        return true
    if dist(cell, map.base_cell) >= INF:
        return true   # додому все одно не доїхати — нехай вирішує обробка перекриття
    _leg_switched = true
    stops.push_front(goal_door)
    GameLog.add("[color=#ffd166]Новий маршрут до %s довший: заряду (%.0f%%) не вистачить туди й назад (~%.0f%%) — спершу на підзарядку[/color]" % [_door_label(goal_door), battery, need])
    going_home = true
    _recharge = true
    goal = map.base_cell
    goal_door = map.base_cell
    charge_stops += 1
    _leg_status = "Їду на підзарядку"
    status = _leg_status
    path.clear()
    state = State.DRIVING
    return false


func _on_blocked(delta: float) -> void:
    state = State.WAITING
    _blocked_time += delta
    if going_home:
        _home_block_time += delta
        if _home_block_reason == "":
            _home_block_reason = "дорогу перекрито"
        status = "Шлях на базу перекрито — шукаю об'їзд (%d с)" % ceili(HOME_BLOCK_GRACE - _home_block_time)
        if _home_block_time >= HOME_BLOCK_GRACE:
            _enter_no_route_home()
        return
    if not _deferred.has(goal_door) and not stops.is_empty():
        _deferred[goal_door] = true
        _was_deferred[goal_door] = true
        stops.append(goal_door)
        if _is_urgent_door(goal_door):
            GameLog.add("[color=#ff8fab]Термінова адреса %s відрізана[/color] — відкладаю: везу інші, повторю спробу, щойно дорога відкриється" % _door_label(goal_door))
        else:
            GameLog.add("[color=#ffb347]%s зараз відрізана[/color] — спершу везу інші замовлення" % _door_label(goal_door))
        _next_leg()
        return
    if _blocked_time >= unreachable_timeout:
        _deferred[goal_door] = true
        _mark_failed(goal_door, "адреса відрізана")
        GameLog.add("[color=#ff6b6b]Не вдалося доставити[/color] на %s (адреса відрізана). Повезу назад на базу." % _door_label(goal_door))
        _next_leg()
        return
    status = "Адреса відрізана, чекаю (%d c)" % ceili(unreachable_timeout - _blocked_time)


func _enter_no_route_home() -> void:
    state = State.NO_ROUTE_HOME
    _timer = HOME_RECHECK
    blockers = _find_blockers(cell, map.base_cell)
    var where := "перекриття"
    if not blockers.is_empty():
        var b := blockers[0]
        where = "%s (%d, %d)" % [map.street_name(b), b.x, b.y]
    status = "Немає дороги на базу: %s. Чекаю з вантажем (%d пос.)" % [where, carried()]
    if _home_block_reason.begins_with("на об'їзд"):
        status = "Немає дороги на базу: %s. Чекаю, поки відкриють коротший шлях" % _home_block_reason
    GameLog.add("[color=#ff6b6b]Немає дороги на базу[/color] — %s. Робот стоїть і перевіряє дорогу щосекунди. Оператор може прибрати перешкоду (ПКМ або кнопка в панелі) чи евакуювати робота." % (where if _home_block_reason == "дорогу перекрито" else _home_block_reason))


## Дорога додому відкрилась? Тоді продовжуємо повернення з тим самим вантажем.
func _try_resume_home() -> void:
    _home_block_reason = ""
    if _replan({}) and _route_energy_ok():
        state = State.DRIVING
        status = _leg_status
        blockers.clear()
        _home_block_time = 0.0
        GameLog.add("[color=#7ee081]Дорогу на базу відкрито[/color] — повертаюсь (вантаж: %d пос.)" % carried())
    else:
        path.clear()
        blockers = _find_blockers(cell, map.base_cell)


## Перешкоди (ремонти) на найкоротшому шляху, якби їх не було.
func _find_blockers(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
    var res: Array[Vector2i] = []
    var p := Pathfinder.find_path(from, to, map.is_road)
    for c in p:
        if map.has_roadworks(c):
            res.append(c)
    return res


func _enter_no_energy(step_e: float) -> void:
    state = State.NO_ENERGY
    path.clear()
    status = "Розряджено: заряду %.2f%% не вистачає на наступний крок (%.2f%%). Потрібна евакуація." % [battery, step_e]
    GameLog.add("[color=#ff6b6b]Робот зупинився: бракує енергії на крок[/color] (%.2f%% < %.2f%%). Оператор може евакуювати його на базу." % [battery, step_e])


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
        _start_charging("посеред рейсу")
    elif going_home:
        _finish_trip()
    else:
        state = State.DELIVERING
        status = "Передаю посилку: " + _door_label(goal_door)
        if cell != goal_door:
            GameLog.add("Біля дверей %s ремонт — віддаю посилку з сусідньої клітинки" % _door_label(goal_door))
        _timer = 0.8


func _deliver_here() -> void:
    var any_urgent := false
    var any := false
    for o in cargo:
        if o.status == Order.Status.PENDING and o.house.door == goal_door:
            any = true
            any_urgent = any_urgent or o.urgent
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
    if any:
        stop_log.append({"door": goal_door, "urgent": any_urgent, "deferred": _was_deferred.has(goal_door)})
    cargo_changed.emit()


func _mark_failed(door: Vector2i, reason: String) -> void:
    for o in cargo:
        if o.status == Order.Status.PENDING and o.house.door == door:
            o.status = Order.Status.FAILED
            o.note = reason
            failed_total += 1
    cargo_changed.emit()


func _finish_trip() -> void:
    var returned := 0
    for o in cargo.duplicate():
        if o.status == Order.Status.DELIVERED:
            cargo.erase(o)
        else:
            o.status = Order.Status.PENDING
            o.note = ""
            returned += 1
    state = State.AT_BASE
    going_home = false
    path.clear()
    blockers.clear()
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
        "battery_used": _trip_energy,   # спожито енергії (з урахуванням підзарядок)
        "replans": replans - _trip_replans,
        "recalled": _recalled,
        "evacuated": _evacuated,
        "earned": earned_trip,
    })
    Garage.save()


# малювання

## Для 2D і 3D-вигляду: двері, які ще треба відвідати, у порядку об'їзду (на базі — з плану).
func stop_order() -> Array[Vector2i]:
    var order: Array[Vector2i] = []
    if is_home():
        if not preview.is_empty():
            order.assign(preview["doors"])
    else:
        if not going_home and state != State.PLANNING:
            order.append(goal_door)
        order.append_array(stops)
    return order


## Для 3D-вигляду: двері термінових адрес.
func urgent_doors() -> Dictionary:
    return _urgent_doors()


## Для 3D-вигляду: що зараз бачить сенсор. kind: 0 — нічого, 1 — перешкода, 2 — червоне світло.
func sensor() -> Dictionary:
    return {"cell": _sensor_cell, "kind": _sensor_kind}


func anim_time() -> float:
    return _anim_t


func _draw() -> void:
    var dp := draw_pos()
    # попередній план рейсу (на базі)
    if is_home() and not preview.is_empty():
        var line: PackedVector2Array = preview["line"]
        if line.size() > 1:
            draw_polyline(line, Color(0.25, 0.9, 1.0, 0.35), 3.0, true)

    # маршрут до поточної цілі
    if state in [State.DRIVING, State.WAITING] and not path.is_empty():
        var pts := PackedVector2Array([dp])
        for c in path:
            pts.append(map.cell_center(c))
        draw_polyline(pts, Color(0.1, 0.1, 0.15, 0.6), 5.0, true)
        draw_polyline(pts, Color(0.25, 0.9, 1.0, 0.95), 3.0, true)
        draw_circle(map.cell_center(goal), 4, Color(0.25, 0.9, 1.0))

    # номери зупинок у порядку об'їзду
    var order := stop_order()
    var urgent := _urgent_doors()
    for i in order.size():
        var c := map.cell_center(order[i])
        var ring := Color("#ff8fab") if urgent.has(order[i]) else Color(0.25, 0.9, 1.0)
        draw_circle(c, 8, Color(0.06, 0.07, 0.09, 0.9))
        draw_circle(c, 8, ring, false, 1.5, true)
        draw_string(ThemeDB.fallback_font, c + Vector2(-20, 4), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 40, 10, Color.WHITE)

    # «сенсори»: зона огляду попереду і те, що зупинило робота
    if state in [State.DRIVING, State.WAITING]:
        var cone := PackedVector2Array([dp])
        for k in 7:
            cone.append(dp + Vector2.from_angle(heading - 0.6 + k * 0.2) * 34.0)
        draw_colored_polygon(cone, Color(0.3, 0.9, 1.0, 0.10))
    # перешкоди, що відрізали дорогу на базу: пульсуюча рамка і лінія від робота
    if not blockers.is_empty():
        var pulse := 0.5 + 0.5 * sin(_anim_t * 6.0)
        for b in blockers:
            var br := Rect2(Vector2(b) * CityMap.CELL, Vector2(CityMap.CELL, CityMap.CELL)).grow(3.0 + 3.0 * pulse)
            draw_rect(br, Color(1, 0.2, 0.2, 0.5 + 0.5 * pulse), false, 3.0)
        draw_dashed_line(dp, map.cell_center(blockers[0]), Color(1, 0.3, 0.3, 0.9), 2.0, 6.0)
    if state == State.WAITING and _sensor_kind != 0:
        var r := Rect2(Vector2(_sensor_cell) * CityMap.CELL, Vector2(CityMap.CELL, CityMap.CELL)).grow(-2)
        draw_rect(r, Color("#ff4d4d") if _sensor_kind == 1 else Color("#ffd166"), false, 3.0)

    # сам робот
    var body := body_color
    if is_stranded():
        body = Color("#ff9b9b")
    elif state == State.WAITING:
        body = Color("#ffd166")
    elif state == State.CHARGING:
        body = Color("#9fd3f0")
    draw_set_transform(dp, draw_heading(), Vector2(body_size, body_size))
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
    var bp := dp + Vector2(-9, -15)
    draw_rect(Rect2(bp, Vector2(18, 3)), Color(0, 0, 0, 0.6))
    var bc := Color("#7ee081") if battery > 50 else (Color("#ffd166") if battery > 20 else Color("#ff6b6b"))
    draw_rect(Rect2(bp, Vector2(18 * battery / 100.0, 3)), bc)

    if is_stranded():
        draw_circle(dp + Vector2(11, -13), 6, Color("#ff4d4d"))
        draw_string(ThemeDB.fallback_font, dp + Vector2(1, -9), "!", HORIZONTAL_ALIGNMENT_CENTER, 20, 11, Color.WHITE)
    elif state == State.WAITING:
        draw_circle(dp + Vector2(11, -13), 5, Color("#ffd166"))
        draw_string(ThemeDB.fallback_font, dp + Vector2(1, -9), "!", HORIZONTAL_ALIGNMENT_CENTER, 20, 10, Color.BLACK)
