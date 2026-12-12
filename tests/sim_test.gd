extends SceneTree
## Основа регресійних тестів. Запуск:
##   godot --headless --path . -s tests/<назва>.gd
## Тест сам викликає кроки симуляції (main.sim_tick), тому результат не залежить від FPS.

const STEP := 1.0 / 60.0

var main
var fails := 0
var checks := 0


func _initialize() -> void:
    Garage.persist = false
    Garage.reset_values()
    main = load("res://main.tscn").instantiate()
    root.add_child(main)
    _go()


func _go() -> void:
    await process_frame
    await process_frame
    main.ui._close_modal()
    main.sim_paused = true      # кроки симуляції робить тест
    main.ui._paused = true
    await run()
    print("RESULT %s: %s (%d перевірок)" % [get_script().resource_path.get_file(), "PASS" if fails == 0 else "FAIL — %d" % fails, checks])
    quit(0 if fails == 0 else 1)


## Перевизначається в тесті.
func run() -> void:
    pass


func check(cond: bool, msg: String) -> void:
    checks += 1
    print(("  [ok]   " if cond else "  [FAIL] ") + msg)
    if not cond:
        fails += 1


## Крутити симуляцію до seconds секунд або поки until() не стане true. Повертає true, якщо умова справдилась.
func sim(seconds: float, until := Callable()) -> bool:
    var n := int(seconds / STEP)
    for i in n:
        main.sim_tick(STEP)
        if until.is_valid() and until.call():
            return true
    return not until.is_valid()


func quiet() -> void:
    main.traffic.clear()
    main.map.random_roadworks = false


func house(addr: String) -> House:
    for h in main.map.houses:
        if h.address() == addr:
            return h
    push_error("no house " + addr)
    return null


func product(n: String) -> Dictionary:
    for p in Catalog.products:
        if p["name"] == n:
            return p
    return {}


func log_has(fragment: String) -> bool:
    for l in GameLog.lines:
        if l.contains(fragment):
            return true
    return false
