extends Control
## Minimal screen for "Мой лес" (transparent overlay over the 3D diorama, fixed camera, no controls)
## and stub panels for later sections (statistics, settings).

signal back_requested

const UiStyle = preload("res://src/presentation/ui_style.gd")
const SafeArea = preload("res://src/presentation/safe_area.gd")

const FOREST_HINT := "Наблюдение · фиксированный ракурс"

var _section := ""
var _section_title: Label
var _section_body: Label
var _badge: Label
var _hint: Label
var _overlay: ColorRect
var _panel: PanelContainer
var _column: VBoxContainer
var _spacer: Control
var _back_button: Button
var _safe_margin: MarginContainer
var _built := false


func _ready() -> void:
	_build()
	resized.connect(_apply_safe_area)
	_apply_safe_area()


func _build() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_overlay = ColorRect.new()
	_overlay.name = "Overlay"
	_overlay.color = Color(0.031, 0.075, 0.055, 0.94)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	_safe_margin = MarginContainer.new()
	_safe_margin.name = "SafeMargin"
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_safe_margin)

	_column = VBoxContainer.new()
	_column.name = "Column"
	_column.add_theme_constant_override("separation", 8)
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_margin.add_child(_column)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(header)

	_section_title = UiStyle.make_label("", 42, UiStyle.TEXT, "SectionTitle")
	_section_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_section_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_section_title.add_theme_color_override("font_outline_color", Color(0.03, 0.07, 0.05, 0.8))
	_section_title.add_theme_constant_override("outline_size", 8)
	header.add_child(_section_title)

	_badge = UiStyle.make_label("Демо-участок", 24, UiStyle.TEXT_MUTED, "ForestBadge")
	_badge.autowrap_mode = TextServer.AUTOWRAP_OFF
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_badge.add_theme_color_override("font_outline_color", Color(0.03, 0.07, 0.05, 0.8))
	_badge.add_theme_constant_override("outline_size", 6)
	header.add_child(_badge)

	_panel = PanelContainer.new()
	_panel.name = "StubPanel"
	_panel.add_theme_stylebox_override("panel", UiStyle.panel_style(UiStyle.PANEL, UiStyle.PANEL_BORDER, 32, 26))
	_column.add_child(_panel)

	_section_body = UiStyle.make_label("", 30, UiStyle.TEXT_MUTED, "SectionBody")
	_panel.add_child(_section_body)

	_spacer = Control.new()
	_spacer.name = "Spacer"
	_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_spacer)

	_hint = UiStyle.make_label(FOREST_HINT, 24, UiStyle.TEXT_MUTED, "ForestHint")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_outline_color", Color(0.03, 0.07, 0.05, 0.8))
	_hint.add_theme_constant_override("outline_size", 6)
	_column.add_child(_hint)

	_back_button = UiStyle.make_button("Назад", "primary", "BackButton", UiStyle.TOUCH_MIN)
	_back_button.add_theme_font_size_override("font_size", 36)
	_back_button.pressed.connect(func() -> void: back_requested.emit())
	_column.add_child(_back_button)


func show_section(section: String, showcase: bool = true, tree_count: int = 0) -> void:
	if not _built:
		return
	_section = section
	match section:
		"forest":
			_overlay.visible = false
			_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_panel.visible = false
			_hint.visible = true
			_badge.visible = true
			_section_title.text = "Мой лес"
			if showcase:
				_badge.text = "Демо-участок"
				_badge.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
			else:
				_badge.text = "Ваш лес · %d" % tree_count
				_badge.add_theme_color_override("font_color", UiStyle.ACCENT)
		"statistics":
			_show_stub("Статистика", "Подробная статистика по дням, неделям и месяцам, история сессий и категории появятся на этапе 006. Прерванные сессии не входят в успешные минуты.")
		"settings":
			_show_stub("Настройки", "Интервалы, категории, уведомления и резервное копирование появятся на следующих этапах. Выбор длительности и растения сохраняется автоматически.")
		_:
			_show_stub("Living Forest", "Раздел в разработке.")


func _show_stub(title_text: String, body_text: String) -> void:
	_overlay.visible = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = true
	_hint.visible = false
	_badge.visible = false
	_section_title.text = title_text
	_section_body.text = body_text


func current_section() -> String:
	return _section


## Effective region for the 3D diorama on the "Мой лес" screen (below header, above hint/back).
func get_diorama_rect() -> Rect2:
	if not _built:
		return Rect2()
	# Observation mode: the 3D diorama uses the full viewport; the title, hint and back button
	# are drawn as overlays above it without shrinking the 3D area.
	return Rect2(Vector2.ZERO, get_viewport_rect().size)


func _apply_safe_area() -> void:
	if not _built:
		return
	var insets := SafeArea.margins(get_viewport_rect().size)
	_safe_margin.add_theme_constant_override("margin_left", 20 + int(insets["left"]))
	_safe_margin.add_theme_constant_override("margin_right", 20 + int(insets["right"]))
	_safe_margin.add_theme_constant_override("margin_top", 12 + int(insets["top"]))
	_safe_margin.add_theme_constant_override("margin_bottom", 12 + int(insets["bottom"]))
