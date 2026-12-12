extends "res://tests/sim_test.gd"
## P2.10: тривалий затор (агент не рухається) і ремонт прямо біля дверей адреси.

func run() -> void:
    quiet()
    var r = main.robot
    var m = main.map
    var t = main.traffic
    # --- ремонт у точці доставки
    var h := house("вул. Шолом-Алейхема, 9")
    m.roadworks[h.door] = -1.0
    m._roadworks_changed()
    r.add_order(product("Ліки"), h)
    check(str(r.preview["door_state"][h.door]) == "ok", "адреса з ремонтом біля дверей у плані доступна (сусідня клітинка %s)" % str(m.stop_cell(h.door)))
    r.start_trip()
    check(sim(120, func() -> bool: return r.is_home()), "рейс завершено")
    check(r.delivered_total == 1, "посилку вручено")
    check(log_has("з сусідньої клітинки"), "журнал: віддав із сусідньої клітинки")
    m.remove_roadworks(h.door)

    # --- тривалий затор: «застиглий» пішохід на єдиному проїзді до адреси
    var h2 := house("вул. Валентина Отамановського, 3")
    r.add_order(product("Ліки"), h2)
    r.start_trip()
    sim(60, func() -> bool: return r.path.size() > 0 and r.path.size() < 12 and not r.going_home)
    var block_cell: Vector2i = r.path[min(3, r.path.size() - 1)]
    t.pedestrians = 1
    t.cars = 0
    t.respawn()
    var a = t.agents[0]
    m.release(a.cell, a.id)
    a.cell = block_cell
    a.from = block_cell
    a.pause = 100000.0     # стоїть «назавжди»
    m.reserve(block_cell, a.id)
    var start := GameLog.sim_time
    var delivered := sim(60, func() -> bool: return r.stop_log.size() >= 1)
    check(delivered, "робот не застряг: доставив за %.1f с" % (GameLog.sim_time - start))
    check(log_has("Об'їжджаю перешкоду") or log_has("поступився"), "об'їзд або агент поступився")
    check(sim(120, func() -> bool: return r.is_home()), "повернувся на базу")
