class_name Pathfinder
extends RefCounted
## Пошук шляху по сітці доріг: A* для маршруту і BFS для таблиці відстаней.

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const INF := 1000000


## Повертає шлях від start до goal включно з обома кінцями.
## Порожній масив, якщо шляху немає. passable: func(cell: Vector2i) -> bool
static func find_path(start: Vector2i, goal: Vector2i, passable: Callable) -> Array[Vector2i]:
    var result: Array[Vector2i] = []
    if start == goal:
        result.append(start)
        return result
    if not passable.call(goal):
        return result

    var open: Array[Vector2i] = [start]
    var g := {start: 0}
    var f := {start: _h(start, goal)}
    var came := {}
    var closed := {}

    while not open.is_empty():
        var best_i := 0
        for i in range(1, open.size()):
            if f[open[i]] < f[open[best_i]]:
                best_i = i
        var cur: Vector2i = open[best_i]
        open.remove_at(best_i)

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
            var ng := cur_g + 1
            if not g.has(n) or ng < int(g[n]):
                g[n] = ng
                f[n] = ng + _h(n, goal)
                came[n] = cur
                if not open.has(n):
                    open.append(n)
    return result


## Відстань (у клітинках) від start до кожної досяжної клітинки.
static func distance_field(start: Vector2i, passable: Callable) -> Dictionary:
    var dist := {start: 0}
    var queue: Array[Vector2i] = [start]
    var i := 0
    while i < queue.size():
        var c := queue[i]
        i += 1
        var dc: int = dist[c]
        for d in DIRS:
            var n := c + d
            if dist.has(n) or not passable.call(n):
                continue
            dist[n] = dc + 1
            queue.append(n)
    return dist


static func _h(a: Vector2i, b: Vector2i) -> int:
    return absi(a.x - b.x) + absi(a.y - b.y)
