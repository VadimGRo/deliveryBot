extends "res://tests/sim_test.gd"
## P0.3: той самий рейс за фіксованих умов (seed, трафік, ремонти) через справжні кадри.
## Запуск: godot --headless --fixed-fps <30|60|120> --path . -s tests/test_fps.gd -- --seed=11 --speed=<1|8>
## Друкує рядок FPSRUN, який порівнює tests/run_all.sh.

func run() -> void:
    var r = main.robot
    var ui = main.ui
    var spd := 8
    for a in OS.get_cmdline_user_args():
        if a.begins_with("--speed="):
            spd = int(a.substr(8))
    check(main.sim_steps == 0, "до старту симуляція не робила кроків")
    for a in ["вул. Магістратська, 32", "вул. Валентина Отамановського, 3", "вул. Шолом-Алейхема, 9", "вул. Миколи Оводова, 30"]:
        r.add_order(product("Піца"), house(a), a.contains("Оводова"))
    check(r.start_trip() == "", "старт")
    ui._paused = false
    ui._set_speed(spd)
    var frames := 0
    while not r.is_home() and frames < 200000:
        await process_frame
        frames += 1
    main.sim_paused = true
    var order: Array = r.stop_log.map(func(s): return "%d,%d" % [s["door"].x, s["door"].y])
    print("FPSRUN fps=%d speed=%d frames=%d steps=%d time=%.4f order=%s cells=%.3f energy=%.4f earned=%d replans=%d" % [
        Engine.max_fps if Engine.max_fps > 0 else Engine.physics_ticks_per_second, spd, frames, main.sim_steps, r._trip_time, "|".join(order), r._trip_cells, r._trip_energy, r.earned_trip, r.replans])
    check(r.is_home() and r.cargo.is_empty(), "рейс завершено")
