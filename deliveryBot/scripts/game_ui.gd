class_name GameUI
extends CanvasLayer
## Інтерфейс бази: вибір адреси і товару, вантаж робота, старт рейсу, журнал.

var main: Node
var map: CityMap
var robot: Robot
var traffic: Traffic

var selected_house: House = null
var selected_product: Dictionary = {}

var _state_label: Label
var _battery_bar: ProgressBar
var _load_label: Label
var _addr_label: Label
var _product_group := ButtonGroup.new()
var _cargo_list: VBoxContainer
var _plan_label: Label
var _start_btn: Button
var _msg_label: Label
var _msg_time := 0.0
var _stats_label: Label
var _log: RichTextLabel
var _log_version := -1
var _speed_buttons: Array[Button] = []

const PANEL_X := 1145.0
const ACCENT := Color("#4cc9f0")


func setup(m: Node) -> void:
    main = m
    map = m.map
    robot = m.robot
    traffic = m.traffic
    _build()
    map.house_clicked.connect(select_house)
    robot.cargo_changed.connect(_refresh_cargo)
    _refresh_cargo()


# ================================================================ побудова

func _build() -> void:
    var theme := Theme.new()
    theme.default_font_size = 14

    # ---- права панель
    var panel := PanelContainer.new()
    panel.theme = theme
    panel.position = Vector2(PANEL_X, 10)
    panel.custom_minimum_size = Vector2(1600 - PANEL_X - 10, 880)
    panel.add_theme_stylebox_override("panel", _box(Color("#1e222a"), 12))
    add_child(panel)

    var scroll := ScrollContainer.new()
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    panel.add_child(scroll)

    var v := VBoxContainer.new()
    v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    v.add_theme_constant_override("separation", 6)
    scroll.add_child(v)

    var title := _label(v, "РОБОТ-КУР'ЄР", 22)
    title.add_theme_color_override("font_color", ACCENT)
    _label(v, "Автономна доставка посилок містом", 12).modulate = Color(1, 1, 1, 0.6)

    # ---- стан робота
    _section(v, "Стан робота")
    _state_label = _label(v, "")
    _state_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    var bat_row := HBoxContainer.new()
    v.add_child(bat_row)
    _label(bat_row, "Заряд")
    _battery_bar = ProgressBar.new()
    _battery_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _battery_bar.custom_minimum_size.y = 20
    _battery_bar.add_theme_stylebox_override("background", _box(Color("#2b303a"), 0, 4))
    _battery_bar.add_theme_stylebox_override("fill", _box(Color("#2a9d8f"), 0, 4))
    bat_row.add_child(_battery_bar)
    _load_label = _label(v, "")

    # ---- адреса
    _section(v, "1. Адреса доставки")
    _addr_label = _label(v, "")
    _addr_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    var addr_row := HBoxContainer.new()
    v.add_child(addr_row)
    _button(addr_row, "Випадкова адреса", func() -> void:
        select_house(map.houses[randi() % map.houses.size()]))

    # ---- товар
    _section(v, "2. Товар")
    var grid := GridContainer.new()
    grid.columns = 2
    grid.add_theme_constant_override("h_separation", 6)
    grid.add_theme_constant_override("v_separation", 4)
    v.add_child(grid)
    for p in Catalog.products:
        var b := Button.new()
        b.text = "%s  (%.1f кг)" % [p["name"], p["weight"]]
        b.toggle_mode = true
        b.button_group = _product_group
        b.focus_mode = Control.FOCUS_NONE
        b.alignment = HORIZONTAL_ALIGNMENT_LEFT
        b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b.icon = _swatch(p["color"])
        b.toggled.connect(func(on: bool) -> void:
            if on:
                selected_product = p)
        grid.add_child(b)

    var load_btn := _button(v, "Завантажити в робота  ↓", _on_load)
    load_btn.custom_minimum_size.y = 34

    # ---- вантаж
    _section(v, "3. Вантаж робота")
    var cargo_scroll := ScrollContainer.new()
    cargo_scroll.custom_minimum_size.y = 160
    cargo_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    v.add_child(cargo_scroll)
    _cargo_list = VBoxContainer.new()
    _cargo_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    cargo_scroll.add_child(_cargo_list)

    var row := HBoxContainer.new()
    v.add_child(row)
    _button(row, "+5 випадкових (R)", func() -> void: add_random(5)).size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _button(row, "Очистити", func() -> void: robot.clear_cargo()).size_flags_horizontal = Control.SIZE_EXPAND_FILL

    _plan_label = _label(v, "", 12)
    _plan_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _plan_label.modulate = Color(0.75, 0.9, 1.0)

    _start_btn = _button(v, "ВІДПРАВИТИ В РЕЙС  (Пробіл)", try_start)
    _start_btn.custom_minimum_size.y = 46
    _start_btn.add_theme_font_size_override("font_size", 17)
    _start_btn.add_theme_stylebox_override("normal", _box(Color("#2a9d8f"), 6, 6))
    _start_btn.add_theme_stylebox_override("hover", _box(Color("#34b3a4"), 6, 6))
    _start_btn.add_theme_stylebox_override("pressed", _box(Color("#1f7a70"), 6, 6))
    _start_btn.add_theme_stylebox_override("disabled", _box(Color("#3a3f4a"), 6, 6))

    _msg_label = _label(v, "")
    _msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _msg_label.add_theme_color_override("font_color", Color("#ff6b6b"))

    # ---- симуляція
    _section(v, "Симуляція")
    var speed_row := HBoxContainer.new()
    v.add_child(speed_row)
    _label(speed_row, "Швидкість:")
    for s in [1, 2, 4, 8]:
        var sb := _button(speed_row, "x%d" % s, func() -> void: _set_speed(s))
        sb.toggle_mode = true
        sb.button_pressed = s == 1
        sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        _speed_buttons.append(sb)

    var traffic_cb := CheckBox.new()
    traffic_cb.text = "Машини та пішоходи"
    traffic_cb.button_pressed = true
    traffic_cb.focus_mode = Control.FOCUS_NONE
    traffic_cb.toggled.connect(func(on: bool) -> void:
        if on:
            traffic.respawn()
        else:
            traffic.clear())
    v.add_child(traffic_cb)

    var rw_cb := CheckBox.new()
    rw_cb.text = "Випадкові дорожні роботи"
    rw_cb.button_pressed = true
    rw_cb.focus_mode = Control.FOCUS_NONE
    rw_cb.toggled.connect(func(on: bool) -> void: map.random_roadworks = on)
    v.add_child(rw_cb)

    _button(v, "Нове місто", func() -> void: main.new_city())

    _section(v, "Статистика")
    _stats_label = _label(v, "", 13)

    _section(v, "Керування")
    var help := _label(v, "ЛКМ по будинку — обрати адресу\nПКМ по дорозі — поставити / прибрати перешкоду\nПробіл — старт рейсу,  R — 5 випадкових замовлень\nПід час рейсу робот керує собою сам.", 12)
    help.modulate = Color(1, 1, 1, 0.65)

    # ---- журнал під картою
    var log_panel := PanelContainer.new()
    log_panel.theme = theme
    log_panel.position = Vector2(10, map.H * CityMap.CELL + 20)
    log_panel.custom_minimum_size = Vector2(map.W * CityMap.CELL, 900 - (map.H * CityMap.CELL + 20) - 10)
    log_panel.add_theme_stylebox_override("panel", _box(Color("#1e222a"), 8))
    add_child(log_panel)
    _log = RichTextLabel.new()
    _log.bbcode_enabled = true
    _log.scroll_following = true
    _log.add_theme_font_size_override("normal_font_size", 13)
    _log.add_theme_font_size_override("bold_font_size", 13)
    log_panel.add_child(_log)


# ================================================================ дії

func select_house(h: House) -> void:
    selected_house = h
    map.selected_house = h


func _on_load() -> void:
    var err := robot.add_order(selected_product, selected_house)
    if err != "":
        _show_msg(err)
    else:
        GameLog.add("Завантажено: %s → %s" % [selected_product["name"], selected_house.address()])


func add_random(n: int) -> void:
    if not robot.is_home():
        _show_msg("Робот зараз у рейсі")
        return
    var added := 0
    for i in n * 4:
        if added >= n:
            break
        var h := map.houses[randi() % map.houses.size()]
        if robot.add_order(Catalog.random_product(), h) == "":
            added += 1
    if added == 0:
        _show_msg("Робот заповнений: більше не влазить")
    else:
        GameLog.add("Додано %d випадкових замовлень" % added)


func try_start() -> void:
    var err := robot.start_trip()
    if err != "":
        _show_msg(err)


func _set_speed(s: int) -> void:
    Engine.time_scale = s
    for b in _speed_buttons:
        b.set_pressed_no_signal(b.text == "x%d" % s)


func _show_msg(t: String) -> void:
    _msg_label.text = t
    _msg_time = 4.0


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo:
        match event.keycode:
            KEY_SPACE:
                try_start()
            KEY_R:
                add_random(5)
            KEY_ESCAPE:
                select_house(null)


# ================================================================ оновлення

func _process(delta: float) -> void:
    _state_label.text = robot.status
    _battery_bar.value = robot.battery
    var fill := _battery_bar.get_theme_stylebox("fill") as StyleBoxFlat
    fill.bg_color = Color("#2a9d8f") if robot.battery > 50 else (Color("#e9a23b") if robot.battery > 20 else Color("#e63946"))
    _load_label.text = "Вантаж: %.1f / %.0f кг   ·   відсіки: %d / %d" % [robot.load_kg(), robot.capacity_kg, robot.pending().size(), robot.max_slots]
    _addr_label.text = selected_house.address() if selected_house else "Клікни на будинок на карті"
    _start_btn.disabled = not robot.is_home()

    if robot.is_home() and not robot.preview.is_empty():
        var pv := robot.preview
        var t := "План: %d адрес, ~%d клітинок (без оптимізації %d). Потрібно ~%.0f%% заряду." % [
            pv["doors"].size(), pv["length"], pv["naive"], robot.energy_needed()]
        if int(pv["unreachable"]) > 0:
            t += " Відрізано перешкодами: %d." % pv["unreachable"]
        _plan_label.text = t
    elif not robot.is_home():
        _plan_label.text = "Рейс триває. Залишилось адрес: %d" % (robot.stops.size() + (0 if robot.going_home else 1))
    else:
        _plan_label.text = ""

    _stats_label.text = "Рейсів: %d   Доставлено: %d   Не вдалося: %d\nПерепланувань маршруту: %d   Пройдено: %d кл." % [
        robot.trips, robot.delivered_total, robot.failed_total, robot.replans, robot.cells_total]

    if _msg_time > 0.0:
        _msg_time -= delta / maxf(Engine.time_scale, 0.001)
        if _msg_time <= 0.0:
            _msg_label.text = ""

    if _log_version != GameLog.version:
        _log_version = GameLog.version
        _log.text = "\n".join(GameLog.lines)


func _refresh_cargo() -> void:
    for c in _cargo_list.get_children():
        c.queue_free()
    if robot.cargo.is_empty():
        _label(_cargo_list, "Порожньо", 13).modulate = Color(1, 1, 1, 0.5)
        return
    for o in robot.cargo:
        var row := HBoxContainer.new()
        _cargo_list.add_child(row)
        var sw := TextureRect.new()
        sw.texture = _swatch(o.product_color())
        sw.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
        row.add_child(sw)
        var text := "%s → %s" % [o.product_name(), o.house.address()]
        var col := Color.WHITE
        match o.status:
            Order.Status.DELIVERED:
                text += "  ✓"
                col = Color("#7ee081")
            Order.Status.FAILED:
                text += "  (не вдалося)"
                col = Color("#ff6b6b")
        var l := _label(row, text, 13)
        l.add_theme_color_override("font_color", col)
        l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        l.clip_text = true
        if robot.is_home():
            var del := _button(row, "x", func() -> void: robot.remove_order(o))
            del.custom_minimum_size = Vector2(26, 0)


# ================================================================ допоміжне

func _label(parent: Node, text: String, size := 14) -> Label:
    var l := Label.new()
    l.text = text
    l.add_theme_font_size_override("font_size", size)
    parent.add_child(l)
    return l


func _section(parent: Node, text: String) -> void:
    var sep := HSeparator.new()
    parent.add_child(sep)
    var l := _label(parent, text.to_upper(), 12)
    l.add_theme_color_override("font_color", ACCENT)


func _button(parent: Node, text: String, cb: Callable) -> Button:
    var b := Button.new()
    b.text = text
    b.focus_mode = Control.FOCUS_NONE
    b.pressed.connect(cb)
    parent.add_child(b)
    return b


func _box(col: Color, margin: float, radius := 8) -> StyleBoxFlat:
    var s := StyleBoxFlat.new()
    s.bg_color = col
    s.set_corner_radius_all(radius)
    s.set_content_margin_all(margin)
    return s


func _swatch(col: Color) -> ImageTexture:
    var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
    img.fill(col)
    return ImageTexture.create_from_image(img)
