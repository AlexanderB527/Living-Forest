extends Control
## Statistics screen (Stage 006): periods day/week/month, totals, daily goal, activity chart,
## category filter/breakdown and session history. All numbers come from StatisticsController.

signal navigate_requested(section: String)

const UiStyle = preload("res://src/presentation/ui_style.gd")
const SafeArea = preload("res://src/presentation/safe_area.gd")
const UIFmtScript = preload("res://src/presentation/ui_format.gd")
const ActivityChartScript = preload("res://src/presentation/activity_chart.gd")

const MAX_HISTORY_ROWS := 100

var offset_minutes := 0

var _stats = null
var _period := "day"
var _category_filter := ""
var _status_filter := "all"
var _result: Dictionary = {}
var _built := false

var _safe_margin: MarginContainer
var _title: Label
var _period_buttons: Dictionary = {}
var _period_row: HBoxContainer
var _total_label: Label
var _sessions_label: Label
var _plants_label: Label
var _cancelled_label: Label
var _goal_value: Label
var _goal_status: Label
var _goal_progress: ProgressBar
var _chart: Control
var _activity_empty: Label
var _category_scroll: ScrollContainer
var _category_row: HBoxContainer
var _breakdown_box: VBoxContainer
var _breakdown_empty: Label
var _reset_filter_button: Button
var _status_buttons: Dictionary = {}
var _status_row: HBoxContainer
var _history_box: VBoxContainer
var _history_empty: Label
var _history_more: Label
var _nav_row: HBoxContainer


func _ready() -> void:
	_build()
	resized.connect(_apply_safe_area)
	_apply_safe_area()


func configure(statistics_controller) -> void:
	_stats = statistics_controller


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

	_title = _make_label("Статистика", 44, UiStyle.TEXT, "ScreenTitle")
	root.add_child(_title)

	_period_row = HBoxContainer.new()
	_period_row.name = "PeriodRow"
	_period_row.add_theme_constant_override("separation", 8)
	root.add_child(_period_row)
	_period_buttons["day"] = _make_tab_button("День", "PeriodDay")
	_period_buttons["week"] = _make_tab_button("Неделя", "PeriodWeek")
	_period_buttons["month"] = _make_tab_button("Месяц", "PeriodMonth")
	for key in ["day", "week", "month"]:
		var btn: Button = _period_buttons[key]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_period_pressed.bind(key))
		_period_row.add_child(btn)

	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(scroll)

	var content := VBoxContainer.new()
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	# Summary card
	var summary_panel := _make_panel("SummaryPanel")
	content.add_child(summary_panel)
	var summary_box := VBoxContainer.new()
	summary_box.name = "SummaryBox"
	summary_box.add_theme_constant_override("separation", 4)
	summary_panel.add_child(summary_box)
	var total_caption := _make_label("Время концентрации", 24, UiStyle.TEXT_MUTED, "TotalCaption")
	total_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary_box.add_child(total_caption)
	_total_label = _make_label("0 мин", 66, UiStyle.ACCENT, "TotalTime")
	_total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary_box.add_child(_total_label)
	var metrics := GridContainer.new()
	metrics.name = "Metrics"
	metrics.columns = 3
	metrics.add_theme_constant_override("h_separation", 6)
	metrics.add_theme_constant_override("v_separation", 4)
	summary_box.add_child(metrics)
	_sessions_label = _make_label("Успешных: 0", 24, UiStyle.TEXT_MUTED, "SessionsCount")
	_sessions_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sessions_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_sessions_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	metrics.add_child(_sessions_label)
	_plants_label = _make_label("Растений: 0", 24, UiStyle.TEXT_MUTED, "PlantsCount")
	_plants_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_plants_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_plants_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	metrics.add_child(_plants_label)
	_cancelled_label = _make_label("Отменено: 0", 24, UiStyle.TEXT_MUTED, "CancelledCount")
	_cancelled_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cancelled_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_cancelled_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	metrics.add_child(_cancelled_label)

	# Daily goal card
	var goal_panel := _make_panel("GoalPanel")
	content.add_child(goal_panel)
	var goal_box := VBoxContainer.new()
	goal_box.name = "GoalBox"
	goal_box.add_theme_constant_override("separation", 6)
	goal_panel.add_child(goal_box)
	var goal_header := HBoxContainer.new()
	goal_header.add_theme_constant_override("separation", 8)
	goal_box.add_child(goal_header)
	var goal_title := _make_label("Цель дня", 28, UiStyle.TEXT, "GoalTitle")
	goal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	goal_header.add_child(goal_title)
	_goal_status = _make_label("", 24, UiStyle.ACCENT, "GoalStatus")
	_goal_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	goal_header.add_child(_goal_status)
	_goal_value = _make_label("Цель дня выключена", 26, UiStyle.TEXT_MUTED, "GoalValue")
	goal_box.add_child(_goal_value)
	_goal_progress = ProgressBar.new()
	_goal_progress.name = "GoalProgress"
	_goal_progress.custom_minimum_size = Vector2(0, 24)
	_goal_progress.min_value = 0.0
	_goal_progress.max_value = 100.0
	_goal_progress.show_percentage = false
	_goal_progress.add_theme_stylebox_override("background", UiStyle.flat_style(UiStyle.CARD, UiStyle.CARD_BORDER, 12, 2, 0, 0))
	_goal_progress.add_theme_stylebox_override("fill", UiStyle.flat_style(UiStyle.CTA, UiStyle.CTA, 12, 0, 0, 0))
	goal_box.add_child(_goal_progress)

	# Activity chart card
	var activity_panel := _make_panel("ActivityPanel")
	content.add_child(activity_panel)
	var activity_box := VBoxContainer.new()
	activity_box.name = "ActivityBox"
	activity_box.add_theme_constant_override("separation", 6)
	activity_panel.add_child(activity_box)
	var activity_title := _make_label("Активность", 28, UiStyle.TEXT, "ActivityTitle")
	activity_box.add_child(activity_title)
	_activity_empty = _make_label("Пока нет завершённых сессий", 24, UiStyle.TEXT_MUTED, "ActivityEmpty")
	_activity_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	activity_box.add_child(_activity_empty)
	_chart = Control.new()
	_chart.set_script(ActivityChartScript)
	_chart.name = "ActivityChart"
	activity_box.add_child(_chart)

	# Categories filter/breakdown
	var categories_panel := _make_panel("CategoriesPanel")
	content.add_child(categories_panel)
	var categories_box := VBoxContainer.new()
	categories_box.name = "CategoriesBox"
	categories_box.add_theme_constant_override("separation", 6)
	categories_panel.add_child(categories_box)
	categories_box.add_child(_make_label("Категории", 28, UiStyle.TEXT, "CategoriesTitle"))
	_category_scroll = ScrollContainer.new()
	_category_scroll.name = "CategoryScroll"
	_category_scroll.custom_minimum_size = Vector2(0, 96)
	_category_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_category_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	categories_box.add_child(_category_scroll)
	_category_row = HBoxContainer.new()
	_category_row.name = "CategoryRow"
	_category_row.add_theme_constant_override("separation", 8)
	_category_scroll.add_child(_category_row)
	var breakdown_caption := _make_label("По категориям", 26, UiStyle.TEXT_MUTED, "BreakdownTitle")
	categories_box.add_child(breakdown_caption)
	_breakdown_box = VBoxContainer.new()
	_breakdown_box.name = "BreakdownList"
	_breakdown_box.add_theme_constant_override("separation", 4)
	categories_box.add_child(_breakdown_box)
	_breakdown_empty = _make_label("Нет данных по категориям", 24, UiStyle.TEXT_MUTED, "BreakdownEmpty")
	categories_box.add_child(_breakdown_empty)

	# History header + status filter
	var history_header := HBoxContainer.new()
	history_header.name = "HistoryHeader"
	history_header.add_theme_constant_override("separation", 8)
	content.add_child(history_header)
	var history_title := _make_label("История", 28, UiStyle.TEXT, "HistoryTitle")
	history_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history_header.add_child(history_title)
	_reset_filter_button = _make_compact_button("Сбросить фильтр", "ResetFilterButton")
	_reset_filter_button.pressed.connect(_on_reset_filter_pressed)
	history_header.add_child(_reset_filter_button)

	_status_row = HBoxContainer.new()
	_status_row.name = "StatusRow"
	_status_row.add_theme_constant_override("separation", 8)
	content.add_child(_status_row)
	_status_buttons["all"] = _make_tab_button("Все", "StatusAll")
	_status_buttons["completed"] = _make_tab_button("Успешные", "StatusCompleted")
	_status_buttons["cancelled"] = _make_tab_button("Отменённые", "StatusCancelled")
	for key in ["all", "completed", "cancelled"]:
		var btn: Button = _status_buttons[key]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_status_pressed.bind(key))
		btn.add_theme_font_size_override("font_size", 24)
		_status_row.add_child(btn)

	_history_empty = _make_label("Пока нет завершённых сессий. Начните первый фокус.", 26, UiStyle.TEXT_MUTED, "HistoryEmpty")
	_history_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_history_empty)
	_history_box = VBoxContainer.new()
	_history_box.name = "HistoryList"
	_history_box.add_theme_constant_override("separation", 8)
	content.add_child(_history_box)
	_history_more = _make_label("", 24, UiStyle.TEXT_MUTED, "HistoryMore")
	_history_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_history_more.visible = false
	content.add_child(_history_more)

	# Bottom navigation
	_nav_row = HBoxContainer.new()
	_nav_row.name = "BottomNav"
	_nav_row.add_theme_constant_override("separation", 8)
	root.add_child(_nav_row)
	var nav_home := _make_tab_button("Лес", "NavHome")
	nav_home.pressed.connect(func() -> void: navigate_requested.emit("home"))
	_nav_row.add_child(nav_home)
	var nav_stats := _make_tab_button("Статистика", "NavStatistics")
	nav_stats.pressed.connect(func() -> void: navigate_requested.emit("statistics"))
	_nav_row.add_child(nav_stats)
	var nav_settings := _make_tab_button("Настройки", "NavSettings")
	nav_settings.pressed.connect(func() -> void: navigate_requested.emit("settings"))
	_nav_row.add_child(nav_settings)
	for child in _nav_row.get_children():
		(child as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL


func refresh() -> void:
	if not _built or _stats == null:
		return
	var all_categories: Array = _stats.get_categories(true)
	if _category_filter != "" and _category_filter != "__none__":
		var found := false
		for cat in all_categories:
			if typeof(cat) == TYPE_DICTIONARY and str(cat.get("id", "")) == _category_filter:
				found = true
				break
		if not found:
			_category_filter = ""
	_result = _stats.get_statistics(_period, -1, offset_minutes, {
		"category_id": _category_filter,
		"status": _status_filter,
	})
	_render(all_categories)


func _render(all_categories: Array) -> void:
	_update_button_styles()
	_render_summary()
	_render_goal()
	_render_activity()
	_render_categories(all_categories)
	_render_breakdown()
	_render_history()


func _update_button_styles() -> void:
	for key in _period_buttons:
		_style_tab_button(_period_buttons[key], key == _period)
	for key in _status_buttons:
		_style_tab_button(_status_buttons[key], key == _status_filter)


func _render_summary() -> void:
	var total_ms := int(_result.get("total_success_ms", 0))
	_total_label.text = UIFmtScript.duration_text(total_ms)
	_sessions_label.text = "Успешных: %d" % int(_result.get("successful_sessions", 0))
	_plants_label.text = "Растений: %d" % int(_result.get("plants_earned", 0))
	_cancelled_label.text = "Отменено: %d" % int(_result.get("cancelled_sessions", 0))


func _render_goal() -> void:
	var goal = _result.get("goal", {})
	var goal_dict: Dictionary = goal if typeof(goal) == TYPE_DICTIONARY else {}
	if bool(goal_dict.get("enabled", false)):
		var target_ms := int(goal_dict.get("target_ms", 0))
		var today_ms := int(goal_dict.get("today_success_ms", 0))
		var ratio := float(goal_dict.get("progress", 0.0))
		_goal_status.visible = true
		if bool(goal_dict.get("achieved", false)):
			_goal_status.text = "Цель достигнута"
			_goal_status.add_theme_color_override("font_color", UiStyle.ACCENT)
		else:
			_goal_status.text = "Осталось %s" % UIFmtScript.duration_text(maxi(0, target_ms - today_ms))
			_goal_status.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
		_goal_value.add_theme_color_override("font_color", UiStyle.TEXT)
		_goal_value.text = "Сегодня: %s из %s · %s" % [
			UIFmtScript.duration_text(today_ms),
			UIFmtScript.duration_text(target_ms),
			UIFmtScript.percent(ratio),
		]
		_goal_progress.visible = true
		_goal_progress.value = clampf(ratio * 100.0, 0.0, 100.0)
	else:
		_goal_status.visible = false
		_goal_value.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
		_goal_value.text = "Цель дня выключена — включите её в настройках"
		_goal_progress.visible = false
		_goal_progress.value = 0.0


func _render_activity() -> void:
	var buckets = _result.get("activity", [])
	var total_ms := int(_result.get("total_success_ms", 0))
	_chart.set_data(buckets if typeof(buckets) == TYPE_ARRAY else [], _period)
	var has_completed := total_ms > 0
	_chart.visible = has_completed
	_activity_empty.visible = not has_completed
	if not has_completed:
		var has_any: bool = (_result.get("history", []) as Array).size() > 0
		_activity_empty.text = "Пока нет завершённых сессий" if not has_any else "Нет завершённых сессий с активностью за выбранный период"


func _render_categories(all_categories: Array) -> void:
	for child in _category_row.get_children():
		_category_row.remove_child(child)
		child.queue_free()
	_category_row.add_child(_make_category_chip("Все", "", "CategoryAll"))
	_category_row.add_child(_make_category_chip("Без категории", "__none__", "CategoryNone"))
	for cat in all_categories:
		if typeof(cat) != TYPE_DICTIONARY:
			continue
		var cat_id := str(cat.get("id", ""))
		var label := str(cat.get("name", ""))
		if bool(cat.get("archived", false)):
			label += " (архив)"
		_category_row.add_child(_make_category_chip(label, cat_id, "Category_%s" % cat_id))


func _make_category_chip(text_value: String, filter_id: String, node_name: String) -> Button:
	var active := _category_filter == filter_id
	var btn := _make_compact_button(text_value, node_name)
	btn.toggle_mode = false
	_style_tab_button(btn, active)
	if active:
		_style_tab_button(btn, true)
	btn.add_theme_font_size_override("font_size", 24)
	btn.pressed.connect(_on_category_pressed.bind(filter_id))
	return btn


func _render_breakdown() -> void:
	for child in _breakdown_box.get_children():
		_breakdown_box.remove_child(child)
		child.queue_free()
	var items = _result.get("categories_breakdown", [])
	var list: Array = items if typeof(items) == TYPE_ARRAY else []
	_breakdown_empty.visible = list.is_empty()
	for item in list:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var name_label := _make_label(str(item.get("name", "Без категории")), 26, UiStyle.TEXT)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(name_label)
		var right := _make_label("%s · %d" % [
			UIFmtScript.duration_text(int(item.get("total_success_ms", 0))),
			int(item.get("successful_sessions", 0)),
		], 24, UiStyle.TEXT_MUTED)
		right.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.add_child(right)
		_breakdown_box.add_child(row)


func _render_history() -> void:
	for child in _history_box.get_children():
		_history_box.remove_child(child)
		child.queue_free()
	var items = _result.get("history", [])
	var list: Array = items if typeof(items) == TYPE_ARRAY else []
	var filter_active: bool = _category_filter != "" or _status_filter != "all"
	_reset_filter_button.visible = filter_active
	_history_empty.visible = list.is_empty()
	if list.is_empty():
		if filter_active:
			_history_empty.text = "Нет сессий за выбранный период и фильтр."
		else:
			_history_empty.text = "Пока нет завершённых сессий. Начните первый фокус."
	else:
		_history_empty.text = ""
	var limit: int = mini(list.size(), MAX_HISTORY_ROWS)
	for i in limit:
		_history_box.add_child(_make_history_row(list[i]))
	_history_more.visible = list.size() > MAX_HISTORY_ROWS
	if list.size() > MAX_HISTORY_ROWS:
		_history_more.text = "Показаны последние %d из %d" % [MAX_HISTORY_ROWS, list.size()]


func _make_history_row(raw: Variant) -> Control:
	var item: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	var completed: bool = str(item.get("status", "")) == "completed"
	var panel := PanelContainer.new()
	panel.name = "HistoryRow_%s" % str(item.get("id", ""))
	panel.add_theme_stylebox_override("panel", UiStyle.flat_style(UiStyle.CARD, UiStyle.CARD_BORDER, 20, 2, 16, 12))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	box.add_child(top)
	var badge := PanelContainer.new()
	if completed:
		badge.add_theme_stylebox_override("panel", UiStyle.flat_style(UiStyle.CARD_SELECTED, UiStyle.SELECTED_BORDER, 12, 2, 10, 4))
	else:
		badge.add_theme_stylebox_override("panel", UiStyle.flat_style(UiStyle.DANGER_BG, UiStyle.DANGER, 12, 2, 10, 4))
	var badge_label := _make_label("Завершено" if completed else "Отменено", 24, UiStyle.TEXT)
	badge_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	badge.add_child(badge_label)
	top.add_child(badge)
	var date_label := _make_label(UIFmtScript.date_time_label(int(item.get("end_utc_ms", 0)), offset_minutes, false), 24, UiStyle.TEXT_MUTED)
	date_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	date_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	top.add_child(date_label)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	box.add_child(bottom)
	var species_label := _make_label(UIFmtScript.species_name(str(item.get("species", ""))), 24, UiStyle.TEXT)
	species_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	bottom.add_child(species_label)
	var category_text := str(item.get("category_name", "Без категории"))
	if not completed and str(item.get("cancel_reason", "")) == "clock_anomaly":
		category_text += " · смена часов"
	var category_label := _make_label(category_text, 24, UiStyle.TEXT_MUTED)
	category_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	category_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	bottom.add_child(category_label)
	var duration_text := ""
	if completed:
		duration_text = UIFmtScript.duration_text(int(item.get("success_ms", item.get("planned_ms", 0))))
	else:
		duration_text = UIFmtScript.elapsed_text(int(item.get("end_utc_ms", 0)) - int(item.get("started_utc_ms", 0)))
	var duration_label := _make_label(duration_text, 26, UiStyle.TEXT)
	duration_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	bottom.add_child(duration_label)
	return panel


func _on_period_pressed(period: String) -> void:
	if _period == period:
		return
	_period = period
	refresh()


func _on_status_pressed(status: String) -> void:
	if _status_filter == status:
		return
	_status_filter = status
	refresh()


func _on_category_pressed(filter_id: String) -> void:
	if _category_filter == filter_id:
		return
	_category_filter = filter_id
	refresh()


func _on_reset_filter_pressed() -> void:
	_category_filter = ""
	_status_filter = "all"
	refresh()


func get_period() -> String:
	return _period


func get_category_filter() -> String:
	return _category_filter


func get_status_filter() -> String:
	return _status_filter


func _make_label(text_value: String, font_size: int, color: Color, node_name: String = "") -> Label:
	return UiStyle.make_label(text_value, font_size, color, node_name)


func _make_panel(node_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = node_name
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(UiStyle.PANEL, UiStyle.PANEL_BORDER, 28, 16))
	return panel


func _make_tab_button(text_value: String, node_name: String) -> Button:
	var btn := UiStyle.make_button(text_value, "secondary", node_name, UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", 26)
	return btn


func _style_tab_button(button: Button, active: bool) -> void:
	UiStyle.style_button(button, "primary" if active else "secondary", UiStyle.TOUCH_MIN)
	button.add_theme_font_size_override("font_size", 24 if button.name.begins_with("Status") or button.name.begins_with("Category") else 26)
	if active:
		for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(color_name, UiStyle.CTA_TEXT)


func _make_compact_button(text_value: String, node_name: String) -> Button:
	var btn := UiStyle.make_button(text_value, "secondary", node_name, UiStyle.TOUCH_MIN)
	btn.add_theme_font_size_override("font_size", 24)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := btn.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if style != null:
			style.content_margin_left = 14
			style.content_margin_right = 14
			btn.add_theme_stylebox_override(state, style)
	return btn


func _apply_safe_area() -> void:
	if not _built:
		return
	var insets := SafeArea.margins(get_viewport_rect().size)
	_safe_margin.add_theme_constant_override("margin_left", 20 + int(insets["left"]))
	_safe_margin.add_theme_constant_override("margin_right", 20 + int(insets["right"]))
	_safe_margin.add_theme_constant_override("margin_top", 20 + int(insets["top"]))
	_safe_margin.add_theme_constant_override("margin_bottom", 16 + int(insets["bottom"]))
