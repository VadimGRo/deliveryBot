extends "res://tests/sim_test.gd"
## P0.2: заряд і запас ходу. Граничні випадки:
##  A) тимчасово мало заряду → робот дозаряджається на базі й везе (не їде з 0%);
##  B) адреса поза запасом ходу навіть зі 100% → жодного виїзду до неї, зрозуміла причина без порад «до 184%»;
##  C) довгий рейс → вчасно повертається на підзарядку посеред рейсу й завершує;
##  D) бракує енергії на крок → зупинка з поясненням, евакуація.

var min_battery := 100.0
var drove_to := {}


func _watch() -> void:
    var r = main.robot
    min_battery = minf(min_battery, r.battery)
    if r.state == Robot.State.DRIVING and not r.going_home:
        drove_to[r.goal_door] = true


func watched(seconds: float, until: Callable) -> bool:
    for i in int(seconds / STEP):
        main.sim_tick(STEP)
        _watch()
        if until.call():
            return true
    return false


func run() -> void:
    quiet()
    var r = main.robot
    var m = main.map
    var near := house("вул. Магістратська, 32")
    var far := house("вул. Валентина Отамановського, 3")

    # ---- A: тимчасово мало заряду
    r.add_order(product("Ліки"), near)
    var need: float = r.preview["first_need"]
    r.battery = need - 3.0
    check(r.can_start() == "", "A: старт дозволено, хоч заряду (%.1f%%) менше за потрібне (%.1f%%)" % [r.battery, need])
    r.start_trip()
    check(watched(5, func() -> bool: return r.state == Robot.State.CHARGING), "A: робот спершу заряджається на базі")
    check(r.cell == m.base_cell, "A: і не виїхав з бази")
    check(watched(120, func() -> bool: return r.is_home()), "A: рейс завершено")
    check(r.delivered_total == 1 and r.state != Robot.State.NO_ENERGY, "A: доставлено, без розрядки")
    check(min_battery >= 1.0, "A: мінімальний заряд у рейсі %.1f%% (не їздив з 0%%)" % min_battery)

    # ---- B: адреса поза запасом ходу навіть зі 100%
    r.battery = 100.0
    r.drain_per_cell = 1.2      # «слабкий акумулятор»: далека адреса поза запасом, близька — ні
    r.add_order(product("Ліки"), far)
    var why: String = r.can_start()
    check(why.contains("поза запасом ходу"), "B: лише далека адреса — старт заблоковано: " + why)
    check(not why.contains("Зарядка") and not why.contains("зарядись"), "B: без порад зарядитися понад 100%")
    r.add_order(product("Книги"), near)
    check(r.can_start() == "", "B: з доступною адресою старт дозволено")
    check(str(r.preview["door_state"][far.door]) == "range", "B: у плані далека адреса позначена «поза запасом ходу»")
    drove_to.clear()
    r.start_trip()
    check(watched(200, func() -> bool: return r.is_home()), "B: рейс завершено")
    check(not drove_to.has(far.door), "B: жодного виїзду до адреси поза запасом ходу")
    check(r.cargo.size() == 1 and r.cargo[0].house == far, "B: далека посилка повернулась на склад")
    check(log_has("поза запасом ходу"), "B: пояснення в журналі")
    r.clear_cargo()

    # ---- C: рейс довший за один заряд — підзарядка посеред рейсу
    r.drain_per_cell = 0.6
    r.battery = 100.0
    min_battery = 100.0
    var addrs := ["вул. Магістратська, 32", "вул. Валентина Отамановського, 3", "вул. Шолом-Алейхема, 9", "вул. Миколи Оводова, 30"]
    for a in addrs:
        r.add_order(product("Документи"), house(a))
    var total: float = r.energy_needed()
    var charges0: int = r.charge_stops
    r.start_trip()
    check(watched(400, func() -> bool: return r.is_home()), "C: рейс на ~%.0f%% заряду завершено" % total)
    check(r.charge_stops > charges0, "C: робот заїжджав на підзарядку (%d раз)" % (r.charge_stops - charges0))
    check(r.cargo.is_empty(), "C: усі 4 адреси доставлено")
    check(min_battery > 0.5, "C: мінімальний заряд %.1f%% — повертався вчасно" % min_battery)

    # ---- D: енергії на крок бракує (аварійна ситуація) — зупинка й евакуація
    r.drain_per_cell = 0.12
    r.battery = 100.0
    r.add_order(product("Ліки"), far)
    r.start_trip()
    watched(30, func() -> bool: return r.state == Robot.State.DRIVING and r._trip_cells > 5.0)
    r.battery = 0.05
    var cell_before: Vector2i = r.cell
    check(watched(5, func() -> bool: return r.state == Robot.State.NO_ENERGY), "D: стан «розряджено» з поясненням: " + r.status)
    watched(5, func() -> bool: return false)
    check(r.cell == cell_before or r.cell == r._from, "D: робот стоїть (не повзе з 0%)")
    r.evacuate()
    check(r.is_home() and r.cell == m.base_cell and r.cargo.size() == 1, "D: евакуація — на базі, посилка на складі")
