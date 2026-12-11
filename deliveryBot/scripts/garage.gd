class_name Garage
extends RefCounted
## Гроші, моделі роботів і покращення. Прогрес зберігається у user://garage.cfg.

const SAVE_PATH := "user://garage.cfg"
const START_MONEY := 300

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


static func level(id: String) -> int:
    return int(levels.get(id, 0))


static func max_level(id: String) -> int:
    return (UPGRADES[id]["prices"] as Array).size()


static func upgrade_price(id: String) -> int:
    var lv := level(id)
    return -1 if lv >= max_level(id) else int(UPGRADES[id]["prices"][lv])


## Підсумкові характеристики поточного робота.
static func stats() -> Dictionary:
    var m: Dictionary = MODELS[model]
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
    save()
    return ""


static func buy_or_select_model(id: String) -> String:
    if not owned.has(id):
        var price: int = MODELS[id]["price"]
        if money < price:
            return "Не вистачає %d грн" % (price - money)
        money -= price
        owned.append(id)
    model = id
    save()
    return ""


static func save() -> void:
    if not persist:
        return
    var cfg := ConfigFile.new()
    cfg.set_value("garage", "money", money)
    cfg.set_value("garage", "earned_total", earned_total)
    cfg.set_value("garage", "model", model)
    cfg.set_value("garage", "owned", owned)
    cfg.set_value("garage", "levels", levels)
    cfg.save(SAVE_PATH)


static func load_progress() -> void:
    var cfg := ConfigFile.new()
    if not persist or cfg.load(SAVE_PATH) != OK:
        return
    money = int(cfg.get_value("garage", "money", START_MONEY))
    earned_total = int(cfg.get_value("garage", "earned_total", 0))
    owned = cfg.get_value("garage", "owned", ["mini"])
    model = str(cfg.get_value("garage", "model", "mini"))
    if not MODELS.has(model) or not owned.has(model):
        model = "mini"
    levels = cfg.get_value("garage", "levels", {})


static func reset() -> void:
    money = START_MONEY
    earned_total = 0
    model = "mini"
    owned = ["mini"]
    levels = {}
    save()
