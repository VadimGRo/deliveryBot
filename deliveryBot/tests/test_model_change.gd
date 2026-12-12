extends "res://tests/sim_test.gd"
## P1.4: зміна моделі з вантажем. PRO везе воду 19 л і вакцину → Міні несумісна
## (вага й термобокс): модель лишається, гроші не списуються, причина показана.

func run() -> void:
    var r = main.robot
    var ui = main.ui
    Garage.owned = ["mini", "pro"]
    Garage.model = "pro"
    Garage.money = 5000
    r.apply_stats()
    check(r.add_order(product("Вода 19 л"), house("вул. Магістратська, 32")) == "", "PRO: вода 19 л завантажена")
    check(r.add_order(product("Вакцина"), house("вул. Шолом-Алейхема, 9")) == "", "PRO: вакцина завантажена")
    ui.open_garage()
    ui._garage_model("mini")
    check(Garage.model == "pro" and r.model_name == "Універсал PRO", "модель лишилась PRO")
    check(ui._garage_msg.text.contains("19.2 кг > 15 кг") and ui._garage_msg.text.contains("термобокса"), "причина: " + ui._garage_msg.text)
    var money: int = Garage.money
    ui._garage_model("sprint")   # не куплена, гроші є, але вантаж не влізе
    check(Garage.money == money and not Garage.owned.has("sprint"), "несумісну модель не куплено, гроші не списано (%d грн)" % Garage.money)
    check(ui._garage_msg.text.contains("Спринтер"), "причина для Спринтера: " + ui._garage_msg.text)
    ui._garage_model("cargo")    # Вантажник: 45 кг, але без термобокса
    check(Garage.money == money and Garage.model == "pro", "Вантажник без термобокса теж відхилено")
    # перед стартом: якщо модель змінилась іншим шляхом (напр., старий файл прогресу) — старт заблоковано
    Garage.model = "mini"
    r.apply_stats()
    check(r.can_start().contains("не візьме"), "старт заблоковано для несумісної моделі: " + r.can_start())
    check(ui._start_btn != null, "кнопка старту є")
    await process_frame
    await process_frame
    check(ui._start_btn.disabled, "кнопка старту неактивна")
    Garage.model = "pro"
    r.apply_stats()
    # сумісний вантаж — модель змінюється
    r.clear_cargo()
    r.add_order(product("Ліки"), house("вул. Магістратська, 32"))
    ui._garage_model("mini")
    check(Garage.model == "mini" and ui._garage_msg.text == "", "легкий вантаж — перехід на Міні дозволено")
    ui.close_garage()
