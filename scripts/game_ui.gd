class_name GameUI
extends CanvasLayer
## Інтерфейс бази: вибір адреси і товару, вантаж робота, старт рейсу, журнал.

var main: Node
var map: CityMap
var robot: Robot
var traffic: Traffic

var selected_houses: Array[House] = []   # можна обрати кілька адрес одразу
var selected_product: Dictionary = {}

var _state_label: Label
var _battery_bar: ProgressBar
var _load_label: Label
var _addr_label: Label
var _load_btn: Button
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
var _speed := 1
var _saved_total := 0.0
var _co2_total := 0.0
var _paused := false
var _urgent_cb: CheckBox
var _recall_btn: Button
var _modal: Control
var _modal_text: RichTextLabel
var _modal_btn: Button
var _model_label: Label
var _money_label: Label
var _product_buttons: Array[Button] = []
var _product_info: Label
var _garage: Control
var _garage_box: VBoxContainer
var _garage_msg: Label
var _modal_cancel: Button
var _modal_ok_cb := Callable()
var _restart_btn: Button
var _alert: PanelContainer
var _alert_label: Label
var _alert_show: Button
var _alert_clear: Button
var _alert_evac: Button
var _pick_menu: PopupMenu
var _pick_list: Array = []
var _pick_mode := 0
var _garage_err_version := 0
var _cargo_sig := ""
var _last_ticks := 0
# зручніший інтерфейс: картка стану, кроки, закріплена кнопка старту, підказки
var _theme: Theme
var _footer: VBoxContainer
var _state_dot: Label
var _weight_bar: ProgressBar
var _weight_text: Label
var _slots_bar: ProgressBar
var _slots_text: Label
var _step_badges: Array[Label] = []
var _step_titles: Array[Label] = []
var _toast: PanelContainer
var _hover_product: Dictionary = {}
var _cargo_title: Label
var _prep_box: VBoxContainer
var _home_only: Array[Control] = []
var _step_hints: Array[Label] = []

## Деморейс для журі: три адреси на різних вулицях (одна термінова), легкі товари для будь-якої моделі.
const DEMO_ORDERS := [
    ["вул. Магістратська, 32", "Піца", true],
    ["вул. Миколи Оводова, 30", "Ліки", false],
    ["вул. Шолом-Алейхема, 9", "Квіти", false],
]

const PANEL_X := 1145.0
var _view_btn: Button = null
const ACCENT := Color("#4cc9f0")
const BRAND := Color("#ff6a13")         # помаранчевий, як у робота
const OK_GREEN := Color("#5fd38d")
const PANEL_BG := Color("#1b1f27")
const CARD_BG := Color("#252a34")
const MUTED := Color("#8a93a6")


func setup(m: Node) -> void:
    main = m
    map = m.map
    robot = m.robot
    traffic = m.traffic
    _build()
    map.house_clicked.connect(_on_house_clicked)
    map.house_ambiguous.connect(_on_house_ambiguous)
    robot.cargo_changed.connect(_refresh_cargo)
    robot.trip_finished.connect(_on_trip_finished)
    _refresh_cargo()


func show_welcome() -> void:
    _show_modal("""[font_size=26][color=#4cc9f0][b]РОБОТ-КУР'ЄР[/b][/color][/font_size]
[color=#aab4c3]Симулятор автономної доставки посилок · карта: центр Вінниці[/color]

Ви — оператор складу. Завантажте в робота товари й вкажіть адреси.
Далі робот [b]усе робить сам[/b]: будує маршрут, об'їжджає машини,
пішоходів і ремонти доріг, стоїть на червоне світло, сам заїжджає
на підзарядку, розвозить замовлення й повертається на базу.

[b]Як грати[/b]
  1. [color=#ffe066]ЛКМ[/color] по будинку — обрати адресу
  2. Обрати товар праворуч → [color=#ffe066]«Завантажити в робота»[/color]
       [color=#ffe066]Ctrl + ЛКМ[/color] — обрати [b]кілька адрес[/b] і завантажити на всі одразу
       [color=#ffe066]Shift + ЛКМ[/color] — одразу завантажити товар на будинок
  3. [color=#ffe066]Пробіл[/color] — відправити в рейс
       Позначка «Терміново»: такі [b]адреси[/b] робот відвідує першими; на одній зупинці
       віддає всі посилки цієї адреси. Відрізану термінову адресу відкладає
       і повертається до неї, щойно дорога відкриється (пише про це в журналі).
  4. За доставки платять. [color=#ffe066]G[/color] — гараж: купуйте нових роботів
       і покращення (рама, відсіки, акумулятор, мотор, термобокс, сейф)

[b]Під час рейсу[/b]
  [color=#ffe066]ПКМ[/color] по дорозі — перекрити її й подивитися, як робот об'їде
  [color=#ffe066]P[/color] — пауза,  [color=#ffe066]1–4[/color] — швидкість,  [color=#ffe066]H[/color] — ця довідка
  [color=#ffe066]Колесо[/color] — масштаб,  [color=#ffe066]СКМ / WASD[/color] — рух карти,  [color=#ffe066]F[/color] — стежити за роботом
  [color=#ffe066]V[/color] — 3D / 2D,  у 3D: [color=#ffe066]ПКМ + рух миші[/color] або [color=#ffe066]Q / E[/color] — обертати,  [color=#ffe066]Home[/color] — усе місто

[color=#8a93a6]Вулиці й будинки — справжні (© OpenStreetMap contributors), номери будинків — умовні.[/color]""", "Почати")


# побудова

func _build() -> void:
    var theme := _make_theme()
    _theme = theme

    var content := _build_dispatch_panel(theme)
    _build_robot_status(content)
    _build_route_alert(content)
    # кроки 1–2 потрібні лише на базі; під час рейсу ховаємо їх, щоб було видно вантаж
    _prep_box = VBoxContainer.new()
    _prep_box.add_theme_constant_override("separation", 6)
    content.add_child(_prep_box)
    _build_address_picker(_prep_box)
    _build_product_picker(_prep_box)
    _build_cargo_controls(content)
    _build_reference_sections(content)
    _build_simulation_bar(theme)
    _build_toast(theme)
    _build_modal(theme)
    _build_garage(theme)
    _update_product_info()
    _build_house_picker(theme)


func _build_dispatch_panel(theme: Theme) -> VBoxContainer:
    # Панель: заголовок і стан угорі, кроки 1–2–3 прокручуються, кнопка старту завжди видна внизу.
    var panel := PanelContainer.new()
    panel.theme = theme
    panel.position = Vector2(PANEL_X, 10)
    panel.custom_minimum_size = Vector2(1600 - PANEL_X - 10, 880)
    panel.size = panel.custom_minimum_size
    panel.add_theme_stylebox_override("panel", _box(PANEL_BG, 12, 12))
    panel.clip_contents = true
    add_child(panel)

    var root := VBoxContainer.new()
    root.add_theme_constant_override("separation", 8)
    panel.add_child(root)

    var header := HBoxContainer.new()
    root.add_child(header)
    var title := _label(header, "РОБОТ-КУР'ЄР", 22)
    title.add_theme_color_override("font_color", BRAND)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _money_label = _label(header, "", 16)
    _money_label.add_theme_color_override("font_color", Color("#ffe066"))
    _money_label.tooltip_text = "Гаманець: гроші за доставки"
    _money_label.mouse_filter = Control.MOUSE_FILTER_PASS
    var garage_button := _button(header, "Гараж  G", open_garage)
    garage_button.tooltip_text = "Купити кращого робота або покращити поточного (клавіша G)"

    var status := PanelContainer.new()
    status.add_theme_stylebox_override("panel", _box(CARD_BG, 10, 10))
    root.add_child(status)
    var status_box := VBoxContainer.new()
    status_box.add_theme_constant_override("separation", 6)
    status.add_child(status_box)
    status.set_meta("box", status_box)
    panel.set_meta("status", status_box)

    var scroll := ScrollContainer.new()
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    root.add_child(scroll)

    var content := VBoxContainer.new()
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_theme_constant_override("separation", 6)
    content.set_meta("status", status_box)
    scroll.add_child(content)

    _footer = VBoxContainer.new()
    _footer.add_theme_constant_override("separation", 6)
    root.add_child(_footer)
    return content


func _build_robot_status(content: VBoxContainer) -> void:
    var box: VBoxContainer = content.get_meta("status")
    var state_row := HBoxContainer.new()
    state_row.add_theme_constant_override("separation", 8)
    box.add_child(state_row)
    _state_dot = _label(state_row, "●", 18)
    _state_label = _label(state_row, "", 15)
    _state_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _state_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

    _battery_bar = _meter(box, "Заряд", Color("#2a9d8f"), 20)
    _battery_bar.show_percentage = true
    var weight := _meter_with_text(box, "Вага", Color("#4cc9f0"))
    _weight_bar = weight[0]
    _weight_text = weight[1]
    var slots := _meter_with_text(box, "Відсіки", Color("#b39ddb"))
    _slots_bar = slots[0]
    _slots_text = slots[1]
    _load_label = _label(box, "", 1)
    _load_label.visible = false
    _model_label = _label(box, "", 13)
    _model_label.add_theme_color_override("font_color", MUTED)


func _build_route_alert(content: VBoxContainer) -> void:
    _alert = PanelContainer.new()
    var alert_style := _box(Color("#4a1f24"), 8, 6)
    alert_style.border_color = Color("#ff6b6b")
    alert_style.set_border_width_all(1)
    _alert.add_theme_stylebox_override("panel", alert_style)
    _alert.visible = false
    content.add_child(_alert)
    var alert_content := VBoxContainer.new()
    _alert.add_child(alert_content)
    _alert_label = _label(alert_content, "", 13)
    _alert_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    var button_row := HBoxContainer.new()
    alert_content.add_child(button_row)
    _alert_show = _button(button_row, "Показати", func() -> void:
        if not robot.blockers.is_empty():
            main.focus_cell(robot.blockers[0]))
    _alert_clear = _button(button_row, "Прибрати", func() -> void:
        for button in robot.blockers.duplicate():
            map.remove_roadworks(button))
    _alert_evac = _button(button_row, "Евакуювати", func() -> void: robot.evacuate())
    _alert_show.tooltip_text = "Показати перешкоду на карті крупним планом"
    _alert_clear.tooltip_text = "Прибрати перешкоду, що відрізала дорогу на базу"
    _alert_evac.tooltip_text = "Забрати робота на базу вручну; недоставлені посилки повернуться на склад"
    for button in [_alert_show, _alert_clear, _alert_evac]:
        button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        button.clip_text = true


func _build_address_picker(content: VBoxContainer) -> void:
    _step(content, 1, "Оберіть адреси", "Клік по будинку на карті. Ctrl + клік — кілька адрес")
    _addr_label = _label(content, "", 14)
    _addr_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _addr_label.custom_minimum_size.y = 40
    var address_row := HBoxContainer.new()
    content.add_child(address_row)
    var random_btn := _button(address_row, "Випадкова", func() -> void:
        select_house(map.houses[randi() % map.houses.size()]))
    random_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    random_btn.tooltip_text = "Обрати одну випадкову адресу"
    var plus_btn := _button(address_row, "+3 випадкові", func() -> void:
        for i in 3:
            var house := map.houses[randi() % map.houses.size()]
            if not selected_houses.has(house):
                toggle_house(house))
    plus_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    plus_btn.tooltip_text = "Додати до вибору ще три випадкові адреси"
    var reset_btn := _button(address_row, "Скинути", func() -> void: select_house(null))
    reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    reset_btn.tooltip_text = "Зняти вибір адрес (Esc)"


func _build_product_picker(content: VBoxContainer) -> void:
    _step(content, 2, "Оберіть товар", "Наведіть на товар, щоб побачити вагу й вимоги")
    var grid := GridContainer.new()
    grid.columns = 3
    grid.add_theme_constant_override("h_separation", 6)
    grid.add_theme_constant_override("v_separation", 6)
    content.add_child(grid)
    for product in Catalog.products:
        var button := Button.new()
        button.text = product["name"]
        button.tooltip_text = Catalog.describe(product)
        button.add_theme_font_size_override("font_size", 13)
        button.clip_text = true
        button.toggle_mode = true
        button.button_group = _product_group
        button.focus_mode = Control.FOCUS_NONE
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        button.custom_minimum_size.y = 30
        button.icon = _swatch(product["color"])
        button.toggled.connect(func(selected: bool) -> void:
            if selected:
                selected_product = product
                _update_product_info())
        button.mouse_entered.connect(func() -> void:
            _hover_product = product
            _update_product_info())
        button.mouse_exited.connect(func() -> void:
            if _hover_product == product:
                _hover_product = {}
                _update_product_info())
        button.set_meta("product", product)
        grid.add_child(button)
        _product_buttons.append(button)
    # перший товар обрано одразу — менше кліків до першого рейсу
    if not _product_buttons.is_empty():
        _product_buttons[0].button_pressed = true
    var info_card := PanelContainer.new()
    info_card.add_theme_stylebox_override("panel", _box(CARD_BG, 8, 8))
    content.add_child(info_card)
    _product_info = _label(info_card, "", 13)
    _product_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _product_info.custom_minimum_size.y = 36

    var load_row := HBoxContainer.new()
    load_row.add_theme_constant_override("separation", 10)
    content.add_child(load_row)
    _load_btn = _button(load_row, "Завантажити в робота  ↓", _on_load)
    _load_btn.custom_minimum_size.y = 38
    _load_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _load_btn.add_theme_font_size_override("font_size", 15)
    _style_button(_load_btn, Color("#2f6fb0"))
    _load_btn.tooltip_text = "Покласти обраний товар у робота для кожної обраної адреси (Shift + клік по будинку — одразу)"
    _urgent_cb = CheckBox.new()
    _urgent_cb.text = "Терміново"
    _urgent_cb.focus_mode = Control.FOCUS_NONE
    _urgent_cb.tooltip_text = "Термінові адреси робот відвідує першими (+30% до оплати)"
    _urgent_cb.add_theme_color_override("font_color", Color("#ff8fab"))
    _urgent_cb.add_theme_color_override("font_hover_color", Color("#ffb3c6"))
    _urgent_cb.add_theme_color_override("font_pressed_color", Color("#ff8fab"))
    load_row.add_child(_urgent_cb)


func _build_cargo_controls(content: VBoxContainer) -> void:
    _step(content, 3, "Перевірте вантаж і відправте", "Хрестик прибирає замовлення")
    _cargo_title = _label(content, "", 13)
    _cargo_title.add_theme_color_override("font_color", MUTED)
    var cargo_card := PanelContainer.new()
    cargo_card.add_theme_stylebox_override("panel", _box(CARD_BG, 6, 8))
    content.add_child(cargo_card)
    var cargo_scroll := ScrollContainer.new()
    cargo_scroll.custom_minimum_size.y = 130
    cargo_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    cargo_card.add_child(cargo_scroll)
    _cargo_list = VBoxContainer.new()
    _cargo_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _cargo_list.add_theme_constant_override("separation", 3)
    cargo_scroll.add_child(_cargo_list)

    var cargo_actions := HBoxContainer.new()
    content.add_child(cargo_actions)
    _home_only.append(cargo_actions)
    var random_btn := _button(cargo_actions, "+5 випадкових  R", func() -> void: add_random(5))
    random_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    random_btn.tooltip_text = "Додати 5 випадкових замовлень на випадкові адреси"
    var clear_btn := _button(cargo_actions, "Очистити", func() -> void: robot.clear_cargo())
    clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    clear_btn.tooltip_text = "Вивантажити все з робота назад на склад"
    var demo_btn := _button(content, "Підготувати деморейс (3 замовлення для показу)", func() -> void:
        var error := prepare_demo()
        if error != "":
            _show_msg(error))
    demo_btn.tooltip_text = "Очистить вантаж і завантажить 3 замовлення на різні вулиці (одне термінове)"
    _home_only.append(demo_btn)

    # закріплений низ панелі: план рейсу і головна кнопка завжди на виду
    var sep := HSeparator.new()
    _footer.add_child(sep)
    _plan_label = _label(_footer, "", 13)
    _plan_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

    _start_btn = _button(_footer, "ВІДПРАВИТИ В РЕЙС  (Пробіл)", try_start)
    _start_btn.custom_minimum_size.y = 50
    _start_btn.add_theme_font_size_override("font_size", 18)
    _style_button(_start_btn, BRAND)

    _recall_btn = _button(_footer, "Відкликати на базу", func() -> void: robot.recall())
    _recall_btn.tooltip_text = "Робот повернеться на базу, недоставлені посилки повернуться на склад"
    _recall_btn.visible = false


func _build_reference_sections(content: VBoxContainer) -> void:
    _stats_label = _label(null, "", 13)
    _collapsible(content, "Статистика сесії", _stats_label, true)
    var help := _label(null, "ЛКМ — обрати адресу,  Ctrl+ЛКМ — кілька адрес\nShift+ЛКМ — одразу завантажити товар\nПКМ по дорозі — перекрити / відкрити\nКолесо — масштаб,  СКМ / WASD — рух карти,  F — стежити\nПробіл — старт,  R — 5 випадкових,  P — пауза,  1–4 — швидкість\nG — гараж,  V — 3D / 2D,  H — довідка", 13)
    help.add_theme_color_override("font_color", Color("#c4cad6"))
    _collapsible(content, "Клавіші й миша", help, false)


func _build_simulation_bar(theme: Theme) -> void:
    var bottom_y := map.H * CityMap.CELL + 20
    var bottom_height := 900 - bottom_y - 10
    var map_width := map.W * CityMap.CELL
    var controls_width := 400.0
    var log_panel := PanelContainer.new()
    log_panel.theme = theme
    log_panel.position = Vector2(10, bottom_y)
    log_panel.custom_minimum_size = Vector2(map_width - controls_width - 10, bottom_height)
    log_panel.size = log_panel.custom_minimum_size
    log_panel.add_theme_stylebox_override("panel", _box(Color("#1e222a"), 8))
    add_child(log_panel)
    _log = RichTextLabel.new()
    _log.bbcode_enabled = true
    _log.scroll_following = true
    _log.add_theme_font_size_override("normal_font_size", 13)
    _log.add_theme_font_size_override("bold_font_size", 13)
    log_panel.add_child(_log)

    # симуляція (праворуч від журналу)
    var controls_panel := PanelContainer.new()
    controls_panel.theme = theme
    controls_panel.position = Vector2(10 + map_width - controls_width, bottom_y)
    controls_panel.custom_minimum_size = Vector2(controls_width, bottom_height)
    controls_panel.add_theme_stylebox_override("panel", _box(Color("#1e222a"), 8))
    add_child(controls_panel)
    var controls := VBoxContainer.new()
    controls.add_theme_constant_override("separation", 3)
    controls_panel.add_child(controls)
    var speed_row := HBoxContainer.new()
    controls.add_child(speed_row)
    _label(speed_row, "Швидкість:")
    for speed in [0, 1, 2, 4, 8]:
        var speed_button := _button(speed_row, "Пауза" if speed == 0 else "x%d" % speed, func() -> void:
            if speed == 0:
                toggle_pause()
            else:
                _set_speed(speed))
        speed_button.toggle_mode = true
        speed_button.button_pressed = speed == 1
        speed_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        speed_button.set_meta("speed", speed)
        _speed_buttons.append(speed_button)

    var cb_row := HBoxContainer.new()
    controls.add_child(cb_row)
    var traffic_cb := CheckBox.new()
    traffic_cb.text = "Трафік"
    traffic_cb.button_pressed = true
    traffic_cb.focus_mode = Control.FOCUS_NONE
    traffic_cb.toggled.connect(func(on: bool) -> void:
        if on:
            traffic.respawn()
        else:
            traffic.clear())
    cb_row.add_child(traffic_cb)

    var rw_cb := CheckBox.new()
    rw_cb.text = "Ремонти"
    rw_cb.button_pressed = true
    rw_cb.focus_mode = Control.FOCUS_NONE
    rw_cb.toggled.connect(func(on: bool) -> void: map.random_roadworks = on)
    cb_row.add_child(rw_cb)

    var tl_cb := CheckBox.new()
    tl_cb.text = "Світлофори"
    tl_cb.button_pressed = true
    tl_cb.focus_mode = Control.FOCUS_NONE
    tl_cb.toggled.connect(func(on: bool) -> void: map.traffic_lights = on)
    cb_row.add_child(tl_cb)

    var city_row := HBoxContainer.new()
    controls.add_child(city_row)
    _restart_btn = _button(city_row, "Перезапуск", request_restart)
    _restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _restart_btn.tooltip_text = "Почати сесію заново (гроші й гараж збережуться). Під час рейсу недоступно."
    _button(city_row, "Довідка (H)", show_welcome).size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _view_btn = _button(city_row, "2D (V)", func() -> void: main.toggle_view())
    _view_btn.tooltip_text = "Перемкнути вигляд міста: 3D або плоска 2D-карта (клавіша V)"


## Main повідомляє, який вигляд увімкнено: кнопка пропонує інший.
func view_changed(is_3d: bool) -> void:
    if _view_btn != null:
        _view_btn.text = "2D (V)" if is_3d else "3D (V)"


func _build_house_picker(theme: Theme) -> void:
    _pick_menu = PopupMenu.new()
    _pick_menu.theme = theme
    add_child(_pick_menu)
    _pick_menu.id_pressed.connect(func(id: int) -> void:
        if id >= 0 and id < _pick_list.size():
            _on_house_clicked(_pick_list[id], _pick_mode))


func _build_modal(theme: Theme) -> void:
    _modal = ColorRect.new()
    (_modal as ColorRect).color = Color(0, 0, 0, 0.55)
    _modal.position = Vector2.ZERO
    _modal.size = Vector2(1600, 900)
    _modal.mouse_filter = Control.MOUSE_FILTER_STOP
    _modal.theme = theme
    _modal.visible = false
    add_child(_modal)
    var center := CenterContainer.new()
    center.size = _modal.size
    _modal.add_child(center)
    var panel := PanelContainer.new()
    var style := _box(Color("#1e222a"), 24, 12)
    style.border_color = ACCENT
    style.set_border_width_all(2)
    panel.add_theme_stylebox_override("panel", style)
    center.add_child(panel)
    var v := VBoxContainer.new()
    v.add_theme_constant_override("separation", 16)
    panel.add_child(v)
    _modal_text = RichTextLabel.new()
    _modal_text.bbcode_enabled = true
    _modal_text.fit_content = true
    _modal_text.custom_minimum_size = Vector2(620, 0)
    _modal_text.add_theme_font_size_override("normal_font_size", 16)
    _modal_text.add_theme_font_size_override("bold_font_size", 16)
    v.add_child(_modal_text)
    var brow := HBoxContainer.new()
    brow.alignment = BoxContainer.ALIGNMENT_CENTER
    brow.add_theme_constant_override("separation", 16)
    v.add_child(brow)
    _modal_btn = _button(brow, "OK", _on_modal_ok)
    _modal_btn.custom_minimum_size = Vector2(200, 42)
    _modal_btn.add_theme_font_size_override("font_size", 16)
    _style_button(_modal_btn, BRAND)
    _modal_cancel = _button(brow, "Скасувати", _close_modal)
    _modal_cancel.custom_minimum_size = Vector2(200, 42)
    _modal_cancel.add_theme_font_size_override("font_size", 16)
    _modal_cancel.visible = false


func _build_garage(theme: Theme) -> void:
    _garage = ColorRect.new()
    (_garage as ColorRect).color = Color(0, 0, 0, 0.6)
    _garage.size = Vector2(1600, 900)
    _garage.mouse_filter = Control.MOUSE_FILTER_STOP
    _garage.theme = theme
    _garage.visible = false
    add_child(_garage)
    var center := CenterContainer.new()
    center.size = _garage.size
    _garage.add_child(center)
    var panel := PanelContainer.new()
    var style := _box(Color("#1e222a"), 22, 12)
    style.border_color = Color("#ffe066")
    style.set_border_width_all(2)
    panel.add_theme_stylebox_override("panel", style)
    center.add_child(panel)
    var v := VBoxContainer.new()
    v.custom_minimum_size = Vector2(760, 0)
    v.add_theme_constant_override("separation", 6)
    panel.add_child(v)
    _garage_box = VBoxContainer.new()
    _garage_box.add_theme_constant_override("separation", 6)
    v.add_child(_garage_box)
    _garage_msg = _label(v, "", 14)
    _garage_msg.add_theme_color_override("font_color", Color("#ff6b6b"))
    var close := _button(v, "Закрити", close_garage)
    close.custom_minimum_size = Vector2(200, 40)
    close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    _style_button(close, BRAND)


func open_garage() -> void:
    if not robot.is_home():
        _show_msg("Гараж доступний, коли робот на базі")
        return
    _garage_msg.text = ""
    _refresh_garage()
    _garage.visible = true
    _apply_speed()


func close_garage() -> void:
    _garage.visible = false
    _apply_speed()


func _refresh_garage() -> void:
    for c in _garage_box.get_children():
        c.queue_free()
    var head := HBoxContainer.new()
    _garage_box.add_child(head)
    var t := _label(head, "ГАРАЖ", 24)
    t.add_theme_color_override("font_color", Color("#ffe066"))
    t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _label(head, "Гаманець: %d грн" % Garage.money, 18).add_theme_color_override("font_color", Color("#ffe066"))
    var s := Garage.stats()
    var cur := _label(_garage_box, "Зараз: %s · %.0f кг · %d відсіків · %.1f км/год · %s%s" % [
        s["name"], s["capacity"], s["slots"], s["speed"], "заряду на %.1f км" % _range_km(s["drain"]),
        ("" if not (s["thermo"] or s["safe"]) else " · " + " + ".join(_extras(s)))], 13)
    cur.modulate = Color(0.75, 0.9, 1.0)

    _section(_garage_box, "Моделі роботів")
    for id in Garage.MODEL_ORDER:
        var m: Dictionary = Garage.MODELS[id]
        var row := HBoxContainer.new()
        _garage_box.add_child(row)
        var sw := TextureRect.new()
        sw.texture = _swatch(Color(m["color"]))
        sw.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
        row.add_child(sw)
        var info := VBoxContainer.new()
        info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        info.add_theme_constant_override("separation", 0)
        row.add_child(info)
        _label(info, m["name"], 15)
        var extra := " · термобокс + сейф" if m["thermo"] else ""
        var l := _label(info, "%.0f кг · %d відс. · %.1f км/год · заряду на %.1f км%s — %s" % [
            m["capacity"], m["slots"], m["speed"], _range_km(m["drain"]), extra, m["desc"]], 12)
        l.modulate = Color(1, 1, 1, 0.7)
        var b: Button
        if id == Garage.model:
            b = _button(row, "Обрано", func() -> void: pass)
            b.disabled = true
        elif Garage.owned.has(id):
            b = _button(row, "Обрати", func() -> void: _garage_model(id))
        else:
            b = _button(row, "Купити · %d грн" % m["price"], func() -> void: _garage_model(id))
            b.disabled = Garage.money < int(m["price"])
        b.custom_minimum_size = Vector2(170, 34)

    _section(_garage_box, "Покращення (діють на будь-яку модель)")
    for id in Garage.UPGRADE_ORDER:
        var u: Dictionary = Garage.UPGRADES[id]
        var row := HBoxContainer.new()
        _garage_box.add_child(row)
        var lv := Garage.level(id)
        var mx := Garage.max_level(id)
        var dots := ""
        for i in mx:
            dots += "●" if i < lv else "○"
        var name_l := _label(row, "%s  %s" % [u["name"], dots], 15)
        name_l.custom_minimum_size.x = 230
        var d := _label(row, u["desc"], 12)
        d.modulate = Color(1, 1, 1, 0.7)
        d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        var price := Garage.upgrade_price(id)
        var built_in: bool = (id == "thermo" and s["thermo"] and lv == 0) or (id == "safe" and s["safe"] and lv == 0)
        var b: Button
        if price < 0:
            b = _button(row, "Максимум", func() -> void: pass)
            b.disabled = true
        elif built_in:
            b = _button(row, "Є в моделі", func() -> void: pass)
            b.disabled = true
        else:
            b = _button(row, ("Купити" if mx == 1 else "Покращити") + " · %d грн" % price, func() -> void:
                _garage_result(Garage.buy_upgrade(id)))
            b.disabled = Garage.money < price
        b.custom_minimum_size = Vector2(170, 32)

    var hint := _label(_garage_box, "Гроші заробляються доставками: термінові +30%, гаряча їжа вчасно +50%. Прогрес зберігається.", 12)
    hint.modulate = Color(1, 1, 1, 0.55)


func _garage_model(id: String) -> void:
    # сумісність із вантажем перевіряється ДО списання грошей; несумісна модель не обирається
    _garage_result(Garage.buy_or_select_model(id, robot.check_cargo_for))


func _garage_result(err: String) -> void:
    _garage_msg.text = err
    if err == "":
        robot.apply_stats()
        var s := Garage.stats()
        GameLog.add("[color=#ffe066]Гараж:[/color] %s — %.0f кг, %d відсіків, залишок %d грн" % [s["name"], s["capacity"], s["slots"], Garage.money])
    _refresh_garage()


## Швидкість у інтерфейсі: 1 клітинка за секунду симуляції ≈ 1 км/год реального робота.
func _range_km(drain: float) -> float:
    return 100.0 / drain * map.meters_per_cell / 1000.0


func _extras(s: Dictionary) -> Array[String]:
    var e: Array[String] = []
    if s["thermo"]:
        e.append("термобокс")
    if s["safe"]:
        e.append("сейф")
    return e


func _update_product_info() -> void:
    if _product_info == null:
        return
    var p := _hover_product if not _hover_product.is_empty() else selected_product
    if p.is_empty():
        _product_info.text = "Наведіть на товар, щоб побачити деталі."
        _product_info.add_theme_color_override("font_color", MUTED)
        return
    var text := Catalog.describe(p)
    var need := _product_block_reason(p)
    if need != "":
        text += "\nНедоступно: " + need
        _product_info.add_theme_color_override("font_color", Color("#ffb347"))
    else:
        _product_info.add_theme_color_override("font_color", Color("#dfe5ee"))
    _product_info.text = text


## Чому товар зараз не можна взяти (порожньо — можна).
func _product_block_reason(p: Dictionary) -> String:
    var reasons: Array[String] = []
    if p.get("cold", false) and not robot.has_thermo:
        reasons.append("потрібен термобокс (гараж)")
    if p.get("safe", false) and not robot.has_safe:
        reasons.append("потрібен сейф (гараж)")
    if float(p.get("weight", 0.0)) > robot.capacity_kg:
        reasons.append("заважкий для цієї моделі")
    if int(p.get("slots", 1)) > robot.max_slots:
        reasons.append("не влазить у відсіки")
    return ", ".join(reasons)


func _show_modal(bbcode: String, button_text := "OK", on_ok := Callable(), cancel_text := "") -> void:
    _modal_text.text = bbcode
    _modal_btn.text = button_text
    _modal_ok_cb = on_ok
    _modal_cancel.visible = cancel_text != ""
    _modal_cancel.text = cancel_text
    _modal.visible = true
    _apply_speed()   # поки вікно відкрите, симуляція стоїть


func _on_modal_ok() -> void:
    var cb := _modal_ok_cb
    _close_modal()
    if cb.is_valid():
        cb.call()


func _close_modal() -> void:
    _modal.visible = false
    _modal_ok_cb = Callable()
    _apply_speed()


## Помилка (наприклад, не вдалося записати прогрес) — помітне повідомлення в панелі й журналі.
func show_error(msg: String) -> void:
    GameLog.add("[color=#ff6b6b]%s[/color]" % msg)
    _show_msg(msg)
    _msg_time = 10.0


## «Перезапуск»: під час рейсу недоступний; з підготовленими замовленнями — лише після підтвердження.
func request_restart() -> void:
    if not robot.is_home():
        _show_msg("Під час рейсу перезапуск вимкнено — відклич робота на базу")
        return
    if robot.cargo.is_empty():
        main.new_city()
        return
    _show_modal("[font_size=20][b]Почати сесію заново?[/b][/font_size]\n\nПідготовлено замовлень: [b]%d[/b]. Вони й статистика сесії зникнуть.\nГроші та гараж збережуться." % robot.cargo.size(),
        "Перезапустити", func() -> void: main.new_city(), "Скасувати")


## Підготувати деморейс: три замовлення (одне термінове) на різних вулицях.
func prepare_demo() -> String:
    if not robot.is_home():
        return "Робот зараз у рейсі — дочекайся повернення"
    robot.clear_cargo()
    select_house(null)
    var loaded := 0
    var last := ""
    for d in DEMO_ORDERS:
        var h := _house_by_address(d[0])
        var p := _product_by_name(d[1])
        if h == null or p.is_empty():
            last = "У даних немає адреси %s" % d[0]
            continue
        last = robot.add_order(p, h, d[2])
        if last == "":
            loaded += 1
            toggle_house(h)
    if loaded < DEMO_ORDERS.size():
        return "Деморейс підготовлено частково (%d з %d): %s" % [loaded, DEMO_ORDERS.size(), last]
    GameLog.add("[color=#4cc9f0]Деморейс готовий:[/color] 3 замовлення, одне термінове. Пробіл — старт; під час рейсу ПКМ по дорозі на маршруті, щоб побачити об'їзд.")
    return ""


func _house_by_address(addr: String) -> House:
    for h in map.houses:
        if h.address() == addr:
            return h
    return null


func _product_by_name(n: String) -> Dictionary:
    for p in Catalog.products:
        if p["name"] == n:
            return p
    return {}


# дії

## Обрати одну адресу (null — скинути вибір).
func select_house(h: House) -> void:
    selected_houses.clear()
    if h != null:
        selected_houses.append(h)
    map.selected_houses = selected_houses


## Додати адресу до вибору або прибрати її звідти.
func toggle_house(h: House) -> void:
    if selected_houses.has(h):
        selected_houses.erase(h)
    else:
        selected_houses.append(h)
    map.selected_houses = selected_houses


## Під курсором кілька адрес — показуємо список.
func _on_house_ambiguous(list: Array, mode: int) -> void:
    _pick_list = list
    _pick_mode = mode
    _pick_menu.clear()
    _pick_menu.add_separator("Кілька адрес тут — обери:")
    for i in list.size():
        var h: House = list[i]
        _pick_menu.add_item("%s  (%s)" % [h.address(), h.title if h.title != "" else h.kind_label()], i)
    var mp := get_viewport().get_mouse_position()
    _pick_menu.position = Vector2i(get_viewport().get_screen_transform() * mp) + get_window().position
    _pick_menu.reset_size()
    _pick_menu.popup()


func _on_house_clicked(h: House, mode: int) -> void:
    match mode:
        1:
            toggle_house(h)
        2:
            select_house(h)
            _on_load()
        _:
            select_house(h)


## Завантажити обраний товар на всі обрані адреси.
func _on_load() -> void:
    if selected_houses.is_empty():
        _show_msg("Спершу обери адресу (клікни на будинок; Ctrl+клік — кілька адрес)")
        return
    var urgent := _urgent_cb.button_pressed
    var loaded: Array[String] = []
    var err := ""
    for h in selected_houses:
        err = robot.add_order(selected_product, h, urgent)
        if err != "":
            break
        loaded.append(h.address())
    if not loaded.is_empty():
        var tag := " [color=#ff8fab](терміново)[/color]" if urgent else ""
        if loaded.size() == 1:
            GameLog.add("Завантажено%s: %s → %s" % [tag, selected_product["name"], loaded[0]])
        else:
            GameLog.add("Завантажено%s: %s на %d адрес — %s" % [tag, selected_product["name"], loaded.size(), "; ".join(loaded)])
    if err != "":
        if loaded.is_empty():
            _show_msg(err)
        else:
            _show_msg("Завантажено %d з %d адрес. %s" % [loaded.size(), selected_houses.size(), err])


func _on_trip_finished(s: Dictionary) -> void:
    var saved := int(s["naive"]) - int(s["planned"])
    var t := "[font_size=22][color=#4cc9f0][b]Рейс #%d завершено[/b][/color][/font_size]\n\n" % s["trip"]
    if s.get("evacuated", false):
        t += "[color=#ffb347]Робота евакуйовано оператором.[/color]\n\n"
    elif s["recalled"]:
        t += "[color=#ffb347]Робота відкликано оператором.[/color]\n\n"
    t += "Доставлено посилок:  [b][color=#7ee081]%d[/color][/b]\n" % s["delivered"]
    if int(s["returned"]) > 0:
        t += "Повернуто на склад:  [b][color=#ffb347]%d[/color][/b]\n" % s["returned"]
    t += "Час рейсу:  [b]%d с[/b]\n" % int(s["time"])
    var mpc := map.meters_per_cell / 1000.0
    t += "Пройдено:  [b]%.2f км[/b]  (план %.2f км)\n" % [float(s["cells"]) * mpc, int(s["planned"]) * mpc]
    if saved > 0:
        t += "Оптимізація маршруту зекономила:  [b][color=#7ee081]%d м (%d%%)[/color][/b]\n" % [roundi(saved * map.meters_per_cell), roundi(100.0 * saved / maxf(1.0, s["naive"]))]
    t += "Перепланувань у дорозі:  [b]%d[/b]\n" % s["replans"]
    t += "Витрачено заряду:  [b]%.0f%%[/b]\n" % s["battery_used"]
    t += "Зароблено:  [b][color=#ffe066]%d грн[/color][/b]   (у гаманці %d грн — заглянь у гараж)" % [s.get("earned", 0), Garage.money]

    if int(s["delivered"]) > 0:
        var e: Dictionary = Economics.compare(float(s["cells"]), int(s["delivered"]), float(s["battery_used"]))
        _saved_total += float(e["saved"])
        _co2_total += float(e["car_co2"])
        t += "\n\n[color=#4cc9f0][b]Робот проти кур'єра на авто[/b][/color]  [color=#8a93a6](оцінка для %.1f км)[/color]\n" % e["km"]
        t += "[table=3]"
        t += "[cell][color=#8a93a6]        [/color][/cell][cell][b]  Робот  [/b][/cell][cell][b]  Кур'єр  [/b][/cell]"
        t += "[cell]Час[/cell][cell]  %.0f хв[/cell][cell]  %.0f хв[/cell]" % [e["robot_min"], e["car_min"]]
        t += "[cell]Вартість[/cell][cell][color=#7ee081]  %.0f грн[/color][/cell][cell]  %.0f грн[/cell]" % [e["robot_cost"], e["car_cost"]]
        t += "[cell]CO2  [/cell][cell][color=#7ee081]  0 кг[/color][/cell][cell]  %.1f кг[/cell]" % e["car_co2"]
        t += "[/table]\n"
        var ratio: float = float(e["car_cost"]) / maxf(0.01, float(e["robot_cost"]))
        t += "Робот повільніший, але [b][color=#7ee081]у %.0f раз дешевший[/color][/b], не забруднює повітря\nі може працювати цілодобово, а люди займаються складнішою роботою." % ratio
    if main.has_method("is_auto_mode") and main.is_auto_mode():
        return
    _show_modal(t, "Добре")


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
    if not robot.is_home():
        return
    var err := robot.start_trip()
    if err != "":
        _show_msg(err)


func _set_speed(s: int) -> void:
    _speed = s
    _paused = false
    _apply_speed()


func toggle_pause() -> void:
    _paused = not _paused
    _apply_speed()


func _apply_speed() -> void:
    # Engine.time_scale не чіпаємо: швидкість і пауза — це годинник симуляції в main.gd
    main.sim_speed = _speed
    main.sim_paused = _paused
    main.modal_open = _modal.visible or (_garage != null and _garage.visible)
    for b in _speed_buttons:
        var s: int = b.get_meta("speed")
        b.set_pressed_no_signal(s == 0 if _paused else s == _speed)


func _show_msg(t: String) -> void:
    _msg_label.text = t
    _msg_time = 4.0
    if _toast != null:
        _toast.visible = t != ""


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo:
        if _garage.visible:
            if event.keycode in [KEY_ESCAPE, KEY_G]:
                close_garage()
                get_viewport().set_input_as_handled()
            return
        if _modal.visible:
            if event.keycode in [KEY_ENTER, KEY_KP_ENTER] or (event.keycode in [KEY_SPACE, KEY_H] and not _modal_cancel.visible):
                _on_modal_ok()
                get_viewport().set_input_as_handled()
            elif event.keycode == KEY_ESCAPE:
                _close_modal()
                get_viewport().set_input_as_handled()
            return
        match event.keycode:
            KEY_SPACE:
                try_start()
            KEY_P:
                toggle_pause()
            KEY_1:
                _set_speed(1)
            KEY_2:
                _set_speed(2)
            KEY_3:
                _set_speed(4)
            KEY_4:
                _set_speed(8)
            KEY_H, KEY_F1:
                show_welcome()
            KEY_R:
                add_random(5)
            KEY_G:
                open_garage()
            KEY_ESCAPE:
                select_house(null)


# оновлення

func _process(_delta: float) -> void:
    var elapsed := _real_delta()
    _refresh_robot_status()
    _refresh_product_availability()
    _refresh_address_selection()
    var start_block_reason := _refresh_trip_controls()
    _refresh_route_preview(start_block_reason)
    _refresh_statistics()
    _refresh_messages(elapsed)


func _refresh_robot_status() -> void:
    _state_label.text = robot.status + ("   [ПАУЗА]" if _paused else "")
    _state_dot.add_theme_color_override("font_color", _state_color())
    if robot.is_home() and not _cargo_state_ok():
        _refresh_cargo()
    _battery_bar.value = robot.battery
    var fill := _battery_bar.get_theme_stylebox("fill") as StyleBoxFlat
    fill.bg_color = Color("#2a9d8f") if robot.battery > 50 else (Color("#e9a23b") if robot.battery > 20 else Color("#e63946"))
    _weight_bar.max_value = maxf(0.01, robot.capacity_kg)
    _weight_bar.value = robot.load_kg()
    _weight_text.text = "%.1f / %.0f кг" % [robot.load_kg(), robot.capacity_kg]
    _slots_bar.max_value = maxi(1, robot.max_slots)
    _slots_bar.value = robot.slots_used()
    _slots_text.text = "%d / %d" % [robot.slots_used(), robot.max_slots]
    _load_label.text = "Вантаж: %.1f / %.0f кг   ·   відсіки: %d / %d" % [robot.load_kg(), robot.capacity_kg, robot.slots_used(), robot.max_slots]
    _model_label.text = "Модель: %s" % robot.model_name
    _money_label.text = "%d грн" % Garage.money
    _refresh_steps()


func _state_color() -> Color:
    if robot.is_stranded():
        return Color("#ff6b6b")
    if _paused:
        return Color("#ffe066")
    match robot.state:
        Robot.State.AT_BASE:
            return OK_GREEN
        Robot.State.WAITING:
            return Color("#ffd166")
        Robot.State.CHARGING:
            return Color("#9fd3f0")
    return ACCENT


## Кроки 1–2–3: виконаний — зелена галочка, поточний — помаранчевий, решта — сірі.
func _refresh_steps() -> void:
    if _step_badges.size() < 3:
        return
    var home := robot.is_home()
    var done := [
        not selected_houses.is_empty() or not robot.cargo.is_empty(),
        not selected_product.is_empty() and (not robot.cargo.is_empty() or not selected_houses.is_empty()),
        not robot.cargo.is_empty(),
    ]
    var current := -1
    if home:
        for i in 3:
            if not done[i]:
                current = i
                break
        if current == -1:
            current = 2
    for i in 3:
        var badge := _step_badges[i]
        var col := Color("#3a404c")
        var txt := str(i + 1)
        if not home:
            col = Color("#3a404c")
        elif i == current:
            col = BRAND
        elif done[i]:
            col = OK_GREEN.darkened(0.15)
            txt = "✓"
        badge.text = txt
        (badge.get_theme_stylebox("normal") as StyleBoxFlat).bg_color = col
        _step_titles[i].add_theme_color_override("font_color", Color.WHITE if (home and i == current) else Color("#c4cad6"))


func _refresh_product_availability() -> void:
    for button in _product_buttons:
        var product: Dictionary = button.get_meta("product")
        var compatible: bool = (not product["cold"] or robot.has_thermo) and (not product["safe"] or robot.has_safe) \
            and float(product["weight"]) <= robot.capacity_kg and int(product["slots"]) <= robot.max_slots
        button.modulate = Color.WHITE if compatible else Color(1, 1, 1, 0.4)


func _refresh_address_selection() -> void:
    match selected_houses.size():
        0:
            _addr_label.text = "Адресу ще не обрано — клікніть на будинок на карті."
            _addr_label.add_theme_color_override("font_color", MUTED)
        1:
            _addr_label.text = selected_houses[0].address() + "\n" + (selected_houses[0].title if selected_houses[0].title != "" else selected_houses[0].kind_label())
            _addr_label.add_theme_color_override("font_color", Color.WHITE)
        _:
            var names: Array[String] = []
            for i in mini(3, selected_houses.size()):
                names.append(selected_houses[i].address())
            _addr_label.text = "Обрано адрес: %d\n%s%s" % [selected_houses.size(), "; ".join(names), "…" if selected_houses.size() > 3 else ""]
            _addr_label.add_theme_color_override("font_color", Color.WHITE)
    _load_btn.text = "Завантажити на %d адрес  ↓" % selected_houses.size() if selected_houses.size() > 1 else "Завантажити в робота  ↓"
    _load_btn.disabled = not robot.is_home()
    _prep_box.visible = robot.is_home()
    for c in _home_only:
        c.visible = robot.is_home()
    _start_btn.visible = robot.is_home()
    if _step_hints.size() >= 3:
        _step_hints[2].visible = robot.is_home()
    if _step_titles.size() >= 3:
        _step_titles[2].text = "Перевірте вантаж і відправте" if robot.is_home() else "Вантаж у рейсі"
    if _cargo_title != null:
        _cargo_title.text = "У роботі: %d замовл." % robot.cargo.size() if not robot.cargo.is_empty() else "Робот порожній — додайте хоча б одне замовлення"


func _refresh_trip_controls() -> String:
    var start_block_reason := robot.can_start() if robot.is_home() and not robot.cargo.is_empty() else ""
    var empty := robot.is_home() and robot.cargo.is_empty()
    _start_btn.disabled = not robot.is_home() or start_block_reason != "" or empty
    _start_btn.tooltip_text = start_block_reason if start_block_reason != "" else ("Спершу завантажте хоча б одне замовлення" if empty else "Відправити робота розвозити замовлення (Пробіл)")
    _recall_btn.visible = robot.can_recall()
    _restart_btn.disabled = not robot.is_home()
    _update_alert()
    if Garage.error_version != _garage_err_version:
        _garage_err_version = Garage.error_version
        show_error(Garage.last_error)
    return start_block_reason


func _refresh_route_preview(start_block_reason: String) -> void:
    _plan_label.add_theme_color_override("font_color", Color(0.75, 0.9, 1.0))
    if start_block_reason != "":
        _plan_label.text = "Старт неможливий: " + start_block_reason
        _plan_label.add_theme_color_override("font_color", Color("#ff8f8f"))
    elif robot.is_home() and not robot.preview.is_empty():
        var preview := robot.preview
        var kilometers_per_cell := map.meters_per_cell / 1000.0
        var reachable_count: int = preview["doors"].size() - int(preview["unreachable"])
        var description := "План: %d адрес, ~%.1f км (без оптимізації %.1f км), ~%d с. Потрібно ~%.0f%% заряду." % [
            reachable_count, int(preview["length"]) * kilometers_per_cell, int(preview["naive"]) * kilometers_per_cell, int(preview["eta"]), robot.energy_needed()]
        if robot.battery < float(preview["first_need"]):
            description += " Зараз заряду мало (%.0f%%): перед виїздом робот дозарядиться до ~%.0f%%." % [robot.battery, preview["first_need"]]
        elif not robot.enough_for_whole_trip():
            description += " Робот підзарядиться посеред рейсу."
        if int(preview["unreachable"]) > 0:
            description += " Відрізано перешкодами: %d (спробує після інших)." % preview["unreachable"]
        if not (preview["out_of_range"] as Dictionary).is_empty():
            description += " Поза запасом ходу: %d (залишаться на складі)." % (preview["out_of_range"] as Dictionary).size()
        _plan_label.text = description
    elif not robot.is_home():
        _plan_label.text = "Рейс триває. Залишилось адрес: %d" % (robot.stops.size() + (0 if robot.going_home else 1))
    elif robot.is_home() and robot.cargo.is_empty():
        _plan_label.text = "Щоб відправити робота, завантажте хоча б одне замовлення (кроки 1–2)."
        _plan_label.add_theme_color_override("font_color", MUTED)
    else:
        _plan_label.text = ""


func _refresh_statistics() -> void:
    var average_time := robot.delivery_time_sum / robot.delivered_total if robot.delivered_total > 0 else 0.0
    var savings := "\nЕкономія проти кур'єра на авто: %.0f грн, CO2: %.1f кг" % [_saved_total, _co2_total] if _saved_total > 0.0 else ""
    _stats_label.text = "Зароблено всього: %d грн\n" % Garage.earned_total + "Рейсів: %d   Доставлено: %d   Не вдалося: %d\nСередній час доставки: %.0f с   Пройдено: %.1f км\nПерепланувань: %d   Світлофорів: %d   Підзарядок: %d" % [
        robot.trips, robot.delivered_total, robot.failed_total, average_time, robot.cells_total * map.meters_per_cell / 1000.0, robot.replans, robot.red_stops, robot.charge_stops] + savings


func _refresh_messages(elapsed: float) -> void:
    if _msg_time > 0.0:
        _msg_time -= elapsed
        if _msg_time <= 0.0:
            _msg_label.text = ""
            if _toast != null:
                _toast.visible = false

    if _log_version != GameLog.version:
        _log_version = GameLog.version
        _log.text = "\n".join(GameLog.lines)


## Реальний час між кадрами (не залежить від паузи та прискорення).
func _real_delta() -> float:
    var now := Time.get_ticks_msec()
    var d := 0.0 if _last_ticks == 0 else (now - _last_ticks) / 1000.0
    _last_ticks = now
    return d

## Підпис стану списку вантажу: якщо план змінився (ремонти), список треба перемалювати.
func _cargo_state_ok() -> bool:
    return _cargo_sig == _cargo_signature()


func _cargo_signature() -> String:
    return str(robot.cargo.size()) + str(robot.preview.get("door_state", {})) + str(robot.preview.get("out_of_range", {}))


func _update_alert() -> void:
    _alert.visible = robot.is_stranded()
    if not _alert.visible:
        return
    if robot.state == Robot.State.NO_ROUTE_HOME:
        _alert_label.text = "%s\nРобот сам продовжить повернення, щойно дорогу відкриють." % robot.status
        _alert_show.visible = not robot.blockers.is_empty()
        _alert_clear.visible = not robot.blockers.is_empty()
    else:
        _alert_label.text = robot.status
        _alert_show.visible = false
        _alert_clear.visible = false
    _alert_evac.visible = true


func _refresh_cargo() -> void:
    _cargo_sig = _cargo_signature()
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
        var text := "%s%s → %s" % ["[!] " if o.urgent else "", o.product_name(), o.house.address()]
        var col := Color("#ffc2d1") if o.urgent else Color.WHITE
        match o.status:
            Order.Status.DELIVERED:
                text += "  ✓ %d с" % int(o.delivered_at)
                col = Color("#7ee081")
            Order.Status.FAILED:
                text += "  (%s)" % (o.note if o.note != "" else "не вдалося")
                col = Color("#ff6b6b")
            _:
                if robot.is_home() and not robot.preview.is_empty():
                    match str((robot.preview["door_state"] as Dictionary).get(o.house.door, "ok")):
                        "cut":
                            text += "  (відрізано)"
                            col = Color("#ffb347")
                        "range":
                            text += "  (поза запасом ходу ~%.0f%%)" % float(robot.preview["out_of_range"][o.house.door])
                            col = Color("#ff6b6b")
        var l := _label(row, text, 13)
        l.add_theme_color_override("font_color", col)
        l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        l.clip_text = true
        if robot.is_home():
            var del := _button(row, "x", func() -> void: robot.remove_order(o))
            del.custom_minimum_size = Vector2(22, 18)
            del.add_theme_font_size_override("font_size", 11)
            del.add_theme_stylebox_override("normal", _box(Color("#2b303a"), 0, 4))
            del.add_theme_stylebox_override("hover", _box(Color("#3a3f4a"), 0, 4))
            del.tooltip_text = "Прибрати замовлення"


# допоміжне

func _label(parent: Node, text: String, size := 14) -> Label:
    var l := Label.new()
    l.text = text
    l.add_theme_font_size_override("font_size", size)
    if parent != null:
        parent.add_child(l)
    return l


func _section(parent: Node, text: String) -> void:
    var sep := HSeparator.new()
    parent.add_child(sep)
    var l := _label(parent, text.to_upper(), 12)
    l.add_theme_color_override("font_color", ACCENT)


## Заголовок кроку: кружечок з номером (або ✓), назва і коротка підказка.
func _step(parent: Node, n: int, title: String, hint: String) -> void:
    var spacer := Control.new()
    spacer.custom_minimum_size.y = 4
    parent.add_child(spacer)
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 8)
    parent.add_child(row)
    var badge := Label.new()
    badge.text = str(n)
    badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    badge.custom_minimum_size = Vector2(24, 24)
    badge.add_theme_font_size_override("font_size", 14)
    badge.add_theme_stylebox_override("normal", _box(Color("#3a404c"), 0, 12))
    row.add_child(badge)
    var t := _label(row, title, 16)
    t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _step_badges.append(badge)
    _step_titles.append(t)
    var h := _label(parent, hint, 12)
    h.add_theme_color_override("font_color", MUTED)
    h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _step_hints.append(h)


## Розгортний розділ: кнопка-заголовок ховає й показує вміст.
func _collapsible(parent: Node, title: String, body: Control, open: bool) -> void:
    parent.add_child(HSeparator.new())
    var head := Button.new()
    head.flat = true
    head.focus_mode = Control.FOCUS_NONE
    head.alignment = HORIZONTAL_ALIGNMENT_LEFT
    head.add_theme_font_size_override("font_size", 13)
    head.add_theme_color_override("font_color", ACCENT)
    head.add_theme_color_override("font_hover_color", ACCENT.lightened(0.3))
    parent.add_child(head)
    parent.add_child(body)
    body.visible = open
    var sync := func() -> void:
        head.text = ("−  " if body.visible else "+  ") + title.to_upper()
    sync.call()
    head.pressed.connect(func() -> void:
        body.visible = not body.visible
        sync.call())


## Смужка-індикатор з підписом зліва.
func _meter(parent: Node, caption: String, col: Color, height := 14) -> ProgressBar:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 8)
    parent.add_child(row)
    var c := _label(row, caption, 13)
    c.custom_minimum_size.x = 62
    c.add_theme_color_override("font_color", MUTED)
    var bar := ProgressBar.new()
    bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    bar.custom_minimum_size.y = height
    bar.show_percentage = false
    bar.add_theme_stylebox_override("background", _box(Color("#323844"), 0, 5))
    bar.add_theme_stylebox_override("fill", _box(col, 0, 5))
    bar.add_theme_font_size_override("font_size", 12)
    row.add_child(bar)
    return bar


func _meter_with_text(parent: Node, caption: String, col: Color) -> Array:
    var bar := _meter(parent, caption, col)
    var t := _label(bar.get_parent(), "", 13)
    t.custom_minimum_size.x = 96
    t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    return [bar, t]


## Повідомлення поверх карти: помітне, зникає саме.
func _build_toast(theme: Theme) -> void:
    _toast = PanelContainer.new()
    _toast.theme = theme
    var style := _box(Color("#3b1d22"), 12, 10)
    style.border_color = Color("#ff6b6b")
    style.set_border_width_all(2)
    style.shadow_color = Color(0, 0, 0, 0.4)
    style.shadow_size = 8
    _toast.add_theme_stylebox_override("panel", style)
    _toast.position = Vector2(main.MAP_SCREEN.position.x + main.MAP_SCREEN.size.x * 0.5 - 300, 24)
    _toast.custom_minimum_size = Vector2(600, 0)
    _toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _toast.visible = false
    add_child(_toast)
    _msg_label = _label(_toast, "", 16)
    _msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _msg_label.add_theme_color_override("font_color", Color("#ffd6d6"))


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
    s.anti_aliasing = true
    return s


## Кнопка з власним кольором: звичайна, під курсором, натиснута, неактивна.
func _style_button(b: Button, col: Color) -> void:
    var normal := _box(col, 6, 8)
    normal.content_margin_left = 12
    normal.content_margin_right = 12
    var hover := normal.duplicate() as StyleBoxFlat
    hover.bg_color = col.lightened(0.12)
    var pressed := normal.duplicate() as StyleBoxFlat
    pressed.bg_color = col.darkened(0.2)
    var disabled := normal.duplicate() as StyleBoxFlat
    disabled.bg_color = Color("#343a45")
    b.add_theme_stylebox_override("normal", normal)
    b.add_theme_stylebox_override("hover", hover)
    b.add_theme_stylebox_override("pressed", pressed)
    b.add_theme_stylebox_override("hover_pressed", pressed)
    b.add_theme_stylebox_override("disabled", disabled)
    b.add_theme_color_override("font_color", Color.WHITE)
    b.add_theme_color_override("font_hover_color", Color.WHITE)
    b.add_theme_color_override("font_pressed_color", Color.WHITE)
    b.add_theme_color_override("font_disabled_color", Color("#7d8593"))


## Спільна тема: акуратні кнопки, прапорці, підказки й смуги прокрутки.
func _make_theme() -> Theme:
    var t := Theme.new()
    t.default_font_size = 14
    var normal := _box(Color("#2c323d"), 6, 7)
    normal.content_margin_left = 10
    normal.content_margin_right = 10
    var hover := normal.duplicate() as StyleBoxFlat
    hover.bg_color = Color("#3a4250")
    var pressed := normal.duplicate() as StyleBoxFlat
    pressed.bg_color = BRAND.darkened(0.25)
    pressed.border_color = BRAND
    pressed.set_border_width_all(1)
    var disabled := normal.duplicate() as StyleBoxFlat
    disabled.bg_color = Color("#23272f")
    t.set_stylebox("normal", "Button", normal)
    t.set_stylebox("hover", "Button", hover)
    t.set_stylebox("pressed", "Button", pressed)
    t.set_stylebox("hover_pressed", "Button", pressed)
    t.set_stylebox("disabled", "Button", disabled)
    t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
    t.set_color("font_color", "Button", Color("#e6ebf2"))
    t.set_color("font_hover_color", "Button", Color.WHITE)
    t.set_color("font_pressed_color", "Button", Color.WHITE)
    t.set_color("font_hover_pressed_color", "Button", Color.WHITE)
    t.set_color("font_disabled_color", "Button", Color("#6c7480"))
    t.set_color("font_color", "Label", Color("#e6ebf2"))
    # прапорці — без фону кнопки, лише галочка й текст
    var cb_box := _box(Color(0, 0, 0, 0), 4, 6)
    var cb_hover := _box(Color(1, 1, 1, 0.06), 4, 6)
    for st in ["normal", "pressed", "disabled"]:
        t.set_stylebox(st, "CheckBox", cb_box)
    t.set_stylebox("hover", "CheckBox", cb_hover)
    t.set_stylebox("hover_pressed", "CheckBox", cb_hover)
    t.set_color("font_pressed_color", "CheckBox", Color("#e6ebf2"))
    t.set_color("font_hover_pressed_color", "CheckBox", Color.WHITE)
    var tip := _box(Color("#11141a"), 8, 6)
    tip.border_color = Color("#3a4250")
    tip.set_border_width_all(1)
    t.set_stylebox("panel", "TooltipPanel", tip)
    t.set_color("font_color", "TooltipLabel", Color("#e6ebf2"))
    t.set_font_size("font_size", "TooltipLabel", 13)
    var grab := _box(Color("#4a5262"), 0, 4)
    var grab_hi := _box(Color("#5d6678"), 0, 4)
    var track := _box(Color("#20242c"), 0, 4)
    for sb in ["VScrollBar", "HScrollBar"]:
        t.set_stylebox("scroll", sb, track)
        t.set_stylebox("grabber", sb, grab)
        t.set_stylebox("grabber_highlight", sb, grab_hi)
        t.set_stylebox("grabber_pressed", sb, grab_hi)
    var sep := StyleBoxLine.new()
    sep.color = Color("#2f3540")
    sep.thickness = 1
    t.set_stylebox("separator", "HSeparator", sep)
    t.set_constant("separation", "HSeparator", 10)
    return t


func _swatch(col: Color) -> ImageTexture:
    var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
    img.fill(col)
    return ImageTexture.create_from_image(img)
