extends Control
## Home screen: title, visible diorama behind, focus setup (duration + species) and bottom navigation.
## Contains no business logic; emits requests to the app shell / controller bridge.

signal start_requested(duration_minutes: int, species_id: String)
signal selection_changed(duration_minutes: int, species_id: String)
signal navigate_requested(section: String)
signal update_requested()

const UiStyle = preload("res://src/presentation/ui_style.gd")
const TreePreview3D = preload("res://src/presentation/tree_preview_3d.gd")
const SafeArea = preload("res://src/presentation/safe_area.gd")

var durations: Array = []
var species_ids: Array[String] = []

var selected_minutes := 25
var selected_species := "pine"

var _title: Label
var _subtitle: Label
var _forest_badge: Label
var _update_banner: Button
var _update_version := ""
var _panel: PanelContainer
var _panel_host: MarginContainer
var _duration_row: HBoxContainer
var _duration_buttons: Dictionary = {}
var _rest_hint: Label
var _species_name: Label
var _species_row: HBoxContainer
var _species_cards: Dictionary = {}
var _species_scroll: ScrollContainer
var _start_button: Button
var _status_label: Label
var _built := false


func _ready() -> void:
	_build()
	resized.connect(_apply_safe_area)
	_apply_safe_area()


func _build() -> void:
	if _built:
		return
	_built = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_title = UiStyle.make_label("Living Forest", 42, UiStyle.TEXT, "Title")
	_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.add_theme_color_override("font_outline_color", Color(0.03, 0.07, 0.05, 0.75))
	_title.add_theme_constant_override("outline_size", 8)
	add_child(_title)

	_subtitle = UiStyle.make_label("Твой лес концентрации", 24, UiStyle.TEXT, "Subtitle")
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_OFF
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_subtitle.add_theme_color_override("font_outline_color", Color(0.03, 0.07, 0.05, 0.8))
	_subtitle.add_theme_constant_override("outline_size", 6)
	add_child(_subtitle)

	_forest_badge = UiStyle.make_label("Демо-участок", 24, UiStyle.TEXT_MUTED, "ForestBadge")
	_forest_badge.autowrap_mode = TextServer.AUTOWRAP_OFF
	_forest_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_forest_badge.add_theme_color_override("font_outline_color", Color(0.03, 0.07, 0.05, 0.8))
	_forest_badge.add_theme_constant_override("outline_size", 6)
	add_child(_forest_badge)

	_update_banner = UiStyle.make_button("Обновить", "primary", "UpdateBanner", 64)
	_update_banner.visible = false
	_update_banner.add_theme_font_size_override("font_size", 24)
	_update_banner.pressed.connect(func() -> void: update_requested.emit())
	add_child(_update_banner)

	_panel_host = MarginContainer.new()
	_panel_host.name = "PanelHost"
	_panel_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_panel_host)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_host.add_child(column)

	var spacer := Control.new()
	spacer.name = "DioramaSpacer"
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)

	_panel = PanelContainer.new()
	_panel.name = "FocusSetupPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", UiStyle.panel_style(Color(UiStyle.PANEL, 0.96), UiStyle.PANEL_BORDER, 28, 10))
	column.add_child(_panel)

	var content := VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 4)
	_panel.add_child(content)

	# Duration header
	var duration_header := HBoxContainer.new()
	duration_header.name = "DurationHeader"
	content.add_child(duration_header)
	var duration_title := UiStyle.make_label("Длительность", 24, UiStyle.TEXT_MUTED)
	duration_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	duration_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	duration_header.add_child(duration_title)
	_rest_hint = UiStyle.make_label("", 24, UiStyle.TEXT_MUTED, "RestHint")
	_rest_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	duration_header.add_child(_rest_hint)

	_duration_row = HBoxContainer.new()
	_duration_row.name = "DurationRow"
	_duration_row.add_theme_constant_override("separation", 10)
	content.add_child(_duration_row)
	_build_duration_buttons()

	# Species selection header is folded into the duration/rest row to keep the diorama large.
	_species_name = null
	_species_scroll = ScrollContainer.new()
	_species_scroll.name = "SpeciesScroll"
	_species_scroll.custom_minimum_size = Vector2(0, 116)
	_species_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_species_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_species_scroll.follow_focus = true
	content.add_child(_species_scroll)

	_species_row = HBoxContainer.new()
	_species_row.name = "SpeciesRow"
	_species_row.add_theme_constant_override("separation", 10)
	_species_scroll.add_child(_species_row)
	_build_species_cards()

	_start_button = UiStyle.make_button("Начать фокус", "primary", "StartButton", 112)
	_start_button.add_theme_font_size_override("font_size", 36)
	_start_button.pressed.connect(_on_start_pressed)
	content.add_child(_start_button)

	_status_label = UiStyle.make_label("", 24, UiStyle.ACCENT, "StatusLabel")
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.visible = false
	content.add_child(_status_label)

	var nav := HBoxContainer.new()
	nav.name = "BottomNav"
	nav.add_theme_constant_override("separation", 10)
	content.add_child(nav)
	nav.add_child(_make_nav_button("Лес", "forest", "NavForest"))
	nav.add_child(_make_nav_button("Статистика", "statistics", "NavStatistics"))
	nav.add_child(_make_nav_button("Настройки", "settings", "NavSettings"))

	_refresh_selection()


func _build_duration_buttons() -> void:
	for child in _duration_row.get_children():
		_duration_row.remove_child(child)
		child.queue_free()
	_duration_buttons.clear()
	for entry in durations:
		var minutes: int = int(entry.get("focus_minutes", entry.get("minutes", 25)))
		var is_test: bool = bool(entry.get("test", false))
		var button := Button.new()
		button.name = "Duration1Test" if is_test else "Duration%d" % minutes
		button.text = "1 мин · тест" if is_test else "%d мин" % minutes
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiStyle.style_button(button, "secondary", UiStyle.TOUCH_MIN)
		button.add_theme_font_size_override("font_size", _duration_font_size(is_test))
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			var style := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			if style != null:
				style.content_margin_left = 4 if is_test else 8
				style.content_margin_right = 4 if is_test else 8
				button.add_theme_stylebox_override(state, style)
		button.pressed.connect(_on_duration_pressed.bind(minutes))
		_duration_row.add_child(button)
		_duration_buttons[minutes] = button


func _build_species_cards() -> void:
	for child in _species_row.get_children():
		_species_row.remove_child(child)
		child.queue_free()
	_species_cards.clear()
	for id in species_ids:
		var card := Button.new()
		card.name = "Species_%s" % id
		card.custom_minimum_size = Vector2(146, 96)
		card.focus_mode = Control.FOCUS_ALL
		card.pressed.connect(_on_species_pressed.bind(id))
		_species_row.add_child(card)

		var preview: Control = TreePreview3D.new()
		preview.name = "Preview"
		preview.custom_minimum_size = Vector2(0, 0)
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview.set_anchors_preset(Control.PRESET_FULL_RECT)
		preview.offset_left = 14
		preview.offset_right = -14
		preview.offset_top = 2
		preview.offset_bottom = -30
		card.add_child(preview)
		preview.set("species_id", id)
		preview.set("growth", 1.0)
		preview.set("tree_scale", 1.0)

		var label := UiStyle.make_label(_species_name_for(id), 22, UiStyle.TEXT, "Name")
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		label.offset_left = 4
		label.offset_right = -4
		label.offset_top = -32
		label.offset_bottom = 0
		card.add_child(label)
		_species_cards[id] = card


func _make_nav_button(text_value: String, section: String, node_name: String) -> Button:
	var button := UiStyle.make_button(text_value, "ghost", node_name, UiStyle.TOUCH_MIN)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 27)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if style != null:
			style.content_margin_left = 8
			style.content_margin_right = 8
			button.add_theme_stylebox_override(state, style)
	button.pressed.connect(func() -> void: navigate_requested.emit(section))
	return button


func set_selection(minutes: int, species_id: String) -> void:
	selected_minutes = minutes
	if species_id != "":
		selected_species = species_id
	_refresh_selection()


func show_status(message: String) -> void:
	if message == "":
		_status_label.visible = false
		return
	_status_label.text = message
	_status_label.visible = true


func set_start_enabled(enabled: bool) -> void:
	_start_button.disabled = not enabled


func _refresh_selection() -> void:
	if not _built:
		return
	for minutes in _duration_buttons.keys():
		var button: Button = _duration_buttons[minutes]
		var is_test: bool = _is_test_duration(minutes)
		var is_selected: bool = minutes == selected_minutes
		UiStyle.style_button(button, "primary" if is_selected else "secondary", UiStyle.TOUCH_MIN)
		button.add_theme_font_size_override("font_size", _duration_font_size(is_test))
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			var style := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			if style != null:
				style.content_margin_left = 4 if is_test else 8
				style.content_margin_right = 4 if is_test else 8
				button.add_theme_stylebox_override(state, style)
		if is_selected:
			for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
				button.add_theme_color_override(color_name, UiStyle.CTA_TEXT)
	_rest_hint.text = "%s · отдых %d мин" % [_species_name_for(selected_species), _rest_minutes_for(selected_minutes)]

	for id in _species_cards.keys():
		var card: Button = _species_cards[id]
		var chosen: bool = id == selected_species
		var normal_bg := UiStyle.CARD_SELECTED if chosen else UiStyle.CARD
		var border := UiStyle.SELECTED_BORDER if chosen else UiStyle.CARD_BORDER
		card.add_theme_stylebox_override("normal", UiStyle.flat_style(normal_bg, border, 24, 3 if chosen else 2, 0, 0))
		card.add_theme_stylebox_override("hover", UiStyle.flat_style(normal_bg.lightened(0.05), UiStyle.SELECTED_BORDER, 24, 2, 0, 0))
		card.add_theme_stylebox_override("pressed", UiStyle.flat_style(normal_bg, UiStyle.SELECTED_BORDER, 24, 3, 0, 0))
		card.add_theme_stylebox_override("focus", UiStyle.flat_style(Color(0, 0, 0, 0), UiStyle.SELECTED_BORDER, 24, 3, 0, 0))
	if _species_name != null:
		_species_name.text = _species_name_for(selected_species)
	if _status_label.visible and _status_label.text.begins_with("Не удалось"):
		show_status("")
	call_deferred("_ensure_selected_visible")


func _ensure_selected_visible() -> void:
	if _species_scroll == null or not is_instance_valid(_species_scroll):
		return
	var card: Control = _species_cards.get(selected_species)
	if card != null and is_instance_valid(card):
		_species_scroll.ensure_control_visible(card)


func _is_test_duration(minutes: int) -> bool:
	for entry in durations:
		if int(entry.get("focus_minutes", entry.get("minutes", 0))) == minutes:
			return bool(entry.get("test", false))
	return false


static func _duration_font_size(is_test: bool) -> int:
	return 20 if is_test else 26


func _rest_minutes_for(minutes: int) -> int:
	for entry in durations:
		if int(entry.get("focus_minutes", entry.get("minutes", 0))) == minutes:
			return int(entry.get("rest_minutes", 5))
	return 5


func _species_name_for(id: String) -> String:
	return str(FocusSession.SPECIES_LABELS.get(id, UIFmt.species_name(id)))


func _on_duration_pressed(minutes: int) -> void:
	if minutes == selected_minutes:
		return
	selected_minutes = minutes
	_refresh_selection()
	selection_changed.emit(selected_minutes, selected_species)


func _on_species_pressed(id: String) -> void:
	if id == selected_species:
		return
	selected_species = id
	_refresh_selection()
	selection_changed.emit(selected_minutes, selected_species)


func _on_start_pressed() -> void:
	start_requested.emit(selected_minutes, selected_species)


func _apply_safe_area() -> void:
	if not _built:
		return
	var viewport_size := get_viewport_rect().size
	var insets := SafeArea.margins(viewport_size)
	var left := 24.0 + float(insets["left"])
	var right := 24.0 + float(insets["right"])
	var top := 10.0 + float(insets["top"])
	var bottom := 10.0 + float(insets["bottom"])

	_title.position = Vector2(left, top)
	_title.size = Vector2(viewport_size.x - left - right, 54.0)
	_subtitle.position = Vector2(left, top + 44.0)
	_subtitle.size = Vector2(viewport_size.x - left - right, 34.0)
	_forest_badge.position = Vector2(left, top + 44.0)
	_forest_badge.size = Vector2(viewport_size.x - left - right, 34.0)
	if _update_banner != null:
		var banner_w := 232.0
		_update_banner.position = Vector2(viewport_size.x - right - banner_w, top + 84.0)
		_update_banner.size = Vector2(banner_w, 64.0)

	_panel_host.add_theme_constant_override("margin_left", 12)
	_panel_host.add_theme_constant_override("margin_right", 12)
	_panel_host.add_theme_constant_override("margin_top", 0)
	_panel_host.add_theme_constant_override("margin_bottom", bottom)


## Effective screen region available for the 3D diorama above the setup panel.
func get_diorama_rect() -> Rect2:
	if not _built:
		return Rect2()
	var viewport_size := get_viewport_rect().size
	var insets := SafeArea.margins(viewport_size)
	var top := _subtitle.position.y + 28.0
	var panel_top := viewport_size.y * 0.62
	if _panel != null:
		var rect := _panel.get_global_rect()
		if rect.size.y > 10.0 and rect.position.y > top + 80.0:
			panel_top = rect.position.y - 6.0
	return Rect2(0.0, top, viewport_size.x, maxf(140.0, panel_top - top))


func set_update_available(version: String) -> void:
	if not _built:
		return
	_update_version = version
	if version == "":
		_update_banner.visible = false
		return
	_update_banner.text = "Обновить · v%s" % version
	_update_banner.visible = true
	_apply_safe_area()


func set_forest_badge(showcase: bool, tree_count: int) -> void:
	if not _built:
		return
	if showcase:
		_forest_badge.text = "Демо-участок"
		_forest_badge.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	else:
		_forest_badge.text = "Ваш лес · %d" % tree_count
		_forest_badge.add_theme_color_override("font_color", UiStyle.ACCENT)
