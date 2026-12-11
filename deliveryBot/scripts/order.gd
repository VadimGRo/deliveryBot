class_name Order
extends RefCounted
## Одне замовлення: товар + будинок, куди його треба привезти.

enum Status { PENDING, DELIVERED, FAILED }

var id: int
var product: Dictionary
var house: House
var status: Status = Status.PENDING
var urgent := false
var delivered_at := -1.0   # секунд від початку рейсу


func weight() -> float:
    return product["weight"]


func product_name() -> String:
    return product["name"]


func product_color() -> Color:
    return product["color"]
