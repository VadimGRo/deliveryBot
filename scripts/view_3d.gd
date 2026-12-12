class_name View3D
extends Node3D
## 3D-вигляд міста. Лише ЧИТАЄ стан симуляції (карта, трафік, робот) і малює його в 3D —
## нічого не змінює: кліки передаються в ті самі функції, що й у 2D (CityMap.click_at / hover_at).
## Випадкові числа — лише власний генератор (глобальний randi() належить симуляції й тестам за сидом).
## Координати: x = x карти в пікселях, z = y карти, y — висота (1 клітинка = 16 одиниць ≈ 20 м).

const FLOOR_H := 5.0          # висота поверху (масштаб стилізований: робот і машини збільшені, як у 2D)
const MAX_H := 90.0           # вище за найвищий будинок — звідси починаємо шукати влучання променя
const ROAD_WIDTHS := {1: 5.0, 2: 9.0, 3: 11.0, 4: 13.0, 5: 15.0}
const MIN_DIST := 90.0
const MAX_DIST := 1500.0
const FOV := 45.0

var main: Node
var map: CityMap
var robot: Robot
var traffic: Traffic
var active := false

var cam: Camera3D
var sun: DirectionalLight3D
var target := Vector3.ZERO
var yaw := 0.0                # 0 — північ угорі, як у 2D
var pitch := deg_to_rad(58.0)
var distance := 1000.0

var heights: Array[float] = []      # висота кожного будинку з адресою (індекс = House.id)
var _house_meshes := {}             # House.id -> ArrayMesh для підсвічування вибору
var _rng := RandomNumberGenerator.new()

# динамічні об'єкти
var _robot_node: Node3D
var _robot_body: MeshInstance3D
var _robot_body_mat: StandardMaterial3D
var _robot_cargo: Array[MeshInstance3D] = []
var _robot_label: Label3D
var _robot_alert: Label3D
var _robot_scale := -1.0
var _agent_nodes: Array = []        # [{node, car, color}]
var _roadworks_root: Node3D
var _roadworks_version := -1
var _roadworks_labels := {}         # клітинка -> Label3D з таймером
var _lights := {}                   # клітинка -> [MeshInstance3D ×6] (лампи й стоп-лінії)
var _lights_root: Node3D
var _fx: MeshInstance3D             # маршрут, сенсор, лінія до перешкоди (перемальовується щокадру)
var _fx_mesh: ImmediateMesh
var _stop_pool: Array = []          # [Node3D з кільцем і номером]
var _pin_pool: Array[MeshInstance3D] = []
var _pin_ring_pool: Array[MeshInstance3D] = []
var _box_pool: Array[MeshInstance3D] = []
var _sel_pool: Array[MeshInstance3D] = []
var _flash_pool: Array[MeshInstance3D] = []
var _goal_marker: MeshInstance3D

var _mat_cache := {}
var _tooltip: PanelContainer
var _tooltip_label: Label
var _hover_screen := Vector2(-1, -1)
var _rdown := false
var _rdrag := false
var _rpress := Vector2.ZERO
var _mdrag := false
var _env: Environment
var low_quality := false
var auto_quality := true            # слабка відеокарта: якість знижується сама (тіні, світіння, роздільність 3D)
var _fps_time := 0.0
var _fps_frames := 0


func setup(m: Node) -> void:
    main = m
    map = m.map
    robot = m.robot
    traffic = m.traffic
    _rng.seed = 20261212
    _build_environment()
    _build_ground()
    _build_roads()
    _build_buildings()
    _build_trees()
    _build_base()
    _build_labels()
    _build_lights()
    _build_dynamic()
    _build_tooltip()
    reset_camera()
    for a in OS.get_cmdline_user_args():
        if a == "--quality=low":
            set_low_quality(true)
            auto_quality = false
        elif a == "--quality=high":
            auto_quality = false


## Низька якість: без тіней і світіння, 3D рендериться в меншій роздільності (інтерфейс лишається чітким).
func set_low_quality(on: bool) -> void:
    low_quality = on
    sun.shadow_enabled = not on
    _env.glow_enabled = not on
    get_viewport().scaling_3d_scale = 0.7 if on else 1.0


# увімкнення / вимкнення

func set_active(on: bool) -> void:
    active = on
    visible = on
    cam.current = on
    _tooltip.visible = false
    set_process(on)
    _fps_time = 0.0
    _fps_frames = 0
    get_viewport().scaling_3d_scale = 0.7 if (on and low_quality) else 1.0
    if not on:
        map.clear_hover()


func reset_camera() -> void:
    target = Vector3(map.W * CityMap.CELL * 0.5, 0, map.H * CityMap.CELL * 0.5)
    yaw = 0.0
    pitch = deg_to_rad(58.0)
    distance = 1000.0
    _update_camera_transform()


## Показати клітинку крупним планом (кнопка «Показати перешкоду»).
func focus(c: Vector2i) -> void:
    var p := map.cell_center(c)
    target = Vector3(p.x, 0, p.y)
    distance = 260.0
    _update_camera_transform()


# середовище

func _build_environment() -> void:
    var env := Environment.new()
    var sky := Sky.new()
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color("#5d8fd6")
    sky_mat.sky_horizon_color = Color("#c9dcef")
    sky_mat.ground_horizon_color = Color("#c9dcef")
    sky_mat.ground_bottom_color = Color("#6b7d5c")
    sky.sky_material = sky_mat
    env.background_mode = Environment.BG_SKY
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy = 0.55
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_white = 6.0
    env.glow_enabled = true
    env.glow_intensity = 0.6
    env.glow_bloom = 0.05
    env.glow_hdr_threshold = 1.2
    env.fog_enabled = true
    env.fog_light_color = Color("#c9dcef")
    env.fog_density = 0.00018
    env.fog_sky_affect = 0.0
    env.adjustment_enabled = true
    env.adjustment_saturation = 1.2
    env.adjustment_contrast = 1.1
    _env = env
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)

    sun = DirectionalLight3D.new()
    sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(-35.0), 0)
    sun.light_energy = 1.1
    sun.light_color = Color("#fff3df")
    sun.shadow_enabled = true
    sun.shadow_blur = 1.5
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    sun.directional_shadow_max_distance = 1600.0
    sun.shadow_bias = 0.08
    sun.shadow_normal_bias = 1.5
    add_child(sun)

    cam = Camera3D.new()
    cam.fov = FOV
    cam.near = 2.0
    cam.far = 6000.0
    add_child(cam)


# матеріали

func _mat(col: Color, emissive := 0.0, unshaded := false) -> StandardMaterial3D:
    var key := "%s|%.2f|%s" % [col.to_html(), emissive, str(unshaded)]
    if _mat_cache.has(key):
        return _mat_cache[key]
    var m := StandardMaterial3D.new()
    m.albedo_color = col
    m.roughness = 0.85
    if col.a < 0.999:
        m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    if emissive > 0.0:
        m.emission_enabled = true
        m.emission = col
        m.emission_energy_multiplier = emissive
    if unshaded:
        m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        m.cull_mode = BaseMaterial3D.CULL_DISABLED
    _mat_cache[key] = m
    return m


func _vc_mat(tex: Texture2D = null) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.vertex_color_use_as_albedo = true
    m.cull_mode = BaseMaterial3D.CULL_DISABLED
    m.roughness = 0.92
    if tex != null:
        m.albedo_texture = tex
        m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    return m


func _mesh_instance(mesh: Mesh, mat: Material, parent: Node3D = null, shadows := true) -> MeshInstance3D:
    var mi := MeshInstance3D.new()
    mi.mesh = mesh
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    (parent if parent != null else self).add_child(mi)
    return mi


func _box(size: Vector3) -> BoxMesh:
    var b := BoxMesh.new()
    b.size = size
    return b


# земля, зелень, вода

func _build_ground() -> void:
    var size := Vector2(map.W, map.H) * CityMap.CELL
    var outer := PlaneMesh.new()
    outer.size = Vector2(9000, 9000)
    var o := _mesh_instance(outer, _mat(Color("#7a9a62")), null, false)
    o.position = Vector3(size.x * 0.5, -0.6, size.y * 0.5)

    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    _flat_quad(st, Vector2.ZERO, size, 0.0, Color("#8fb573"))
    for p in map.green_areas():
        _flat_poly(st, p, 0.25, Color("#6fa55a"))
    for p in map.water_areas():
        _flat_poly(st, p, 0.15, Color("#4f8fcf"))
    st.generate_normals()
    var gm := _vc_mat()
    gm.roughness = 1.0
    _mesh_instance(st.commit(), gm, null, false)


func _flat_quad(st: SurfaceTool, a: Vector2, b: Vector2, y: float, col: Color) -> void:
    st.set_color(col)
    var v := [Vector3(a.x, y, a.y), Vector3(b.x, y, a.y), Vector3(b.x, y, b.y), Vector3(a.x, y, b.y)]
    for i in [0, 1, 2, 0, 2, 3]:
        st.add_vertex(v[i])


func _flat_poly(st: SurfaceTool, p: PackedVector2Array, y: float, col: Color) -> void:
    var tri := Geometry2D.triangulate_polygon(p)
    st.set_color(col)
    for i in tri:
        st.add_vertex(Vector3(p[i].x, y, p[i].y))


func _flat_disc(st: SurfaceTool, c: Vector2, r: float, y: float, col: Color, seg := 10) -> void:
    st.set_color(col)
    for i in seg:
        var a0 := TAU * i / seg
        var a1 := TAU * (i + 1) / seg
        st.add_vertex(Vector3(c.x, y, c.y))
        st.add_vertex(Vector3(c.x + cos(a0) * r, y, c.y + sin(a0) * r))
        st.add_vertex(Vector3(c.x + cos(a1) * r, y, c.y + sin(a1) * r))


func _ribbon(st: SurfaceTool, pts: PackedVector2Array, w: float, y: float, col: Color, joints := true) -> void:
    st.set_color(col)
    for i in pts.size() - 1:
        var a := pts[i]
        var b := pts[i + 1]
        var d := b - a
        if d.length() < 0.01:
            continue
        var n := Vector2(-d.y, d.x).normalized() * w * 0.5
        var v := [a + n, b + n, b - n, a - n]
        for k in [0, 1, 2, 0, 2, 3]:
            st.add_vertex(Vector3(v[k].x, y, v[k].y))
    if joints:
        for p in pts:
            _flat_disc(st, p, w * 0.5, y, col)


# дороги

func _build_roads() -> void:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var lines := map.road_lines()
    # тротуари (бордюр), асфальт, розмітка — кожен шар трохи вище за попередній
    for l in lines:
        var pts: PackedVector2Array = l[1]
        if pts.size() > 1:
            _ribbon(st, pts, float(ROAD_WIDTHS[int(l[0])]) + 4.0, 0.5, Color("#b9b5ab"))
    for l in lines:
        var pts: PackedVector2Array = l[1]
        if pts.size() > 1:
            var rank: int = l[0]
            _ribbon(st, pts, float(ROAD_WIDTHS[rank]), 0.8, Color("#4b5059") if rank >= 2 else Color("#6c717a"))
    for l in lines:
        var pts: PackedVector2Array = l[1]
        if pts.size() > 1 and int(l[0]) >= 3:
            _dashes(st, pts, 0.95, Color("#e8e6df"))
    # «зебри» біля перехресть зі світлофорами
    for c in map.lights:
        var ctr := map.cell_center(c)
        for k in 5:
            var off := -6.0 + k * 3.0
            for side in [-1.0, 1.0]:
                _flat_quad(st, Vector2(ctr.x + off - 0.7, ctr.y + side * 11.0 - 2.5), Vector2(ctr.x + off + 0.7, ctr.y + side * 11.0 + 2.5), 0.9, Color("#dcdad2"))
                _flat_quad(st, Vector2(ctr.x + side * 11.0 - 2.5, ctr.y + off - 0.7), Vector2(ctr.x + side * 11.0 + 2.5, ctr.y + off + 0.7), 0.9, Color("#dcdad2"))
    st.generate_normals()
    var m := _vc_mat()
    m.roughness = 0.75
    _mesh_instance(st.commit(), m, null, false)


func _dashes(st: SurfaceTool, pts: PackedVector2Array, y: float, col: Color) -> void:
    var dash := 6.0
    var gap := 6.0
    var t := 0.0
    for i in pts.size() - 1:
        var a := pts[i]
        var b := pts[i + 1]
        var seg := a.distance_to(b)
        if seg < 0.01:
            continue
        var s := 0.0
        while s < seg:
            var phase := fmod(t + s, dash + gap)
            var step := minf((dash - phase) if phase < dash else (dash + gap - phase), seg - s)
            if phase < dash and step > 0.2:
                _ribbon(st, PackedVector2Array([a.lerp(b, s / seg), a.lerp(b, (s + step) / seg)]), 0.9, y, col, false)
            s += maxf(step, 0.01)
        t += seg


# будинки

## Скільки поверхів: за типом будівлі й площею; стабільно для того самого будинку (хеш від номера).
static func floors_for(kind: String, poly: PackedVector2Array, key: int) -> int:
    var area := absf(_signed_area(poly)) * 1.5625   # 1 піксель ≈ 1,25 м
    var r := float((key * 2654435761) % 1000) / 1000.0
    match kind:
        "garages", "garage", "shed", "roof", "service", "kiosk":
            return 1
        "house", "detached", "semidetached_house", "terrace":
            return 1 + int(r * 2.0)
        "apartments", "residential", "dormitory":
            return 5 + int(r * 5.0)
        "office", "hotel", "commercial":
            return 4 + int(r * 6.0)
        "retail":
            return 2 + int(r * 3.0)
        "school", "kindergarten", "hospital", "university", "civic", "public":
            return 2 + int(r * 3.0)
        "church", "synagogue", "cathedral":
            return 3 + int(r * 2.0)
        "industrial", "warehouse":
            return 2
    if area < 150.0:
        return 1 + int(r * 2.0)
    if area < 500.0:
        return 2 + int(r * 2.0)
    if area < 1500.0:
        return 3 + int(r * 3.0)
    return 4 + int(r * 5.0)


const WALL_PALETTE: Array[Color] = [Color("#ead7b7"), Color("#f2e4c6"), Color("#dcc3a1"), Color("#e8cdbd"),
    Color("#cfdadf"), Color("#f4e8d2"), Color("#e6c9a3"), Color("#d9cdc6"), Color("#f3dcae"), Color("#cbd9c5"),
    Color("#e9bfa8"), Color("#d6dbe8")]
const ROOF_PALETTE: Array[Color] = [Color("#7d7873"), Color("#6c625a"), Color("#8f857b"), Color("#5f5c59"),
    Color("#9b5b3c"), Color("#707a80")]


## Колір стін: заклади — за типом (як у 2D), житло — пастельна палітра (стабільно для будинку).
static func wall_color(kind: String, key: int) -> Color:
    match kind:
        "retail", "commercial":
            return Color("#dcb5c9")
        "office":
            return Color("#b9c6df")
        "hotel":
            return Color("#a9cfe0")
        "civic", "public", "school", "kindergarten", "hospital":
            return Color("#cdd7a6")
        "garages", "garage", "shed":
            return Color("#bdb8b0")
    return WALL_PALETTE[(key * 40503) % WALL_PALETTE.size()]


static func _signed_area(p: PackedVector2Array) -> float:
    var s := 0.0
    for i in p.size():
        var a := p[i]
        var b := p[(i + 1) % p.size()]
        s += a.x * b.y - b.x * a.y
    return s * 0.5


func _window_texture() -> ImageTexture:
    var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    img.fill(Color(1, 1, 1))
    # одне вікно на клітинку текстури (8 пікселів стіни × 1 поверх): рама + скло
    img.fill_rect(Rect2i(14, 18, 36, 32), Color(0.78, 0.78, 0.8))
    img.fill_rect(Rect2i(17, 21, 30, 26), Color(0.34, 0.45, 0.6))
    img.fill_rect(Rect2i(17, 21, 30, 9), Color(0.5, 0.62, 0.76))
    img.fill_rect(Rect2i(0, 60, 64, 4), Color(0.86, 0.86, 0.86))   # міжповерхова смуга
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)


func _build_buildings() -> void:
    var walls := SurfaceTool.new()
    walls.begin(Mesh.PRIMITIVE_TRIANGLES)
    var roofs := SurfaceTool.new()
    roofs.begin(Mesh.PRIMITIVE_TRIANGLES)
    heights.clear()
    heights.resize(map.houses.size())
    for h in map.houses:
        var floors := floors_for(h.kind, h.polygon, h.id + 17)
        var height := floors * FLOOR_H
        heights[h.id] = height
        for part in _outside_garage(h.polygon):
            _add_prism(walls, roofs, part, height, wall_color(h.kind, h.id), floors > 1 or h.kind == "", ROOF_PALETTE[(h.id * 7919) % ROOF_PALETTE.size()])
    var i := 0
    for p in map.other_buildings():
        i += 1
        var floors := floors_for("", p, 100000 + i)
        for part in _outside_garage(p):
            _add_prism(walls, roofs, part, floors * FLOOR_H, wall_color("", i * 31).lerp(Color("#bdb8b0"), 0.4), floors > 1, ROOF_PALETTE[(i * 7919) % ROOF_PALETTE.size()])
    walls.generate_normals()
    roofs.generate_normals()
    _mesh_instance(walls.commit(), _vc_mat(_window_texture()))
    var rm := _vc_mat()
    rm.roughness = 1.0
    _mesh_instance(roofs.commit(), rm)


## Частини контуру поза гаражем бази: центр міста щільний, тож сусідні будинки «підрізаються»,
## щоб робот у гаражі не стояв усередині чужої стіни.
func _outside_garage(poly: PackedVector2Array) -> Array[PackedVector2Array]:
    var res: Array[PackedVector2Array] = []
    var garage := map.garage_corners()
    if poly.size() < 3 or Geometry2D.intersect_polygons(poly, garage).is_empty():
        res.append(poly)
        return res
    for part in Geometry2D.clip_polygons(poly, garage):
        if not Geometry2D.is_polygon_clockwise(part) or Geometry2D.is_polygon_clockwise(poly):
            res.append(part)
    return res


func _add_prism(walls: SurfaceTool, roofs: SurfaceTool, poly: PackedVector2Array, h: float, col: Color, windows: bool, roof := Color(0, 0, 0, 0), y0 := 0.0) -> void:
    if poly.size() < 3:
        return
    var tri := Geometry2D.triangulate_polygon(poly)
    if tri.is_empty():
        return
    # низ стіни темніший — дешеве «затінення біля землі» замість SSAO (його нема в Compatibility)
    var cols := [col.darkened(0.3), col.darkened(0.3), col, col]
    var u := 0.0
    var n := poly.size()
    for i in n:
        var a := poly[i]
        var b := poly[(i + 1) % n]
        var len := a.distance_to(b)
        if len < 0.05:
            continue
        var u0 := u / 8.0
        var u1 := (u + len) / 8.0
        u += len
        var vt := h / FLOOR_H
        var uv := [Vector2(u0, vt), Vector2(u1, vt), Vector2(u1, 0), Vector2(u0, 0)]
        if not windows:
            uv = [Vector2(0.02, 0.02), Vector2(0.03, 0.02), Vector2(0.03, 0.03), Vector2(0.02, 0.03)]
        var v := [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, h, b.y), Vector3(a.x, h, a.y)]
        for k in [0, 1, 2, 0, 2, 3]:
            walls.set_color(cols[k])
            walls.set_uv(uv[k])
            walls.add_vertex(v[k])
    roofs.set_color(roof if roof.a > 0.0 else col.darkened(0.28))
    for k in tri:
        roofs.add_vertex(Vector3(poly[k].x, h, poly[k].y))


## Об'ємна «оболонка» будинку для підсвічування вибору й наведення.
func _house_shell(h: House) -> ArrayMesh:
    if _house_meshes.has(h.id):
        return _house_meshes[h.id]
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var grown := Geometry2D.offset_polygon(h.polygon, 1.2)
    var poly: PackedVector2Array = grown[0] if not grown.is_empty() else h.polygon
    _add_prism(st, st, poly, heights[h.id] + 1.0, Color.WHITE, false)
    var mesh := st.commit()
    _house_meshes[h.id] = mesh
    return mesh


# дерева (власний генератор випадкових чисел: глобальний належить симуляції)

func _build_trees() -> void:
    var points: Array[Vector2] = []
    for p in map.green_areas():
        if p.size() < 3:
            continue
        var lo := p[0]
        var hi := p[0]
        for v in p:
            lo = lo.min(v)
            hi = hi.max(v)
        var want := clampi(int(absf(_signed_area(p)) / 260.0), 1, 140)
        for k in want * 3:
            if want <= 0:
                break
            var q := Vector2(_rng.randf_range(lo.x, hi.x), _rng.randf_range(lo.y, hi.y))
            if not Geometry2D.is_point_in_polygon(q, p):
                continue
            var c := map.world_to_cell(q)
            if map.is_road(c) or map.house_cells.has(c) or map.near_base(c, 2):
                continue
            points.append(q)
            want -= 1
    if points.is_empty():
        return
    var trunk := CylinderMesh.new()
    trunk.top_radius = 0.6
    trunk.bottom_radius = 0.8
    trunk.height = 5.0
    trunk.radial_segments = 6
    var crown := SphereMesh.new()
    crown.radius = 4.2
    crown.height = 7.5
    crown.radial_segments = 10
    crown.rings = 6
    var mm_t := MultiMesh.new()
    mm_t.transform_format = MultiMesh.TRANSFORM_3D
    mm_t.mesh = trunk
    mm_t.instance_count = points.size()
    var mm_c := MultiMesh.new()
    mm_c.transform_format = MultiMesh.TRANSFORM_3D
    mm_c.use_colors = true
    mm_c.mesh = crown
    mm_c.instance_count = points.size()
    for i in points.size():
        var s := _rng.randf_range(0.8, 1.35)
        var q := points[i]
        mm_t.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(q.x, 2.5 * s, q.y)))
        mm_c.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(q.x, 7.5 * s, q.y)))
        mm_c.set_instance_color(i, Color("#4e8a3e").lerp(Color("#7fb04f"), _rng.randf()))
    var ti := MultiMeshInstance3D.new()
    ti.multimesh = mm_t
    ti.material_override = _mat(Color("#6b4f36"))
    add_child(ti)
    var ci := MultiMeshInstance3D.new()
    ci.multimesh = mm_c
    var cm := StandardMaterial3D.new()
    cm.vertex_color_use_as_albedo = true
    cm.roughness = 1.0
    ci.material_override = cm
    add_child(ci)


# база, підписи, світлофори

## База — гараж під розмір робота: в'їзд із боку дороги, скляні дах і боки (робота видно на зарядці),
## суцільна задня стіна. Справжній контур будівлі бази лишається підлогою.
func _build_base() -> void:
    var bp := map.base_polygon()
    var dock := map.base_dock
    const ROOF_Y := 28.0
    var g := map.garage_corners()
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    if bp.size() >= 3:
        _flat_poly(st, bp, 0.9, Color("#39424e"))
    _flat_poly(st, g, 0.95, Color("#2b3440"))
    _wall(st, g[2], g[3], 0.0, ROOF_Y, Color("#2d6a8f"))          # задня стіна
    for side in [[g[1], g[2]], [g[3], g[0]]]:                     # низ бічних стін
        _wall(st, side[0], side[1], 0.0, 4.0, Color("#2d6a8f"))
    _wall(st, g[0], g[1], ROOF_Y - 5.0, ROOF_Y, Color("#2d6a8f"))  # балка над в'їздом
    st.generate_normals()
    _mesh_instance(st.commit(), _vc_mat())
    var glass := SurfaceTool.new()
    glass.begin(Mesh.PRIMITIVE_TRIANGLES)
    _flat_poly(glass, g, ROOF_Y, Color(0.4, 0.75, 0.95, 0.4))
    for side in [[g[1], g[2]], [g[3], g[0]]]:
        _wall(glass, side[0], side[1], 4.0, ROOF_Y, Color(0.55, 0.85, 1.0, 0.25))
    glass.generate_normals()
    var gm := _vc_mat()
    gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    gm.roughness = 0.15
    gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _mesh_instance(glass.commit(), gm, null, false)
    var pillar := _box(Vector3(2.0, ROOF_Y, 2.0))
    for v in g:
        var pm := _mesh_instance(pillar, _mat(Color("#d7dde3")))
        pm.position = Vector3(v.x, ROOF_Y * 0.5, v.y)
    var strip := SurfaceTool.new()
    strip.begin(Mesh.PRIMITIVE_TRIANGLES)
    _ribbon(strip, PackedVector2Array([g[0], g[1], g[2], g[3], g[0]]), 0.9, ROOF_Y + 0.3, Color("#7fe3ff"))
    _mesh_instance(strip.commit(), _mat(Color("#7fe3ff"), 2.5, true), null, false)
    # зарядна площадка там, де стоїть робот у гаражі
    var pad := CylinderMesh.new()
    pad.top_radius = 7.0
    pad.bottom_radius = 7.0
    pad.height = 0.5
    var pi := _mesh_instance(pad, _mat(Color("#2d6a8f")), null, false)
    pi.position = Vector3(dock.x, 1.1, dock.y)
    var ring := TorusMesh.new()
    ring.inner_radius = 6.0
    ring.outer_radius = 7.2
    var ri := _mesh_instance(ring, _mat(Color("#7fe3ff"), 2.0), null, false)
    ri.position = Vector3(dock.x, 1.4, dock.y)
    var l := _label("БАЗА", 64, Color.WHITE, Color("#123047"))
    l.position = Vector3(dock.x, ROOF_Y + 12.0, dock.y)
    l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    l.no_depth_test = true
    l.render_priority = 4
    l.pixel_size = 0.16
    add_child(l)


func _wall(st: SurfaceTool, a: Vector2, b: Vector2, y0: float, y1: float, col: Color) -> void:
    st.set_color(col)
    var v := [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)]
    for k in [0, 1, 2, 0, 2, 3]:
        st.add_vertex(v[k])


func _label(text: String, font_size: int, col: Color, outline: Color) -> Label3D:
    var l := Label3D.new()
    l.text = text
    l.font_size = font_size
    l.outline_size = maxi(4, font_size / 6)
    l.modulate = col
    l.outline_modulate = outline
    l.pixel_size = 0.2
    return l


func _build_labels() -> void:
    for lb in map.street_labels():
        var l := _label(str(lb["text"]), 40, Color(1, 1, 1, 0.95), Color(0.12, 0.13, 0.17, 0.9))
        l.pixel_size = 0.25
        var a := float(lb["a"])
        # лежить на дорозі, повернутий уздовж вулиці (як у 2D)
        l.transform = Transform3D(Basis(Vector3.UP, -a) * Basis(Vector3.RIGHT, -PI * 0.5), Vector3(float(lb["x"]), 1.3, float(lb["y"])))
        add_child(l)
    var at := _label("© OpenStreetMap contributors · Overture Maps", 32, Color(1, 1, 1, 0.8), Color(0, 0, 0, 0.7))
    at.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(map.W * CityMap.CELL - 120, 1.3, map.H * CityMap.CELL - 6))
    add_child(at)


func _build_lights() -> void:
    _lights_root = Node3D.new()
    add_child(_lights_root)
    var pole := CylinderMesh.new()
    pole.top_radius = 0.45
    pole.bottom_radius = 0.55
    pole.height = 13.0
    pole.radial_segments = 6
    var head := _box(Vector3(2.4, 5.5, 2.4))
    var lamp := SphereMesh.new()
    lamp.radius = 1.3
    lamp.height = 2.6
    var stop_x := _box(Vector3(1.2, 0.3, 10.0))
    var stop_y := _box(Vector3(10.0, 0.3, 1.2))
    for c in map.lights:
        var ctr := map.cell_center(c)
        var root := Node3D.new()
        root.position = Vector3(ctr.x, 0, ctr.y)
        _lights_root.add_child(root)
        var p := _mesh_instance(pole, _mat(Color("#2c3038")), root)
        p.position = Vector3(9, 6.5, 9)
        var hd := _mesh_instance(head, _mat(Color("#1d2026")), root)
        hd.position = Vector3(9, 14.5, 9)
        # лампа для руху вздовж X дивиться на схід/захід, для руху вздовж Y — на північ/південь
        var lx := _mesh_instance(lamp, null, root, false)
        lx.position = Vector3(10.4, 15.5, 9)
        var ly := _mesh_instance(lamp, null, root, false)
        ly.position = Vector3(9, 13.0, 10.4)
        var parts := [lx, ly]
        for sx in [-1.0, 1.0]:
            var s := _mesh_instance(stop_x, null, root, false)
            s.position = Vector3(sx * 8.0, 1.1, 0)
            parts.append(s)
        for sy in [-1.0, 1.0]:
            var s := _mesh_instance(stop_y, null, root, false)
            s.position = Vector3(0, 1.1, sy * 8.0)
            parts.append(s)
        _lights[c] = [root, parts]


# динамічні об'єкти

func _build_dynamic() -> void:
    _roadworks_root = Node3D.new()
    add_child(_roadworks_root)
    _fx_mesh = ImmediateMesh.new()
    _fx = _mesh_instance(_fx_mesh, null, null, false)
    var fm := StandardMaterial3D.new()
    fm.vertex_color_use_as_albedo = true
    fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    fm.cull_mode = BaseMaterial3D.CULL_DISABLED
    _fx.material_override = fm
    var goal := CylinderMesh.new()
    goal.top_radius = 4.0
    goal.bottom_radius = 4.0
    goal.height = 0.4
    _goal_marker = _mesh_instance(goal, _mat(Color(0.25, 0.9, 1.0), 1.5), null, false)
    _build_robot()


func _build_robot() -> void:
    _robot_node = Node3D.new()
    add_child(_robot_node)
    _robot_body_mat = StandardMaterial3D.new()
    _robot_body_mat.roughness = 0.45
    _robot_body_mat.metallic = 0.1
    _robot_body = _mesh_instance(_box(Vector3(30, 12, 22)), _robot_body_mat, _robot_node)
    _robot_body.position = Vector3(0, 10, 0)
    var lid := _mesh_instance(_box(Vector3(26, 1.5, 18)), _mat(Color("#2d6a8f")), _robot_node)
    lid.position = Vector3(-1, 16.6, 0)
    var bumper := _mesh_instance(_box(Vector3(2, 4, 20)), _mat(Color("#2d6a8f")), _robot_node)
    bumper.position = Vector3(15.5, 7, 0)
    for z in [-6.0, 6.0]:
        var eye := _mesh_instance(_box(Vector3(1, 2.4, 4)), _mat(Color("#7fe3ff"), 3.0), _robot_node, false)
        eye.position = Vector3(16.6, 11.5, z)
    var wheel := CylinderMesh.new()
    wheel.top_radius = 3.6
    wheel.bottom_radius = 3.6
    wheel.height = 3.0
    wheel.radial_segments = 12
    for x in [-10.0, 0.0, 10.0]:
        for z in [-12.0, 12.0]:
            var w := _mesh_instance(wheel, _mat(Color("#1e222a")), _robot_node)
            w.position = Vector3(x, 3.6, z)
            w.rotation = Vector3(PI * 0.5, 0, 0)
    # антена з прапорцем — щоб робота було видно між будинками
    var mast := CylinderMesh.new()
    mast.top_radius = 0.35
    mast.bottom_radius = 0.35
    mast.height = 18.0
    var m := _mesh_instance(mast, _mat(Color("#d0d4da")), _robot_node)
    m.position = Vector3(-11, 26, -7)
    var flag := _mesh_instance(_box(Vector3(6, 3.6, 0.4)), _mat(Color("#ff7b29"), 1.2), _robot_node)
    flag.position = Vector3(-8, 33, -7)
    for i in 6:
        var cube := _mesh_instance(_box(Vector3(5, 4, 5)), _mat(Color.WHITE), _robot_node)
        cube.position = Vector3(-8 + (i % 3) * 7, 19.5, -4 + int(i / 3.0) * 8)
        _robot_cargo.append(cube)
    _robot_label = _label("100%", 40, Color.WHITE, Color(0, 0, 0, 0.8))
    _robot_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    _robot_label.no_depth_test = true
    _robot_label.render_priority = 10
    _robot_label.position = Vector3(0, 42, 0)
    _robot_label.pixel_size = 0.22
    _robot_node.add_child(_robot_label)
    _robot_alert = _label("!", 72, Color.WHITE, Color("#b00000"))
    _robot_alert.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    _robot_alert.no_depth_test = true
    _robot_alert.render_priority = 10
    _robot_alert.position = Vector3(0, 56, 0)
    _robot_alert.pixel_size = 0.3
    _robot_node.add_child(_robot_alert)


func _make_agent(car: bool, col: Color) -> Node3D:
    var n := Node3D.new()
    add_child(n)
    if car:
        var body := _mesh_instance(_box(Vector3(15, 4.5, 8.6)), _mat(col), n)
        body.position = Vector3(0, 3.6, 0)
        var cabin := _mesh_instance(_box(Vector3(7.5, 3.6, 7.6)), _mat(col.lightened(0.15)), n)
        cabin.position = Vector3(-1, 7.6, 0)
        var glass := _mesh_instance(_box(Vector3(7.7, 2.4, 7.8)), _mat(Color("#9cc7e8")), n)
        glass.position = Vector3(-1, 7.8, 0)
        for x in [-4.8, 4.8]:
            for z in [-4.3, 4.3]:
                var w := _mesh_instance(_box(Vector3(3.4, 3.4, 1.4)), _mat(Color("#16181d")), n)
                w.position = Vector3(x, 1.7, z)
        for z in [-2.8, 2.8]:
            var hl := _mesh_instance(_box(Vector3(0.6, 1.2, 1.8)), _mat(Color("#fff6d0"), 2.0), n, false)
            hl.position = Vector3(7.6, 4.2, z)
    else:
        var body := CapsuleMesh.new()
        body.radius = 1.9
        body.height = 8.0
        var b := _mesh_instance(body, _mat(col), n)
        b.position = Vector3(0, 4.0, 0)
        var head := SphereMesh.new()
        head.radius = 1.7
        head.height = 3.4
        var hd := _mesh_instance(head, _mat(Color("#ffd6a5")), n)
        hd.position = Vector3(0, 9.4, 0)
    return n


func _build_tooltip() -> void:
    var layer := CanvasLayer.new()
    layer.layer = 5
    add_child(layer)
    _tooltip = PanelContainer.new()
    var sb := StyleBoxFlat.new()
    sb.bg_color = Color(0.08, 0.09, 0.11, 0.92)
    sb.border_color = Color(1, 1, 1, 0.25)
    sb.set_border_width_all(1)
    sb.set_content_margin_all(8)
    sb.set_corner_radius_all(4)
    _tooltip.add_theme_stylebox_override("panel", sb)
    _tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _tooltip.visible = false
    layer.add_child(_tooltip)
    _tooltip_label = Label.new()
    _tooltip_label.add_theme_font_size_override("font_size", 13)
    _tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _tooltip.add_child(_tooltip_label)


# камера

func _update_camera_transform() -> void:
    var size := Vector2(map.W, map.H) * CityMap.CELL
    target.x = clampf(target.x, 0.0, size.x)
    target.z = clampf(target.z, 0.0, size.y)
    distance = clampf(distance, MIN_DIST, MAX_DIST)
    pitch = clampf(pitch, deg_to_rad(22.0), deg_to_rad(89.0))
    var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
    cam.position = target + dir * distance
    cam.look_at(target, Vector3.UP)
    # центр карти — посередині видимої її частини (праворуч і знизу — панелі інтерфейсу)
    var vis := get_viewport().get_visible_rect().size
    var area: Rect2 = main.MAP_SCREEN
    area.size.y = map.H * CityMap.CELL + 10
    var want := area.get_center()
    var px_per_unit := (vis.y * 0.5) / (distance * tan(deg_to_rad(FOV) * 0.5))
    cam.h_offset = (vis.x * 0.5 - want.x) / px_per_unit
    cam.v_offset = -(vis.y * 0.5 - want.y) / px_per_unit
    sun.directional_shadow_max_distance = clampf(distance * 2.2, 500.0, 3000.0)


func _ground_at(screen: Vector2) -> Vector3:
    var from := cam.project_ray_origin(screen)
    var dir := cam.project_ray_normal(screen)
    if dir.y > -0.0001:
        return Vector3(INF, 0, INF)
    return from + dir * (-from.y / dir.y)


## Що під точкою екрана: {"p": точка карти, "hits": будинки, у які влучив промінь (або null — земля)}.
## Промінь іде від камери: береться найближчий будинок, у чий дах чи стіну він влучив (точний перетин);
## кандидатів дає той самий індекс клітинок, що й 2D-вибір (CityMap._pick_index).
func pick_at(screen: Vector2) -> Dictionary:
    var from := cam.project_ray_origin(screen)
    var dir := cam.project_ray_normal(screen)
    if dir.y > -0.0001:
        return {}
    var t_ground := -from.y / dir.y
    var t := maxf(0.0, (MAX_H - from.y) / dir.y)
    var dt := minf(1.0 / maxf(Vector2(dir.x, dir.z).length(), 0.001), 8.0)   # ≈ 1 піксель карти по горизонталі
    var seen := {}
    var best_t := INF
    var best: Array = []
    while t <= t_ground + dt and t < best_t:
        var p := from + dir * minf(t, t_ground)
        for h: House in map._pick_index.get(map.world_to_cell(Vector2(p.x, p.z)), []):
            if seen.has(h.id):
                continue
            seen[h.id] = true
            var th := _ray_hit_house(from, dir, t_ground, h)
            if th < best_t - 0.01:
                best_t = th
                best = [h]
            elif absf(th - best_t) <= 0.01:
                best.append(h)
        t += dt
    if not best.is_empty():
        var hp := from + dir * best_t
        return {"p": Vector2(hp.x, hp.z), "hits": best}
    var g := from + dir * t_ground
    return {"p": Vector2(g.x, g.z), "hits": null}


## Відстань уздовж променя до даху або стіни будинку (INF — не влучив).
func _ray_hit_house(from: Vector3, dir: Vector3, t_ground: float, h: House) -> float:
    var poly := h.polygon
    if poly.size() < 3:
        return INF
    var top: float = heights[h.id]
    var best := INF
    var garage := map.garage_corners()
    var t_roof := (top - from.y) / dir.y
    if t_roof >= 0.0:
        var r := from + dir * t_roof
        var rq := Vector2(r.x, r.z)
        if Geometry2D.is_point_in_polygon(rq, poly) and not Geometry2D.is_point_in_polygon(rq, garage):
            best = t_roof
    var a2 := Vector2(from.x, from.z)
    var b2 := Vector2(from.x + dir.x * t_ground, from.z + dir.z * t_ground)
    var flat := b2 - a2
    var flat_len2 := flat.length_squared()
    if flat_len2 < 0.0001:
        return best
    for i in poly.size():
        var hit = Geometry2D.segment_intersects_segment(a2, b2, poly[i], poly[(i + 1) % poly.size()])
        if hit == null:
            continue
        var tw := t_ground * (hit as Vector2 - a2).dot(flat) / flat_len2
        var y := from.y + dir.y * tw
        if Geometry2D.is_point_in_polygon(hit as Vector2, garage):
            continue   # ця частина стіни вирізана гаражем
        if y >= -0.01 and y <= top + 0.01 and tw < best:
            best = tw
    return best


func _unhandled_input(event: InputEvent) -> void:
    if not active or main.modal_open:
        return
    if event is InputEventMouseButton:
        var mb := event as InputEventMouseButton
        if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
            _zoom(mb.position, 1.0 / 1.18)
        elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
            _zoom(mb.position, 1.18)
        elif mb.button_index == MOUSE_BUTTON_MIDDLE:
            _mdrag = mb.pressed
        elif mb.button_index == MOUSE_BUTTON_RIGHT:
            if mb.pressed:
                _rdown = true
                _rdrag = false
                _rpress = mb.position
            else:
                if _rdown and not _rdrag:
                    _click(mb.position, MOUSE_BUTTON_RIGHT, mb)
                _rdown = false
        elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
            _click(mb.position, MOUSE_BUTTON_LEFT, mb)
        get_viewport().set_input_as_handled()
    elif event is InputEventMouseMotion:
        var mm := event as InputEventMouseMotion
        if _rdown and (_rdrag or mm.position.distance_to(_rpress) > 6.0):
            _rdrag = true
            yaw -= mm.relative.x * 0.006
            pitch += mm.relative.y * 0.004
            _update_camera_transform()
        elif _mdrag:
            _pan(-mm.relative)
        _hover_screen = mm.position
        _update_hover()
    elif event is InputEventKey and event.pressed:
        match (event as InputEventKey).keycode:
            KEY_Q:
                yaw += 0.12
                _update_camera_transform()
            KEY_E:
                yaw -= 0.12
                _update_camera_transform()
            KEY_HOME:
                reset_camera()


func _click(screen: Vector2, button: int, mb: InputEventMouseButton) -> void:
    var pick := pick_at(screen)
    if pick.is_empty():
        return
    map.click_at(pick["p"], button, mb.ctrl_pressed or mb.meta_pressed, mb.shift_pressed, pick["hits"])


func _update_hover() -> void:
    if _hover_screen.x < 0 or not main.MAP_SCREEN.has_point(_hover_screen) or _hover_screen.y > map.H * CityMap.CELL + 10:
        map.clear_hover()
        return
    var pick := pick_at(_hover_screen)
    if pick.is_empty():
        map.clear_hover()
        return
    map.hover_at(pick["p"], pick["hits"])


func _zoom(screen: Vector2, f: float) -> void:
    var g := _ground_at(screen)
    var nd := clampf(distance * f, MIN_DIST, MAX_DIST)
    f = nd / distance
    if g.x != INF:
        target = g + (target - g) * f
        target.y = 0
    distance = nd
    _update_camera_transform()


func _pan(screen_delta: Vector2) -> void:
    var vis := get_viewport().get_visible_rect().size
    var units := 2.0 * distance * tan(deg_to_rad(FOV) * 0.5) / vis.y
    var right := Vector3(cos(yaw), 0, -sin(yaw))
    var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
    target += (right * screen_delta.x - fwd * screen_delta.y / maxf(sin(pitch), 0.35)) * units
    main.follow_robot = false
    _update_camera_transform()


# кадр

func _process(delta: float) -> void:
    if not active:
        return
    _watch_fps(delta)
    _keyboard_camera(delta)
    if main.follow_robot:
        var rp := Vector3(robot.draw_pos().x, 0, robot.draw_pos().y)
        target = target.lerp(rp, minf(1.0, 6.0 * delta))
        if distance > 420.0:
            distance = lerpf(distance, 420.0, minf(1.0, 4.0 * delta))
    _update_camera_transform()
    _update_robot()
    _update_agents()
    _update_lights()
    _update_roadworks()
    _update_fx()
    _update_markers()
    _update_tooltip()


## Перші ~4 с у 3D міряємо FPS; якщо менше 24 — знижуємо якість (один раз, з повідомленням у журналі).
func _watch_fps(delta: float) -> void:
    if not auto_quality or low_quality or _fps_time > 4.0:
        return
    _fps_time += delta
    _fps_frames += 1
    if _fps_time > 4.0 and _fps_frames / _fps_time < 24.0:
        set_low_quality(true)
        GameLog.add("3D: відеокарта не встигає (%.0f FPS) — вимкнено тіні й світіння. Плаский вигляд — клавіша V." % (_fps_frames / _fps_time))


func _keyboard_camera(delta: float) -> void:
    if main.modal_open:
        return
    var move := Vector2.ZERO
    if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
        move.y -= 1
    if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
        move.y += 1
    if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
        move.x -= 1
    if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
        move.x += 1
    if move != Vector2.ZERO:
        _pan(move.normalized() * 700.0 * delta)


func _flat_angle(v: Vector2) -> float:
    return -v.angle()


func _update_robot() -> void:
    var dp := robot.draw_pos()
    _robot_node.position = Vector3(dp.x, 0, dp.y)
    _robot_node.rotation = Vector3(0, -robot.draw_heading(), 0)
    if not is_equal_approx(_robot_scale, robot.body_size):
        _robot_scale = robot.body_size
        var s := robot.body_size
        _robot_node.scale = Vector3(s, s, s)
    var body := robot.body_color
    if robot.is_stranded():
        body = Color("#ff9b9b")
    elif robot.state == Robot.State.WAITING:
        body = Color("#ffd166")
    elif robot.state == Robot.State.CHARGING:
        body = Color("#9fd3f0")
    _robot_body_mat.albedo_color = body
    var p := robot.pending()
    for i in _robot_cargo.size():
        _robot_cargo[i].visible = i < p.size()
        if i < p.size():
            _robot_cargo[i].material_override = _mat(p[i].product_color())
    var b := robot.battery
    _robot_label.text = "%d%%" % roundi(b)
    _robot_label.modulate = Color("#7ee081") if b > 50 else (Color("#ffd166") if b > 20 else Color("#ff6b6b"))
    _robot_alert.visible = robot.is_stranded() or robot.state == Robot.State.WAITING
    _robot_alert.outline_modulate = Color("#b00000") if robot.is_stranded() else Color("#9a6b00")


func _update_agents() -> void:
    var agents := traffic.agents
    while _agent_nodes.size() > agents.size():
        (_agent_nodes.pop_back()["node"] as Node3D).queue_free()
    for i in agents.size():
        var a: Traffic.Agent = agents[i]
        if i >= _agent_nodes.size():
            _agent_nodes.append({"node": _make_agent(a.car, a.color), "car": a.car, "color": a.color})
        elif _agent_nodes[i]["car"] != a.car or _agent_nodes[i]["color"] != a.color:
            (_agent_nodes[i]["node"] as Node3D).queue_free()
            _agent_nodes[i] = {"node": _make_agent(a.car, a.color), "car": a.car, "color": a.color}
        var n: Node3D = _agent_nodes[i]["node"]
        var p := map.cell_center(a.from).lerp(map.cell_center(a.cell), a.t)
        n.position = Vector3(p.x, 0, p.y)
        if a.dir != Vector2i.ZERO:
            n.rotation.y = _flat_angle(Vector2(a.dir))


func _update_lights() -> void:
    _lights_root.visible = map.traffic_lights
    if not map.traffic_lights:
        return
    for c in _lights:
        var cols := map.light_colors(c)
        var parts: Array = _lights[c][1]
        parts[0].material_override = _mat(cols[0], 3.0)
        parts[1].material_override = _mat(cols[1], 3.0)
        parts[2].material_override = _mat(cols[0], 1.5)
        parts[3].material_override = _mat(cols[0], 1.5)
        parts[4].material_override = _mat(cols[1], 1.5)
        parts[5].material_override = _mat(cols[1], 1.5)


func _update_roadworks() -> void:
    if _roadworks_version != map.roadworks_version or _roadworks_root.get_child_count() != map.roadworks.size():
        _roadworks_version = map.roadworks_version
        for ch in _roadworks_root.get_children():
            ch.queue_free()
        _roadworks_labels.clear()
        var cone := CylinderMesh.new()
        cone.top_radius = 0.2
        cone.bottom_radius = 2.4
        cone.height = 7.0
        cone.radial_segments = 8
        var stripe := CylinderMesh.new()
        stripe.top_radius = 1.25
        stripe.bottom_radius = 1.5
        stripe.height = 1.3
        stripe.radial_segments = 8
        for c: Vector2i in map.roadworks:
            var ctr := map.cell_center(c)
            var root := Node3D.new()
            root.position = Vector3(ctr.x, 0, ctr.y)
            _roadworks_root.add_child(root)
            var plate := _mesh_instance(_box(Vector3(14, 0.4, 14)), _mat(Color("#f28c28")), root, false)
            plate.position.y = 1.1
            var bar := _mesh_instance(_box(Vector3(14, 2.2, 1.2)), _mat(Color("#ff8c1a"), 0.6), root)
            bar.position = Vector3(0, 6.0, 0)
            for x in [-6.0, 6.0]:
                var leg := _mesh_instance(_box(Vector3(1, 6, 1)), _mat(Color("#fff4e0")), root)
                leg.position = Vector3(x, 3.0, 0)
            for off in [Vector3(-4.5, 0, 5), Vector3(4.5, 0, -5), Vector3(4.5, 0, 5)]:
                var cn := _mesh_instance(cone, _mat(Color("#ff6a00")), root)
                cn.position = off + Vector3(0, 3.5, 0)
                var st := _mesh_instance(stripe, _mat(Color("#ffffff")), root, false)
                st.position = off + Vector3(0, 4.0, 0)
            var lbl := _label("", 40, Color("#ffd166"), Color.BLACK)
            lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
            lbl.position = Vector3(0, 15, 0)
            root.add_child(lbl)
            _roadworks_labels[c] = lbl
    for c in _roadworks_labels:
        var left: float = map.roadworks.get(c, -1.0)
        (_roadworks_labels[c] as Label3D).text = "%d" % ceili(left) if left >= 0.0 else ""


func _strip(pts: Array[Vector3], w: float, col: Color) -> void:
    if pts.size() < 2:
        return
    _fx_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
    _fx_mesh.surface_set_color(col)
    for i in pts.size() - 1:
        var a := pts[i]
        var b := pts[i + 1]
        var d := Vector2(b.x - a.x, b.z - a.z)
        if d.length() < 0.01:
            continue
        var n2 := Vector2(-d.y, d.x).normalized() * w * 0.5
        var n := Vector3(n2.x, 0, n2.y)
        for v in [a + n, b + n, b - n, a + n, b - n, a - n]:
            _fx_mesh.surface_add_vertex(v)
        # стик між відрізками
        for k in 8:
            var a0 := TAU * k / 8.0
            var a1 := TAU * (k + 1) / 8.0
            _fx_mesh.surface_add_vertex(b)
            _fx_mesh.surface_add_vertex(b + Vector3(cos(a0), 0, sin(a0)) * w * 0.5)
            _fx_mesh.surface_add_vertex(b + Vector3(cos(a1), 0, sin(a1)) * w * 0.5)
    _fx_mesh.surface_end()


func _update_fx() -> void:
    _fx_mesh.clear_surfaces()
    # попередній план рейсу (на базі)
    if robot.is_home() and not robot.preview.is_empty():
        var line: PackedVector2Array = robot.preview["line"]
        var pts: Array[Vector3] = []
        for p in line:
            pts.append(Vector3(p.x, 1.6, p.y))
        _strip(pts, 3.0, Color(0.25, 0.9, 1.0, 0.45))
    # маршрут до поточної цілі
    var driving := robot.state in [Robot.State.DRIVING, Robot.State.WAITING]
    _goal_marker.visible = driving and not robot.path.is_empty()
    if _goal_marker.visible:
        var pts: Array[Vector3] = [Vector3(robot.draw_pos().x, 1.7, robot.draw_pos().y)]
        for c in robot.path:
            var p := map.cell_center(c)
            pts.append(Vector3(p.x, 1.7, p.y))
        _strip(pts, 5.5, Color(0.05, 0.08, 0.12, 0.55))
        for i in pts.size():
            pts[i].y = 1.9
        _strip(pts, 3.2, Color(0.25, 0.9, 1.0, 0.95))
        var g := map.cell_center(robot.goal)
        _goal_marker.position = Vector3(g.x, 1.4 + 0.6 * sin(robot.anim_time() * 4.0), g.y)
    # «сенсори»: зона огляду попереду
    if driving:
        _fx_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
        _fx_mesh.surface_set_color(Color(0.3, 0.9, 1.0, 0.16))
        var o := Vector3(robot.pos.x, 2.2, robot.pos.y)
        for k in 6:
            var a0 := robot.heading - 0.6 + k * 0.2
            var a1 := a0 + 0.2
            _fx_mesh.surface_add_vertex(o)
            _fx_mesh.surface_add_vertex(o + Vector3(cos(a0), 0, sin(a0)) * 40.0)
            _fx_mesh.surface_add_vertex(o + Vector3(cos(a1), 0, sin(a1)) * 40.0)
        _fx_mesh.surface_end()
    # лінія до перешкоди, що відрізала дорогу на базу
    if not robot.blockers.is_empty():
        var b := map.cell_center(robot.blockers[0])
        var from := Vector3(robot.pos.x, 2.4, robot.pos.y)
        var to := Vector3(b.x, 2.4, b.y)
        var seg: Array[Vector3] = []
        var n := int(from.distance_to(to) / 6.0)
        for i in range(0, n, 2):
            seg = [from.lerp(to, float(i) / maxf(n, 1)), from.lerp(to, float(i + 1) / maxf(n, 1))]
            _strip(seg, 1.6, Color(1, 0.3, 0.3, 0.9))


func _pool_get(pool: Array, idx: int, make: Callable) -> MeshInstance3D:
    while pool.size() <= idx:
        pool.append(make.call())
    var mi: MeshInstance3D = pool[idx]
    mi.visible = true
    return mi


func _pool_hide(pool: Array, from: int) -> void:
    for i in range(from, pool.size()):
        pool[i].visible = false


func _update_markers() -> void:
    var t := robot.anim_time()
    # номери зупинок у порядку об'їзду
    var order := robot.stop_order()
    var urgent := robot.urgent_doors()
    for i in order.size():
        while _stop_pool.size() <= i:
            var n := Node3D.new()
            add_child(n)
            var ring := TorusMesh.new()
            ring.inner_radius = 5.5
            ring.outer_radius = 7.5
            var r := _mesh_instance(ring, null, n, false)
            r.position.y = 1.6
            var l := _label("", 48, Color.WHITE, Color(0.06, 0.07, 0.09))
            l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
            l.no_depth_test = true
            l.render_priority = 5
            l.position.y = 16
            n.add_child(l)
            _stop_pool.append(n)
        var node: Node3D = _stop_pool[i]
        node.visible = true
        var c := map.cell_center(order[i])
        node.position = Vector3(c.x, 0, c.y)
        var col := Color("#ff8fab") if urgent.has(order[i]) else Color(0.25, 0.9, 1.0)
        (node.get_child(0) as MeshInstance3D).material_override = _mat(col, 1.5)
        var lbl := node.get_child(1) as Label3D
        lbl.text = str(i + 1)
        lbl.outline_modulate = col.darkened(0.6)
    for i in range(order.size(), _stop_pool.size()):
        _stop_pool[i].visible = false

    # підсвічування вибраних будинків і будинку під курсором
    var sel_idx := 0
    for h in map.selected_houses:
        var mi := _pool_get(_sel_pool, sel_idx, _new_shell)
        mi.mesh = _house_shell(h)
        mi.material_override = _mat(Color(1.0, 0.88, 0.3, 0.45), 0.8, true)
        sel_idx += 1
    for hh: House in map.hover_houses:
        if map.selected_houses.has(hh):
            continue
        var mi := _pool_get(_sel_pool, sel_idx, _new_shell)
        mi.mesh = _house_shell(hh)
        mi.material_override = _mat(Color(1, 1, 1, 0.28), 0.0, true)
        sel_idx += 1
    _pool_hide(_sel_pool, sel_idx)

    # «шпильки» замовлень над дахами
    var per_house := {}
    for o: Order in robot.cargo:
        if o.status == Order.Status.DELIVERED:
            continue
        if not per_house.has(o.house.id):
            per_house[o.house.id] = []
        per_house[o.house.id].append(o)
    var pin_idx := 0
    var ring_idx := 0
    for hid in per_house:
        var list: Array = per_house[hid]
        var h := map.houses[hid]
        for i in list.size():
            var o: Order = list[i]
            var x := h.center.x + (i - (list.size() - 1) * 0.5) * 9.0
            var y := heights[hid] + 9.0 + 1.5 * sin(t * 3.0 + hid)
            var pin := _pool_get(_pin_pool, pin_idx, _new_pin)
            pin.position = Vector3(x, y, h.center.y)
            pin.material_override = _mat(o.product_color() if o.status == Order.Status.PENDING else Color(0.5, 0.5, 0.5), 0.6)
            pin_idx += 1
            if o.urgent:
                var ring := _pool_get(_pin_ring_pool, ring_idx, _new_pin_ring)
                ring.position = Vector3(x, y, h.center.y)
                ring.rotation.y = t * 2.0
                ring_idx += 1
    _pool_hide(_pin_pool, pin_idx)
    _pool_hide(_pin_ring_pool, ring_idx)

    # «доставлено»: зелене кільце піднімається над дахом
    var f_idx := 0
    var fl := map.flashes()
    for id in fl:
        var h := map.houses[id]
        var left: float = fl[id]
        var k := clampf(1.0 - left / 2.5, 0.0, 1.0)
        var mi := _pool_get(_flash_pool, f_idx, _new_flash)
        mi.position = Vector3(h.center.x, heights[id] + 4.0 + k * 22.0, h.center.y)
        var s := 1.0 + k * 1.5
        mi.scale = Vector3(s, 1, s)
        _set_own(mi, Color(0.3, 0.95, 0.45, clampf(left, 0.0, 1.0)), 2.0)
        f_idx += 1
    _pool_hide(_flash_pool, f_idx)

    # перешкоди, що відрізали дорогу на базу (пульсують), і клітинка, яку бачить сенсор
    var b_idx := 0
    var pulse := 0.5 + 0.5 * sin(t * 6.0)
    for b in robot.blockers:
        var mi := _pool_get(_box_pool, b_idx, _new_box)
        var c := map.cell_center(b)
        mi.position = Vector3(c.x, 8, c.y)
        var s := 1.0 + 0.25 * pulse
        mi.scale = Vector3(s, 1, s)
        _set_own(mi, Color(1, 0.2, 0.2, 0.25 + 0.3 * pulse), 1.0)
        b_idx += 1
    var sensor := robot.sensor()
    if robot.state == Robot.State.WAITING and int(sensor["kind"]) != 0:
        var mi := _pool_get(_box_pool, b_idx, _new_box)
        var c := map.cell_center(sensor["cell"])
        mi.position = Vector3(c.x, 8, c.y)
        mi.scale = Vector3(0.9, 1, 0.9)
        _set_own(mi, Color(1, 0.3, 0.3, 0.4) if int(sensor["kind"]) == 1 else Color(1, 0.82, 0.4, 0.4), 1.0)
        b_idx += 1
    _pool_hide(_box_pool, b_idx)


## Власний матеріал елемента пулу: колір змінюється щокадру, тож новий матеріал не створюється.
func _set_own(mi: MeshInstance3D, col: Color, emissive: float) -> void:
    var m := mi.material_override as StandardMaterial3D
    if m == null or not mi.has_meta("own"):
        m = StandardMaterial3D.new()
        m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        m.cull_mode = BaseMaterial3D.CULL_DISABLED
        m.emission_enabled = true
        mi.material_override = m
        mi.set_meta("own", true)
    m.albedo_color = col
    m.emission = col
    m.emission_energy_multiplier = emissive


func _new_shell() -> MeshInstance3D:
    return _mesh_instance(null, null, null, false)


func _new_pin() -> MeshInstance3D:
    var s := SphereMesh.new()
    s.radius = 3.2
    s.height = 6.4
    return _mesh_instance(s, null, null, false)


func _new_pin_ring() -> MeshInstance3D:
    var r := TorusMesh.new()
    r.inner_radius = 3.8
    r.outer_radius = 5.0
    var mi := _mesh_instance(r, _mat(Color("#ff8fab"), 1.5), null, false)
    return mi


func _new_flash() -> MeshInstance3D:
    var r := TorusMesh.new()
    r.inner_radius = 7.0
    r.outer_radius = 9.0
    return _mesh_instance(r, null, null, false)


func _new_box() -> MeshInstance3D:
    return _mesh_instance(_box(Vector3(17, 16, 17)), null, null, false)


func _update_tooltip() -> void:
    var lines := map.hover_lines()
    if lines.is_empty() or main.modal_open:
        _tooltip.visible = false
        return
    _tooltip_label.text = "\n".join(lines)
    _tooltip.visible = true
    _tooltip.reset_size()
    var p := _hover_screen + Vector2(18, 16)
    var limit := Vector2(main.MAP_SCREEN.end.x, map.H * CityMap.CELL + 10)
    if p.x + _tooltip.size.x > limit.x:
        p.x = _hover_screen.x - _tooltip.size.x - 12
    if p.y + _tooltip.size.y > limit.y:
        p.y = _hover_screen.y - _tooltip.size.y - 12
    _tooltip.position = p
