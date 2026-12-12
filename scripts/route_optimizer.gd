class_name RouteOptimizer
extends RefCounted
## Порядок об'їзду адрес (задача комівояжера): «найближчий сусід» + покращення 2-opt.
## distances[i][j] — відстань по дорогах між точками. Індекс 0 — база.
## Термінові точки об'їжджаються першими, решта — після них.


## Повний план: спершу термінові (urgent), потім звичайні (normal), потім повернення на базу (0).
static func plan(distances: Array, urgent: Array[int], normal: Array[int]) -> Array[int]:
    var urgent_finish := 0 if normal.is_empty() else -1
    var urgent_order := solve(distances, urgent, 0, urgent_finish)
    var normal_start: int = 0 if urgent_order.is_empty() else urgent_order[-1]
    var order := urgent_order.duplicate()
    order.append_array(solve(distances, normal, normal_start, 0))
    return order


## Порядок точок stops: старт у start, фініш у finish (-1 — відкритий шлях без повернення).
static func solve(distances: Array, stops: Array[int], start := 0, finish := 0) -> Array[int]:
    var order: Array[int] = []
    var remaining: Array[int] = stops.duplicate()
    var current := start
    while not remaining.is_empty():
        var closest: int = remaining[0]
        for candidate in remaining:
            if distances[current][candidate] < distances[current][closest]:
                closest = candidate
        order.append(closest)
        remaining.erase(closest)
        current = closest

    var stop_count := order.size()
    var improved := true
    var passes := 0
    while improved and passes < 200:
        passes += 1
        improved = false
        for first in range(stop_count - 1):
            for last in range(first + 1, stop_count):
                var before: int = start if first == 0 else order[first - 1]
                var entry: int = order[first]
                var exit_point: int = order[last]
                var after: int = finish if last == stop_count - 1 else order[last + 1]
                var old_exit: int = 0 if after < 0 else distances[exit_point][after]
                var new_exit: int = 0 if after < 0 else distances[entry][after]
                var old_cost: int = distances[before][entry] + old_exit
                var new_cost: int = distances[before][exit_point] + new_exit
                if new_cost < old_cost:
                    _reverse(order, first, last)
                    improved = true
    return order


## Довжина замкненого маршруту: старт → усі точки по порядку → старт.
static func length(distances: Array, order: Array[int]) -> int:
    var total := 0
    var current := 0
    for next_stop in order:
        total += distances[current][next_stop]
        current = next_stop
    return total + distances[current][0]


static func _reverse(arr: Array[int], i: int, j: int) -> void:
    while i < j:
        var t := arr[i]
        arr[i] = arr[j]
        arr[j] = t
        i += 1
        j -= 1
