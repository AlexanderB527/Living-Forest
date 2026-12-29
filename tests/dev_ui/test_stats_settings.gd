extends SceneTree
## Stage 006-007 UI tests: StatisticsScreen, SettingsScreen, categories, goal, backup export/import.
## Run: <godot> --headless --path . --script res://tests/dev_ui/test_stats_settings.gd
## Uses LFApp directly (no Diorama dependency) with deterministic clock and scripted bridge.

const AppScript = preload("res://src/presentation/app.gd")
const TestClock = preload("res://tests/dev_ui/test_clock.gd")
const FakeBridge = preload("res://tests/dev_ui/fake_android_bridge.gd")
const BackupCodecScript = preload("res://src/data/backup_codec.gd")
const UIFmtScript = preload("res://src/presentation/ui_format.gd")

const MIN := 60000
const DAY_MS := 86400000

var _failures: Array[String] = []
var _checks := 0
var _clock: RefCounted


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		print("FAIL: ", message)


func _press(node: Node) -> void:
	(node as BaseButton).pressed.emit()


func _dir_for(tag: String) -> String:
	return "user://ui_ss_%s_%d" % [tag, Time.get_ticks_usec()]


func _cleanup_dir(dir: String) -> void:
	var absolute := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(absolute):
		return
	for file_name in DirAccess.get_files_at(absolute):
		DirAccess.remove_absolute(absolute + "/" + file_name)
	DirAccess.remove_absolute(absolute)


func _make_app(clock: RefCounted, dir: String, bridge = null) -> CanvasLayer:
	var app: CanvasLayer = AppScript.new()
	app.clock_override = clock
	app.store_dir_override = dir
	app.offset_minutes_override = 0
	if bridge != null:
		app.bridge_override = bridge
	root.add_child(app)
	return app


func _free_app(app: Node) -> void:
	app.queue_free()
	await process_frame
	await process_frame


func _labels_text(node: Node) -> String:
	var parts: PackedStringArray = []
	for label in node.find_children("*", "Label", true, false):
		parts.append((label as Label).text)
	return " | ".join(parts)


func _all_buttons_text(node: Node) -> String:
	var parts: PackedStringArray = []
	for btn in node.find_children("*", "Button", true, false):
		parts.append((btn as Button).text)
	return " | ".join(parts)


func _complete_session(app: CanvasLayer, species: String, minutes: int, category_id: String = "") -> void:
	var result: Dictionary = app.controller.start_focus(species, minutes * MIN, category_id)
	_expect(bool(result.get("ok", false)), "seed start_focus %s/%d failed: %s" % [species, minutes, str(result.get("error", ""))])
	_clock.advance(minutes * MIN)
	app.controller.reconcile()
	_expect(app.controller.get_state_name() == "completed", "seed session must complete at deadline")
	app.controller.dismiss()
	await process_frame


func _run() -> void:
	_test_ui_format()
	await _test_statistics_screen()
	await _test_settings_screen()
	await _test_test_focus_mode()
	await _test_backup_flow()
	await _test_unavailable_bridge_and_back()
	if _failures.is_empty():
		print("STATS SETTINGS TEST PASS: %d checks passed." % _checks)
		quit(0)
	else:
		for failure in _failures:
			print("STATS SETTINGS TEST FAIL: ", failure)
		quit(1)


func _test_ui_format() -> void:
	_expect(UIFmtScript.duration_text(0) == "0 мин", "duration_text(0)")
	_expect(UIFmtScript.duration_text(25 * MIN) == "25 мин", "duration_text(25m)")
	_expect(UIFmtScript.duration_text(75 * MIN) == "1 ч 15 мин", "duration_text(75m)")
	_expect(UIFmtScript.duration_text(120 * MIN) == "2 ч", "duration_text(120m)")
	_expect(UIFmtScript.percent(0.8333) == "83%", "percent(83%)")
	_expect(UIFmtScript.percent(1.25) == "125%", "percent(125%)")
	_expect(UIFmtScript.species_name("pine") == "Сосна" and UIFmtScript.species_name("oak") == "Дуб" and UIFmtScript.species_name("birch") == "Берёза", "species labels")
	_expect(UIFmtScript.species_name("spruce") == "Ель" and UIFmtScript.species_name("maple") == "Клён" and UIFmtScript.species_name("willow") == "Ива" and UIFmtScript.species_name("larch") == "Лиственница" and UIFmtScript.species_name("rowan") == "Рябина" and UIFmtScript.species_name("cherry") == "Вишня", "six new species labels")
	_expect(UIFmtScript.SPECIES_IDS == FocusSession.SPECIES, "UIFmt species ids must match FocusSession canonical order")
	_expect(UIFmtScript.date_time_label(0, 0, true) == "01.01.1970 00:00", "date_time_label epoch")
	_expect(UIFmtScript.date_time_label(0, 180, false) == "01.01 03:00", "date_time_label offset")


func _test_statistics_screen() -> void:
	_clock = TestClock.new()
	_clock.utc_value = int(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 1, "day": 15, "hour": 9, "minute": 0, "second": 0})) * 1000
	_clock.mono_value = 10000
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	var dir := _dir_for("stats")
	var app := _make_app(_clock, dir, bridge)
	await process_frame

	var home: Control = app.get_node("Screen")
	var stats_screen: Control = app.get_node("StatisticsScreen")
	var stats_controller = app._stats_controller

	# Seed: category + 25 min pine (no category) + 50 min oak (category) + cancelled 15 min birch.
	var cat_result: Dictionary = stats_controller.create_category("Учёба", "#4FA85A")
	_expect(bool(cat_result.get("ok", false)), "category must be created")
	var cat_id := str(cat_result.get("category", {}).get("id", ""))
	await _complete_session(app, "pine", 25)
	await _complete_session(app, "oak", 50, cat_id)
	_expect(app.controller.start_focus("birch", 15 * MIN, "").get("ok", false), "cancel seed start")
	_clock.advance(10 * MIN)
	app.controller.cancel_focus()
	await create_timer(1.0).timeout
	await process_frame
	_expect(app.controller.get_state_name() == "idle", "cancel seed returns to idle")
	_expect(home.visible, "home visible after seeded sessions")

	# Empty state check on a separate fresh dir is covered by unavailable app; here open populated stats.
	_press(home.find_child("NavStatistics", true, false))
	await process_frame
	await process_frame
	_expect(stats_screen.visible and not home.visible, "statistics screen must open from home nav")
	_expect((stats_screen.find_child("ScreenTitle", true, false) as Label).text == "Статистика", "statistics title")
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "1 ч 15 мин", "day total must be 1 ч 15 мин, got %s" % (stats_screen.find_child("TotalTime", true, false) as Label).text)
	_expect((stats_screen.find_child("SessionsCount", true, false) as Label).text.contains("2"), "successful sessions must be 2")
	_expect((stats_screen.find_child("PlantsCount", true, false) as Label).text.contains("3"), "plants earned must be 3")
	_expect((stats_screen.find_child("CancelledCount", true, false) as Label).text.contains("1"), "cancelled count must be 1")
	var goal_progress := stats_screen.find_child("GoalProgress", true, false) as ProgressBar
	_expect(goal_progress != null and not goal_progress.visible, "goal progress hidden while goal disabled")
	_expect((stats_screen.find_child("GoalValue", true, false) as Label).text.contains("выключена"), "goal disabled text")

	var chart = stats_screen.find_child("ActivityChart", true, false)
	var buckets: Array = chart.get("_buckets")
	_expect(chart.visible and buckets.size() == 24, "day chart must have 24 buckets and be visible")
	var bucket_sum := 0
	for bucket in buckets:
		bucket_sum += int(bucket.get("success_ms", 0))
	_expect(bucket_sum == 75 * MIN, "sum of day activity buckets must equal total success ms, got %d" % bucket_sum)

	stats_controller.create_category("Работа", "#5FA8D3")
	_press(stats_screen.find_child("PeriodDay", true, false))
	await process_frame
	# Refresh rebuilds dynamic chips (categories changed outside the screen).
	stats_screen.refresh()
	await process_frame
	_expect(stats_screen.find_child("Category_cat_1", true, false) != null, "category chip for cat:1 must exist")
	_expect(stats_screen.find_child("Category_cat_2", true, false) != null, "category chip for cat:2 must exist")
	var breakdown_text := _labels_text(stats_screen.find_child("BreakdownList", true, false))
	_expect(breakdown_text.contains("Учёба") and breakdown_text.contains("50 мин"), "breakdown must show Учёба 50 мин: %s" % breakdown_text)
	_expect(breakdown_text.contains("Без категории") and breakdown_text.contains("25 мин"), "breakdown must show Без категории 25 мин")

	var history_list: Node = stats_screen.find_child("HistoryList", true, false)
	_expect(history_list.get_child_count() == 3, "history must show 3 sessions, got %d" % history_list.get_child_count())
	var history_text := _labels_text(history_list)
	_expect(history_text.contains("Завершено") and history_text.contains("Отменено"), "history must distinguish completed/cancelled by text")
	_expect(history_text.contains("Сосна") and history_text.contains("Дуб") and history_text.contains("Берёза"), "history must show species names")
	_expect(history_text.contains("Учёба") and history_text.contains("Без категории"), "history must show category names")
	_expect(not (stats_screen.find_child("HistoryEmpty", true, false) as Label).visible, "history empty state hidden when data exists")

	# Period switching.
	_press(stats_screen.find_child("PeriodWeek", true, false))
	await process_frame
	_expect(stats_screen.get_period() == "week", "period must switch to week")
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "1 ч 15 мин", "week total same day dataset")
	_expect((chart.get("_buckets") as Array).size() == 7, "week chart must have 7 buckets")
	_press(stats_screen.find_child("PeriodMonth", true, false))
	await process_frame
	_expect(stats_screen.get_period() == "month", "period must switch to month")
	_expect((chart.get("_buckets") as Array).size() == 31, "January month chart must have 31 buckets")
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "1 ч 15 мин", "month total same day dataset")
	_press(stats_screen.find_child("PeriodDay", true, false))
	await process_frame

	# Category filters.
	_press(stats_screen.find_child("Category_cat_1", true, false))
	await process_frame
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "50 мин", "category filter must show 50 мин")
	_expect((stats_screen.find_child("SessionsCount", true, false) as Label).text.contains("1"), "category filter sessions=1")
	_expect((stats_screen.find_child("PlantsCount", true, false) as Label).text.contains("2"), "category filter plants=2")
	_expect((stats_screen.find_child("HistoryList", true, false) as Node).get_child_count() == 1, "category filter history=1")
	_expect((stats_screen.find_child("ResetFilterButton", true, false) as Button).visible, "reset filter button visible when filtered")
	_press(stats_screen.find_child("CategoryNone", true, false))
	await process_frame
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "25 мин", "none category shows 25 мин")
	_expect((stats_screen.find_child("CancelledCount", true, false) as Label).text.contains("1"), "none category includes cancelled session")
	_expect((stats_screen.find_child("HistoryList", true, false) as Node).get_child_count() == 2, "none category history=2")
	_press(stats_screen.find_child("Category_cat_2", true, false))
	await process_frame
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "0 мин", "empty category total 0")
	var empty_label := stats_screen.find_child("HistoryEmpty", true, false) as Label
	_expect(empty_label.visible and empty_label.text.contains("Нет сессий"), "empty filtered period message must be shown")
	_press(stats_screen.find_child("ResetFilterButton", true, false))
	await process_frame
	_expect(stats_screen.get_category_filter() == "" and stats_screen.get_status_filter() == "all", "reset filter clears filters")
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "1 ч 15 мин", "reset restores total")
	_expect(not (stats_screen.find_child("ResetFilterButton", true, false) as Button).visible, "reset button hidden when no filter")

	# Status filter.
	_press(stats_screen.find_child("StatusCancelled", true, false))
	await process_frame
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "0 мин", "cancelled filter excludes minutes")
	var cancelled_history: Node = stats_screen.find_child("HistoryList", true, false)
	_expect(cancelled_history.get_child_count() == 1, "cancelled filter history=1")
	_expect(_labels_text(cancelled_history).contains("Отменено"), "cancelled row labelled")
	_press(stats_screen.find_child("StatusAll", true, false))
	await process_frame
	_expect((stats_screen.find_child("HistoryList", true, false) as Node).get_child_count() == 3, "status all restores history")

	# Daily goal states from StatisticsController.
	stats_controller.set_daily_goal(120)
	stats_screen.refresh()
	await process_frame
	goal_progress = stats_screen.find_child("GoalProgress", true, false) as ProgressBar
	_expect(goal_progress.visible and absf(goal_progress.value - 62.5) < 0.01, "goal progress 75/120 = 62.5%%, got %s" % str(goal_progress.value))
	_expect((stats_screen.find_child("GoalStatus", true, false) as Label).text.contains("Осталось 45 мин"), "goal remaining text")
	stats_controller.set_daily_goal(60)
	stats_screen.refresh()
	await process_frame
	goal_progress = stats_screen.find_child("GoalProgress", true, false) as ProgressBar
	_expect(absf(goal_progress.value - 100.0) < 0.01, "goal bar clamps at 100%%")
	_expect((stats_screen.find_child("GoalStatus", true, false) as Label).text == "Цель достигнута", "goal achieved text")
	_expect((stats_screen.find_child("GoalValue", true, false) as Label).text.contains("125%"), "goal percent text can exceed 100%")
	stats_controller.set_daily_goal(0)
	stats_screen.refresh()
	await process_frame
	_expect(not (stats_screen.find_child("GoalProgress", true, false) as ProgressBar).visible, "goal hidden after disabling")
	_expect((stats_screen.find_child("GoalValue", true, false) as Label).text.contains("выключена"), "goal disabled text restored")

	# Back from statistics root returns home.
	app.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_expect(home.visible and not stats_screen.visible, "back from statistics must return home")

	await _free_app(app)
	_cleanup_dir(dir)


func _test_settings_screen() -> void:
	_clock = TestClock.new()
	_clock.utc_value = int(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 1, "day": 15, "hour": 9, "minute": 0, "second": 0})) * 1000
	_clock.mono_value = 10000
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	var dir := _dir_for("settings")
	var app := _make_app(_clock, dir, bridge)
	await process_frame

	var home: Control = app.get_node("Screen")
	var settings: Control = app.get_node("SettingsScreen")
	var stats_controller = app._stats_controller
	stats_controller.create_category("Учёба", "#4FA85A")

	_press(home.find_child("NavSettings", true, false))
	await process_frame
	await process_frame
	_expect(settings.visible and not home.visible, "settings screen must open")
	_expect((settings.find_child("ScreenTitle", true, false) as Label).text == "Настройки", "settings title")

	# Presets and species sync to settings + home selection.
	_press(settings.find_child("Preset_50_10", true, false))
	await process_frame
	var cfg: Dictionary = app.controller.get_settings()
	_expect(int(cfg.get("focus_duration_ms", 0)) == 50 * MIN and int(cfg.get("rest_duration_ms", 0)) == 10 * MIN, "preset 50/10 must persist focus/rest")
	_expect(str(cfg.get("last_preset_id", "")) == "50_10", "last_preset_id must persist")
	_expect(home.selected_minutes == 50, "home selection must sync to preset 50")
	_press(settings.find_child("SpeciesOption_oak", true, false))
	await process_frame
	_expect(str(app.controller.get_settings().get("selected_species", "")) == "oak", "default species must persist")
	_expect(home.selected_species == "oak", "home selection must sync species")

	# Notifications toggle.
	_press(settings.find_child("NotificationsToggle", true, false))
	await process_frame
	_expect(not bool(app.controller.get_settings().get("notifications_enabled", true)), "notifications must disable")
	_expect((settings.find_child("NotificationsStatus", true, false) as Label).text.contains("выключены"), "notifications disabled status text")
	_press(settings.find_child("NotificationsToggle", true, false))
	await process_frame
	_expect(bool(app.controller.get_settings().get("notifications_enabled", false)), "notifications must enable again")
	_expect((settings.find_child("NotificationsStatus", true, false) as Label).text.contains("точные будильники"), "notifications permission status shown")

	# Daily goal controls.
	_press(settings.find_child("GoalToggle", true, false))
	await process_frame
	_expect(int(app.controller.get_settings().get("daily_goal_minutes", 0)) == 30, "goal toggle enables 30 min")
	_press(settings.find_child("GoalChip_45", true, false))
	await process_frame
	_expect(int(app.controller.get_settings().get("daily_goal_minutes", 0)) == 45, "goal chip sets 45 min")
	_expect((settings.find_child("GoalValue", true, false) as Label).text.contains("45"), "goal value text shows 45")
	_press(settings.find_child("GoalToggle", true, false))
	await process_frame
	_expect(int(app.controller.get_settings().get("daily_goal_minutes", -1)) == 0, "goal toggle disables goal")

	# Performance profile.
	_press(settings.find_child("ProfileOption_high", true, false))
	await process_frame
	_expect(str(app.controller.get_settings().get("performance_profile", "")) == "high", "profile high selected")
	_expect((settings.find_child("ProfileDescription", true, false) as Label).text.contains("40"), "profile description shows high agent limit")
	_press(settings.find_child("ProfileOption_saver", true, false))
	await process_frame
	_expect(str(app.controller.get_settings().get("performance_profile", "")) == "saver", "profile saver selected")
	_press(settings.find_child("ProfileOption_balanced", true, false))
	await process_frame

	# Category editor: create, validation, edit, default, archive.
	_press(settings.find_child("AddCategoryButton", true, false))
	await process_frame
	var editor := settings.find_child("CategoryEditorModal", true, false) as Control
	_expect(editor.visible, "category editor modal must open")
	var name_input := settings.find_child("CategoryNameInput", true, false) as LineEdit
	name_input.text = "Спорт"
	_press(settings.find_child("Color_2", true, false))
	_press(settings.find_child("CategorySaveButton", true, false))
	await process_frame
	_expect(not editor.visible, "editor closes after save")
	var cats: Array = stats_controller.get_categories(false)
	var sport_id := ""
	var study_id := ""
	for cat in cats:
		if str(cat.get("name", "")) == "Спорт":
			sport_id = str(cat.get("id", ""))
			_expect(str(cat.get("color", "")) == "#5FA8D3", "chosen color must be saved, got %s" % str(cat.get("color", "")))
		if str(cat.get("name", "")) == "Учёба":
			study_id = str(cat.get("id", ""))
	_expect(sport_id != "" and study_id != "", "created and existing categories present")
	_expect(settings.find_child("CategoryRow_%s" % sport_id.replace(":", "_"), true, false) != null, "category row rendered")

	# Duplicate name rejected (case-insensitive) with readable error.
	_press(settings.find_child("AddCategoryButton", true, false))
	await process_frame
	name_input.text = "учёба"
	_press(settings.find_child("CategorySaveButton", true, false))
	await process_frame
	_expect(editor.visible, "duplicate category must keep editor open")
	var editor_error := settings.find_child("CategoryEditorError", true, false) as Label
	_expect(editor_error.visible and editor_error.text.contains("уже существует"), "duplicate category error shown: %s" % editor_error.text)
	_press(settings.find_child("CategoryCancelButton", true, false))
	await process_frame
	_expect(not editor.visible, "editor cancel closes modal")

	# Empty name rejected.
	_press(settings.find_child("AddCategoryButton", true, false))
	await process_frame
	name_input.text = "   "
	_press(settings.find_child("CategorySaveButton", true, false))
	await process_frame
	_expect(editor.visible and editor_error.visible, "empty name must be rejected with error")
	app.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_expect(not editor.visible and settings.visible, "back closes modal before leaving settings")

	# Rename + recolor.
	_press(settings.find_child("CategoryEdit_%s" % sport_id.replace(":", "_"), true, false))
	await process_frame
	_expect(editor.visible and name_input.text == "Спорт", "edit modal prefilled")
	name_input.text = "Здоровье"
	_press(settings.find_child("Color_4", true, false))
	_press(settings.find_child("CategorySaveButton", true, false))
	await process_frame
	var renamed := false
	for cat in stats_controller.get_categories(false):
		if str(cat.get("id", "")) == sport_id:
			renamed = str(cat.get("name", "")) == "Здоровье" and str(cat.get("color", "")) == "#D98B3A"
	_expect(renamed, "category rename and recolor persisted")

	# Default category selection.
	_press(settings.find_child("DefaultCategory_%s" % study_id.replace(":", "_"), true, false))
	await process_frame
	_expect(str(app.controller.get_settings().get("selected_category_id", "")) == study_id, "default category must persist")

	# Home start uses default category (50 min / oak from settings).
	_press(settings.find_child("NavHome", true, false))
	await process_frame
	_press(home.find_child("StartButton", true, false))
	await process_frame
	var active = app.controller.get_snapshot().get("active_session")
	_expect(typeof(active) == TYPE_DICTIONARY and str(active.get("category_id", "")) == study_id, "started session must use default category")
	_expect(typeof(active) == TYPE_DICTIONARY and str(active.get("species", "")) == "oak", "started session must use default species")
	app.controller.cancel_focus()
	await create_timer(1.0).timeout
	await process_frame
	_expect(app.controller.get_state_name() == "idle" and home.visible, "cancel cleanup returns home")

	# Archive: cancel first, then confirm; selected default resets.
	_press(home.find_child("NavSettings", true, false))
	await process_frame
	_press(settings.find_child("CategoryArchive_%s" % study_id.replace(":", "_"), true, false))
	await process_frame
	var archive_modal := settings.find_child("ArchiveModal", true, false) as Control
	_expect(archive_modal.visible, "archive confirmation must open")
	_expect((settings.find_child("ArchiveText", true, false) as Label).text.contains("Учёба"), "archive dialog names category")
	_press(settings.find_child("ArchiveCancelButton", true, false))
	await process_frame
	_expect(not archive_modal.visible and not bool(stats_controller.get_categories(true)[0].get("archived", false)), "archive cancel keeps category active")
	_press(settings.find_child("CategoryArchive_%s" % study_id.replace(":", "_"), true, false))
	await process_frame
	_press(settings.find_child("ArchiveConfirmButton", true, false))
	await process_frame
	_expect(not archive_modal.visible, "archive confirms and closes")
	var archived := false
	for cat in stats_controller.get_categories(true):
		if str(cat.get("id", "")) == study_id:
			archived = bool(cat.get("archived", false))
	_expect(archived, "category archived flag persisted")
	_expect(str(app.controller.get_settings().get("selected_category_id", "not-empty")) == "", "archiving default category resets selected_category_id")
	var default_chips_text := _all_buttons_text(settings.find_child("DefaultCategoryRow", true, false))
	_expect(not default_chips_text.contains("Учёба"), "archived category not offered for new sessions")
	_press(settings.find_child("CategoryArchive_%s" % sport_id.replace(":", "_"), true, false))
	await process_frame
	_press(settings.find_child("ArchiveConfirmButton", true, false))
	await process_frame
	# Unarchive not supported; keep at least one active category for later backup tests.
	stats_controller.create_category("Дом", "#8FD16B")
	settings.refresh()
	await process_frame

	# Settings back from root returns home; non-modal back closes modal handled above.
	app.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_expect(home.visible and not settings.visible, "back from settings root returns home")

	await _free_app(app)
	_cleanup_dir(dir)


func _test_backup_flow() -> void:
	_clock = TestClock.new()
	_clock.utc_value = int(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 1, "day": 15, "hour": 9, "minute": 0, "second": 0})) * 1000
	_clock.mono_value = 10000
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	var dir := _dir_for("backup")
	var app := _make_app(_clock, dir, bridge)
	await process_frame

	var home: Control = app.get_node("Screen")
	var settings: Control = app.get_node("SettingsScreen")
	var stats_controller = app._stats_controller

	# Seed data: one category, one completed 25-min session.
	stats_controller.create_category("Учёба", "#4FA85A")
	await _complete_session(app, "pine", 25)
	_press(home.find_child("NavSettings", true, false))
	await process_frame

	var export_btn := settings.find_child("ExportBackupButton", true, false) as Button
	var import_btn := settings.find_child("ImportBackupButton", true, false) as Button
	var status_label := settings.find_child("BackupStatusLabel", true, false) as Label
	_expect(not export_btn.disabled and not import_btn.disabled, "backup buttons enabled while idle")

	# Export success.
	bridge.export_result = {"ok": true}
	bridge.export_calls.clear()
	_press(export_btn)
	await process_frame
	_expect(bridge.export_calls.size() == 1, "export must call bridge pick_export_file once")
	var call: Dictionary = bridge.export_calls[0] if bridge.export_calls.size() > 0 else {}
	_expect(str(call.get("mime", "")) == "application/json", "export MIME must be application/json")
	_expect(str(call.get("name", "")).begins_with("living-forest-backup-") and str(call.get("name", "")).ends_with(".json"), "export filename pattern: %s" % str(call.get("name", "")))
	var exported_text := str(call.get("content", ""))
	var parsed_backup: Dictionary = BackupCodecScript.parse_and_validate(exported_text, _clock.utc_value)
	_expect(bool(parsed_backup.get("ok", false)), "exported text must pass BackupCodec validation: %s" % str(parsed_backup.get("error", "")))
	_expect(int(parsed_backup.get("summary", {}).get("sessionsCount", 0)) == 1 and int(parsed_backup.get("summary", {}).get("treesCount", 0)) == 1, "export summary must reflect state")
	_expect(status_label.visible and status_label.text.contains("Сохранено"), "export success status shown: %s" % status_label.text)

	# Export cancel and export error.
	bridge.export_result = {"ok": false, "error": "cancelled"}
	_press(export_btn)
	await process_frame
	_expect(status_label.text.contains("отменено"), "export cancel message shown")
	bridge.export_result = {"ok": false, "error": "io_error"}
	_press(export_btn)
	await process_frame
	_expect(status_label.text.contains("файл"), "export io error message shown: %s" % status_label.text)

	# Mutate state after export (extra category + completed session) to verify import replace.
	stats_controller.create_category("Лишняя", "#D1664F")
	await _complete_session(app, "oak", 25)
	_press(home.find_child("NavSettings", true, false))
	await process_frame
	_expect(stats_controller.get_categories(true).size() == 2, "extra category present before import")

	# Import preview + cancel.
	bridge.import_result = {"ok": true, "content": exported_text}
	bridge.import_calls.clear()
	_press(import_btn)
	await process_frame
	var import_modal := settings.find_child("ImportModal", true, false) as Control
	_expect(import_modal.visible, "import preview modal must open")
	_expect((settings.find_child("ImportWarningLabel", true, false) as Label).text.contains("будет заменено"), "import warning about replacement shown")
	var summary_text: String = settings.get_import_summary_text()
	_expect(summary_text.contains("Сессий: 1") and summary_text.contains("Деревьев: 1"), "import preview summary must show counts: %s" % summary_text)
	_expect(summary_text.contains("Версия приложения: 0.4.0") and summary_text.contains("Экспортировано:"), "import preview shows version/date")
	_expect(summary_text.contains("завершено 1") and summary_text.contains("отменено 0"), "import preview shows completed/cancelled breakdown")
	_press(settings.find_child("ImportCancelButton", true, false))
	await process_frame
	_expect(not import_modal.visible, "import cancel closes preview")
	_expect(status_label.text.contains("Импорт отменён"), "import cancel status shown")
	_expect(stats_controller.get_categories(true).size() == 2, "import cancel must not change state")

	# Import confirm: atomic replace, repository reload, settings refreshed, stays on settings screen.
	var wildlife_before = app._wildlife_controller
	_press(import_btn)
	await process_frame
	_expect(import_modal.visible, "import preview reopens")
	_press(settings.find_child("ImportConfirmButton", true, false))
	await process_frame
	await process_frame
	_expect(not import_modal.visible, "import confirm closes modal")
	_expect(status_label.text.contains("Импорт завершён"), "import success status shown: %s" % status_label.text)
	_expect(settings.visible, "after import UI stays on settings screen")
	_expect(app.controller.get_state_name() == "idle", "focus controller reset to idle after import")
	_expect(app._wildlife_controller != wildlife_before, "wildlife controller must be recreated after import")
	var cats_after: Array = stats_controller.get_categories(true)
	_expect(cats_after.size() == 1 and str(cats_after[0].get("name", "")) == "Учёба", "import must restore categories from backup")
	var restored_stats: Dictionary = stats_controller.get_statistics("day", _clock.utc_value, 0, {})
	_expect(int(restored_stats.get("successful_sessions", 0)) == 1, "import must restore completed session count")
	_expect(int(restored_stats.get("total_success_ms", 0)) == 25 * MIN, "import must restore 25 minutes")
	_expect(int(restored_stats.get("plants_earned", 0)) == 1, "import must restore 1 plant")
	_expect((settings.find_child("BackupStatusLabel", true, false) as Label).text.contains("Импорт завершён"), "backup status persists after refresh")

	# Duplicate import of the same file is allowed and idempotent.
	bridge.import_result = {"ok": true, "content": exported_text}
	_press(import_btn)
	await process_frame
	_press(settings.find_child("ImportConfirmButton", true, false))
	await process_frame
	await process_frame
	_expect(int(stats_controller.get_statistics("day", _clock.utc_value, 0, {}).get("total_success_ms", 0)) == 25 * MIN, "repeat import keeps same totals")

	# Invalid backup content: readable error, no preview.
	bridge.import_result = {"ok": true, "content": "{ definitely not json"}
	_press(import_btn)
	await process_frame
	_expect(not import_modal.visible, "invalid backup must not open preview")
	_expect(status_label.text.contains("JSON"), "invalid JSON error message shown: %s" % status_label.text)
	_expect(stats_controller.get_categories(true).size() == 1, "invalid backup does not touch state")

	# Import at focusing is rejected before file pick: simulate focus and navigate to settings.
	_app_start_focus(app)
	await process_frame
	app._on_navigate_requested("settings")
	await process_frame
	await process_frame
	_expect(settings.visible, "settings can be shown for focusing-state test")
	_expect(export_btn.disabled and import_btn.disabled, "backup buttons disabled while focusing")
	_expect((settings.find_child("BackupInfoLabel", true, false) as Label).text.contains("недоступны"), "focusing backup explanation shown")
	bridge.import_calls.clear()
	_press(import_btn)
	await process_frame
	_expect(bridge.import_calls.size() == 0, "focusing must reject import before picking a file")
	_expect(status_label.text.contains("завершите"), "focusing import error message shown: %s" % status_label.text)
	app.controller.cancel_focus()
	await create_timer(1.0).timeout
	await process_frame

	await _free_app(app)
	_cleanup_dir(dir)


func _app_start_focus(app: CanvasLayer) -> void:
	var result: Dictionary = app.controller.start_focus("pine", 25 * MIN, "")
	_expect(bool(result.get("ok", false)), "focusing test start must succeed")


func _test_test_focus_mode() -> void:
	_clock = TestClock.new()
	_clock.utc_value = int(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 1, "day": 15, "hour": 9, "minute": 0, "second": 0})) * 1000
	_clock.mono_value = 10000
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	var dir := _dir_for("testfocus")
	var app := _make_app(_clock, dir, bridge)
	await process_frame
	var home: Control = app.get_node("Screen")
	var settings: Control = app.get_node("SettingsScreen")
	var focus: Control = app.get_node("FocusScreen")
	_press(home.find_child("NavSettings", true, false))
	await process_frame
	await process_frame
	var test_button := settings.find_child("StartTestFocusButton", true, false) as Button
	_expect(test_button != null, "test focus button exists in settings")
	_press(test_button)
	await process_frame
	await process_frame
	_expect(app.controller.get_state_name() == "focusing", "test focus must start focusing")
	var snapshot: Dictionary = app.controller.get_snapshot()
	_expect(int(snapshot.get("planned_ms", 0)) == MIN, "test focus planned_ms must be 60000")
	_expect(focus.visible, "test focus must open focus screen")
	_clock.advance(30000)
	app._process(0.3)
	await process_frame
	_expect((focus.find_child("GrowthLabel", true, false) as Label).text == "Рост: 50%", "test focus sapling grows to 50% in 30s")
	_expect((focus.find_child("Timer", true, false) as Label).text == "00:30", "test focus timer shows 00:30 at half")
	_clock.advance(30000)
	app._process(0.3)
	await process_frame
	await process_frame
	_expect(app.controller.get_state_name() == "completed", "test focus completes in 1 minute")
	var after: Dictionary = app.controller.get_snapshot()
	_expect(int(after.get("reward_remainder_ms", -1)) == 0, "test focus does not touch R01 remainder")
	_expect(int(after.get("tree_count", 0)) == 1, "test focus plants exactly 1 tree")
	var tree: Dictionary = after.get("forest", {}).get("trees", [])[0]
	_expect(int(tree.get("growth_floor", 0)) == ForestGrowth.FULL_AGE_MS, "test tree is fully adult (growth_floor=FULL_AGE_MS)")
	var complete: Control = app.get_node("CompleteScreen")
	_expect(complete.visible, "completion screen opens after test focus")
	_expect((complete.find_child("RewardSummary", true, false) as Label).text.contains("1 дерево"), "completion shows +1 tree for test focus")
	_expect((complete.find_child("TestModeNote", true, false) as Label).visible, "completion shows test mode note")
	# Statistics count the test session as 1 successful minute and 1 plant.
	_press(complete.find_child("CompleteHomeButton", true, false))
	await process_frame
	_press(home.find_child("NavStatistics", true, false))
	await process_frame
	await process_frame
	var stats_screen: Control = app.get_node("StatisticsScreen")
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "1 мин", "test focus adds 1 successful minute to statistics")
	_expect((stats_screen.find_child("PlantsCount", true, false) as Label).text.contains("1"), "test focus adds 1 plant to statistics")
	await _free_app(app)
	_cleanup_dir(dir)


func _test_unavailable_bridge_and_back() -> void:
	_clock = TestClock.new()
	var dir := _dir_for("unavail")
	var app := _make_app(_clock, dir, null)
	await process_frame
	var home: Control = app.get_node("Screen")
	var stats_screen: Control = app.get_node("StatisticsScreen")
	var settings: Control = app.get_node("SettingsScreen")

	# Empty statistics state without any sessions.
	_press(home.find_child("NavStatistics", true, false))
	await process_frame
	await process_frame
	_expect((stats_screen.find_child("TotalTime", true, false) as Label).text == "0 мин", "empty statistics total 0")
	_expect((stats_screen.find_child("SessionsCount", true, false) as Label).text == "Успешных: 0", "empty successful sessions 0")
	_expect((stats_screen.find_child("PlantsCount", true, false) as Label).text == "Растений: 0", "empty plants 0")
	_expect(not stats_screen.find_child("ActivityChart", true, false).visible, "empty chart hidden")
	_expect((stats_screen.find_child("ActivityEmpty", true, false) as Label).visible, "empty activity message shown")
	_expect((stats_screen.find_child("HistoryEmpty", true, false) as Label).visible, "empty history message shown")
	_expect((stats_screen.find_child("HistoryEmpty", true, false) as Label).text.contains("Пока нет завершённых сессий"), "empty history message text")
	_expect((stats_screen.find_child("HistoryList", true, false) as Node).get_child_count() == 0, "empty history has no rows")

	# Settings with unavailable SAF bridge.
	_press(stats_screen.find_child("NavSettings", true, false))
	await process_frame
	await process_frame
	_expect(settings.visible, "settings opens from statistics nav")
	var status_label := settings.find_child("BackupStatusLabel", true, false) as Label
	_press(settings.find_child("ExportBackupButton", true, false))
	await process_frame
	_expect(status_label.visible and status_label.text.contains("недоступен"), "unavailable export message: %s" % status_label.text)
	_press(settings.find_child("ImportBackupButton", true, false))
	await process_frame
	_expect(status_label.text.contains("недоступен"), "unavailable import message: %s" % status_label.text)

	# AndroidBridge fallback for SAF methods on desktop/headless.
	var real_bridge = load("res://src/android/android_bridge.gd").new()
	_expect(real_bridge.pick_export_file("a.json", "application/json", "{}") == {"ok": false, "error": "unavailable"}, "bridge pick_export_file fallback")
	_expect(real_bridge.pick_import_file("application/json") == {"ok": false, "error": "unavailable"}, "bridge pick_import_file fallback")

	await _free_app(app)
	_cleanup_dir(dir)
