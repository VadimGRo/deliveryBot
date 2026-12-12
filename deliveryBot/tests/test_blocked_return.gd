extends "res://tests/sim_test.gd"
## P0.1: дорогу на базу перекрито → обмежене очікування, пошук об'їзду, стан NO_ROUTE_HOME
## з поясненням і діями оператора; після відкриття — повернення з тим самим вантажем.

func run() -> void:
    quiet()
    var r = main.robot
    var m = main.map
    var h1 := house("вул. Валентина Отамановського, 3")
    var h2 := house("вул. Магістратська, 32")
    # Отамановського, 3 — термінова, тож робот везе її першою; друга посилка ще в ньому
    check(r.add_order(product("Ліки"), h1, true) == "" and r.add_order(product("Книги"), h2) == "", "два замовлення завантажено")
    check(r.start_trip() == "", "старт")
    check(sim(120, func() -> bool: return r.stop_log.size() == 1), "доставлено на Отамановського, 3")
    check(r.cell == h1.door, "робот біля дверей %s" % str(r.cell))
    m.toggle_roadworks(Vector2i(7, 43))
    check(m.has_roadworks(Vector2i(7, 43)), "перекрито клітинку (7, 43)")
    var cargo_before: int = r.cargo.size()
    var reached := sim(60, func() -> bool: return r.state == Robot.State.NO_ROUTE_HOME)
    check(reached, "робот перейшов у стан «немає дороги на базу» (а не чекає безстроково)")
    check(GameLog.sim_time < 1000.0 and r._home_block_time <= Robot.HOME_BLOCK_GRACE + 0.1, "звичайне очікування обмежене %.0f с" % Robot.HOME_BLOCK_GRACE)
    check(r.blockers.has(Vector2i(7, 43)), "перешкода (7, 43) визначена й підсвічена: %s" % str(r.blockers))
    check(r.status.contains("Немає дороги на базу"), "статус: " + r.status)
    check(log_has("Немає дороги на базу"), "пояснення в журналі")
    await process_frame
    var ui = main.ui
    ui._update_alert()
    check(ui._alert.visible and ui._alert_clear.visible and ui._alert_show.visible and ui._alert_evac.visible, "панель оператора: показати / прибрати перешкоду / евакуювати")
    check(not r.can_recall(), "відкликання вимкнене (робот і так їде додому)")
    var pos_cell: Vector2i = r.cell
    var bat: float = r.battery
    sim(20)
    check(r.state == Robot.State.NO_ROUTE_HOME and r.cell == pos_cell and is_equal_approx(r.battery, bat), "через 20 с робот стоїть на місці й не витрачає заряд")
    check(r.status.contains("(1 пос.)"), "у статусі видно недоставлену посилку: " + r.status)
    # оператор прибирає перешкоду кнопкою в панелі
    ui._alert_clear.pressed.emit()
    check(not m.has_roadworks(Vector2i(7, 43)), "кнопка «Прибрати перешкоду» відкрила дорогу")
    var resumed := sim(3, func() -> bool: return r.state == Robot.State.DRIVING or r.state == Robot.State.WAITING)
    check(resumed, "робот продовжив повернення з (%d, %d)" % [pos_cell.x, pos_cell.y])
    check(r.cargo.size() == cargo_before, "вантаж той самий (%d → %d)" % [cargo_before, r.cargo.size()])
    var home := sim(120, func() -> bool: return r.is_home())
    check(home and r.cell == m.base_cell, "робот на базі")
    check(log_has("Дорогу на базу відкрито"), "журнал: дорогу відкрито")

    # Варіант 2: тимчасовий ремонт сам закінчується — робот продовжує без оператора.
    GameLog.lines.clear()
    r.clear_cargo()
    check(r.add_order(product("Ліки"), h1) == "", "друге випробування: замовлення")
    r.start_trip()
    sim(120, func() -> bool: return r.going_home)
    m.roadworks[Vector2i(7, 43)] = 12.0
    m._roadworks_changed()
    check(sim(30, func() -> bool: return r.state == Robot.State.NO_ROUTE_HOME), "тимчасовий ремонт → стан «немає дороги»")
    check(sim(30, func() -> bool: return r.state == Robot.State.DRIVING), "ремонт завершився → робот сам поїхав далі")
    check(sim(120, func() -> bool: return r.is_home()), "і повернувся на базу")
