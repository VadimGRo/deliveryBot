class_name Garage
extends RefCounted
## Гроші, моделі роботів і покращення. Прогрес зберігається у user://garage.cfg.

const DEFAULT_SAVE_PATH := "user://garage.cfg"
const START_MONEY := 300
const MAX_MONEY := 1000000000

## Моделі: базові характеристики. Покращення додаються зверху.
const MODELS := {
    "mini": {"name": "Кур'єр-Міні", "price": 0, "capacity": 15.0, "slots": 10, "speed": 6.0, "drain": 0.12,
        "thermo": false, "safe": false, "color": "#e8f1f5", "size": 0.55,
        "desc": "Стартовий робот. Усього потроху."},
    "sprint": {"name": "Спринтер", "price": 1500, "capacity": 10.0, "slots": 6, "speed": 9.0, "drain": 0.10,
        "thermo": false, "safe": false, "color": "#ffd166", "size": 0.5,
        "desc": "Швидкий і економний, але мало везе. Для гарячої їжі."},
    "cargo": {"name": "Вантажник", "price": 2500, "capacity": 45.0, "slots": 16, "speed": 4.5, "drain": 0.16,
        "thermo": false, "safe": false, "color": "#f4a261", "size": 0.7,
        "desc": "Повільний, зате бере воду, телевізори й великі посилки."},
    "pro": {"name": "Універсал PRO", "price": 6000, "capacity": 30.0, "slots": 14, "speed": 7.0, "drain": 0.09,
        "thermo": true, "safe": true, "color": "#9be7c4", "size": 0.62,
        "desc": "Термобокс і сейф уже вбудовані. Найкращий з усіх."},
}
const MODEL_ORDER := ["mini", "sprint", "cargo", "pro"]

## Покращення: ціна кожного рівня і що він дає.
const UPGRADES := {
    "frame": {"name": "Посилена рама", "prices": [400, 800, 1600], "desc": "+5 кг вантажопідйомності за рівень"},
    "slots": {"name": "Додаткові відсіки", "prices": [300, 600, 1200], "desc": "+2 відсіки за рівень"},
    "battery": {"name": "Акумулятор", "prices": [350, 700, 1400], "desc": "−15% витрати заряду за рівень"},
    "motor": {"name": "Мотор", "prices": [500, 1000, 2000], "desc": "+12% швидкості за рівень"},
    "thermo": {"name": "Термобокс", "prices": [600], "desc": "можна возити суші, морозиво, вакцини"},
    "safe": {"name": "Сейф", "prices": [700], "desc": "можна возити ноутбуки, телефони, ювелірку, телевізори"},
}
const UPGRADE_ORDER := ["frame", "slots", "battery", "motor", "thermo", "safe"]

static var money := START_MONEY
static var earned_total := 0
static var model := "mini"
static var owned: Array = ["mini"]
static var levels := {}
static var persist := true    # в автотесті нічого не зберігаємо
static var save_path := DEFAULT_SAVE_PATH
static var last_error := ""   # текст останньої помилки збереження / читання (для інтерфейсу)
static var error_version := 0
static var load_warnings: Array[String] = []


static func level(id: String) -> int:
    return int(levels.get(id, 0))


static func max_level(id: String) -> int:
    return (UPGRADES[id]["prices"] as Array).size()


static func upgrade_price(id: String) -> int:
    var lv := level(id)
    return -1 if lv >= max_level(id) else int(UPGRADES[id]["prices"][lv])


## Підсумкові характеристики поточного робота.
static func stats() -> Dictionary:
    return stats_for(model)


## Характеристики моделі id з урахуванням куплених покращень (для перевірки перед покупкою).
static func stats_for(id: String) -> Dictionary:
    var m: Dictionary = MODELS[id]
    return {
        "name": m["name"],
        "capacity": float(m["capacity"]) + 5.0 * level("frame"),
        "slots": int(m["slots"]) + 2 * level("slots"),
        "speed": float(m["speed"]) * (1.0 + 0.12 * level("motor")),
        "drain": float(m["drain"]) * pow(0.85, level("battery")),
        "thermo": bool(m["thermo"]) or level("thermo") > 0,
        "safe": bool(m["safe"]) or level("safe") > 0,
        "color": Color(m["color"]),
        "size": float(m["size"]),
    }


static func earn(amount: int) -> void:
    money += amount
    earned_total += amount


## Повертає текст помилки або "".
static func buy_upgrade(id: String) -> String:
    var price := upgrade_price(id)
    if price < 0:
        return "Уже максимальний рівень"
    if money < price:
        return "Не вистачає %d грн" % (price - money)
    money -= price
    levels[id] = level(id) + 1
    save()   # помилку запису інтерфейс покаже через Garage.last_error
    return ""


## Купити або обрати модель. compat(stats) -> String перевіряє, чи влізе поточний вантаж;
## перевірка йде ДО списання грошей, тож несумісна модель не купується й не обирається.
static func buy_or_select_model(id: String, compat := Callable()) -> String:
    if not MODELS.has(id):
        return "Невідома модель"
    if compat.is_valid():
        var why: String = compat.call(stats_for(id))
        if why != "":
            return why
    if not owned.has(id):
        var price: int = MODELS[id]["price"]
        if money < price:
            return "Не вистачає %d грн" % (price - money)
        money -= price
        owned.append(id)
    model = id
    save()   # помилку запису інтерфейс покаже через Garage.last_error
    return ""


## Зберегти прогрес. Повертає текст помилки або "".
static func save() -> String:
    if not persist:
        return ""
    var cfg := ConfigFile.new()
    cfg.set_value("garage", "money", money)
    cfg.set_value("garage", "earned_total", earned_total)
    cfg.set_value("garage", "model", model)
    cfg.set_value("garage", "owned", owned)
    cfg.set_value("garage", "levels", levels)
    var err := cfg.save(save_path)
    if err != OK:
        _set_error("Не вдалося зберегти прогрес гаража (%s): %s. Гра продовжиться, але покупки можуть не зберегтися." % [
            ProjectSettings.globalize_path(save_path), error_string(err)])
        return last_error
    return ""


static func _set_error(msg: String) -> void:
    last_error = msg
    error_version += 1
    push_warning(msg)


## Прочитати прогрес. Кожне поле перевіряється окремо: пошкоджене поле
## замінюється безпечним значенням, решта прогресу зберігається.
static func load_progress() -> void:
    load_warnings.clear()
    if not persist or not FileAccess.file_exists(save_path):
        return
    var cfg := ConfigFile.new()
    var err := cfg.load(save_path)
    if err != OK:
        _set_error("Файл прогресу пошкоджений (%s) — починаємо з початковими значеннями." % error_string(err))
        reset_values()
        return
    money = _int_field(cfg, "money", START_MONEY, 0, MAX_MONEY)
    earned_total = _int_field(cfg, "earned_total", 0, 0, MAX_MONEY)
    _load_models(cfg)
    _load_levels(cfg)
    if not load_warnings.is_empty():
        _set_error("У файлі прогресу виправлено пошкоджені поля: " + "; ".join(load_warnings))


static func _load_models(cfg: ConfigFile) -> void:
    var valid_models: Array = ["mini"]
    var raw_owned: Variant = cfg.get_value("garage", "owned", ["mini"])
    if raw_owned is Array:
        for id in raw_owned:
            if id is String and MODELS.has(id) and not valid_models.has(id):
                valid_models.append(id)
            elif not (id is String and id == "mini"):
                load_warnings.append("owned: невідома модель %s" % str(id))
    else:
        load_warnings.append("owned: очікувався список")
    owned = valid_models

    var raw_model: Variant = cfg.get_value("garage", "model", "mini")
    model = "mini"
    if raw_model is String and owned.has(raw_model):
        model = raw_model
    else:
        load_warnings.append("model: %s недоступна" % str(raw_model))


static func _load_levels(cfg: ConfigFile) -> void:
    levels = {}
    var raw_levels: Variant = cfg.get_value("garage", "levels", {})
    if raw_levels is Dictionary:
        for id in raw_levels:
            if not (id is String and UPGRADES.has(id)):
                load_warnings.append("levels: невідоме покращення %s" % str(id))
                continue
            var saved_level: Variant = raw_levels[id]
            if (saved_level is int or saved_level is float) and int(saved_level) >= 0 and int(saved_level) <= max_level(id):
                if int(saved_level) > 0:
                    levels[id] = int(saved_level)
            else:
                load_warnings.append("levels.%s: недопустимий рівень %s" % [id, str(saved_level)])
    else:
        load_warnings.append("levels: очікувався словник")


static func _int_field(cfg: ConfigFile, key: String, def: int, lo: int, hi: int) -> int:
    var v: Variant = cfg.get_value("garage", key, def)
    if (v is int or v is float) and is_finite(float(v)) and int(v) >= lo and int(v) <= hi:
        return int(v)
    load_warnings.append("%s: недопустиме значення %s" % [key, str(v)])
    return def


static func reset_values() -> void:
    money = START_MONEY
    earned_total = 0
    model = "mini"
    owned = ["mini"]
    levels = {}


static func reset() -> void:
    reset_values()
    save()
