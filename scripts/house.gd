class_name House
extends RefCounted
## Адреса доставки на карті. Поле door вказує на клітинку дороги, де зупиняється робот.

var id: int
var street: String
var number: int
var kind: String
var title: String

var cell: Vector2i
var cells: Array[Vector2i] = []
var door: Vector2i
var polygon: PackedVector2Array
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
