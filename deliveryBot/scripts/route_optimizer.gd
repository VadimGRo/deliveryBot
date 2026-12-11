class_name RouteOptimizer
extends RefCounted
## Порядок об'їзду адрес (задача комівояжера): «найближчий сусід» + покращення 2-opt.
## mat[i][j] — реальна довжина шляху по дорогах між точками, індекс 0 — старт/база.


static func solve(mat: Array, stops: Array[int]) -> Array[int]:
    var order: Array[int] = []
    var left: Array[int] = stops.duplicate()
    var cur := 0
    while not left.is_empty():
        var best: int = left[0]
        for i in left:
            if mat[cur][i] < mat[cur][best]:
                best = i
        order.append(best)
        left.erase(best)
        cur = best

    var n := order.size()
    var improved := true
    var guard := 0
    while improved and guard < 200:
        guard += 1
        improved = false
        for i in range(n - 1):
            for j in range(i + 1, n):
                var a: int = 0 if i == 0 else order[i - 1]
                var b: int = order[i]
                var c: int = order[j]
                var d: int = 0 if j == n - 1 else order[j + 1]
                var delta: int = mat[a][c] + mat[b][d] - mat[a][b] - mat[c][d]
                if delta < 0:
                    _reverse(order, i, j)
                    improved = true
    return order


## Довжина замкненого маршруту: старт → усі точки по порядку → старт.
static func length(mat: Array, order: Array[int]) -> int:
    var total := 0
    var cur := 0
    for i in order:
        total += mat[cur][i]
        cur = i
    return total + mat[cur][0]


static func _reverse(arr: Array[int], i: int, j: int) -> void:
    while i < j:
        var t := arr[i]
        arr[i] = arr[j]
        arr[j] = t
        i += 1
        j -= 1
