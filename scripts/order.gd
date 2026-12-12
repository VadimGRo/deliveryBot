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
var note := ""             # чому не доставлено (поза запасом ходу, адреса відрізана)


func weight() -> float:
    return product["weight"]


func slots() -> int:
    return int(product.get("slots", 1))


func hot_in_time() -> bool:
    return delivered_at >= 0.0 and delivered_at <= Catalog.HOT_SECONDS


## Скільки заплатять за доставку.
func pay() -> int:
    var multiplier := 1.0
    if urgent:
        multiplier += Catalog.URGENT_BONUS
    if product.get("hot", false) and hot_in_time():
        multiplier += Catalog.HOT_BONUS
    return roundi(int(product.get("fee", 40)) * multiplier)


func product_name() -> String:
    return product["name"]


func product_color() -> Color:
    return product["color"]
