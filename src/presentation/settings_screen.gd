extends Control
## Settings screen (Stages 006–007): intervals, species/default category, notifications,
## daily goal, performance profile, categories editor, manual backup export/import, about.

signal navigate_requested(section: String)
signal settings_changed()
signal import_completed(summary: Dictionary)
signal test_focus_requested()

const UiStyle = preload("res://src/presentation/ui_style.gd")
const SafeArea = preload("res://src/presentation/safe_area.gd")
const UIFmtScript = preload("res://src/presentation/ui_format.gd")
const AppSettingsScript = preload("res://src/core/app_settings.gd")
const PerformanceProfileScript = preload("res://src/core/performance_profile.gd")

const GOAL_PRESETS := [20, 30, 45, 60, 90]
const CATEGORY_COLORS := [
	{"name": "Зелёный", "hex": "#4FA85A"},
	{"name": "Салатовый", "hex": "#8FD16B"},
	{"name": "Голубой", "hex": "#5FA8D3"},
	{"name": "Янтарный", "hex": "#E8B25A"},
	{"name": "Оранжевый", "hex": "#D98B3A"},
	{"name": "Красный", "hex": "#D1664F"},
	{"name": "Сиреневый", "hex": "#B58BD9"},
	{"name": "Розовый", "hex": "#E8A0B4"},
]

var offset_minutes := 0
var app_version := "0.4.0"

var _stats = null
var _backup = null
var _focus = null
var _bridge = null
var _updates = null
var _built := false

var _safe_margin: MarginContainer
var _content: VBoxContainer
var _settings_message: Label
var _preset_buttons: Dictionary = {}
var _species_buttons: Dictionary = {}
var _default_category_row: HBoxContainer
var _default_category_empty: Label
var _notifications_button: Button
var _notifications_status: Label
var _goal_value: Label
var _goal_toggle: Button
var _goal_chips: Dictionary = {}
var _profile_buttons: Dictionary = {}
var _profile_description: Label
var _categories_box: VBoxContainer
var _add_category_button: Button
var _backup_info: Label
var _export_button: Button
var _import_button: Button
var _backup_status: Label
var _update_info: Label
var _update_status: Label
var _update_check_button: Button
var _update_action_button: Button
var _update_section: Control
var _test_focus_button: Button
var _scroll: ScrollContainer

# Category editor modal
var _editor_modal: Control
var _editor_title: Label
var _name_input: LineEdit
var _color_buttons: Array[Button] = []
var _editor_error: Label
var _editor_save: Button
var _editor_cancel: Button
var _editing_category_id := ""
var _editor_color := "#4FA85A"

# Archive confirmation modal
var _archive_modal: Control
var _archive_text: Label
var _archive_error: Label
var _archive_confirm: Button
var _archive_cancel: Button
var _archiving_category_id := ""

# Import preview modal
var _import_modal: Control
var _import_summary_label: Label
var _import_warning: Label
var _import_error: Label
var _import_confirm: Button
var _import_cancel: Button
var _import_token := ""
var _import_failed := false


func _ready() -> void:
	_build()
	resized.connect(_apply_safe_area)
	_apply_safe_area()


func configure(statistics_controller, backup_controller, focus_controller, bridge, version: String = "0.4.0", update_controller = null) -> void:
	_stats = statistics_controller
	_backup = backup_controller
	_focus = focus_controller
	_bridge = bridge
	app_version = version
	_updates = update_controller
	if _updates != null and _updates.has_signal("state_changed") and not _updates.state_changed.is_connected(apply_update_state):
		_updates.state_changed.connect(apply_update_state)
	if _updates != null:
		apply_update_state(_updates.get_state())


func set_time_offset(minutes: int) -> void:
	offset_minutes = minutes


func _build() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var background := ColorRect.new()
	background.name = "Background"
	background.color = Color("0f231b")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(background)

	_safe_margin = MarginContainer.new()
	_safe_margin.name = "SafeMargin"
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_margin)

	var root := VBoxContainer.new()
	root.name = "Root"
	root.add_theme_constant_override("separation", 10)
	_safe_margin.add_child(root)

	var title := _label("Настройки", 44, UiStyle.TEXT, "ScreenTitle")
	root.add_child(title)
	_settings_message = _label("", 24, UiStyle.ACCENT, "SettingsMessage")
	_settings_message.visible = false
	root.add_child(_settings_message)

	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(_scroll)

	_content = VBoxContainer.new()
	_content.name = "Content"
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.custom_minimum_size = Vector2(0, 0)
	_content.add_theme_constant_override("separation", 12)
	_scroll.add_child(_content)

	_build_intervals_section()
	_build_notifications_section()
	_build_goal_section()
	_build_profile_section()
	_build_categories_section()
	_build_backup_section()
	_build_test_mode_section()
	_build_updates_section()
	_build_about_section()

	# Bottom navigation
	var nav := HBoxContainer.new()
	nav.name = "BottomNav"
	nav.add_theme_constant_override("separation", 8)
	root.add_child(nav)
	var nav_home := _tab_button("Лес", "NavHome")
	nav_home.pressed.connect(func() -> void: navigate_requested.emit("home"))
	nav.add_child(nav_home)
	var nav_stats := _tab_button("Статистика", "NavStatistics")
	nav_stats.pressed.connect(func() -> void: navigate_requested.emit("statistics"))
	nav.add_child(nav_stats)
	var nav_settings := _tab_button("Настройки", "NavSettings")
	nav_settings.pressed.connect(func() -> void: navigate_requested.emit("settings"))
	nav.add_child(nav_settings)
	for child in nav.get_children():
		(child as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_build_category_editor()
	_build_archive_modal()
	_build_import_modal()


func _make_section(section_name: String, title_text: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.name = section_name
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(UiStyle.PANEL, UiStyle.PANEL_BORDER, 28, 16))
	_content.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(_label(title_text, 30, UiStyle.TEXT))
	return box


func _build_intervals_section() -> void:
	var box := _make_section("IntervalsSection", "Интервалы")
	box.add_child(_label("Фокус / отдых, мин", 24, UiStyle.TEXT_MUTED))
	var presets_row := HBoxContainer.new()
	presets_row.name = "PresetsRow"
	presets_row.add_theme_constant_override("separation", 8)
	box.add_child(presets_row)
	for preset in AppSettingsScript.PRESETS:
		var id := str(preset.get("id", ""))
		var focus_min: int = int(preset.get("focus_ms", 0)) / 60000
		var rest_min: int = int(preset.get("rest_ms", 0)) / 60000
		var btn := _secondary_button("%d / %d" % [focus_min, rest_min], "Preset_%s" % id, 24)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_preset_pressed.bind(id, int(preset.get("focus_ms", 0)), int(preset.get("rest_ms", 0))))
		presets_row.add_child(btn)
		_preset_buttons[id] = btn

	box.add_child(_label("Растение по умолчанию", 24, UiStyle.TEXT_MUTED))
	var species_grid := GridContainer.new()
	species_grid.name = "SpeciesGrid"
	species_grid.columns = 3
	species_grid.add_theme_constant_override("h_separation", 8)
	species_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(species_grid)
	for species_id in FocusSession.SPECIES:
		var btn := _secondary_button(UIFmtScript.species_name(species_id), "SpeciesOption_%s" % species_id, 24)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_species_pressed.bind(species_id))
		species_grid.add_child(btn)
		_species_buttons[species_id] = btn

	box.add_child(_label("Категория по умолчанию", 24, UiStyle.TEXT_MUTED))
	var scroll := ScrollContainer.new()
	scroll.name = "DefaultCategoryScroll"
	scroll.custom_minimum_size = Vector2(0, 96)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_default_category_row = HBoxContainer.new()
	_default_category_row.name = "DefaultCategoryRow"
	_default_category_row.add_theme_constant_override("separation", 8)
	scroll.add_child(_default_category_row)
	_default_category_empty = _label("Категорий пока нет — создайте ниже.", 24, UiStyle.TEXT_MUTED, "DefaultCategoryEmpty")
	box.add_child(_default_category_empty)


func _build_notifications_section() -> void:
	var box := _make_section("NotificationsSection", "Уведомления")
	_notifications_button = _secondary_button("Уведомления: включены", "NotificationsToggle", 26)
	_notifications_button.pressed.connect(_on_notifications_pressed)
	box.add_child(_notifications_button)
	_notifications_status = _label("", 24, UiStyle.TEXT_MUTED, "NotificationsStatus")
	box.add_child(_notifications_status)


func _build_goal_section() -> void:
	var box := _make_section("GoalSection", "Дневная цель")
	_goal_value = _label("Цель дня выключена", 26, UiStyle.TEXT_MUTED, "GoalValue")
	box.add_child(_goal_value)
	_goal_toggle = _secondary_button("Включить цель", "GoalToggle", 26)
	_goal_toggle.pressed.connect(_on_goal_toggle_pressed)
	box.add_child(_goal_toggle)
	var row := HBoxContainer.new()
	row.name = "GoalChipsRow"
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	for minutes in GOAL_PRESETS:
		var btn := _chip_button("%d мин" % minutes, "GoalChip_%d" % minutes, false)
		btn.pressed.connect(_on_goal_chip_pressed.bind(minutes))
		row.add_child(btn)
		_goal_chips[minutes] = btn


func _build_profile_section() -> void:
	var box := _make_section("ProfileSection", "Производительность")
	var stack := VBoxContainer.new()
	stack.name = "ProfileList"
	stack.add_theme_constant_override("separation", 8)
	box.add_child(stack)
	for profile in PerformanceProfileScript.all_profiles():
		var id := str(profile.get("id", ""))
		var btn := _secondary_button(str(profile.get("label", id)), "ProfileOption_%s" % id, 26)
		btn.pressed.connect(_on_profile_pressed.bind(id))
		stack.add_child(btn)
		_profile_buttons[id] = btn
	_profile_description = _label("", 24, UiStyle.TEXT_MUTED, "ProfileDescription")
	box.add_child(_profile_description)


func _build_categories_section() -> void:
	var box := _make_section("CategoriesSection", "Категории")
	_categories_box = VBoxContainer.new()
	_categories_box.name = "CategoriesBox"
	_categories_box.add_theme_constant_override("separation", 8)
	box.add_child(_categories_box)
	_add_category_button = _secondary_button("Добавить категорию", "AddCategoryButton", 26)
	_add_category_button.pressed.connect(func() -> void: _open_category_editor(""))
	box.add_child(_add_category_button)


func _build_backup_section() -> void:
	var box := _make_section("BackupSection", "Резервная копия")
	_backup_info = _label("Системный выбор файла · JSON · до 32 МБ", 24, UiStyle.TEXT_MUTED, "BackupInfoLabel")
	box.add_child(_backup_info)
	var row := HBoxContainer.new()
	row.name = "BackupButtons"
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	_export_button = _secondary_button("Экспортировать", "ExportBackupButton", 26)
	_export_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_export_button.pressed.connect(_on_export_pressed)
	row.add_child(_export_button)
	_import_button = _secondary_button("Импортировать", "ImportBackupButton", 26)
	_import_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_import_button.pressed.connect(_on_import_pressed)
	row.add_child(_import_button)
	_backup_status = _label("", 24, UiStyle.TEXT_MUTED, "BackupStatusLabel")
	_backup_status.visible = false
	box.add_child(_backup_status)


func _build_test_mode_section() -> void:
	var box := _make_section("TestModeSection", "Тестовый режим")
	box.add_child(_label("Фокус 1 минута: дерево вырастает до полного состояния. Награда — по обычным правилам R01.", 24, UiStyle.TEXT_MUTED, "TestModeInfo"))
	_test_focus_button = _primary_button("Начать тестовый фокус · 1 мин", "StartTestFocusButton", 26)
	_test_focus_button.pressed.connect(func() -> void: test_focus_requested.emit())
	box.add_child(_test_focus_button)


func _render_test_mode(state: String) -> void:
	if _test_focus_button != null:
		_test_focus_button.disabled = state == "focusing"


func _build_updates_section() -> void:
	var box := _make_section("UpdatesSection", "Обновления")
	_update_section = box.get_parent() as Control
	_update_info = _label("Текущая версия: %s" % app_version, 24, UiStyle.TEXT_MUTED, "UpdateInfoLabel")
	box.add_child(_update_info)
	_update_status = _label("Обновления доступны в Android-приложении.", 24, UiStyle.TEXT_MUTED, "UpdateStatusLabel")
	box.add_child(_update_status)
	_update_check_button = _secondary_button("Проверить обновления", "UpdateCheckButton", 26)
	_update_check_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_check_button.pressed.connect(_on_update_check_pressed)
	box.add_child(_update_check_button)
	_update_action_button = _primary_button("Скачать и установить", "UpdateActionButton", 26)
	_update_action_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_action_button.visible = false
	_update_action_button.pressed.connect(_on_update_action_pressed)
	box.add_child(_update_action_button)


func scroll_to_updates() -> void:
	call_deferred("_scroll_to_updates")


func _scroll_to_updates() -> void:
	if _scroll != null and _update_section != null:
		_scroll.ensure_control_visible(_update_section)


func _build_about_section() -> void:
	var box := _make_section("AboutSection", "О приложении")
	box.add_child(_label("Living Forest · версия %s" % app_version, 24, UiStyle.TEXT_MUTED, "AboutVersion"))
	box.add_child(_label("Оригинальные процедурные low-poly ассеты. Движок Godot Engine (MIT). Сеть используется только для проверки обновлений; аккаунт не требуется.", 24, UiStyle.TEXT_MUTED, "AboutLicense"))


func _update_supported() -> bool:
	return _updates != null and _updates.has_method("is_supported") and bool(_updates.is_supported())


func apply_update_state(state: Dictionary) -> void:
	if not _built:
		return
	var status := str(state.get("status", "idle"))
	var current := str(state.get("current_version", app_version))
	var latest := str(state.get("latest_version", ""))
	var progress := float(state.get("progress", 0.0))
	_update_info.text = "Текущая версия: %s" % current
	var message := str(state.get("message", ""))
	if not _update_supported():
		message = "Обновления доступны только в Android-приложении."
	elif status == "idle":
		message = "Нажмите «Проверить обновления»."
	_update_status.text = message
	var accent := status in ["available", "error", "permission_required", "checksum_mismatch", "download_failed", "size_mismatch", "install_failed", "unavailable"]
	_update_status.add_theme_color_override("font_color", UiStyle.ACCENT if accent else UiStyle.TEXT_MUTED)
	_update_check_button.disabled = (not _update_supported()) or status in ["checking", "downloading", "ready", "installing"]
	_update_action_button.visible = _update_supported() and status in ["available", "downloading", "ready", "permission_required", "installing"]
	_update_action_button.disabled = status in ["downloading", "installing"]
	match status:
		"available":
			_update_action_button.text = "Скачать и установить"
		"downloading":
			_update_action_button.text = "Загрузка… %d%%" % int(round(progress * 100.0))
		"ready":
			_update_action_button.text = "Установить обновление"
		"permission_required":
			_update_action_button.text = "Разрешить установку"
		"installing":
			_update_action_button.text = "Установщик открыт"
		_:
			_update_action_button.text = "Скачать и установить"


func _on_update_check_pressed() -> void:
	if _updates != null and _update_supported():
		_updates.check_for_updates(true)


func _on_update_action_pressed() -> void:
	if _updates == null or not _update_supported():
		return
	var status := str(_updates.get_state().get("status", ""))
	if status == "available":
		_updates.download_update()
	else:
		_updates.install_or_request_permission()


# --- Modals -------------------------------------------------------------------------------

func _make_modal(node_name: String) -> Array:
	var modal := Control.new()
	modal.name = node_name
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal.visible = false
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(modal)
	var dim := ColorRect.new()
	dim.color = Color(0.016, 0.039, 0.03, 0.85)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	modal.add_child(dim)
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	modal.add_child(margin)
	var center := CenterContainer.new()
	margin.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2(620, 0)
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(UiStyle.PANEL_SOLID, UiStyle.PANEL_BORDER, 32, 22))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Body"
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	return [modal, box]


func _build_category_editor() -> void:
	var parts := _make_modal("CategoryEditorModal")
	_editor_modal = parts[0]
	var box: VBoxContainer = parts[1]
	_editor_title = _label("Новая категория", 36, UiStyle.TEXT, "CategoryEditorTitle")
	_editor_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_editor_title)
	_name_input = LineEdit.new()
	_name_input.name = "CategoryNameInput"
	_name_input.placeholder_text = "Название категории"
	_name_input.max_length = 40
	_name_input.custom_minimum_size = Vector2(0, 96)
	_name_input.add_theme_font_size_override("font_size", 28)
	_name_input.add_theme_color_override("font_color", UiStyle.TEXT)
	_name_input.add_theme_color_override("font_placeholder_color", Color(UiStyle.TEXT_MUTED, 0.7))
	_name_input.add_theme_color_override("caret_color", UiStyle.ACCENT)
	_name_input.add_theme_stylebox_override("normal", UiStyle.flat_style(UiStyle.CARD, UiStyle.CARD_BORDER, 20, 2, 16, 12))
	_name_input.add_theme_stylebox_override("focus", UiStyle.flat_style(UiStyle.CARD, UiStyle.SELECTED_BORDER, 20, 3, 16, 12))
	box.add_child(_name_input)
	box.add_child(_label("Цвет", 24, UiStyle.TEXT_MUTED))
	var grid := GridContainer.new()
	grid.name = "ColorGrid"
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for i in CATEGORY_COLORS.size():
		var entry: Dictionary = CATEGORY_COLORS[i]
		var color_btn := Button.new()
		color_btn.name = "Color_%d" % i
		color_btn.text = str(entry.name)
		color_btn.custom_minimum_size = Vector2(0, 96)
		color_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		color_btn.add_theme_font_size_override("font_size", 24)
		color_btn.add_theme_color_override("font_color", Color("0b1a14"))
		color_btn.add_theme_color_override("font_hover_color", Color("0b1a14"))
		color_btn.add_theme_color_override("font_pressed_color", Color("0b1a14"))
		color_btn.add_theme_color_override("font_focus_color", Color("0b1a14"))
		for state in ["normal", "hover", "pressed"]:
			var style := UiStyle.flat_style(Color(str(entry.hex)), Color(str(entry.hex)), 18, 2, 4, 8)
			color_btn.add_theme_stylebox_override(state, style)
		color_btn.add_theme_stylebox_override("focus", UiStyle.flat_style(Color(0, 0, 0, 0), Color.WHITE, 18, 3, 4, 8))
		color_btn.pressed.connect(_on_editor_color_pressed.bind(str(entry.hex), i))
		grid.add_child(color_btn)
		_color_buttons.append(color_btn)
	_editor_error = _label("", 24, UiStyle.ACCENT, "CategoryEditorError")
	_editor_error.visible = false
	box.add_child(_editor_error)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	box.add_child(buttons)
	_editor_cancel = _secondary_button("Отмена", "CategoryCancelButton", 28)
	_editor_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_cancel.pressed.connect(_close_category_editor)
	buttons.add_child(_editor_cancel)
	_editor_save = _primary_button("Сохранить", "CategorySaveButton", 28)
	_editor_save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_save.pressed.connect(_on_editor_save_pressed)
	buttons.add_child(_editor_save)


func _build_archive_modal() -> void:
	var parts := _make_modal("ArchiveModal")
	_archive_modal = parts[0]
	var box: VBoxContainer = parts[1]
	var title := _label("Архивировать категорию?", 36, UiStyle.TEXT, "ArchiveTitle")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_archive_text = _label("", 26, UiStyle.TEXT_MUTED, "ArchiveText")
	_archive_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_archive_text)
	_archive_error = _label("", 24, UiStyle.ACCENT, "ArchiveError")
	_archive_error.visible = false
	box.add_child(_archive_error)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	box.add_child(buttons)
	_archive_cancel = _secondary_button("Отмена", "ArchiveCancelButton", 28)
	_archive_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_archive_cancel.pressed.connect(_close_archive_modal)
	buttons.add_child(_archive_cancel)
	_archive_confirm = UiStyle.make_button("В архив", "danger", "ArchiveConfirmButton", UiStyle.TOUCH_MIN)
	_archive_confirm.add_theme_font_size_override("font_size", 28)
	_archive_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_archive_confirm.pressed.connect(_on_archive_confirm_pressed)
	buttons.add_child(_archive_confirm)


func _build_import_modal() -> void:
	var parts := _make_modal("ImportModal")
	_import_modal = parts[0]
	var box: VBoxContainer = parts[1]
	var title := _label("Импорт резервной копии", 36, UiStyle.TEXT, "ImportTitle")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_import_warning = _label("Текущее сохранение будет заменено.", 26, UiStyle.ACCENT, "ImportWarningLabel")
	_import_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_import_warning)
	_import_summary_label = _label("", 24, UiStyle.TEXT, "ImportSummaryLabel")
	_import_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_import_summary_label)
	_import_error = _label("", 24, UiStyle.ACCENT, "ImportErrorLabel")
	_import_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_import_error.visible = false
	box.add_child(_import_error)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	box.add_child(buttons)
	_import_cancel = _secondary_button("Отмена", "ImportCancelButton", 28)
	_import_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_import_cancel.pressed.connect(_on_import_cancel_pressed)
	buttons.add_child(_import_cancel)
	_import_confirm = _primary_button("Импортировать", "ImportConfirmButton", 28)
	_import_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_import_confirm.pressed.connect(_on_import_confirm_pressed)
	buttons.add_child(_import_confirm)


# --- Refresh ------------------------------------------------------------------------------

func refresh() -> void:
	if not _built or _focus == null:
		return
	var settings: Dictionary = _focus.get_settings()
	var snapshot: Dictionary = _focus.get_snapshot()
	var state := str(snapshot.get("state", "idle"))
	_render_intervals(settings)
	_render_notifications(settings)
	_render_goal(settings)
	_render_profile(settings)
	_render_categories(settings)
	_render_backup(settings, state)
	_render_test_mode(state)
	if _updates != null and _updates.has_method("get_state"):
		apply_update_state(_updates.get_state())


func _render_intervals(settings: Dictionary) -> void:
	var focus_ms := int(settings.get("focus_duration_ms", 1500000))
	var rest_ms := int(settings.get("rest_duration_ms", 300000))
	for preset in AppSettingsScript.PRESETS:
		var id := str(preset.get("id", ""))
		var active: bool = focus_ms == int(preset.get("focus_ms", 0)) and rest_ms == int(preset.get("rest_ms", 0))
		_style_select(_preset_buttons.get(id), active)
	var selected_species := str(settings.get("selected_species", "pine"))
	for species_id in _species_buttons:
		_style_select(_species_buttons[species_id], species_id == selected_species)

	for child in _default_category_row.get_children():
		_default_category_row.remove_child(child)
		child.queue_free()
	var selected_category := str(settings.get("selected_category_id", ""))
	var all_categories: Array = _stats.get_categories(true) if _stats != null else []
	var active_categories: Array = []
	for cat in all_categories:
		if typeof(cat) == TYPE_DICTIONARY and not bool(cat.get("archived", false)):
			active_categories.append(cat)
	var none_btn := _chip_button("Без категории", "DefaultCategoryNone", selected_category == "")
	none_btn.pressed.connect(_on_default_category_pressed.bind(""))
	_default_category_row.add_child(none_btn)
	for cat in active_categories:
		var cat_id := str(cat.get("id", ""))
		var btn := _chip_button(str(cat.get("name", "")), "DefaultCategory_%s" % _node_id(cat_id), selected_category == cat_id)
		btn.pressed.connect(_on_default_category_pressed.bind(cat_id))
		_default_category_row.add_child(btn)
	_default_category_empty.visible = active_categories.is_empty() and _stats != null


func _render_notifications(settings: Dictionary) -> void:
	var enabled := bool(settings.get("notifications_enabled", true))
	_notifications_button.text = "Уведомления: включены" if enabled else "Уведомления: выключены"
	if not enabled:
		_notifications_status.text = "Уведомления выключены в настройках. Таймер работает как обычно."
		return
	if _bridge == null or not _bridge.is_available():
		_notifications_status.text = "Системные уведомления недоступны на этом устройстве. Таймер работает как обычно."
		return
	if not _bridge.has_notification_permission():
		_notifications_status.text = "Разрешение на уведомления не выдано — оно запросится при старте фокуса."
	elif _bridge.can_schedule_exact():
		_notifications_status.text = "Разрешение выдано · точные будильники доступны."
	else:
		_notifications_status.text = "Разрешение выдано · точные будильники недоступны (возможна задержка)."


func _render_goal(settings: Dictionary) -> void:
	var current := int(settings.get("daily_goal_minutes", 0))
	if current > 0:
		_goal_value.text = "Цель дня: %d мин" % current
		_goal_value.add_theme_color_override("font_color", UiStyle.TEXT)
		_goal_toggle.text = "Выключить цель"
	else:
		_goal_value.text = "Цель дня выключена"
		_goal_value.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
		_goal_toggle.text = "Включить цель"
	for minutes in _goal_chips:
		_style_chip(_goal_chips[minutes], int(minutes) == current)


func _render_profile(settings: Dictionary) -> void:
	var current := str(settings.get("performance_profile", "balanced"))
	for id in _profile_buttons:
		_style_select(_profile_buttons[id], id == current)
	var profile: Dictionary = PerformanceProfileScript.get_profile(current)
	_profile_description.text = "%s · до %d животных, шаг %d мс" % [
		str(profile.get("description", "")),
		int(profile.get("max_active_agents", 0)),
		int(profile.get("sim_tick_ms", 0)),
	]


func _render_categories(_settings: Dictionary) -> void:
	for child in _categories_box.get_children():
		_categories_box.remove_child(child)
		child.queue_free()
	var categories: Array = _stats.get_categories(true) if _stats != null else []
	if categories.is_empty():
		_categories_box.add_child(_label("Нет категорий — добавьте первую.", 24, UiStyle.TEXT_MUTED, "CategoriesEmpty"))
		return
	for raw in categories:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var cat: Dictionary = raw
		var cat_id := str(cat.get("id", ""))
		var archived := bool(cat.get("archived", false))
		var row_panel := PanelContainer.new()
		row_panel.name = "CategoryRow_%s" % _node_id(cat_id)
		row_panel.add_theme_stylebox_override("panel", UiStyle.flat_style(UiStyle.CARD, UiStyle.CARD_BORDER, 20, 2, 10, 8))
		_categories_box.add_child(row_panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row_panel.add_child(row)
		var swatch := ColorRect.new()
		swatch.name = "ColorSwatch"
		swatch.color = Color(str(cat.get("color", "#4FA85A")))
		swatch.custom_minimum_size = Vector2(36, 36)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
		var name_box := VBoxContainer.new()
		name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_box.add_theme_constant_override("separation", 2)
		name_box.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(name_box)
		var name_label := _label(str(cat.get("name", "")), 26, UiStyle.TEXT if not archived else UiStyle.TEXT_MUTED)
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_box.add_child(name_label)
		if archived:
			name_box.add_child(_label("Архив", 24, UiStyle.TEXT_MUTED))
		else:
			var edit_btn := _chip_button("Изменить", "CategoryEdit_%s" % _node_id(cat_id), false)
			edit_btn.pressed.connect(_open_category_editor.bind(cat_id))
			row.add_child(edit_btn)
			var archive_btn := _chip_button("В архив", "CategoryArchive_%s" % _node_id(cat_id), false)
			archive_btn.add_theme_color_override("font_color", UiStyle.ACCENT)
			archive_btn.pressed.connect(_open_archive_modal.bind(cat_id))
			row.add_child(archive_btn)


func _render_backup(_settings: Dictionary, state: String) -> void:
	var focusing := state == "focusing"
	var can_export := true
	var can_import := true
	if _backup != null:
		can_export = bool(_backup.can_export().get("ok", false))
		can_import = bool(_backup.can_import().get("ok", false))
	_export_button.disabled = focusing or not can_export
	_import_button.disabled = focusing or not can_import
	if focusing:
		_backup_info.text = "Экспорт и импорт недоступны во время фокуса — завершите или отмените сессию."
		_backup_info.add_theme_color_override("font_color", UiStyle.ACCENT)
	else:
		_backup_info.text = "Системный выбор файла · JSON · до 32 МБ"
		_backup_info.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)


func show_status_message(text_value: String) -> void:
	_show_settings_message(text_value)


func _show_settings_message(text_value: String) -> void:
	_settings_message.text = text_value
	_settings_message.visible = text_value != ""


func _set_backup_status(text_value: String) -> void:
	_backup_status.text = text_value
	_backup_status.visible = text_value != ""


# --- Actions: settings --------------------------------------------------------------------

func _update_settings(patch: Dictionary) -> bool:
	if _focus == null:
		return false
	var result: Dictionary = _focus.update_settings(patch)
	if not bool(result.get("ok", false)):
		_show_settings_message(UIFmtScript.settings_error_text(str(result.get("error", ""))))
		return false
	_show_settings_message("")
	settings_changed.emit()
	refresh()
	return true


func _on_preset_pressed(preset_id: String, focus_ms: int, rest_ms: int) -> void:
	_update_settings({
		"focus_duration_ms": focus_ms,
		"rest_duration_ms": rest_ms,
		"last_preset_id": preset_id,
	})


func _on_species_pressed(species_id: String) -> void:
	_update_settings({"selected_species": species_id})


func _on_default_category_pressed(category_id: String) -> void:
	_update_settings({"selected_category_id": category_id})


func _on_notifications_pressed() -> void:
	if _focus == null:
		return
	var enabled := bool(_focus.get_settings().get("notifications_enabled", true))
	_update_settings({"notifications_enabled": not enabled})


func _on_goal_toggle_pressed() -> void:
	if _stats == null:
		return
	var current := int(_focus.get_settings().get("daily_goal_minutes", 0)) if _focus != null else 0
	var target: int = 0 if current > 0 else 30
	_apply_goal(target)


func _on_goal_chip_pressed(minutes: int) -> void:
	_apply_goal(minutes)


func _apply_goal(minutes: int) -> void:
	if _stats == null:
		return
	var result: Dictionary = _stats.set_daily_goal(minutes)
	if not bool(result.get("ok", false)):
		_show_settings_message(UIFmtScript.settings_error_text(str(result.get("error", "invalid_goal"))))
		return
	_show_settings_message("")
	settings_changed.emit()
	refresh()


func _on_profile_pressed(profile_id: String) -> void:
	_update_settings({"performance_profile": profile_id})


# --- Actions: categories ------------------------------------------------------------------

func _open_category_editor(category_id: String = "") -> void:
	if _stats == null:
		return
	_editing_category_id = category_id
	_editor_error.visible = false
	if category_id == "":
		_editor_title.text = "Новая категория"
		_name_input.text = ""
		_editor_color = str(CATEGORY_COLORS[0].hex)
	else:
		_editor_title.text = "Изменить категорию"
		var found := {}
		for cat in _stats.get_categories(true):
			if typeof(cat) == TYPE_DICTIONARY and str(cat.get("id", "")) == category_id:
				found = cat
				break
		_name_input.text = str(found.get("name", ""))
		_editor_color = str(found.get("color", CATEGORY_COLORS[0].hex)).to_upper()
	_refresh_color_buttons()
	_editor_modal.visible = true
	_name_input.grab_focus()


func _close_category_editor() -> void:
	_editor_modal.visible = false
	_editing_category_id = ""


func _on_editor_color_pressed(hex_color: String, _index: int) -> void:
	_editor_color = hex_color.to_upper()
	_refresh_color_buttons()


func _refresh_color_buttons() -> void:
	for i in _color_buttons.size():
		var entry: Dictionary = CATEGORY_COLORS[i]
		var hex := str(entry.hex).to_upper()
		var selected := hex == _editor_color
		var btn := _color_buttons[i]
		var border := Color.WHITE if selected else Color(str(entry.hex))
		var width := 5 if selected else 2
		for state in ["normal", "hover", "pressed"]:
			btn.add_theme_stylebox_override(state, UiStyle.flat_style(Color(hex), border, 18, width, 4, 8))


func _on_editor_save_pressed() -> void:
	if _stats == null:
		return
	var name_value := _name_input.text
	var result: Dictionary
	if _editing_category_id == "":
		result = _stats.create_category(name_value, _editor_color)
	else:
		result = _stats.rename_category(_editing_category_id, name_value, _editor_color)
	if not bool(result.get("ok", false)):
		_editor_error.text = UIFmtScript.category_error_text(str(result.get("error", "")))
		_editor_error.visible = true
		return
	_editor_error.visible = false
	_close_category_editor()
	settings_changed.emit()
	refresh()


func _open_archive_modal(category_id: String) -> void:
	if _stats == null:
		return
	_archiving_category_id = category_id
	_archive_error.visible = false
	var name_value := category_id
	for cat in _stats.get_categories(true):
		if typeof(cat) == TYPE_DICTIONARY and str(cat.get("id", "")) == category_id:
			name_value = str(cat.get("name", category_id))
			break
	_archive_text.text = "«%s» будет скрыта из выбора для новых сессий. Старые сессии и статистика сохранят её название." % name_value
	_archive_modal.visible = true


func _close_archive_modal() -> void:
	_archive_modal.visible = false
	_archiving_category_id = ""


func _on_archive_confirm_pressed() -> void:
	if _stats == null or _archiving_category_id == "":
		return
	var result: Dictionary = _stats.archive_category(_archiving_category_id)
	if not bool(result.get("ok", false)):
		_archive_error.text = UIFmtScript.category_error_text(str(result.get("error", "")))
		_archive_error.visible = true
		return
	_archive_error.visible = false
	_close_archive_modal()
	settings_changed.emit()
	refresh()


# --- Actions: backup ----------------------------------------------------------------------

func _on_export_pressed() -> void:
	if _backup == null:
		return
	_set_backup_status("Подготовка файла…")
	var result: Dictionary = _backup.export_via_bridge(null, app_version)
	if bool(result.get("ok", false)):
		var summary: Dictionary = result.get("summary", {}) if typeof(result.get("summary")) == TYPE_DICTIONARY else {}
		_set_backup_status("Сохранено: %d сессий, %d деревьев, %d категорий; файл: %s" % [
			int(summary.get("sessionsCount", 0)),
			int(summary.get("treesCount", 0)),
			int(summary.get("categoriesCount", 0)),
			str(result.get("filename", "")),
		])
		return
	var error_code := str(result.get("error", "io_error"))
	if error_code == "cancelled":
		_set_backup_status("Сохранение отменено.")
	else:
		_set_backup_status(UIFmtScript.backup_error_text(error_code))


func _on_import_pressed() -> void:
	if _backup == null:
		return
	_set_backup_status("Выбор файла…")
	var result: Dictionary = _backup.import_via_bridge(null)
	if bool(result.get("ok", false)):
		var summary: Dictionary = result.get("summary", {}) if typeof(result.get("summary")) == TYPE_DICTIONARY else {}
		var warnings = result.get("warnings", [])
		_open_import_preview(str(result.get("token", "")), summary, warnings if typeof(warnings) == TYPE_ARRAY else [])
		return
	var error_code := str(result.get("error", "io_error"))
	if error_code == "cancelled":
		_set_backup_status("Импорт отменён.")
	elif error_code == "active_session":
		refresh()
		_set_backup_status(UIFmtScript.backup_error_text(error_code))
	else:
		_set_backup_status(UIFmtScript.backup_error_text(error_code))


func _open_import_preview(token: String, summary: Dictionary, warnings: Array) -> void:
	_import_token = token
	_import_failed = false
	_import_error.visible = false
	_import_confirm.disabled = false
	_import_confirm.text = "Импортировать"
	_import_cancel.text = "Отмена"
	_import_summary_label.text = _format_import_summary(summary, warnings)
	_import_modal.visible = true


func _format_import_summary(summary: Dictionary, warnings: Array) -> String:
	var exported_ms := int(summary.get("exportedAtUtcMs", 0))
	var lines: Array[String] = []
	lines.append("Экспортировано: %s %s" % [UIFmtScript.date_time_label(exported_ms, offset_minutes, true), UIFmtScript.offset_label(offset_minutes)])
	lines.append("Версия приложения: %s" % str(summary.get("appVersion", "—")))
	lines.append("Сессий: %d (завершено %d, отменено %d)" % [
		int(summary.get("sessionsCount", 0)),
		int(summary.get("completedSessions", 0)),
		int(summary.get("cancelledSessions", 0)),
	])
	lines.append("Деревьев: %d · категорий: %d" % [int(summary.get("treesCount", 0)), int(summary.get("categoriesCount", 0))])
	lines.append("Остаток до растения: %s" % UIFmtScript.duration_text(int(summary.get("rewardRemainderMs", 0))))
	var has_wildlife := bool(summary.get("hasWildlife", false))
	lines.append("Животные: %s" % ("есть данные" if has_wildlife else "нет данных"))
	lines.append("Политика наград: %s · генератор: v%d" % [str(summary.get("rewardPolicyVersion", "—")), int(summary.get("generatorVersion", 0))])
	for warning in warnings:
		if str(warning) != "":
			lines.append("Предупреждение: %s" % str(warning))
	return "\n".join(lines)


func _on_import_confirm_pressed() -> void:
	if _backup == null:
		return
	if _import_failed:
		_close_import_modal()
		return
	var result: Dictionary = _backup.confirm_import(_import_token)
	if bool(result.get("ok", false)):
		_import_token = ""
		_import_modal.visible = false
		var summary: Dictionary = result.get("summary", {}) if typeof(result.get("summary")) == TYPE_DICTIONARY else {}
		refresh()
		_set_backup_status("Импорт завершён: %d сессий, %d деревьев, %d категорий." % [
			int(summary.get("sessionsCount", 0)),
			int(summary.get("treesCount", 0)),
			int(summary.get("categoriesCount", 0)),
		])
		import_completed.emit(summary)
		return
	var error_code := str(result.get("error", "io_error"))
	_import_error.text = UIFmtScript.backup_error_text(error_code)
	_import_error.visible = true
	_import_failed = true
	_import_confirm.disabled = true
	_import_cancel.text = "Закрыть"
	refresh()


func _on_import_cancel_pressed() -> void:
	if not _import_failed and _import_token != "" and _backup != null:
		_backup.cancel_import(_import_token)
		_set_backup_status("Импорт отменён.")
	_import_failed = false
	_import_token = ""
	_import_modal.visible = false


func _close_import_modal() -> void:
	_import_failed = false
	_import_token = ""
	_import_modal.visible = false


# --- Back handling ------------------------------------------------------------------------

func is_modal_open() -> bool:
	return _editor_modal.visible or _archive_modal.visible or _import_modal.visible


func handle_back() -> bool:
	if _editor_modal.visible:
		_close_category_editor()
		return true
	if _archive_modal.visible:
		_close_archive_modal()
		return true
	if _import_modal.visible:
		if not _import_failed:
			_on_import_cancel_pressed()
		else:
			_close_import_modal()
		return true
	return false


func get_import_summary_text() -> String:
	return _import_summary_label.text


# --- UI helpers ---------------------------------------------------------------------------

func _node_id(raw: String) -> String:
	return raw.replace(":", "_").replace("/", "_").replace(".", "_")


func _label(text_value: String, font_size: int, color: Color, node_name: String = "") -> Label:
	return UiStyle.make_label(text_value, font_size, color, node_name)


func _tab_button(text_value: String, node_name: String) -> Button:
	var btn := UiStyle.make_button(text_value, "secondary", node_name, UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", 26)
	return btn


func _secondary_button(text_value: String, node_name: String, font_size: int = 26) -> Button:
	var btn := UiStyle.make_button(text_value, "secondary", node_name, UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", font_size)
	return btn


func _primary_button(text_value: String, node_name: String, font_size: int = 26) -> Button:
	var btn := UiStyle.make_button(text_value, "primary", node_name, UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", font_size)
	return btn


func _chip_button(text_value: String, node_name: String, active: bool) -> Button:
	var btn := UiStyle.make_button(text_value, "primary" if active else "secondary", node_name, UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", 24)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if active:
		for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			btn.add_theme_color_override(color_name, UiStyle.CTA_TEXT)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := btn.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if style != null:
			style.content_margin_left = 14
			style.content_margin_right = 14
			btn.add_theme_stylebox_override(state, style)
	return btn


func _style_select(button: Variant, active: bool) -> void:
	if button == null or not (button is Button):
		return
	var btn: Button = button
	var font_size: int = int(btn.get_theme_font_size("font_size"))
	UiStyle.style_button(btn, "primary" if active else "secondary", UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", font_size)
	if active:
		for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			btn.add_theme_color_override(color_name, UiStyle.CTA_TEXT)


func _style_chip(button: Variant, active: bool) -> void:
	if button == null or not (button is Button):
		return
	var btn: Button = button
	UiStyle.style_button(btn, "primary" if active else "secondary", UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", 24)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if active:
		for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			btn.add_theme_color_override(color_name, UiStyle.CTA_TEXT)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := btn.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if style != null:
			style.content_margin_left = 14
			style.content_margin_right = 14
			btn.add_theme_stylebox_override(state, style)


func _apply_safe_area() -> void:
	if not _built:
		return
	var insets := SafeArea.margins(get_viewport_rect().size)
	_safe_margin.add_theme_constant_override("margin_left", 20 + int(insets["left"]))
	_safe_margin.add_theme_constant_override("margin_right", 20 + int(insets["right"]))
	_safe_margin.add_theme_constant_override("margin_top", 20 + int(insets["top"]))
	_safe_margin.add_theme_constant_override("margin_bottom", 16 + int(insets["bottom"]))
