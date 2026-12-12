extends "res://tests/sim_test.gd"
## Сценарій для журі зі справжнім вводом у вікні (запуск через xvfb або на ПК):
## кнопка «Підготувати деморейс» → Пробіл → ПКМ по дорозі на маршруті → об'їзд → 3 доставки → база.
## Трафік увімкнений, час іде справжніми кадрами (×4). SHOT=<префікс> — знімки.

func key(k: Key) -> void:
    var e := InputEventKey.new()
    e.keycode = k
    e.pressed = true
    root.push_input(e, true)
    var u := e.duplicate()
    u.pressed = false
    root.push_input(u, true)


func run() -> void:
    var r = main.robot
    var ui = main.ui
    var m = main.map
    check(main.traffic.agents.size() > 20, "трафік увімкнено: %d машин і пішоходів" % main.traffic.agents.size())
    ui._paused = false
    ui._set_speed(4)
    # кнопка в панелі
    var demo_btn: Button = null
    for b in ui.find_children("*", "Button", true, false):
        if (b as Button).text.begins_with("Підготувати деморейс"):
            demo_btn = b
    demo_btn.pressed.emit()
    check(r.cargo.size() == 3, "«Підготувати деморейс»: 3 замовлення (%s)" % ", ".join(r.cargo.map(func(o): return o.house.address())))
    await process_frame
    key(KEY_SPACE)
    await process_frame
    check(not r.is_home(), "Пробіл — робот вирушив")
    # чекаємо, поки робот поїде, і перекриваємо дорогу ПКМ на кілька клітинок попереду
    var blocked := Vector2i(-1, -1)
    var replans0: int = r.replans
    for i in 3000:
        await process_frame
        if r.state == Robot.State.DRIVING and r._trip_cells > 3.0 and r.path.size() > 8:
            for j in range(3, r.path.size() - 2):
                var c: Vector2i = r.path[j]
                if m.can_place_roadworks(c) and not m.near_base(c, 3) and not m.lights.has(c):
                    var screen: Vector2 = m.get_global_transform_with_canvas() * m.cell_center(c)
                    var e := InputEventMouseButton.new()
                    e.button_index = MOUSE_BUTTON_RIGHT
                    e.pressed = true
                    e.position = screen
                    root.push_input(e, true)
                    if m.has_roadworks(c):
                        blocked = c
                        break
            if blocked != Vector2i(-1, -1):
                break
    check(blocked != Vector2i(-1, -1), "ПКМ перекрив дорогу на маршруті: %s (%s)" % [str(blocked), m.street_name(blocked) if blocked.x >= 0 else "-"])
    var detour := false
    for i in 600:
        await process_frame
        if r.replans > replans0:
            detour = true
            break
    check(detour, "робот перебудував маршрут (об'їзд)")
    for i in 20:
        await process_frame
    root.get_texture().get_image().save_png(OS.get_environment("SHOT") + "_detour.png")
    var frames := 0
    while not r.is_home() and frames < 20000:
        await process_frame
        frames += 1
    check(r.delivered_total == 3, "3 доставки")
    check(r.is_home() and r.cell == m.base_cell, "робот повернувся на базу")
    for i in 10:
        await process_frame
    root.get_texture().get_image().save_png(OS.get_environment("SHOT") + "_summary.png")
    check(ui._modal.visible, "показано підсумки рейсу")
