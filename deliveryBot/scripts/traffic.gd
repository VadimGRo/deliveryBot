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
    var color: Color

const CAR_COLORS: Array[Color] = [Color("#e63946"), Color("#f1faee"), Color("#ffb703"), Color("#219ebc"), Color("#8338ec"), Color("#2a9d8f")]
const PED_COLORS: Array[Color] = [Color("#ff006e"), Color("#3a86ff"), Color("#fb5607"), Color("#06d6a0")]

var map: CityMap
var agents: Array[Agent] = []
var cars := 5
var pedestrians := 6
var _next_id := 0


func setup(m: CityMap) -> void:
    map = m
    respawn()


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


func _spawn(car: bool) -> void:
    for i in 60:
        var c := map.road_cells[randi() % map.road_cells.size()]
        if map.near_base(c, 3) or map.occupied.has(c) or map.has_roadworks(c):
            continue
        _next_id += 1
        var a := Agent.new()
        a.id = "a%d" % _next_id
        a.car = car
        a.cell = c
        a.from = c
        a.speed = (2.2 if car else 1.0) * randf_range(0.8, 1.2)
        a.color = CAR_COLORS[randi() % CAR_COLORS.size()] if car else PED_COLORS[randi() % PED_COLORS.size()]
        map.reserve(c, a.id)
        agents.append(a)
        return


func _process(delta: float) -> void:
    for a in agents:
        _step(a, delta)
    queue_redraw()


func _step(a: Agent, delta: float) -> void:
    if a.moving:
        a.t += delta * a.speed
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
        if d == -a.dir:
            back.append(d)
        else:
            forward.append(d)

    var choice := Vector2i.ZERO
    if forward.has(a.dir) and randf() < 0.75:
        choice = a.dir
    elif not forward.is_empty():
        choice = forward[randi() % forward.size()]
    elif not back.is_empty():
        choice = back[0]
    else:
        a.pause = 0.3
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
            draw_rect(Rect2(-13, -8, 26, 16), Color(0, 0, 0, 0.3))
            draw_rect(Rect2(-12, -7, 24, 14), a.color)
            draw_rect(Rect2(2, -5, 6, 10), Color(0.6, 0.8, 0.95))
            draw_rect(Rect2(-10, -5, 4, 10), Color(0.6, 0.8, 0.95, 0.6))
            draw_set_transform(Vector2.ZERO)
        else:
            draw_circle(p + Vector2(1, 2), 7, Color(0, 0, 0, 0.3))
            draw_circle(p, 7, a.color)
            draw_circle(p, 3.5, Color("#ffd6a5"))
