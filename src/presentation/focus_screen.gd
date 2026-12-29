extends Control
## Focus screen: big MM:SS timer, progress bar, sapling growth preview, explicit cancel with confirmation.
## No pause/skip controls by design (D03). State comes from the controller bridge through apply_state().

signal cancel_confirmed

const UiStyle = preload("res://src/presentation/ui_style.gd")
const TreePreview3D = preload("res://src/presentation/tree_preview_3d.gd")
const SafeArea = preload("res://src/presentation/safe_area.gd")

var _timer_label: Label
var _progress: ProgressBar
var _species_label: Label
var _sapling: Control
var _growth_label: Label
var _cancel_button: Button
var _error_label: Label
var _modal: Control
var _modal_margin: MarginContainer
var _modal_body: VBoxContainer
var _confirm_cancel: Button
var _keep_focus: Button
var _content: MarginContainer
var _built := false

var _planned_ms := 0
var _remaining_ms := 0
var _modal_open := false
var _withering := false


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
	overlay.color = Color("10231b")
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	_content = MarginContainer.new()
	_content.name = "Content"
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_content)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override("separation", 8)
	_content.add_child(column)

	var header := HBoxContainer.new()
	header.name = "Header"
	column.add_child(header)
	var heading := UiStyle.make_label("Фокус", 30, UiStyle.TEXT_MUTED, "Heading")
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	_species_label = UiStyle.make_label("", 24, UiStyle.TEXT_MUTED, "FocusSpecies")
	_species_label.visible = false
	header.add_child(_species_label)

	var growth_area := VBoxContainer.new()
	growth_area.name = "GrowthArea"
	growth_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	growth_area.add_theme_constant_override("separation", 4)
	column.add_child(growth_area)

	_sapling = TreePreview3D.new()
	_sapling.name = "Sapling"
	_sapling.custom_minimum_size = Vector2(320, 420)
	_sapling.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sapling.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sapling.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sapling.set("show_base", true)
	growth_area.add_child(_sapling)

	_growth_label = UiStyle.make_label("Рост: 0%", 28, UiStyle.TEXT, "GrowthLabel")
	_growth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	growth_area.add_child(_growth_label)

	var timer_block := VBoxContainer.new()
	timer_block.name = "TimerBlock"
	timer_block.add_theme_constant_override("separation", 4)
	column.add_child(timer_block)

	_timer_label = UiStyle.make_label("25:00", 104, UiStyle.TEXT, "Timer")
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_timer_label.add_theme_constant_override("line_spacing", -8)
	timer_block.add_child(_timer_label)

	_progress = ProgressBar.new()
	_progress.name = "FocusProgress"
	_progress.custom_minimum_size = Vector2(0, 6)
	_progress.min_value = 0.0
	_progress.max_value = 100.0
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("background", UiStyle.flat_style(Color("385442"), Color("385442"), 3, 0, 0, 0))
	_progress.add_theme_stylebox_override("fill", UiStyle.flat_style(Color("93c66c"), Color("93c66c"), 3, 0, 0, 0))
	timer_block.add_child(_progress)

	_error_label = UiStyle.make_label("", 24, UiStyle.ACCENT, "FocusError")
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.visible = false
	column.add_child(_error_label)

	_cancel_button = UiStyle.make_button("Отменить фокус", "danger", "CancelButton", UiStyle.TOUCH_MIN)
	_cancel_button.pressed.connect(_open_confirmation)
	column.add_child(_cancel_button)

	_build_confirmation()
	_reset_visuals()


func _build_confirmation() -> void:
	_modal = Control.new()
	_modal.name = "CancelConfirmation"
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.visible = false
	add_child(_modal)

	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.016, 0.039, 0.03, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.add_child(dim)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	_modal.add_child(margin)
	_modal_margin = margin

	var center := CenterContainer.new()
	center.name = "Center"
	margin.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2(600, 0)
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(UiStyle.PANEL_SOLID, UiStyle.DANGER, 36, 28))
	center.add_child(panel)

	_modal_body = VBoxContainer.new()
	_modal_body.name = "Body"
	_modal_body.add_theme_constant_override("separation", 18)
	panel.add_child(_modal_body)

	var title := UiStyle.make_label("Отменить фокус?", 44, UiStyle.TEXT, "ModalTitle")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_body.add_child(title)

	var text := UiStyle.make_label("Таймер остановится, а текущее растение завянет. Сессия сохранится в истории как отменённая и не попадёт в успешные минуты.", 28, UiStyle.TEXT_MUTED, "ModalText")
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_body.add_child(text)

	_keep_focus = UiStyle.make_button("Продолжить фокус", "primary", "KeepFocusButton", UiStyle.TOUCH_MIN)
	_keep_focus.pressed.connect(_close_confirmation)
	_modal_body.add_child(_keep_focus)

	_confirm_cancel = UiStyle.make_button("Отменить сессию", "danger", "ConfirmCancelButton", UiStyle.TOUCH_MIN)
	_confirm_cancel.pressed.connect(_on_confirmed_cancel)
	_modal_body.add_child(_confirm_cancel)


func set_species(id: String) -> void:
	if not _built:
		return
	if str(_sapling.get("species_id")) != id:
		_sapling.set("species_id", id)
		_species_label.text = _species_name_for(id)


func reset_for_focus() -> void:
	if not _built:
		return
	_planned_ms = 0
	_remaining_ms = 0
	_modal_open = false
	_withering = false
	_modal.visible = false
	_cancel_button.disabled = false
	_keep_focus.disabled = false
	_confirm_cancel.disabled = false
	_sapling.set("wither", 0.0)
	_error_label.visible = false
	_error_label.text = ""
	_reset_visuals()


func set_modal_closed() -> void:
	if not _built:
		return
	_modal_open = false
	_modal.visible = false


func reset_cancel_controls() -> void:
	if not _built or _withering:
		return
	_cancel_button.disabled = false
	_keep_focus.disabled = false
	_confirm_cancel.disabled = false


func show_notice(_message: String) -> void:
	# Intentionally hidden on the focus screen: UI has no notification status text.
	pass


func show_error(message: String) -> void:
	if not _built:
		return
	_error_label.text = message
	_error_label.visible = message != ""


func apply_state(remaining_ms: int, planned_ms: int) -> void:
	if not _built:
		return
	_remaining_ms = maxi(0, remaining_ms)
	_planned_ms = maxi(0, planned_ms)
	var progress := 0.0
	if _planned_ms > 0:
		progress = clampf(float(_planned_ms - _remaining_ms) / float(_planned_ms), 0.0, 1.0)
	_timer_label.text = format_mmss(_remaining_ms)
	_progress.value = progress * 100.0
	_growth_label.text = "Рост: %d%%" % int(round(progress * 100.0))
	_sapling.set("growth", lerpf(0.08, 1.0, progress))


func play_wither() -> void:
	if not _built:
		return
	_withering = true
	_modal.visible = false
	_modal_open = false
	_cancel_button.disabled = true
	_keep_focus.disabled = true
	_confirm_cancel.disabled = true
	var tween := create_tween()
	tween.tween_property(_sapling, "wither", 1.0, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tween.finished


func _reset_visuals() -> void:
	_timer_label.text = "25:00"
	_progress.value = 0.0
	_growth_label.text = "Рост: 0%"


func _open_confirmation() -> void:
	if _withering:
		return
	_modal_open = true
	_modal.visible = true
	_keep_focus.grab_focus()


func request_cancel_confirmation() -> void:
	if _built and visible:
		_open_confirmation()


func _close_confirmation() -> void:
	if _withering:
		return
	_modal_open = false
	_modal.visible = false
	_cancel_button.grab_focus()


func _on_confirmed_cancel() -> void:
	if _withering:
		return
	_cancel_button.disabled = true
	_keep_focus.disabled = true
	_confirm_cancel.disabled = true
	_modal.visible = false
	_modal_open = false
	cancel_confirmed.emit()


func is_confirmation_open() -> bool:
	return _modal_open


func _species_name_for(id: String) -> String:
	return str(FocusSession.SPECIES_LABELS.get(id, UIFmt.species_name(id)))


static func format_mmss(milliseconds: int) -> String:
	var total_sec := int(ceil(float(maxi(milliseconds, 0)) / 1000.0))
	var minutes := total_sec / 60
	var seconds := total_sec % 60
	return "%02d:%02d" % [minutes, seconds]


func _apply_safe_area() -> void:
	if not _built:
		return
	var insets := SafeArea.margins(get_viewport_rect().size)
	_content.add_theme_constant_override("margin_left", 32 + int(insets["left"]))
	_content.add_theme_constant_override("margin_right", 32 + int(insets["right"]))
	_content.add_theme_constant_override("margin_top", 24 + int(insets["top"]))
	_content.add_theme_constant_override("margin_bottom", 24 + int(insets["bottom"]))
	if _modal_margin != null:
		_modal_margin.add_theme_constant_override("margin_left", 28 + int(insets["left"]))
		_modal_margin.add_theme_constant_override("margin_right", 28 + int(insets["right"]))
		_modal_margin.add_theme_constant_override("margin_top", 28 + int(insets["top"]))
		_modal_margin.add_theme_constant_override("margin_bottom", 28 + int(insets["bottom"]))
