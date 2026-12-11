extends Node2D
## Точка входу: створює місто, трафік, робота та інтерфейс.

static var city_seed := 7

var map: CityMap
var traffic: Traffic
var robot: Robot
var ui: GameUI

var _autotest := false
var _autotest_started := false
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

    map = CityMap.new()
    map.position = Vector2(10, 10)
    add_child(map)
    map.generate(city_seed)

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

    GameLog.add("Місто згенеровано (сід %d): %d будинків. Клікни на будинок, обери товар і завантаж робота." % [city_seed, map.houses.size()])

    var args := OS.get_cmdline_user_args()
    _autotest = args.has("--autotest")
    for a in args:
        if a.begins_with("--screenshot="):
            _screenshot_path = a.substr(13)


func new_city() -> void:
    city_seed = randi() % 100000
    get_tree().reload_current_scene()


func _process(delta: float) -> void:
    GameLog.sim_time += delta
    if _autotest:
        _run_autotest()
    if _screenshot_path != "":
        var before := _screenshot_wait
        _screenshot_wait += delta
        if before < 1.0 and _screenshot_wait >= 1.0:
            ui.add_random(7)
            ui.select_house(map.houses[3])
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
        ui.add_random(10)
        var err := robot.start_trip()
        print("AUTOTEST start: ", "ok" if err == "" else err)
        return
    if robot.is_home() and robot.trips > 0:
        print("AUTOTEST done: delivered=%d failed=%d replans=%d cells=%d battery=%.0f cargo_left=%d" % [
            robot.delivered_total, robot.failed_total, robot.replans, robot.cells_total, robot.battery, robot.cargo.size()])
        get_tree().quit()
    elif GameLog.sim_time > 600.0:
        print("AUTOTEST TIMEOUT: status=", robot.status)
        get_tree().quit(1)
