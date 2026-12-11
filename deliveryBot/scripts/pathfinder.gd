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


static func step_cost(d: Vector2i) -> int:
    return DIAGONAL if d.x != 0 and d.y != 0 else STRAIGHT


## Шлях від start до goal включно з обома кінцями; порожній, якщо шляху немає.
## passable: func(cell: Vector2i) -> bool
static func find_path(start: Vector2i, goal: Vector2i, passable: Callable) -> Array[Vector2i]:
    var result: Array[Vector2i] = []
    if start == goal:
        result.append(start)
        return result
    if not passable.call(goal):
        return result

    var heap_k: Array[int] = []
    var heap_v: Array[Vector2i] = []
    var g := {start: 0}
    var came := {}
    var closed := {}
    _push(heap_k, heap_v, _h(start, goal), start)

    while not heap_k.is_empty():
        var cur := _pop(heap_k, heap_v)
        if closed.has(cur):
            continue
        if cur == goal:
            var c := cur
            result.append(c)
            while came.has(c):
                c = came[c]
                result.append(c)
            result.reverse()
            return result
        closed[cur] = true
        var cur_g: int = g[cur]
        for d in DIRS:
            var n := cur + d
            if closed.has(n) or not passable.call(n):
                continue
            var ng := cur_g + step_cost(d)
            if not g.has(n) or ng < int(g[n]):
                g[n] = ng
                came[n] = cur
                _push(heap_k, heap_v, ng + _h(n, goal), n)
    return result


## Вартість шляху (у десятих частках клітинки) від start до кожної досяжної клітинки.
static func distance_field(start: Vector2i, passable: Callable) -> Dictionary:
    var dist := {start: 0}
    var done := {}
    var heap_k: Array[int] = []
    var heap_v: Array[Vector2i] = []
    _push(heap_k, heap_v, 0, start)
    while not heap_k.is_empty():
        var k := heap_k[0]
        var c := _pop(heap_k, heap_v)
        if done.has(c) or k > int(dist[c]):
            continue
        done[c] = true
        for d in DIRS:
            var n := c + d
            if done.has(n) or not passable.call(n):
                continue
            var nd := k + step_cost(d)
            if not dist.has(n) or nd < int(dist[n]):
                dist[n] = nd
                _push(heap_k, heap_v, nd, n)
    return dist


## Довжина шляху з клітинок у «клітинках» (діагональ ≈ 1.4).
static func path_cost(path: Array[Vector2i]) -> int:
    var total := 0
    for i in range(1, path.size()):
        total += step_cost(path[i] - path[i - 1])
    return total


static func _h(a: Vector2i, b: Vector2i) -> int:
    var dx := absi(a.x - b.x)
    var dy := absi(a.y - b.y)
    return STRAIGHT * maxi(dx, dy) + (DIAGONAL - STRAIGHT) * mini(dx, dy)


# ---- двійкова купа (min-heap) на двох паралельних масивах

static func _push(keys: Array[int], vals: Array[Vector2i], k: int, v: Vector2i) -> void:
    keys.append(k)
    vals.append(v)
    var i := keys.size() - 1
    while i > 0:
        var p := (i - 1) >> 1
        if keys[p] <= keys[i]:
            break
        var tk := keys[p]; keys[p] = keys[i]; keys[i] = tk
        var tv := vals[p]; vals[p] = vals[i]; vals[i] = tv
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
        var tk := keys[m]; keys[m] = keys[i]; keys[i] = tk
        var tv := vals[m]; vals[m] = vals[i]; vals[i] = tv
        i = m
    return top
