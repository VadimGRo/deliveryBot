extends "res://tests/sim_test.gd"
## 3D-вигляд: будується, нічого не змінює в симуляції, клік у 3D вибирає ту саму адресу, що й у 2D.
## Потребує вікна (xvfb-run у Linux без дисплея).

func inner_point(h: House) -> Vector2:
    if h.polygon.size() >= 3:
        if Geometry2D.is_point_in_polygon(h.center, h.polygon):
            return h.center
        var tri := Geometry2D.triangulate_polygon(h.polygon)
        if tri.size() >= 3:
            return (h.polygon[tri[0]] + h.polygon[tri[1]] + h.polygon[tri[2]]) / 3.0
    return main.map.cell_center(h.cell)


func _state() -> String:
    var r = main.robot
    var parts: Array[String] = ["%s %s %.4f %d" % [str(r.pos), str(r.cell), r.battery, r.state], str(main.map.roadworks), str(main.sim_steps)]
    for a in main.traffic.agents:
        parts.append("%s%s%.3f" % [str(a.cell), str(a.from), a.t])
    return "|".join(parts)


func _frames(n: int) -> void:
    for i in n:
        await process_frame


func on_map(p: Vector2) -> bool:
    return main.MAP_SCREEN.has_point(p) and p.y < main.map.H * CityMap.CELL


func run() -> void:
    var m = main.map
    var ui = main.ui
    check(not main.view_3d, "тести стартують у 2D (старі тести не змінились)")

    # 1. 3D-вигляд не чіпає симуляцію: стан і глобальний генератор випадкових чисел ті самі
    ui.add_random(4)
    ui.try_start()
    for i in 40:
        main.sim_tick(STEP)
    var before := _state()
    seed(5)
    var expected := randi()
    seed(5)
    main.set_view_3d(true)
    await _frames(3)
    main.set_view_3d(false)
    await _frames(2)
    main.set_view_3d(true)
    await _frames(3)
    var got := randi()
    check(got == expected, "3D не бере глобальних випадкових чисел (сиди дають той самий результат)")
    check(_state() == before, "перемикання 2D/3D і кадри не змінили стану робота, трафіку й ремонтів")
    var v: View3D = main.view3d
    check(v != null and v.active and not m.visible, "3D увімкнено, 2D-карта схована")
    check(v.heights.size() == m.houses.size(), "у кожного з %d будинків є висота" % m.houses.size())
    var overlay := v._delivery_overlay
    var stop_order: Array[Vector2i] = main.robot.stop_order()
    check(overlay.visible and not stop_order.is_empty() and overlay._stops.size() == stop_order.size(),
        "екранні мітки показують усі заплановані зупинки")
    if not stop_order.is_empty() and not overlay._stops.is_empty():
        var first := overlay._stops[0]
        var center: Vector2 = m.cell_center(stop_order[0])
        check(first["next"] and first["number"] == 1
            and Vector2(first["position"].x, first["position"].z).is_equal_approx(center),
            "виділена зупинка прив’язана до адреси доставки")
    _check_static_markers(v)
    var tallest := 0.0
    for h in v.heights:
        tallest = maxf(tallest, h)
    check(tallest < View3D.MAX_H, "найвищий будинок (%.0f) нижчий за межу пошуку променя" % tallest)

    # 2. Промінь із камери влучає в той самий будинок (вигляд згори під кутом)
    v.target = Vector3(m.W * CityMap.CELL * 0.5, 0, m.H * CityMap.CELL * 0.5)
    v.distance = 1050.0
    v.pitch = deg_to_rad(80.0)
    v.yaw = 0.0
    v._update_camera_transform()
    await _frames(2)
    var tested := 0
    var bad := 0
    for h in m.houses:
        var q := inner_point(h)
        var world := Vector3(q.x, v.heights[h.id], q.y)
        if v.cam.is_position_behind(world):
            continue
        var screen := v.cam.unproject_position(world)
        if not on_map(screen):
            continue
        tested += 1
        var pick := v.pick_at(screen)
        var hits = pick.get("hits")
        if hits != null and (hits as Array).has(h):
            continue
        # дозволено лише одне: дах заступив вищий сусід
        var occluded := hits != null and not (hits as Array).is_empty()
        if occluded:
            for o: House in hits:
                if v.heights[o.id] < v.heights[h.id]:
                    occluded = false
        if not occluded:
            bad += 1
            if bad <= 5:
                print("    промінь не влучив: %s" % h.address())
    check(tested > 800 and bad == 0, "промінь у дах вибирає свій будинок: перевірено %d, помилок %d" % [tested, bad])

    # 3. Справжні кліки мишею в 3D (під кутом 55°) — вибір через ті самі сигнали, що й у 2D
    ui.select_house(null)
    v.pitch = deg_to_rad(55.0)
    v.yaw = 0.4
    v.distance = 380.0
    var ok := 0
    var tried := 0
    for i in 8:
        var h: House = m.houses[(i * 113 + 7) % m.houses.size()]
        var q := inner_point(h)
        v.target = Vector3(q.x, 0, q.y)
        v._update_camera_transform()
        await _frames(2)
        var screen := v.cam.unproject_position(Vector3(q.x, v.heights[h.id], q.y))
        if not on_map(screen):
            continue
        var expect = v.pick_at(screen).get("hits")
        if expect == null or not expect.has(h):
            continue   # дах заступив сусід — перевіряємо інші
        tried += 1
        ui.select_house(null)
        _click(screen, MOUSE_BUTTON_LEFT, false)
        await _frames(1)
        if ui._pick_menu.visible:
            ui._pick_menu.hide()
            ui._pick_menu.id_pressed.emit(ui._pick_list.find(h))
        if ui.selected_houses.size() == 1 and ui.selected_houses[0] == h:
            ok += 1
        else:
            print("    кліком не вибрано: ", h.address())
    check(tried >= 5 and ok == tried, "клік мишею в 3D вибрав адресу: %d з %d" % [ok, tried])

    # Ctrl-клік додає другу адресу
    if ui.selected_houses.size() == 1:
        var first: House = ui.selected_houses[0]
        var second: House = null
        for i in range(30, 200):
            var h: House = m.houses[(i * 37) % m.houses.size()]
            if h == first:
                continue
            var q := inner_point(h)
            v.target = Vector3(q.x, 0, q.y)
            v._update_camera_transform()
            await _frames(1)
            var screen := v.cam.unproject_position(Vector3(q.x, v.heights[h.id], q.y))
            var hits = v.pick_at(screen).get("hits")
            if on_map(screen) and hits != null and hits.size() == 1 and hits[0] == h:
                _click(screen, MOUSE_BUTTON_LEFT, true)
                second = h
                break
        await _frames(1)
        check(second != null and ui.selected_houses.size() == 2 and ui.selected_houses.has(second), "Ctrl-клік у 3D додав другу адресу")

    # 4. Наведення: підказка з адресою
    var hh: House = ui.selected_houses[0] if not ui.selected_houses.is_empty() else m.houses[0]
    var hq := inner_point(hh)
    v.target = Vector3(hq.x, 0, hq.y)
    v._update_camera_transform()
    await _frames(1)
    var hs := v.cam.unproject_position(Vector3(hq.x, v.heights[hh.id], hq.y))
    var mv := InputEventMouseMotion.new()
    mv.position = hs
    root.push_input(mv, true)
    await _frames(2)
    check(m.hover_houses.has(hh) and v._tooltip.visible and v._tooltip_label.text.contains(hh.address()), "підказка під курсором: " + hh.address())

    # 5. ПКМ по дорозі в 3D ставить і прибирає перешкоду
    v.pitch = deg_to_rad(85.0)
    var placed := false
    for c in m.road_cells:
        if not m.can_place_roadworks(c) or m.lights.has(c):
            continue
        var cp: Vector2 = m.cell_center(c)
        v.target = Vector3(cp.x, 0, cp.y)
        v._update_camera_transform()
        await _frames(1)
        var screen := v.cam.unproject_position(Vector3(cp.x, 0.8, cp.y))
        var pick := v.pick_at(screen)
        if pick.get("hits") != null or m.world_to_cell(pick["p"]) != c:
            continue
        _click(screen, MOUSE_BUTTON_RIGHT, false)
        await _frames(2)
        var on: bool = m.roadworks.has(c)
        _click(screen, MOUSE_BUTTON_RIGHT, false)
        await _frames(2)
        check(on and not m.roadworks.has(c), "ПКМ у 3D ставить і прибирає перешкоду (%s)" % m.street_name(c))
        placed = true
        break
    check(placed, "знайшлася дорога для перевірки ПКМ")

    # 6. «Показати» в 3D наводить камеру; клавіша V перемикає вигляд
    main.focus_cell(m.base_cell)
    var bc: Vector2 = m.cell_center(m.base_cell)
    check(Vector2(v.target.x, v.target.z).distance_to(bc) < 1.0 and v.distance < 300.0, "focus_cell у 3D показує клітинку крупним планом")
    var key := InputEventKey.new()
    key.keycode = KEY_V
    key.pressed = true
    root.push_input(key)
    await _frames(1)
    check(not main.view_3d and m.visible, "V — назад у 2D")
    check(not overlay.visible, "екранні мітки 3D не перекривають карту в 2D")
    root.push_input(key)
    await _frames(1)
    check(main.view_3d and not m.visible, "V — знову 3D")
    check(overlay.visible, "у 3D екранні мітки знову видимі")

    # 7. Знімок для перегляду
    v.reset_camera()
    await _frames(4)
    var shot := OS.get_environment("SHOT")
    if shot != "":
        root.get_viewport().get_texture().get_image().save_png(shot)
        print("  знімок: ", shot)


func _click(screen: Vector2, button: int, ctrl: bool) -> void:
    var mv := InputEventMouseMotion.new()
    mv.position = screen
    root.push_input(mv, true)
    var ev := InputEventMouseButton.new()
    ev.button_index = button
    ev.pressed = true
    ev.position = screen
    ev.ctrl_pressed = ctrl
    root.push_input(ev, true)
    var up := ev.duplicate()
    up.pressed = false
    root.push_input(up, true)


func _check_static_markers(view: View3D) -> void:
    var overlay := view._delivery_overlay
    var anchor := overlay.map_area.get_center()
    var marker_center := overlay._stop_marker_center(anchor, false)
    var extent := DeliveryMapOverlay.STOP_EXTENT
    var stop_badge := Rect2(marker_center - extent, extent * 2)
    var stops: Array[Rect2] = [stop_badge]
    var arriving_badge := overlay._courier_badge_rect(anchor, stops)
    check(not arriving_badge.intersects(stop_badge)
        and overlay._stop_marker_center(anchor, false).is_equal_approx(marker_center),
        "мітка зупинки не зсувається, коли робот наближається")

    var robot: Robot = main.robot
    var route_ready := sim(5.0, func() -> bool: return not robot.going_home and not robot.path.is_empty())
    check(route_ready, "підготовлено шлях до адреси для перевірки нерухомих міток")
    if not route_ready:
        return
    view._update_fx()
    view._update_markers()
    var ground_marker := view._goal_marker.position
    check(not view._pin_pool.is_empty(), "є мітка над будинком доставки")
    if view._pin_pool.is_empty():
        return
    var house_pin: MeshInstance3D = view._pin_pool[0]
    var house_marker := house_pin.position
    var previous_time := robot._anim_t
    var previous_goal := robot.goal
    robot._anim_t += 0.6
    robot.goal += Vector2i.RIGHT
    view._update_fx()
    view._update_markers()
    check(view._goal_marker.position.is_equal_approx(ground_marker),
        "точка адреси не підстрибує і не зсувається, якщо змінюється місце під’їзду")
    check(house_pin.position.is_equal_approx(house_marker), "мітка над будинком не підстрибує")
    robot._anim_t = previous_time
    robot.goal = previous_goal
