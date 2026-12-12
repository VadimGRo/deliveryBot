extends "res://tests/sim_test.gd"
## P2.9: перевірка garage.cfg — типи, моделі, діапазони; безпечні значення для пошкоджених полів;
## сумісність із чинним форматом; повідомлення, якщо записати не вдалося.

const DIR := "user://cfg_test/"


func write(text: String) -> String:
    DirAccess.make_dir_recursive_absolute(DIR)
    var p := DIR + "garage.cfg"
    var f := FileAccess.open(p, FileAccess.WRITE)
    f.store_string(text)
    f.close()
    return p


func run() -> void:
    Garage.persist = true
    # 1) чинний формат (як зберігає гра) читається без змін
    Garage.save_path = write('[garage]\nmoney=2350\nearned_total=4100\nmodel="pro"\nowned=["mini", "pro"]\nlevels={\n"frame": 2,\n"thermo": 1\n}\n')
    var ev := Garage.error_version
    Garage.load_progress()
    check(Garage.money == 2350 and Garage.model == "pro" and Garage.owned == ["mini", "pro"] and Garage.level("frame") == 2 and Garage.level("thermo") == 1, "чинний формат прочитано")
    check(Garage.error_version == ev, "без попереджень")
    # 2) пошкоджені поля
    Garage.save_path = write('[garage]\nmoney="багато"\nearned_total=-5\nmodel="cargo"\nowned=[123, "pro", "rocket"]\nlevels={\n"frame": 9,\n"motor": 2,\n"jetpack": 1,\n"safe": "так"\n}\n')
    Garage.load_progress()
    check(Garage.money == Garage.START_MONEY, "money: рядок → %d" % Garage.money)
    check(Garage.earned_total == 0, "earned_total: від'ємне → 0")
    check(Garage.owned == ["mini", "pro"], "owned: лишились тільки відомі моделі %s" % str(Garage.owned))
    check(Garage.model == "mini", "model: не куплена модель → mini")
    check(Garage.level("frame") == 0 and Garage.level("motor") == 2 and Garage.level("safe") == 0 and not Garage.levels.has("jetpack"), "levels: перевищення / невідомі / не числа відкинуто, motor=2 збережено")
    check(Garage.error_version > ev and Garage.last_error.contains("виправлено"), "повідомлення: " + Garage.last_error.left(90) + "…")
    # 3) нечитабельний файл
    Garage.save_path = write("це не конфіг {{{ ]]] = = [garage\n")
    Garage.money = 999
    Garage.load_progress()
    check(Garage.money == Garage.START_MONEY and Garage.model == "mini", "пошкоджений файл → початкові значення")
    # 4) немає файлу (чистий профіль) — тихо, з початковими значеннями
    Garage.reset_values()
    Garage.save_path = DIR + "nope.cfg"
    ev = Garage.error_version
    Garage.load_progress()
    check(Garage.error_version == ev and Garage.money == Garage.START_MONEY, "файлу немає — без помилки")
    # 5) запис у неіснуючу теку — помилка й повідомлення в грі
    Garage.save_path = "user://немає/такої/теки/garage.cfg"
    var err := Garage.save()
    check(err.contains("Не вдалося зберегти"), "помилка запису повернута: " + err.left(80) + "…")
    await process_frame
    await process_frame
    check(main.ui._msg_label.text.contains("Не вдалося зберегти"), "інтерфейс показав повідомлення")
    # 6) запис і повторне читання
    Garage.save_path = DIR + "roundtrip.cfg"
    Garage.money = 777
    Garage.levels = {"battery": 3}
    check(Garage.save() == "", "запис у нормальну теку")
    Garage.reset_values()
    Garage.load_progress()
    check(Garage.money == 777 and Garage.level("battery") == 3, "прочитано те, що записали")
    Garage.persist = false
