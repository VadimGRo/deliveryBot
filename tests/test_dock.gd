extends "res://tests/sim_test.gd"
## Між рейсами робот на екрані стоїть у гаражі бази, а не посеред дороги.
## Це лише показ: для логіки він і далі на клітинці дверей бази (cell, pos не змінюються).

func run() -> void:
    var m = main.map
    var r = main.robot
    quiet()
    var garage: PackedVector2Array = m.garage_corners()
    check(Geometry2D.is_point_in_polygon(m.base_dock, garage), "місце стоянки всередині гаража")
    check(not m.is_road(m.world_to_cell(m.base_dock)) or m.base_dock.distance_to(m.cell_center(m.base_cell)) > 10.0, "гараж не посеред дороги: стоянка за %.0f px від дверей" % m.base_dock.distance_to(m.cell_center(m.base_cell)))
    check(r.dock == 1.0 and r.draw_pos() == m.base_dock, "на старті робот стоїть у гаражі")
    check(r.cell == m.base_cell and r.pos == m.cell_center(m.base_cell), "для логіки робот на клітинці дверей бази")

    var h := house("вул. Соборна, 66")
    r.add_order(product("Ліки"), h)
    check(r.start_trip() == "", "рейс стартував")
    sim(0.6)
    check(r.dock == 0.0, "на рейс робот виїхав із гаража (dock=%.2f)" % r.dock)
    var ok := sim(300.0, func() -> bool: return r.is_home() and r.trips > 0)
    check(ok, "рейс завершився, робот на базі")
    check(r.dock < 1.0, "одразу після повернення ще заїжджає (dock=%.2f)" % r.dock)
    sim(1.5)
    check(r.dock == 1.0 and r.draw_pos().distance_to(m.base_dock) < 0.01, "після рейсу знову стоїть у гаражі")
    check(r.pos == m.cell_center(m.base_cell), "логічна позиція не змінилась")
