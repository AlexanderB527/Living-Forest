extends Control
## Completion screen: shows earned minutes/reward and offers a manual rest start (no auto-rest, F11).

signal rest_requested
signal home_requested

const UiStyle = preload("res://src/presentation/ui_style.gd")
const TreePreview3D = preload("res://src/presentation/tree_preview_3d.gd")
const SafeArea = preload("res://src/presentation/safe_area.gd")

var _minutes_label: Label
var _species_label: Label
var _sapling: Control
var _minutes_caption: Label
var _reward_label: Label
var _mode_label: Label
var _rest_hint: Label
var _rest_button: Button
var _home_button: Button
var _panel: PanelContainer
var _built := false
var _rest_minutes := 5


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
	overlay.color = Color(0.031, 0.075, 0.055, 0.78)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var margin := MarginContainer.new()
	margin.name = "SafeMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(margin)
	margin.set_meta("is_safe_margin", true)

	var center := CenterContainer.new()
	center.name = "Center"
	margin.add_child(center)

	_panel = PanelContainer.new()
	_panel.name = "CompletePanel"
	_panel.custom_minimum_size = Vector2(620, 0)
	_panel.add_theme_stylebox_override("panel", UiStyle.panel_style(UiStyle.PANEL, UiStyle.SELECTED_BORDER, 36, 28))
	center.add_child(_panel)

	var content := VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 14)
	_panel.add_child(content)

	var title := UiStyle.make_label("Фокус завершён", 48, UiStyle.TEXT, "CompleteTitle")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)

	_minutes_caption = UiStyle.make_label("Время концентрации", 28, UiStyle.TEXT_MUTED, "MinutesCaption")
	_minutes_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_minutes_caption)

	_minutes_label = UiStyle.make_label("25 мин", 108, UiStyle.ACCENT, "Minutes")
	_minutes_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_minutes_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	content.add_child(_minutes_label)

	_sapling = TreePreview3D.new()
	_sapling.name = "GrownSapling"
	_sapling.custom_minimum_size = Vector2(220, 190)
	_sapling.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_sapling.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sapling.set("growth", 1.0)
	content.add_child(_sapling)

	_species_label = UiStyle.make_label("", 28, UiStyle.TEXT, "SpeciesName")
	_species_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_species_label)

	_mode_label = UiStyle.make_label("", 24, UiStyle.ACCENT, "TestModeNote")
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mode_label.visible = false
	content.add_child(_mode_label)

	_reward_label = UiStyle.make_label("", 30, UiStyle.TEXT, "RewardSummary")
	_reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_reward_label)

	_rest_hint = UiStyle.make_label("Отдых не даёт деревьев. Начните его, когда будете готовы.", 26, UiStyle.TEXT_MUTED, "RestHint")
	_rest_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_rest_hint)

	_rest_button = UiStyle.make_button("Начать отдых", "primary", "StartRestButton", 112)
	_rest_button.add_theme_font_size_override("font_size", 36)
	_rest_button.pressed.connect(func() -> void: rest_requested.emit())
	content.add_child(_rest_button)

	_home_button = UiStyle.make_button("На главную", "ghost", "CompleteHomeButton", UiStyle.TOUCH_MIN)
	_home_button.pressed.connect(func() -> void: home_requested.emit())
	content.add_child(_home_button)


func show_result(result: Dictionary, rest_minutes: int) -> void:
	if not _built:
		return
	_rest_minutes = rest_minutes
	_rest_button.disabled = false
	_home_button.disabled = false
	_rest_hint.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	_rest_hint.text = "Отдых не даёт деревьев. Начните его, когда будете готовы."
	_rest_button.text = "Начать отдых · %d мин" % rest_minutes
	var minutes := int(result.get("minutes", result.get("successful_minutes", 0)))
	_minutes_label.text = "%d мин" % minutes
	var species_id := str(result.get("species_id", "pine"))
	var is_test := bool(result.get("is_test", false))
	_sapling.set("species_id", species_id)
	_sapling.set("growth", 1.0)
	_species_label.text = _species_name_for(species_id)
	_mode_label.visible = is_test
	_mode_label.text = "Тестовый режим · дерево высажено взрослым" if is_test else ""
	var trees := int(result.get("trees_gained", result.get("reward_count", 0)))
	var remainder_ms := int(result.get("remainder_ms", 0))
	if trees > 0:
		if is_test:
			_reward_label.text = "В лесу появилось %d %s" % [trees, _plural_trees_word(trees, "дерево", "дерева", "деревьев")]
		else:
			_reward_label.text = "В лесу появилось %d %s" % [trees, _plural_trees(trees)]
	else:
		var needed_ms := maxi(0, 1500000 - maxi(0, remainder_ms))
		var to_next := int(ceil(float(needed_ms) / 60000.0))
		_reward_label.text = "До нового растения осталось %d мин" % to_next


func set_rest_busy(busy: bool) -> void:
	_rest_button.disabled = busy
	_home_button.disabled = busy


func show_rest_error(message: String) -> void:
	if not _built:
		return
	_rest_hint.add_theme_color_override("font_color", UiStyle.ACCENT)
	_rest_hint.text = message


func _species_name_for(id: String) -> String:
	return str(FocusSession.SPECIES_LABELS.get(id, UIFmt.species_name(id)))


static func _plural_trees(count: int) -> String:
	return _plural_trees_word(count, "растение", "растения", "растений")


static func _plural_trees_word(count: int, one: String, few: String, many: String) -> String:
	var mod10 := count % 10
	var mod100 := count % 100
	if mod10 == 1 and mod100 != 11:
		return one
	if mod10 in [2, 3, 4] and not (mod100 in [12, 13, 14]):
		return few
	return many


func _apply_safe_area() -> void:
	if not _built:
		return
	var node := get_node_or_null("SafeMargin") as MarginContainer
	if node == null:
		return
	var insets := SafeArea.margins(get_viewport_rect().size)
	node.add_theme_constant_override("margin_left", 28 + int(insets["left"]))
	node.add_theme_constant_override("margin_right", 28 + int(insets["right"]))
	node.add_theme_constant_override("margin_top", 24 + int(insets["top"]))
	node.add_theme_constant_override("margin_bottom", 24 + int(insets["bottom"]))
