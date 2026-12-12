extends "res://tests/sim_test.gd"
## P1.5: план на базі оновлюється після встановлення, зняття й завершення ремонтів;
## карта, статуси адрес і кнопка старту спираються на один план; причина блокування видна одразу.

func run() -> void:
    quiet()
    var r = main.robot
    var m = main.map
    var ui = main.ui
    var h := house("вул. Валентина Отамановського, 3")
    r.add_order(product("Ліки"), h)
    await process_frame
    check(str(r.preview["door_state"][h.door]) == "ok" and not ui._start_btn.disabled, "без ремонтів: адреса доступна, старт активний")
    var line_before: int = (r.preview["line"] as PackedVector2Array).size()
    # гравець перекриває дорогу (ПКМ) — план перераховується одразу
    m.toggle_roadworks(Vector2i(7, 43))
    await process_frame
    check(str(r.preview["door_state"][h.door]) == "cut", "після перекриття адреса в плані «відрізана»")
    check(r.can_start().contains("відрізано перешкодами"), "причина: " + r.can_start())
    check(ui._start_btn.disabled and ui._plan_label.text.begins_with("Старт неможливий"), "кнопка старту неактивна, причина в панелі: " + ui._plan_label.text)
    check(ui._cargo_list.get_child(0).get_child(1).text.contains("відрізано"), "у списку вантажу адреса позначена «відрізано»")
    check(r.start_trip() != "", "Пробіл теж не запускає рейс")
    # зняття перешкоди
    m.toggle_roadworks(Vector2i(7, 43))
    await process_frame
    check(str(r.preview["door_state"][h.door]) == "ok" and not ui._start_btn.disabled, "після зняття: знову доступна, старт активний")
    check((r.preview["line"] as PackedVector2Array).size() == line_before, "лінія маршруту на карті відновилась")
    # тимчасовий ремонт сам завершується
    m.roadworks[Vector2i(7, 43)] = 2.0
    m._roadworks_changed()
    check(str(r.preview["door_state"][h.door]) == "cut", "тимчасовий ремонт: відрізано")
    sim(3)
    await process_frame
    check(str(r.preview["door_state"][h.door]) == "ok" and not ui._start_btn.disabled, "ремонт завершився — план і кнопка оновились без дій гравця")
    # ремонт на маршруті (не відрізає) — план перебудовано довшим
    var len0: int = r.preview["length"]
    var on_route: Vector2i = Vector2i(-1, -1)
    var pts: PackedVector2Array = r.preview["line"]
    for i in range(6, pts.size() - 6):
        var c: Vector2i = m.world_to_cell(pts[i])
        if m.can_place_roadworks(c) and not m.lights.has(c):
            var alt := Pathfinder.find_path(m.base_cell, h.door, func(x: Vector2i) -> bool: return m.is_drivable(x) and x != c)
            if not alt.is_empty():
                on_route = c
                break
    m.toggle_roadworks(on_route)
    check(int(r.preview["length"]) >= len0 and str(r.preview["door_state"][h.door]) == "ok", "ремонт на маршруті: план перебудовано (%d → %d кл.)" % [len0, r.preview["length"]])
