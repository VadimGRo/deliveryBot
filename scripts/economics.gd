class_name Economics
extends RefCounted
## Порівняння «робот-кур'єр проти кур'єра-людини на авто» для того самого маршруту.
## Усі числа нижче — ПРИПУЩЕННЯ для оцінки. Змініть їх під свої дані.

# --- масштаб міста (задається картою при завантаженні)
static var meters_per_cell := 20.0

# --- робот-кур'єр (тротуарний електроробот)
const ROBOT_SPEED_KMH := 6.0            # швидкість пішохода
const ROBOT_HANDOVER_MIN := 1.0         # передати посилку
const ROBOT_BATTERY_KWH := 1.0          # ємність батареї (100 %)
const ELECTRICITY_UAH_PER_KWH := 4.32   # тариф на електроенергію
const ROBOT_UAH_PER_HOUR := 15.0        # амортизація + обслуговування

# --- кур'єр-людина на авто
const CAR_SPEED_KMH := 25.0             # середня швидкість у місті
const CAR_HANDOVER_MIN := 4.0           # припаркуватися, дійти до дверей
const COURIER_UAH_PER_HOUR := 200.0     # оплата праці
const FUEL_L_PER_100KM := 8.0
const FUEL_UAH_PER_L := 58.0
const CO2_KG_PER_L := 2.3


## cells — пройдено клітинок, deliveries — доставлено посилок,
## battery_pct — витрачено заряду (%) за рейс.
static func compare(cells: float, deliveries: int, battery_pct: float) -> Dictionary:
    var distance_km := cells * meters_per_cell / 1000.0

    var robot_hours := distance_km / ROBOT_SPEED_KMH + deliveries * ROBOT_HANDOVER_MIN / 60.0
    var energy_kwh := battery_pct / 100.0 * ROBOT_BATTERY_KWH
    var robot_cost := energy_kwh * ELECTRICITY_UAH_PER_KWH + robot_hours * ROBOT_UAH_PER_HOUR

    var car_hours := distance_km / CAR_SPEED_KMH + deliveries * CAR_HANDOVER_MIN / 60.0
    var fuel_liters := distance_km * FUEL_L_PER_100KM / 100.0
    var car_cost := car_hours * COURIER_UAH_PER_HOUR + fuel_liters * FUEL_UAH_PER_L

    return {
        "km": distance_km,
        "robot_min": robot_hours * 60.0,
        "robot_cost": robot_cost,
        "robot_kwh": energy_kwh,
        "car_min": car_hours * 60.0,
        "car_cost": car_cost,
        "car_co2": fuel_liters * CO2_KG_PER_L,
        "saved": car_cost - robot_cost,
    }
