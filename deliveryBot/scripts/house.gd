class_name House
extends RefCounted
## Будинок-адресат: клітинка будинку, клітинка дороги біля дверей і адреса.

var id: int
var cell: Vector2i
var door: Vector2i
var street: String
var number: int
var color: Color


func address() -> String:
    return "вул. %s, %d" % [street, number]
