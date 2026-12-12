extends "res://tests/sim_test.gd"
## P0.3: пауза. Справжні кадри йдуть (main._process), але стан симуляції стоїть:
## робот, бронювання клітинок, заряд, таймери, трафік, світлофори, ремонти. Камера працює.

func snapshot() -> Dictionary:
    var r = main.robot
    var agents := []
    for a in main.traffic.agents:
        agents.append([a.cell, a.t, a.pause])
    return {
        "cell": r.cell, "pos": r.pos, "battery": r.battery, "trip_time": r._trip_time, "state": r.state,
        "occupied": main.map.occupied.duplicate(), "roadworks": main.map.roadworks.duplicate(),
        "light": main.map._light_t, "agents": agents, "sim_time": GameLog.sim_time, "steps": main.sim_steps,
    }


func run() -> void:
    var r = main.robot
    var ui = main.ui
    main.map.roadworks[Vector2i(20, 30)] = 30.0   # тимчасовий ремонт із таймером
    for a in ["вул. Магістратська, 32", "вул. Шолом-Алейхема, 9"]:
        r.add_order(product("Ліки"), house(a))
    r.start_trip()
    # реальні кадри: ×4, симуляція йде
    ui._paused = false
    ui._set_speed(4)
    for i in 90:
        await process_frame
    check(main.sim_steps > 0 and r._trip_cells > 0.0, "до паузи симуляція йде (кроків: %d)" % main.sim_steps)
    ui.toggle_pause()
    var before := snapshot()
    var cam_before: Vector2 = main.cam.position
    main.cam.zoom = Vector2(2, 2)
    for i in 120:
        await process_frame
    main._zoom_at(Vector2(300, 300), 3.0)
    await process_frame
    var after := snapshot()
    for k in before:
        check(str(before[k]) == str(after[k]), "на паузі не змінилось: " + k)
    check(main.cam.zoom.x == 3.0 and main.cam.position != cam_before, "камера на паузі працює (масштаб і зсув)")
    check(ui._state_label.text.contains("ПАУЗА"), "панель показує ПАУЗА")
    # вікно (довідка) теж зупиняє симуляцію
    ui.toggle_pause()
    ui.show_welcome()
    var s1: int = main.sim_steps
    for i in 30:
        await process_frame
    check(main.sim_steps == s1, "відкрите вікно довідки зупиняє симуляцію")
    ui._close_modal()
    for i in 30:
        await process_frame
    check(main.sim_steps > s1, "після закриття вікна симуляція продовжується")
    main.sim_paused = true
