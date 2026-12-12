class_name DeliveryMapOverlay
extends Node2D
## Мітки в координатах екрана читаються з будь-якого масштабу камери.

const INK := Color("#18242f")
const COURIER := Color("#ffd16a")
const STOP := Color("#67e0f2")
const URGENT := Color("#ff96b7")
const ALERT := Color("#ff9898")
const COURIER_SIZE := Vector2(116, 28)
const STOP_EXTENT := Vector2(20, 20)
const STOP_OFFSET := Vector2(0, -29)
const COURIER_BADGE_OFFSETS: Array[Vector2] = [
    Vector2(0, -37), Vector2(-78, -20), Vector2(78, -20),
    Vector2(0, 35), Vector2(0, -76),
]

var camera: Camera3D
var map_area: Rect2
var _courier_position: Vector3
var _battery: int
var _stranded: bool
var _waiting: bool
var _stops: Array[Dictionary] = []
var _courier_style: StyleBoxFlat
var _alert_style: StyleBoxFlat


func _ready() -> void:
    _courier_style = _badge_style(COURIER)
    _alert_style = _badge_style(ALERT)


func begin_frame(position_3d: Vector3, battery: float, stranded: bool, waiting: bool) -> void:
    _courier_position = position_3d
    _battery = roundi(battery)
    _stranded = stranded
    _waiting = waiting
    _stops.clear()
    queue_redraw()


func add_stop(position_3d: Vector3, number: int, next: bool, urgent: bool) -> void:
    _stops.append({"position": position_3d, "number": number, "next": next, "urgent": urgent})


func _draw() -> void:
    if camera == null:
        return
    var stop_badges: Array[Rect2] = []
    # Малюємо наступну зупинку останньою, щоб її номер був поверх сусідніх.
    for index in range(_stops.size() - 1, -1, -1):
        var stop := _stops[index]
        if camera.is_position_behind(stop["position"]):
            continue
        var projected := camera.unproject_position(stop["position"])
        var on_map := map_area.grow(-5).has_point(projected)
        var anchor := projected if on_map else _edge_point(projected)
        var direction := Vector2.ZERO if on_map else (projected - anchor).normalized()
        var center := _stop_marker_center(anchor, not on_map)
        stop_badges.append(Rect2(center - STOP_EXTENT, STOP_EXTENT * 2))
        _draw_stop(stop, anchor, direction, center)

    var courier_anchor := _project_on_map(_courier_position)
    if courier_anchor != Vector2.INF:
        _draw_courier(courier_anchor, _courier_badge_rect(courier_anchor, stop_badges))


func _project_on_map(point: Vector3) -> Vector2:
    if camera.is_position_behind(point):
        return Vector2.INF
    var screen := camera.unproject_position(point)
    return screen if map_area.grow(-5).has_point(screen) else Vector2.INF


func _fit_center(point: Vector2, extent: Vector2) -> Vector2:
    return point.clamp(map_area.position + extent + Vector2(5, 5),
        map_area.end - extent - Vector2(5, 5))


func _edge_point(projected: Vector2) -> Vector2:
    var inner := map_area.grow(-28)
    var center := inner.get_center()
    var offset := projected - center
    var horizontal := inner.size.x * 0.5 / maxf(absf(offset.x), 0.001)
    var vertical := inner.size.y * 0.5 / maxf(absf(offset.y), 0.001)
    return center + offset * minf(horizontal, vertical)


func _stop_marker_center(anchor: Vector2, offscreen: bool) -> Vector2:
    var position_2d := anchor if offscreen else anchor + STOP_OFFSET
    return _fit_center(position_2d, STOP_EXTENT)


func _courier_badge_rect(anchor: Vector2, stop_badges: Array[Rect2]) -> Rect2:
    var extent := COURIER_SIZE * 0.5
    for offset in COURIER_BADGE_OFFSETS:
        var candidate := Rect2(_fit_center(anchor + offset, extent) - extent, COURIER_SIZE)
        var overlaps_stop := false
        for stop in stop_badges:
            if stop.intersects(candidate.grow(4)):
                overlaps_stop = true
                break
        if not overlaps_stop:
            return candidate
    var default_center := _fit_center(anchor + COURIER_BADGE_OFFSETS[0], extent)
    return Rect2(default_center - extent, COURIER_SIZE)


func _draw_stop(stop: Dictionary, anchor: Vector2, direction: Vector2, center: Vector2) -> void:
    var is_next: bool = stop["next"]
    var urgent: bool = stop["urgent"]
    var radius := 17.0 if is_next else 13.0
    var accent := URGENT if urgent and not is_next else STOP
    if direction != Vector2.ZERO:
        _draw_edge_arrow(center, direction, radius, accent)
    else:
        _draw_pointer(anchor, center, accent)
    draw_circle(center + Vector2(0, 2), radius + 2, Color(0.02, 0.04, 0.08, 0.55), true, -1.0, true)
    draw_circle(center, radius, accent if is_next else INK, true, -1.0, true)
    draw_circle(center, radius, INK if is_next else accent, false, 2.5, true)
    if urgent and is_next:
        draw_circle(center + Vector2(radius - 2, -radius + 2), 4.5, INK, true, -1.0, true)
        draw_circle(center + Vector2(radius - 2, -radius + 2), 3.0, URGENT, true, -1.0, true)
    _draw_centered(str(stop["number"]), center, 21 if is_next else 17, INK if is_next else Color.WHITE)


func _draw_edge_arrow(center: Vector2, direction: Vector2, radius: float, accent: Color) -> void:
    var side := Vector2(-direction.y, direction.x)
    var base := center + direction * (radius - 1.0)
    var tip := center + direction * (radius + 8.0)
    var arrow := PackedVector2Array([base + side * 5.0, tip, base - side * 5.0])
    draw_colored_polygon(arrow, accent)
    arrow.append(arrow[0])
    draw_polyline(arrow, INK, 2.0, true)


func _draw_courier(anchor: Vector2, badge: Rect2) -> void:
    var accent := ALERT if _stranded else COURIER
    _draw_pointer(anchor, badge.get_center(), accent)
    var panel := _alert_style if _stranded else _courier_style
    draw_style_box(panel, badge)
    var icon := badge.position + Vector2(16, 14)
    if _stranded or _waiting:
        _draw_centered("!", icon, 17, accent)
    else:
        draw_rect(Rect2(icon + Vector2(-6, -5), Vector2(12, 9)), accent)
        draw_rect(Rect2(icon + Vector2(-3, -8), Vector2(6, 3)), accent)
        draw_circle(icon + Vector2(-3.5, 5), 1.8, accent, true, -1.0, true)
        draw_circle(icon + Vector2(3.5, 5), 1.8, accent, true, -1.0, true)
    _draw_centered("РОБОТ  %d%%" % _battery, badge.get_center() + Vector2(10, 0), 13, accent)


func _badge_style(accent: Color) -> StyleBoxFlat:
    var panel := StyleBoxFlat.new()
    panel.bg_color = INK
    panel.border_color = accent
    panel.set_border_width_all(2)
    panel.set_corner_radius_all(9)
    panel.shadow_color = Color(0.02, 0.04, 0.08, 0.55)
    panel.shadow_size = 3
    return panel


func _draw_pointer(anchor: Vector2, marker: Vector2, accent: Color) -> void:
    draw_line(anchor, marker, INK, 5.0, true)
    draw_line(anchor, marker, accent, 2.0, true)
    draw_circle(anchor, 4.5, INK, true, -1.0, true)
    draw_circle(anchor, 2.5, accent, true, -1.0, true)


func _draw_centered(text: String, center: Vector2, font_size: int, color: Color) -> void:
    var font := ThemeDB.fallback_font
    var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
    var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
    draw_string(font, center + Vector2(-width * 0.5, baseline), text,
        HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
