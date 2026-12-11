class_name House
extends RefCounted
## Будинок-адресат із реальної карти: контур, клітинки, «двері» (клітинка дороги) та адреса.

var id: int
var cell: Vector2i              # головна клітинка будинку
var cells: Array[Vector2i] = [] # усі клітинки, які він займає (для кліку)
var door: Vector2i              # найближча клітинка дороги — сюди під'їжджає робот
var street: String              # коротка назва вулиці, напр. «вул. Соборна»
var number: int
var kind: String                # тип будівлі з OpenStreetMap (house, apartments, ...)
var title: String               # власна назва будівлі, якщо є
var polygon: PackedVector2Array # контур у пікселях карти
var center: Vector2
var color: Color


func address() -> String:
    return "%s, %d" % [street, number]


func kind_label() -> String:
    match kind:
        "apartments", "residential", "dormitory":
            return "багатоквартирний будинок"
        "house", "detached", "semidetached_house", "terrace":
            return "приватний будинок"
        "retail", "commercial":
            return "магазин"
        "office":
            return "офіс"
        "hotel":
            return "готель"
        "civic", "public":
            return "установа"
    return "будівля"
