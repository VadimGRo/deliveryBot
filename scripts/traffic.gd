class_name Traffic
extends Node2D
## Динамічні перешкоди: машини і пішоходи, що випадково рухаються дорогами.
## Вони займають клітинки, тому робот мусить чекати або об'їжджати їх.

class Agent:
    var id: String
    var car: bool
    var cell: Vector2i
    var from: Vector2i
    var dir := Vector2i.ZERO
    var t := 1.0
    var moving := false
    var pause := 0.0
    var speed := 1.0
    var stuck := 0.0
    var color: Color

const CAR_COLORS: Array[Color] = [Color("#e63946"), Color("#f1faee"), Color("#ffb703"), Color("#219ebc"), Color("#8338ec"), Color("#2a9d8f")]
const PED_COLORS: Array[Color] = [Color("#ff006e"), Color("#3a86ff"), Color("#fb5607"), Color("#06d6a0")]
const SPAWN_ATTEMPTS := 60
const NO_SPAWN_CELL := Vector2i(-1, -1)

var map: CityMap
var agents: Array[Agent] = []
var cars := 14
var pedestrians := 16
var _next_id := 0


func setup(m: CityMap) -> void:
    map = m
    map.yield_cell = yield_cell
    respawn()


## Робот довго стоїть перед агентом без об'їзду: агент «поступається» — переходить деінде.
## Повертає true, якщо клітинку звільнено.
func yield_cell(c: Vector2i) -> bool:
    for a in agents:
        if a.cell == c or a.from == c:
            if a.moving:
                return false   # уже їде — звільнить сам
            _relocate(a)
            return not map.occupied.has(c)
    return false


func respawn() -> void:
    clear()
    for i in cars:
        _spawn(true)
    for i in pedestrians:
        _spawn(false)


func clear() -> void:
    for a in agents:
        map.release(a.cell, a.id)
        map.release(a.from, a.id)
    agents.clear()


func _find_spawn_cell(car: bool) -> Vector2i:
    for _attempt in SPAWN_ATTEMPTS:
        var candidate := map.road_cells[randi() % map.road_cells.size()]
        if map.near_base(candidate, 4) or map.occupied.has(candidate) or map.has_roadworks(candidate):
            continue
        if car and map.road_rank(candidate) < 2:
            continue
        return candidate
    return NO_SPAWN_CELL


func _spawn(car: bool) -> void:
    var spawn_cell := _find_spawn_cell(car)
    if spawn_cell == NO_SPAWN_CELL:
        return
    _next_id += 1
    var agent := Agent.new()
    agent.id = "a%d" % _next_id
    agent.car = car
    agent.cell = spawn_cell
    agent.from = spawn_cell
    agent.speed = (5.0 if car else 2.2) * randf_range(0.8, 1.2)
    var palette := CAR_COLORS if car else PED_COLORS
    agent.color = palette[randi() % palette.size()]
    map.reserve(spawn_cell, agent.id)
    agents.append(agent)


func _relocate(agent: Agent) -> void:
    var spawn_cell := _find_spawn_cell(agent.car)
    if spawn_cell == NO_SPAWN_CELL:
        return
    map.release(agent.cell, agent.id)
    map.release(agent.from, agent.id)
    agent.cell = spawn_cell
    agent.from = spawn_cell
    agent.t = 1.0
    agent.moving = false
    agent.stuck = 0.0
    agent.dir = Vector2i.ZERO
    map.reserve(spawn_cell, agent.id)


func _process(_delta: float) -> void:
    queue_redraw()


## Один крок симуляції (фіксований dt).
func sim_tick(delta: float) -> void:
    for a in agents:
        _step(a, delta)


func _step(a: Agent, delta: float) -> void:
    if a.moving:
        a.t += delta * a.speed * Pathfinder.STRAIGHT / float(Pathfinder.step_cost(a.dir))
        if a.t >= 1.0:
            a.t = 1.0
            a.moving = false
            map.release(a.from, a.id)
        return
    if a.pause > 0.0:
        a.pause -= delta
        return

    var forward: Array[Vector2i] = []
    var back: Array[Vector2i] = []
    for d in Pathfinder.DIRS:
        var n := a.cell + d
        if not map.is_drivable(n) or map.occupied.has(n) or map.near_base(n, 1):
            continue
        if a.car and map.road_rank(n) < 2:
            continue   # машини не їздять дворами
        if a.dir != Vector2i.ZERO and d.x * a.dir.x + d.y * a.dir.y < 0:
            back.append(d)
        else:
            forward.append(d)

    var choice := Vector2i.ZERO
    if forward.has(a.dir) and randf() < 0.75:
        choice = a.dir
    elif not forward.is_empty():
        # переважно їдемо «прямо»: напрямки, ближчі до поточного, вибираються частіше
        var best := forward[randi() % forward.size()]
        if a.dir != Vector2i.ZERO and randf() < 0.7:
            var best_dot := -9
            for d in forward:
                var dot := d.x * a.dir.x + d.y * a.dir.y
                if dot > best_dot:
                    best_dot = dot
                    best = d
        choice = best
    elif not back.is_empty():
        choice = back[randi() % back.size()]
    else:
        a.pause = 0.3
        a.stuck += 0.3
        if a.stuck > 2.5:
            _relocate(a)   # застряг у тупику (напр., перед роботом) — йде в інше місце
        return

    # пішоходи іноді зупиняються (переходять дорогу, роздивляються)
    if randf() < (0.04 if a.car else 0.12):
        a.pause = randf_range(0.5, 1.8)
        return

    var nxt := a.cell + choice
    if map.is_red_for(nxt, choice):
        a.dir = choice
        a.pause = 0.25   # стоїть на червоне
        return
    map.reserve(nxt, a.id)
    a.stuck = 0.0
    a.from = a.cell
    a.cell = nxt
    a.dir = choice
    a.t = 0.0
    a.moving = true


func _draw() -> void:
    for a in agents:
        var p := map.cell_center(a.from).lerp(map.cell_center(a.cell), a.t)
        if a.car:
            var ang := Vector2(a.dir).angle() if a.dir != Vector2i.ZERO else 0.0
            draw_set_transform(p, ang)
            draw_rect(Rect2(-8, -5, 16, 10), Color(0, 0, 0, 0.35))
            draw_rect(Rect2(-7.5, -4.5, 15, 9), a.color)
            draw_rect(Rect2(1.5, -3.5, 3.5, 7), Color(0.6, 0.8, 0.95))
            draw_rect(Rect2(-6.5, -3.5, 2.5, 7), Color(0.6, 0.8, 0.95, 0.6))
            draw_set_transform(Vector2.ZERO)
        else:
            draw_circle(p + Vector2(0.5, 1), 4, Color(0, 0, 0, 0.3))
            draw_circle(p, 4, a.color)
            draw_circle(p, 2, Color("#ffd6a5"))
