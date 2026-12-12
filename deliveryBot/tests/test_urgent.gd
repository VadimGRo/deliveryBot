extends "res://tests/sim_test.gd"
## P1.7: пріоритет термінових на рівні зупинок; спільна зупинка — усі посилки за раз;
## відрізана термінова адреса відкладається з поясненням і береться позачергово, щойно відкриється.

func run() -> void:
    quiet()
    var r = main.robot
    var m = main.map
    var cut_h := house("вул. Валентина Отамановського, 3")   # відріжемо (7, 43)
    var shared := house("вул. Магістратська, 32")
    var n1 := house("вул. Шолом-Алейхема, 9")
    var n2 := house("вул. Миколи Оводова, 30")
    r.add_order(product("Ліки"), cut_h, true)
    r.add_order(product("Піца"), shared, true)
    r.add_order(product("Книги"), shared, false)   # та сама адреса — звичайне замовлення
    r.add_order(product("Квіти"), n1)
    r.add_order(product("Документи"), n2)
    m.toggle_roadworks(Vector2i(7, 43))
    check(r.can_start() == "", "старт дозволено (є доступні адреси)")
    r.start_trip()
    check(log_has("Термінова адреса вул. Валентина Отамановського, 3 зараз відрізана"), "журнал пояснює: термінова адреса відрізана, спроба пізніше")
    check(sim(120, func() -> bool: return r.stop_log.size() >= 1), "першу зупинку зроблено")
    check(r.stop_log[0]["door"] == shared.door and r.stop_log[0]["urgent"], "перша зупинка — доступна термінова (Магістратська, 32)")
    var both := 0
    for o in r.cargo:
        if o.house == shared and o.status == Order.Status.DELIVERED:
            both += 1
    check(both == 2, "на спільній зупинці вручено обидві посилки за один раз")
    # дорогу відкрили — відкладена термінова береться позачергово
    m.toggle_roadworks(Vector2i(7, 43))
    check(sim(200, func() -> bool: return r.is_home()), "рейс завершено")
    check(log_has("знову доступна"), "журнал: термінова адреса знову доступна — везу позачергово")
    var order: Array = r.stop_log.map(func(s): return s["door"])
    var idx_cut := order.find(cut_h.door)
    check(idx_cut == 1, "відкладену термінову доставлено одразу після відкриття, раніше звичайних (зупинка №%d з %d)" % [idx_cut + 1, order.size()])
    check(main.urgent_stops_first(r.stop_log), "правило автотесту: доступні термінові зупинки — до звичайних")
    check(r.stop_log.size() == 4 and r.cargo.is_empty(), "4 зупинки, 5 посилок доставлено")
