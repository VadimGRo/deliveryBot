extends Node2D
## Точка входу: створює місто (реальна карта Вінниці), трафік, робота, камеру та інтерфейс.
## Тут же годинник симуляції: фіксований крок SIM_STEP для робота, трафіку, світлофорів
## і ремонтів. Прискорення ×N виконує в N разів більше тих самих кроків, залишок часу
## переноситься на наступний кадр, тож результат не залежить від FPS.

signal sim_stepped(step: int)

const SIM_STEP := 1.0 / 60.0
const MAX_STEPS_PER_FRAME := 480

static var city_seed := 7
static var welcome_shown := false
static var garage_loaded := false
static var view_choice := ""   # "2d" / "3d" — вибір гравця переживає перезапуск сцени

var map: CityMap
var traffic: Traffic
var robot: Robot
var ui: GameUI
var cam: Camera2D
var view3d: View3D = null      # 3D-вигляд (створюється, коли вперше потрібен)
var view_3d := false
var follow_robot := false
var _drag := false

var sim_speed := 1          # 1, 2, 4, 8
var sim_paused := false     # пауза гравця
var modal_open := false     # відкрите вікно (довідка, підсумки, гараж) теж зупиняє симуляцію
var sim_steps := 0
var _acc := 0.0
var map_error := ""

const VIEW_CENTER := Vector2(800, 450)
const MAP_SCREEN := Rect2(10, 10, 1120, 760)   # де на екрані видно карту

var _autotest := false
var _autotest_started := false
var _demotest := false
var _demo := {}
var _screenshot_path := ""
var _screenshot_wait := 0.0


func _ready() -> void:
    randomize()
    for a in OS.get_cmdline_user_args():
        if a.begins_with("--seed="):
            city_seed = int(a.substr(7))
            seed(city_seed)
    GameLog.clear()
    Engine.time_scale = 1.0

    var args := OS.get_cmdline_user_args()
    _autotest = args.has("--autotest")
    _demotest = args.has("--demo-test")
    var map_file := CityMap.MAP_FILE
    for a in args:
        if a.begins_with("--screenshot="):
            _screenshot_path = a.substr(13)
        elif a.begins_with("--map="):
            map_file = a.substr(6)
    if is_auto_mode() or args.has("--welcome"):
        Garage.persist = false   # тести не чіпають збережений прогрес гравця
        Garage.reset_values()
        if _screenshot_path != "":
            Garage.owned = ["mini", "pro"]
            Garage.model = "pro"
            Garage.money = 1840
    elif not garage_loaded:
        garage_loaded = true
        Garage.load_progress()

    map = CityMap.new()
    map.position = Vector2(10, 10)
    add_child(map)
    map_error = map.load_city(map_file)
    if map_error != "":
        _show_fatal(map_error)
        return

    cam = Camera2D.new()
    cam.position = VIEW_CENTER
    add_child(cam)
    cam.make_current()

    traffic = Traffic.new()
    map.add_child(traffic)
    traffic.setup(map)

    robot = Robot.new()
    map.add_child(robot)
    robot.setup(map)
    map.robot = robot

    ui = GameUI.new()
    add_child(ui)
    ui.setup(self)

    _apply_initial_view(args)

    GameLog.add("Карта: %s — %d адрес. Клікни на будинок (Ctrl+клік — кілька), обери товар і завантаж робота." % [map.city_name, map.houses.size()])
    if Garage.last_error != "":
        ui.show_error(Garage.last_error)

    if (not welcome_shown and not is_auto_mode()) or args.has("--welcome"):
        welcome_shown = true
        ui.show_welcome()


## Який вигляд показати на старті. Гравцю — 3D; тестам і автозапускам — 2D (як раніше),
## якщо не попросили --view=3d. Без вікна (headless) 3D не будуємо: його нема кому показати.
func _apply_initial_view(args: PackedStringArray) -> void:
    var want := view_choice
    for a in args:
        if a.begins_with("--view="):
            want = a.substr(7)
    if want == "":
        var test_harness: bool = get_tree().get_script() != null
        want = "2d" if is_auto_mode() or test_harness else "3d"
    if want == "3d" and DisplayServer.get_name() == "headless":
        want = "2d"
    if want == "3d":
        set_view_3d(true)
    ui.view_changed(view_3d)


## Перемкнути 2D / 3D. Симуляція не зупиняється і не змінюється — міняється лише те, як її показано.
func set_view_3d(on: bool) -> void:
    if on and view3d == null:
        var t0 := Time.get_ticks_msec()
        view3d = View3D.new()
        add_child(view3d)
        view3d.setup(self)
        print("VIEW3D built in %d ms" % (Time.get_ticks_msec() - t0))
    view_3d = on
    view_choice = "3d" if on else "2d"
    map.visible = not on
    map.clear_hover()
    if view3d != null:
        view3d.set_active(on)
    if ui != null:
        ui.view_changed(on)


func toggle_view() -> void:
    set_view_3d(not view_3d)


## Карта не завантажилась: зрозуміле повідомлення замість падіння.
func _show_fatal(msg: String) -> void:
    push_error(msg)
    print("MAP ERROR: ", msg)
    var layer := CanvasLayer.new()
    add_child(layer)
    var bg := ColorRect.new()
    bg.color = Color("#16181d")
    bg.size = Vector2(1600, 900)
    layer.add_child(bg)
    var l := Label.new()
    l.text = "Не вдалося завантажити карту міста.\n\n%s\n\nПеревірте, що файл data/vinnytsia.json є поруч із проєктом і не пошкоджений\n(його можна перебудувати скриптом tools/build_city.py)." % msg
    l.position = Vector2(100, 300)
    l.size = Vector2(1400, 300)
    l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    l.add_theme_font_size_override("font_size", 22)
    l.add_theme_color_override("font_color", Color("#ff8f8f"))
    layer.add_child(l)
    if is_auto_mode() or OS.get_cmdline_user_args().has("--quit-on-error"):
        get_tree().quit(2)


## Запуск без гравця (автотест / знімок екрана) — без вікон-підказок.
func is_auto_mode() -> bool:
    return _autotest or _demotest or (_screenshot_path != "" and not OS.get_cmdline_user_args().has("--welcome"))


## Чи йде зараз час симуляції.
func sim_running() -> bool:
    return not sim_paused and not modal_open


func new_city() -> void:
    city_seed = randi() % 100000
    get_tree().reload_current_scene()


## Показати клітинку карти крупним планом (кнопка «Показати перешкоду»).
func focus_cell(c: Vector2i) -> void:
    follow_robot = false
    if view_3d:
        view3d.focus(c)
    cam.zoom = Vector2(2.5, 2.5)
    cam.position = map.position + map.cell_center(c)
    _clamp_camera()


# камера

func _unhandled_input(event: InputEvent) -> void:
    if map_error != "":
        return
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V and not modal_open:
        toggle_view()
        get_viewport().set_input_as_handled()
        return
    if view_3d and not event is InputEventKey:
        return   # мишею в 3D керує View3D
    if event is InputEventMouseButton:
        var on_map := MAP_SCREEN.has_point(event.position)
        if event.pressed and on_map and event.button_index == MOUSE_BUTTON_WHEEL_UP:
            _zoom_at(event.position, cam.zoom.x * 1.2)
        elif event.pressed and on_map and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            _zoom_at(event.position, cam.zoom.x / 1.2)
        elif event.button_index == MOUSE_BUTTON_MIDDLE:
            _drag = event.pressed and on_map
    elif event is InputEventMouseMotion and _drag:
        cam.position -= event.relative / cam.zoom.x
        follow_robot = false
        _clamp_camera()
    elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F:
        follow_robot = not follow_robot
        if follow_robot and cam.zoom.x < 2.0:
            cam.zoom = Vector2(2.5, 2.5)


func _zoom_at(screen_pos: Vector2, z: float) -> void:
    z = clampf(z, 1.0, 5.0)
    var offset := screen_pos - VIEW_CENTER
    var world := cam.position + offset / cam.zoom.x
    cam.zoom = Vector2(z, z)
    cam.position = world - offset / z
    _clamp_camera()


func _clamp_camera() -> void:
    if cam.zoom.x <= 1.001:
        cam.position = VIEW_CENTER
        return
    cam.position.x = clampf(cam.position.x, MAP_SCREEN.position.x, MAP_SCREEN.end.x)
    cam.position.y = clampf(cam.position.y, MAP_SCREEN.position.y, MAP_SCREEN.end.y)


func _update_camera(real_delta: float) -> void:
    if view_3d:
        return   # камерою 3D керує View3D
    var move := Vector2.ZERO
    if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
        move.y -= 1
    if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
        move.y += 1
    if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
        move.x -= 1
    if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
        move.x += 1
    if move != Vector2.ZERO and cam.zoom.x > 1.001:
        follow_robot = false
        cam.position += move.normalized() * 600.0 / cam.zoom.x * real_delta
        _clamp_camera()
    if follow_robot:
        var target := map.position + robot.draw_pos()
        cam.position = cam.position.lerp(target, minf(1.0, 6.0 * real_delta))
        _clamp_camera()


var _last_ticks := 0


func _process(delta: float) -> void:
    if map_error != "":
        return
    # delta — реальний час кадру (Engine.time_scale завжди 1): камера й панель живуть і на паузі
    _update_camera(delta)
    # тести стартують до кроків симуляції, тож рейс починається з кроку 0 на будь-якому ПК
    if _autotest:
        _run_autotest()
    if _demotest:
        _run_demotest()
    if sim_running():
        _acc += delta * sim_speed
        var n := 0
        while _acc >= SIM_STEP and n < MAX_STEPS_PER_FRAME:
            _acc -= SIM_STEP
            sim_tick(SIM_STEP)
            n += 1
        if n >= MAX_STEPS_PER_FRAME:
            _acc = 0.0   # дуже повільний кадр: не намагаємось «наздогнати» без кінця
    if _screenshot_path != "":
        _run_screenshot(delta)


## Один крок симуляції для всього світу — у фіксованому порядку.
func sim_tick(dt: float) -> void:
    sim_steps += 1
    GameLog.sim_time += dt
    map.sim_tick(dt)
    traffic.sim_tick(dt)
    robot.sim_tick(dt)
    sim_stepped.emit(sim_steps)


func _run_screenshot(delta: float) -> void:
    var before := _screenshot_wait
    _screenshot_wait += delta
    if before < 1.0 and _screenshot_wait >= 1.0 and not OS.get_cmdline_user_args().has("--welcome"):
        var demo := [0, 8, 3, 5, 11, 9]
        for i in demo.size():
            robot.add_order(Catalog.products[demo[i]], map.houses[(i * 37 + 11) % map.houses.size()], i < 2)
        ui.select_house(map.houses[3])
        ui.toggle_house(map.houses[40])
        ui.toggle_house(map.houses[120])
    if before < 2.0 and _screenshot_wait >= 2.0:
        ui.try_start()
    if _screenshot_wait >= 9.0:
        get_viewport().get_texture().get_image().save_png(_screenshot_path)
        get_tree().quit()


## Перевірка без гравця: godot --path . -- --autotest [--seed=N]
## 10 випадкових замовлень (3 термінові), посилений трафік і ремонти; робот усе робить сам.
func _run_autotest() -> void:
    if not _autotest_started:
        _autotest_started = true
        sim_speed = 8
        map.max_random_roadworks = 12
        traffic.cars = 10
        traffic.pedestrians = 12
        traffic.respawn()
        var added := 0
        for i in 40:
            if added >= 10:
                break
            var h := map.houses[randi() % map.houses.size()]
            var light := [1, 2, 4, 6]   # товари, які бере стартовий робот без покращень
            if robot.add_order(Catalog.products[light[randi() % light.size()]], h, added < 3) == "":
                added += 1
        var err := robot.start_trip()
        print("AUTOTEST start: ", "ok" if err == "" else err)
        return
    if robot.is_home() and robot.trips > 0:
        print("AUTOTEST done: delivered=%d failed=%d replans=%d cells=%d battery=%.0f cargo_left=%d earned=%d urgent_first=%s sim=%.1fs" % [
            robot.delivered_total, robot.failed_total, robot.replans, robot.cells_total, robot.battery, robot.cargo.size(),
            robot.earned_trip, str(urgent_stops_first(robot.stop_log)), GameLog.sim_time])
        get_tree().quit(0 if robot.failed_total == 0 and urgent_stops_first(robot.stop_log) else 1)
    elif GameLog.sim_time > 900.0:
        print("AUTOTEST TIMEOUT: status=", robot.status)
        get_tree().quit(1)


## Правило пріоритету на рівні зупинок: жодна доступна (не відкладена) термінова зупинка
## не відвідується після звичайної. Відкладені через перекриття — виняток (пояснюються в журналі).
static func urgent_stops_first(stop_log: Array) -> bool:
    var seen_normal := false
    for s in stop_log:
        if not s["urgent"]:
            seen_normal = true
        elif seen_normal and not s["deferred"]:
            return false
    return true


## Сценарій для журі без гравця: godot --path . -- --demo-test
## «Підготувати деморейс» → старт → перекриваємо дорогу на маршруті → об'їзд → 3 доставки → база.
func _run_demotest() -> void:
    if _demo.is_empty():
        _demo = {"phase": 0, "block": Vector2i(-1, -1), "replans": 0}
        sim_speed = 8
        var err := ui.prepare_demo()
        print("DEMOTEST prepare: ", "ok" if err == "" else err)
        var e2 := robot.start_trip()
        print("DEMOTEST start: ", "ok" if e2 == "" else e2)
        if err != "" or e2 != "":
            get_tree().quit(1)
        return
    if _demo["phase"] == 0 and robot.state == Robot.State.DRIVING and not robot.going_home and robot._trip_cells >= 3.0 and robot.path.size() >= 8:
        for i in range(3, robot.path.size() - 2):
            var c: Vector2i = robot.path[i]
            if not map.can_place_roadworks(c) or map.near_base(c, 3) or map.lights.has(c):
                continue
            var detour := Pathfinder.find_path(robot.cell, robot.goal, func(x: Vector2i) -> bool: return map.is_drivable(x) and x != c)
            if detour.is_empty():
                continue
            _demo["replans"] = robot.replans
            map.toggle_roadworks(c)
            _demo["block"] = c
            _demo["phase"] = 1
            print("DEMOTEST blocked ", c, " on ", map.street_name(c))
            break
    if _demo["phase"] == 1 and robot.replans > int(_demo["replans"]):
        _demo["phase"] = 2
        print("DEMOTEST detour ok at %.1fs" % GameLog.sim_time)
    if robot.is_home() and robot.trips > 0:
        var ok: bool = _demo["phase"] == 2 and robot.delivered_total == 3 and robot.cell == map.base_cell and robot.cargo.is_empty()
        print("DEMOTEST done: blocked=%s detour=%s delivered=%d home=%s traffic=%d sim=%.1fs result=%s" % [
            str(_demo["block"]), str(_demo["phase"] == 2), robot.delivered_total, str(robot.cell == map.base_cell),
            traffic.agents.size(), GameLog.sim_time, "PASS" if ok else "FAIL"])
        get_tree().quit(0 if ok else 1)
    elif GameLog.sim_time > 900.0:
        print("DEMOTEST TIMEOUT: status=", robot.status)
        get_tree().quit(1)
