extends "res://tests/sim_test.gd"
## Чистий профіль (запуск: XDG_DATA_HOME=<порожня тека> godot ... -s tests/test_clean_profile.gd):
## файлу прогресу немає → початкові значення без помилок; після рейсу прогрес записується.

func run() -> void:
    Garage.persist = true
    Garage.save_path = Garage.DEFAULT_SAVE_PATH
    check(not FileAccess.file_exists(Garage.save_path), "файлу прогресу ще немає: " + ProjectSettings.globalize_path(Garage.save_path))
    var ev := Garage.error_version
    Garage.load_progress()
    check(Garage.money == Garage.START_MONEY and Garage.model == "mini" and Garage.error_version == ev, "початкові значення, без помилок")
    quiet()
    var r = main.robot
    r.add_order(product("Піца"), house("вул. Магістратська, 32"))
    r.start_trip()
    check(sim(120, func() -> bool: return r.is_home()), "рейс завершено")
    check(FileAccess.file_exists(Garage.save_path) and Garage.error_version == ev, "прогрес записано після рейсу")
    var cfg := ConfigFile.new()
    cfg.load(Garage.save_path)
    check(int(cfg.get_value("garage", "money", 0)) == Garage.money, "у файлі %d грн" % Garage.money)
    Garage.persist = false
