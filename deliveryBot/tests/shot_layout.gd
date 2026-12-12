extends "res://tests/sim_test.gd"
## Знімки екрана для перевірки макета (SHOT=<префікс шляху>): панель зі станом «немає дороги на базу» і гараж.

func run() -> void:
    quiet()
    var r = main.robot
    var ui = main.ui
    ui.prepare_demo()
    r.cargo.clear()
    r.add_order(product("Ліки"), house("вул. Валентина Отамановського, 3"), true)
    r.add_order(product("Книги"), house("вул. Магістратська, 32"))
    r.add_order(product("Піца"), house("вул. Шолом-Алейхема, 9"))
    r.start_trip()
    sim(120, func() -> bool: return r.stop_log.size() == 1)
    main.map.toggle_roadworks(Vector2i(7, 43))
    sim(40, func() -> bool: return r.state == Robot.State.NO_ROUTE_HOME)
    for i in 8:
        await process_frame
    root.get_texture().get_image().save_png(OS.get_environment("SHOT") + "_alert.png")
    var c0: Control = (ui.get_child(0) as PanelContainer).get_child(0).get_child(0)
    check(c0.get_combined_minimum_size().x <= 1600 - GameUI.PANEL_X - 10 - 24 + 0.5, "з панеллю тривоги вміст вміщається: %.0f px" % c0.get_combined_minimum_size().x)
    r.evacuate()
    ui._close_modal()
    Garage.money = 2600
    ui.open_garage()
    for i in 8:
        await process_frame
    root.get_texture().get_image().save_png(OS.get_environment("SHOT") + "_garage.png")
    var content: Control = (ui.get_child(0) as PanelContainer).get_child(0).get_child(0)
    check(content.get_combined_minimum_size().x <= 1600 - GameUI.PANEL_X - 10 - 24 + 0.5, "вміст правої панелі вміщається: %.0f px" % content.get_combined_minimum_size().x)
