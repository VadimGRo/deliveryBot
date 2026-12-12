extends "res://tests/sim_test.gd"
## вибір будинків. Раніше в клітинці зберігався один будинок — частина адрес не клікалась.
## Тепер: усі кандидати в клітинці + потрапляння в контур + список, якщо вибір неоднозначний.

func inner_point(h: House) -> Vector2:
    if h.polygon.size() >= 3:
        if Geometry2D.is_point_in_polygon(h.center, h.polygon):
            return h.center
        var tri := Geometry2D.triangulate_polygon(h.polygon)
        if tri.size() >= 3:
            return (h.polygon[tri[0]] + h.polygon[tri[1]] + h.polygon[tri[2]]) / 3.0
    return main.map.cell_center(h.cell)


func run() -> void:
    var m = main.map
    var ui = main.ui
    # як було: клітинка -> перший будинок
    var first := {}
    for h in m.houses:
        for c in h.cells:
            if not first.has(c):
                first[c] = h
    var old_unreachable := 0
    for h in m.houses:
        if not first.values().has(h):
            old_unreachable += 1
    print("  стара схема: недоступних кліком адрес %d з %d" % [old_unreachable, m.houses.size()])
    var missing := 0
    var ambiguous := 0
    for h in m.houses:
        var hits: Array = m.pick_houses(inner_point(h))
        if not hits.has(h):
            missing += 1
        elif hits.size() > 1:
            ambiguous += 1
    check(missing == 0, "кожна з %d адрес вибирається кліком у свій контур (не знайдено: %d, неоднозначно: %d)" % [m.houses.size(), missing, ambiguous])

    # справжні кліки через вікно: різні масштаби камери
    var samples: Array[House] = []
    for h in m.houses:
        if not first.values().has(h):
            samples.append(h)
        if samples.size() >= 6:
            break
    var ok := 0
    for zoom in [1.0, 2.5, 4.0]:
        for h in samples:
            ui.select_house(null)
            main.cam.zoom = Vector2(zoom, zoom)
            main.cam.position = m.position + inner_point(h) if zoom > 1.0 else main.VIEW_CENTER
            await process_frame
            await process_frame
            var screen: Vector2 = m.get_global_transform_with_canvas() * inner_point(h)
            if not main.MAP_SCREEN.has_point(screen):
                continue
            _click(screen, false)
            await process_frame
            if ui._pick_menu.visible:
                var idx: int = ui._pick_list.find(h)
                ui._pick_menu.hide()
                if idx >= 0:
                    ui._pick_menu.id_pressed.emit(idx)
            if ui.selected_houses.size() == 1 and ui.selected_houses[0] == h:
                ok += 1
            else:
                print("    не вибрано: %s при zoom %.1f (вибрано: %s)" % [h.address(), zoom, str(ui.selected_houses.map(func(x): return x.address()))])
    check(ok == samples.size() * 3, "кліком через вікно вибрано %d з %d (раніше недоступні адреси, zoom 1 / 2.5 / 4)" % [ok, samples.size() * 3])

    # Ctrl-клік після масштабування додає другу адресу
    ui.select_house(samples[0])
    main.cam.zoom = Vector2(2.5, 2.5)
    main.cam.position = m.position + inner_point(samples[1])
    await process_frame
    await process_frame
    _click(m.get_global_transform_with_canvas() * inner_point(samples[1]), true)
    await process_frame
    if ui._pick_menu.visible:
        var idx2: int = ui._pick_list.find(samples[1])
        ui._pick_menu.hide()
        ui._pick_menu.id_pressed.emit(idx2)
    check(ui.selected_houses.size() == 2 and ui.selected_houses.has(samples[1]), "Ctrl-клік після масштабування додав адресу (%d обрано)" % ui.selected_houses.size())

    # неоднозначний клік показує список
    # (контури в даних не перетинаються, тож неоднозначно буває між будинками в спільній клітинці)
    var amb_point := Vector2.ZERO
    var amb_count := 0
    var amb_target: House = null
    for c in m.house_cells:
        if amb_count > 0:
            break
        if (m.house_cells[c] as Array).size() < 2:
            continue
        for sy in 4:
            for sx in 4:
                var p := Vector2(c) * CityMap.CELL + Vector2(sx * 4 + 2, sy * 4 + 2)
                var hits: Array = m.pick_houses(p)
                if hits.size() > 1 and amb_count == 0:
                    amb_point = p
                    amb_count = hits.size()
                    amb_target = hits[1]
    if amb_count > 0:
        main.cam.zoom = Vector2(3, 3)
        main.cam.position = m.position + amb_point
        await process_frame
        await process_frame
        _click(m.get_global_transform_with_canvas() * amb_point, false)
        await process_frame
        check(ui._pick_menu.visible and ui._pick_list.size() == amb_count, "неоднозначний клік: список із %d адрес" % amb_count)
        ui._pick_menu.hide()
        ui._pick_menu.id_pressed.emit(ui._pick_list.find(amb_target))
        check(ui.selected_houses == [amb_target], "вибір зі списку: " + amb_target.address())
    else:
        check(true, "неоднозначних точок не знайдено (список не потрібен)")

    # перетягування карти середньою кнопкою після масштабування
    main.cam.zoom = Vector2(2, 2)
    main.cam.position = main.VIEW_CENTER
    await process_frame
    var p0: Vector2 = main.cam.position
    var press := InputEventMouseButton.new()
    press.button_index = MOUSE_BUTTON_MIDDLE
    press.pressed = true
    press.position = Vector2(500, 400)
    root.push_input(press, true)
    var mv := InputEventMouseMotion.new()
    mv.position = Vector2(400, 350)
    mv.relative = Vector2(-100, -50)
    root.push_input(mv, true)
    press = press.duplicate()
    press.pressed = false
    root.push_input(press, true)
    await process_frame
    check(main.cam.position.is_equal_approx(p0 + Vector2(50, 25)), "перетягування: камера зсунулась на (50, 25) при zoom 2")
    for i in 50:
        root.push_input(_motion_drag(), true)
    check(main.MAP_SCREEN.grow(1).has_point(main.cam.position), "камера не виїжджає за межі карти")
    main.cam.zoom = Vector2.ONE


func _motion_drag() -> InputEventMouseMotion:
    var press := InputEventMouseButton.new()
    press.button_index = MOUSE_BUTTON_MIDDLE
    press.pressed = true
    press.position = Vector2(500, 400)
    root.push_input(press, true)
    var mv := InputEventMouseMotion.new()
    mv.position = Vector2(500, 400)
    mv.relative = Vector2(300, 300)
    return mv


func _click(screen: Vector2, ctrl: bool) -> void:
    var mv := InputEventMouseMotion.new()
    mv.position = screen
    root.push_input(mv, true)
    var ev := InputEventMouseButton.new()
    ev.button_index = MOUSE_BUTTON_LEFT
    ev.pressed = true
    ev.position = screen
    ev.ctrl_pressed = ctrl
    root.push_input(ev, true)
    var up := ev.duplicate()
    up.pressed = false
    root.push_input(up, true)
