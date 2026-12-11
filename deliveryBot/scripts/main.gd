extends Node2D
## Точка входу: створює місто (реальна карта Вінниці), трафік, робота, камеру та інтерфейс.

static var city_seed := 7
static var welcome_shown := false
static var garage_loaded := false

var map: CityMap
var traffic: Traffic
var robot: Robot
var ui: GameUI
var cam: Camera2D
var follow_robot := false
var _drag := false

const VIEW_CENTER := Vector2(800, 450)
const MAP_SCREEN := Rect2(10, 10, 1120, 760)   # де на екрані видно карту

var _autotest := false
var _autotest_started := false
var _screenshot_path := ""
var _screenshot_wait := 0.0
var _seen := {}   # автотест: id замовлення -> [терміново, час доставки]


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
    for a in args:
        if a.begins_with("--screenshot="):
            _screenshot_path = a.substr(13)
    if is_auto_mode() or args.has("--welcome"):
        Garage.persist = false   # тести не чіпають збережений прогрес гравця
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
    map.load_city()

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

    GameLog.add("Карта: %s — %d адрес. Клікни на будинок (Ctrl+клік — кілька), обери товар і завантаж робота." % [map.city_name, map.houses.size()])

    if (not welcome_shown and not is_auto_mode()) or args.has("--welcome"):
        welcome_shown = true
        ui.show_welcome()


## Запуск без гравця (автотест / знімок екрана) — без вікон-підказок.
func is_auto_mode() -> bool:
    return _autotest or (_screenshot_path != "" and not OS.get_cmdline_user_args().has("--welcome"))


func new_city() -> void:
    city_seed = randi() % 100000
    get_tree().reload_current_scene()


# ---------------------------------------------------------------- камера

func _unhandled_input(event: InputEvent) -> void:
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
        var target := map.position + robot.pos
        cam.position = cam.position.lerp(target, minf(1.0, 6.0 * real_delta))
        _clamp_camera()


var _last_ticks := 0


func _process(delta: float) -> void:
    var now := Time.get_ticks_msec()
    var real_delta := 0.0 if _last_ticks == 0 else (now - _last_ticks) / 1000.0
    _last_ticks = now
    _update_camera(real_delta)
    GameLog.sim_time += delta
    if _autotest:
        _run_autotest()
    if _screenshot_path != "":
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


## Перевірка без гравця: запускається так: godot --path . -- --autotest
func _run_autotest() -> void:
    if not _autotest_started:
        _autotest_started = true
        Engine.time_scale = 8.0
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
        robot.cargo_changed.connect(func() -> void:
            for o in robot.cargo:
                if o.status == Order.Status.DELIVERED:
                    _seen[o.id] = [o.urgent, o.delivered_at])
        var err := robot.start_trip()
        print("AUTOTEST start: ", "ok" if err == "" else err)
        return
    if robot.is_home() and robot.trips > 0:
        var last_urgent := 0.0
        var first_normal := INF
        for v in _seen.values():
            if v[0]:
                last_urgent = maxf(last_urgent, v[1])
            else:
                first_normal = minf(first_normal, v[1])
        print("AUTOTEST done: delivered=%d failed=%d replans=%d cells=%d battery=%.0f cargo_left=%d earned=%d urgent_first=%s" % [
            robot.delivered_total, robot.failed_total, robot.replans, robot.cells_total, robot.battery, robot.cargo.size(),
            robot.earned_trip, str(last_urgent <= first_normal)])
        get_tree().quit()
    elif GameLog.sim_time > 600.0:
        print("AUTOTEST TIMEOUT: status=", robot.status)
        get_tree().quit(1)
