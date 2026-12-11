class_name Catalog
extends RefCounted
## Каталог товарів, які можна завантажити в робота.
##   weight — вага, кг;  slots — скільки відсіків займає;  fee — оплата за доставку, грн
##   hot     — гаряче: +50% до оплати, якщо доставлено за HOT_SECONDS
##   cold    — потрібен термобокс (покращення в гаражі)
##   fragile — крихке: поки воно в роботі, той їде повільніше (FRAGILE_SPEED)
##   safe    — цінне: потрібен сейф (покращення або модель PRO)

const HOT_SECONDS := 45.0
const HOT_BONUS := 0.5
const URGENT_BONUS := 0.3
const FRAGILE_SPEED := 0.75

static var products: Array[Dictionary] = [
    _p("Піца", 1.5, 1, 60, Color(1.0, 0.55, 0.15), "Їжа", {"hot": true}),
    _p("Ліки", 0.3, 1, 45, Color(0.95, 0.25, 0.3), "Аптека"),
    _p("Книги", 2.0, 1, 40, Color(0.65, 0.42, 0.25), "Дім"),
    _p("Ноутбук", 2.5, 1, 90, Color(0.6, 0.62, 0.7), "Техніка", {"fragile": true, "safe": true}),
    _p("Квіти", 1.0, 1, 55, Color(1.0, 0.5, 0.8), "Дім", {"fragile": true}),
    _p("Продукти", 6.0, 2, 70, Color(0.35, 0.8, 0.35), "Їжа"),
    _p("Документи", 0.2, 1, 35, Color(0.95, 0.95, 0.8), "Пошта"),
    _p("Посуд", 3.0, 1, 50, Color(0.35, 0.65, 1.0), "Дім", {"fragile": true}),
    _p("Суші", 1.0, 1, 55, Color(0.95, 0.35, 0.45), "Їжа", {"cold": true}),
    _p("Кава", 0.5, 1, 30, Color(0.45, 0.28, 0.18), "Їжа", {"hot": true}),
    _p("Морозиво", 1.0, 1, 45, Color(0.75, 0.9, 1.0), "Їжа", {"cold": true}),
    _p("Вакцина", 0.2, 1, 120, Color(0.3, 0.85, 0.85), "Аптека", {"cold": true, "fragile": true}),
    _p("Телефон", 0.4, 1, 80, Color(0.2, 0.2, 0.25), "Техніка", {"safe": true}),
    _p("Ювелірка", 0.1, 1, 150, Color(1.0, 0.84, 0.2), "Техніка", {"safe": true}),
    _p("Посилка", 3.0, 1, 45, Color(0.8, 0.65, 0.45), "Пошта"),
    _p("Велика посилка", 9.0, 2, 95, Color(0.7, 0.5, 0.3), "Пошта"),
    _p("Вода 19 л", 19.0, 2, 110, Color(0.4, 0.75, 1.0), "Їжа"),
    _p("Телевізор", 14.0, 3, 180, Color(0.25, 0.3, 0.4), "Техніка", {"fragile": true, "safe": true}),
]


static func _p(name: String, weight: float, slots: int, fee: int, color: Color, cat: String, flags := {}) -> Dictionary:
    var d := {"name": name, "weight": weight, "slots": slots, "fee": fee, "color": color, "cat": cat}
    for k in ["hot", "cold", "fragile", "safe"]:
        d[k] = bool(flags.get(k, false))
    return d


static func random_product() -> Dictionary:
    return products[randi() % products.size()]


## Короткий опис товару для інтерфейсу.
static func describe(p: Dictionary) -> String:
    var t := "%s: %.1f кг, %d відс., оплата %d грн" % [p["name"], p["weight"], p["slots"], p["fee"]]
    var f: Array[String] = []
    if p["hot"]:
        f.append("гаряче (+50%% за %d с)" % int(HOT_SECONDS))
    if p["cold"]:
        f.append("потрібен термобокс")
    if p["fragile"]:
        f.append("крихке (робот їде повільніше)")
    if p["safe"]:
        f.append("цінне (потрібен сейф)")
    if not f.is_empty():
        t += "\n" + ", ".join(f)
    return t
