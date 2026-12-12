class_name Pathfinder
extends RefCounted
## Пошук шляху по сітці доріг у 8 напрямках (реальні вулиці йдуть під різними кутами).
## A* — для маршруту до цілі, Дейкстра — для таблиці відстаней між адресами.
## Вартість кроку: 10 по прямій, 14 по діагоналі (≈ 10·√2).

const DIRS: Array[Vector2i] = [
    Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
    Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]
const STRAIGHT := 10
const DIAGONAL := 14
const INF := 100000000


static func step_cost(direction: Vector2i) -> int:
    return DIAGONAL if direction.x != 0 and direction.y != 0 else STRAIGHT


## Шлях від start до goal включно з обома кінцями; порожній, якщо шляху немає.
## passable: func(cell: Vector2i) -> bool
static func find_path(start: Vector2i, goal: Vector2i, passable: Callable) -> Array[Vector2i]:
    var result: Array[Vector2i] = []
    if start == goal:
        result.append(start)
        return result
    if not passable.call(goal):
        return result

    var priorities: Array[int] = []
    var cells: Array[Vector2i] = []
    var costs := {start: 0}
    var previous := {}
    var visited := {}
    _push(priorities, cells, _estimate_cost(start, goal), start)

    while not priorities.is_empty():
        var current := _pop(priorities, cells)
        if visited.has(current):
            continue
        if current == goal:
            var c := current
            result.append(c)
            while previous.has(c):
                c = previous[c]
                result.append(c)
            result.reverse()
            return result
        visited[current] = true
        var current_cost: int = costs[current]
        for direction in DIRS:
            var neighbor := current + direction
            if visited.has(neighbor) or not passable.call(neighbor):
                continue
            var new_cost := current_cost + step_cost(direction)
            if not costs.has(neighbor) or new_cost < int(costs[neighbor]):
                costs[neighbor] = new_cost
                previous[neighbor] = current
                _push(priorities, cells, new_cost + _estimate_cost(neighbor, goal), neighbor)
    return result


## Вартість шляху (у десятих частках клітинки) від start до кожної досяжної клітинки.
static func distance_field(start: Vector2i, passable: Callable) -> Dictionary:
    var distances := {start: 0}
    var visited := {}
    var priorities: Array[int] = []
    var cells: Array[Vector2i] = []
    _push(priorities, cells, 0, start)
    while not priorities.is_empty():
        var cost := priorities[0]
        var current := _pop(priorities, cells)
        if visited.has(current) or cost > int(distances[current]):
            continue
        visited[current] = true
        for direction in DIRS:
            var neighbor := current + direction
            if visited.has(neighbor) or not passable.call(neighbor):
                continue
            var new_cost := cost + step_cost(direction)
            if not distances.has(neighbor) or new_cost < int(distances[neighbor]):
                distances[neighbor] = new_cost
                _push(priorities, cells, new_cost, neighbor)
    return distances


## Довжина шляху в десятих частках клітинки.
static func path_cost(path: Array[Vector2i]) -> int:
    var total := 0
    for i in range(1, path.size()):
        total += step_cost(path[i] - path[i - 1])
    return total


static func _estimate_cost(a: Vector2i, b: Vector2i) -> int:
    var dx := absi(a.x - b.x)
    var dy := absi(a.y - b.y)
    return STRAIGHT * maxi(dx, dy) + (DIAGONAL - STRAIGHT) * mini(dx, dy)


# Двійкова купа зберігає пріоритети й клітинки в паралельних масивах.

static func _push(keys: Array[int], vals: Array[Vector2i], k: int, v: Vector2i) -> void:
    keys.append(k)
    vals.append(v)
    var i := keys.size() - 1
    while i > 0:
        var p := (i - 1) >> 1
        if keys[p] <= keys[i]:
            break
        var parent_priority := keys[p]
        keys[p] = keys[i]
        keys[i] = parent_priority
        var parent_cell := vals[p]
        vals[p] = vals[i]
        vals[i] = parent_cell
        i = p


static func _pop(keys: Array[int], vals: Array[Vector2i]) -> Vector2i:
    var top := vals[0]
    var last_k: int = keys.pop_back()
    var last_v: Vector2i = vals.pop_back()
    if keys.is_empty():
        return top
    keys[0] = last_k
    vals[0] = last_v
    var i := 0
    var n := keys.size()
    while true:
        var l := 2 * i + 1
        var r := l + 1
        var m := i
        if l < n and keys[l] < keys[m]:
            m = l
        if r < n and keys[r] < keys[m]:
            m = r
        if m == i:
            break
        var child_priority := keys[m]
        keys[m] = keys[i]
        keys[i] = child_priority
        var child_cell := vals[m]
        vals[m] = vals[i]
        vals[i] = child_cell
        i = m
    return top
