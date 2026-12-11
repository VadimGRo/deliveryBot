class_name Catalog
extends RefCounted
## Каталог товарів, які можна завантажити в робота.

static var products: Array[Dictionary] = [
    {"name": "Піца", "weight": 1.5, "color": Color(1.0, 0.55, 0.15)},
    {"name": "Ліки", "weight": 0.3, "color": Color(0.95, 0.25, 0.3)},
    {"name": "Книги", "weight": 2.0, "color": Color(0.65, 0.42, 0.25)},
    {"name": "Ноутбук", "weight": 2.5, "color": Color(0.6, 0.62, 0.7)},
    {"name": "Квіти", "weight": 1.0, "color": Color(1.0, 0.5, 0.8)},
    {"name": "Продукти", "weight": 6.0, "color": Color(0.35, 0.8, 0.35)},
    {"name": "Документи", "weight": 0.2, "color": Color(0.95, 0.95, 0.8)},
    {"name": "Посуд", "weight": 3.0, "color": Color(0.35, 0.65, 1.0)},
]


static func random_product() -> Dictionary:
    return products[randi() % products.size()]
