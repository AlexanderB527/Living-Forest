extends Control
## Rest screen: manual rest countdown (no rewards) and the "rest finished" state.

signal finish_requested
signal close_requested

const UiStyle = preload("res://src/presentation/ui_style.gd")
const SafeArea = preload("res://src/presentation/safe_area.gd")

var _title: Label
var _caption: Label
var _timer_label: Label
var _progress: ProgressBar
var _hint: Label
var _action_button: Button
var _safe_margin: MarginContainer
var _built := false
var _finished := false


func _ready() -> void:
	_build()
	resized.connect(_apply_safe_area)
	_apply_safe_area()


func _build() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var overlay := ColorRect.new()
	overlay.name = "Overlay"
	overlay.color = Color(0.031, 0.075, 0.055, 0.92)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	_safe_margin = MarginContainer.new()
	_safe_margin.name = "SafeMargin"
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_margin)

	var center := CenterContainer.new()
	center.name = "Center"
	_safe_margin.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "RestPanel"
	panel.custom_minimum_size = Vector2(620, 0)
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(UiStyle.PANEL, UiStyle.PANEL_BORDER, 36, 28))
	center.add_child(panel)

	var content := VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 18)
	panel.add_child(content)

	_caption = UiStyle.make_label("Отдых", 30, UiStyle.TEXT_MUTED, "RestCaption")
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_caption)

	_title = UiStyle.make_label("Отдых", 46, UiStyle.TEXT, "RestTitle")
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_title)

	_timer_label = UiStyle.make_label("05:00", 112, UiStyle.TEXT, "RestTimer")
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	content.add_child(_timer_label)

	_progress = ProgressBar.new()
	_progress.name = "RestProgress"
	_progress.custom_minimum_size = Vector2(0, 24)
	_progress.min_value = 0.0
	_progress.max_value = 100.0
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("background", UiStyle.flat_style(UiStyle.CARD, UiStyle.CARD_BORDER, 12, 2, 0, 0))
	_progress.add_theme_stylebox_override("fill", UiStyle.flat_style(UiStyle.ACCENT, UiStyle.ACCENT, 12, 0, 0, 0))
	content.add_child(_progress)

	_hint = UiStyle.make_label("Отдых не даёт деревьев. Следующий фокус начнётся только по вашей команде.", 26, UiStyle.TEXT_MUTED, "RestHint")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_hint)

	_action_button = UiStyle.make_button("Закончить отдых", "primary", "RestActionButton", 112)
	_action_button.add_theme_font_size_override("font_size", 36)
	_action_button.pressed.connect(_on_action_pressed)
	content.add_child(_action_button)


func show_rest_state(remaining_ms: int, planned_ms: int) -> void:
	if not _built:
		return
	_finished = false
	_caption.text = "Отдых"
	_title.text = "Восстановление сил"
	var total_sec := int(ceil(float(maxi(remaining_ms, 0)) / 1000.0))
	_timer_label.text = "%02d:%02d" % [total_sec / 60, total_sec % 60]
	var progress := 0.0
	if planned_ms > 0:
		progress = clampf(float(planned_ms - maxi(remaining_ms, 0)) / float(planned_ms), 0.0, 1.0)
	_progress.value = progress * 100.0
	_action_button.text = "Закончить отдых"
	_action_button.disabled = false


func show_finished() -> void:
	if not _built:
		return
	_finished = true
	_caption.text = "Отдых завершён"
	_title.text = "Можно возвращаться к фокусу"
	_timer_label.text = "00:00"
	_progress.value = 100.0
	_action_button.text = "К выбору фокуса"
	_action_button.disabled = false


func is_finished_state() -> bool:
	return _finished


func _on_action_pressed() -> void:
	if _finished:
		close_requested.emit()
	else:
		finish_requested.emit()


func _apply_safe_area() -> void:
	if not _built:
		return
	var insets := SafeArea.margins(get_viewport_rect().size)
	_safe_margin.add_theme_constant_override("margin_left", 28 + int(insets["left"]))
	_safe_margin.add_theme_constant_override("margin_right", 28 + int(insets["right"]))
	_safe_margin.add_theme_constant_override("margin_top", 24 + int(insets["top"]))
	_safe_margin.add_theme_constant_override("margin_bottom", 24 + int(insets["bottom"]))
