extends "res://tests/sim_test.gd"
## P1.8: «Перезапуск» вимкнено під час рейсу; на базі з підготовленими замовленнями — підтвердження.

func run() -> void:
    quiet()
    var r = main.robot
    var ui = main.ui
    r.add_order(product("Ліки"), house("вул. Магістратська, 32"))
    ui.request_restart()
    check(ui._modal.visible and ui._modal_cancel.visible, "на базі із замовленням: запит підтвердження")
    ui._close_modal()   # «Скасувати»
    check(r.cargo.size() == 1 and is_instance_valid(main) and not main.is_queued_for_deletion(), "скасування: замовлення на місці")
    r.start_trip()
    sim(2)
    await process_frame
    check(ui._restart_btn.disabled, "під час рейсу кнопка «Перезапуск» неактивна")
    ui.request_restart()
    check(not ui._modal.visible and r.state != Robot.State.AT_BASE, "виклик під час рейсу нічого не робить")
    check(ui._recall_btn.visible, "доступне контрольоване відкликання")
    r.recall()
    check(sim(60, func() -> bool: return r.is_home()), "відкликаний робот на базі")
    ui._close_modal()
