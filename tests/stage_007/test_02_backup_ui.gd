extends RefCounted
## Приёмочные тесты этапа 007 (UI настроек/backup + SAF-мост): экспорт/импорт через SettingsScreen, отмена, ошибки, фокус.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const StatisticsController = preload("res://src/controllers/statistics_controller.gd")
const BackupController = preload("res://src/controllers/backup_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")
const SettingsScreenScript = preload("res://src/presentation/settings_screen.gd")
const AndroidBridgeScript = preload("res://src/android/android_bridge.gd")

const MIN := 60_000
const BASE_UTC := 1_800_000_000_000


class FakeSafBridge extends RefCounted:
	var export_result: Dictionary = {"ok": true}
	var import_result: Dictionary = {"ok": false, "error": "cancelled"}
	var export_calls: Array = []
	var import_calls: Array = []

	func is_available() -> bool:
		return false

	func get_elapsed_realtime_ms() -> int:
		return -1

	func get_boot_id() -> String:
		return ""

	func has_notification_permission() -> bool:
		return false

	func request_notification_permission() -> void:
		pass

	func can_schedule_exact() -> bool:
		return false

	func schedule_focus_end(_session_id: String, _trigger_at_utc_ms: int, _title: String, _body: String) -> String:
		return "unavailable"

	func cancel_focus_end(_session_id: String) -> void:
		pass

	func pick_export_file(suggested_name: String, mime: String, content: String) -> Dictionary:
		export_calls.append({"name": suggested_name, "mime": mime, "content": content})
		return export_result.duplicate(true)

	func pick_import_file(mime: String) -> Dictionary:
		import_calls.append(mime)
		return import_result.duplicate(true)


func run(t) -> void:
	await _ui(t)
	_saf_fallback(t)


func _setup(case_id: String, t) -> Dictionary:
	var dir: String = t.store_dir(case_id)
	var path: String = dir.path_join("state.json")
	var st: Dictionary = SaveState.empty(10)
	st["forest"] = ForestState.defaults(10)
	SaveStore.new(path).save_state(st)
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	repo = fc.repository
	var stats := StatisticsController.new(repo, fc)
	fc.start_focus("oak", 25 * MIN, "")
	clock.advance(25 * MIN)
	fc.reconcile()
	var cat: Dictionary = stats.create_category("Учёба", "#4FA85A")
	fc.update_settings({"selected_category_id": str(cat.category.id)})
	var now: int = clock.wall_ms
	var backup := BackupController.new(repo, fc, func(): return now)
	return {"path": path, "clock": clock, "repo": repo, "fc": fc, "stats": stats, "backup": backup, "now": now}


func _await_frame() -> void:
	await (Engine.get_main_loop() as SceneTree).process_frame


func _ui(t) -> void:
	t.begin("D02-ui", "SettingsScreen: экспорт/импорт backup, предпросмотр/отмена/подтверждение, ошибки, блокировка при фокусе")
	var ctx = _setup("D07_ui_src", t)
	var repo: ForestRepository = ctx.repo
	var fc: FocusController = ctx.fc
	var stats: StatisticsController = ctx.stats
	var backup: BackupController = ctx.backup
	var fake := FakeSafBridge.new()
	backup.bridge = fake
	var source_text: String = str(backup.build_export_text("0.1.0").text)
	var screen = SettingsScreenScript.new()
	screen.configure(stats, backup, fc, fake, "0.1.0")
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(screen)
	await _await_frame()
	screen.refresh()
	await _await_frame()
	var export_btn = screen.find_child("ExportBackupButton", true, false)
	var import_btn = screen.find_child("ImportBackupButton", true, false)
	var status = screen.find_child("BackupStatusLabel", true, false)
	var info = screen.find_child("BackupInfoLabel", true, false)
	var modal = screen.find_child("ImportModal", true, false)
	var summary_label = screen.find_child("ImportSummaryLabel", true, false)
	var warning_label = screen.find_child("ImportWarningLabel", true, false)
	var confirm_btn = screen.find_child("ImportConfirmButton", true, false)
	var cancel_btn = screen.find_child("ImportCancelButton", true, false)
	t.ok(export_btn != null and import_btn != null and status != null and info != null, "backup controls exist in SettingsScreen")
	t.ok(modal != null and summary_label != null and warning_label != null and confirm_btn != null and cancel_btn != null, "import preview modal controls exist")
	if export_btn == null or import_btn == null or status == null or modal == null:
		screen.free()
		stats.free()
		fc.free()
		backup.free()
		t.end()
		return
	t.eq(export_btn.disabled, false, "idle: export button enabled")
	t.eq(import_btn.disabled, false, "idle: import button enabled")
	t.eq(modal.visible, false, "import modal hidden initially")
	var imported_summaries := []
	screen.import_completed.connect(func(s): imported_summaries.append(s))
	# 1) Экспорт успешен через bridge (SAF).
	fake.export_result = {"ok": true}
	export_btn.emit_signal("pressed")
	await _await_frame()
	t.eq(fake.export_calls.size(), 1, "export: pick_export_file called once")
	t.eq(fake.export_calls[0].mime, "application/json", "export: mime application/json")
	t.ok(str(fake.export_calls[0].name).begins_with("living-forest-backup-"), "export: suggested filename prefix")
	var sent_env: Variant = JSON.parse_string(str(fake.export_calls[0].content))
	t.ok(typeof(sent_env) == TYPE_DICTIONARY and str(sent_env.get("format", "")) == "living-forest-backup", "export: content is backup envelope")
	t.ok(status.visible and status.text.begins_with("Сохранено:"), "export: status shows summary", status.text)
	t.ok(status.text.contains("1 сессий") or status.text.contains("1 сессия") or status.text.contains("сессий"), "export: status contains sessions count", status.text)
	# 2) Отмена выбора файла.
	fake.export_result = {"ok": false, "error": "cancelled"}
	export_btn.emit_signal("pressed")
	await _await_frame()
	t.eq(status.text, "Сохранение отменено.", "export: cancelled status")
	# 3) Недоступный мост (fallback).
	fake.export_result = {"ok": false, "error": "unavailable"}
	export_btn.emit_signal("pressed")
	await _await_frame()
	t.ok(status.text.contains("недоступ"), "export: unavailable friendly message", status.text)
	# 4) Импорт: предпросмотр и отмена — данные не меняются.
	var before_state: String = JSON.stringify(repo.get_state())
	fake.import_result = {"ok": true, "content": source_text}
	import_btn.emit_signal("pressed")
	await _await_frame()
	t.eq(fake.import_calls.size(), 1, "import: pick_import_file called once")
	t.eq(modal.visible, true, "import: preview modal opened")
	t.ok(summary_label.text.contains("Сессий: 1"), "import: preview shows session count", summary_label.text)
	t.ok(summary_label.text.contains("Деревьев:"), "import: preview shows trees")
	t.ok(warning_label.text.contains("будет заменено"), "import: shows replacement warning", warning_label.text)
	cancel_btn.emit_signal("pressed")
	await _await_frame()
	t.eq(modal.visible, false, "import: cancel closes modal")
	t.eq(JSON.stringify(repo.get_state()), before_state, "import: cancel does not change state")
	t.eq(status.text, "Импорт отменён.", "import: cancel status")
	# 5) Импорт: подтверждение — состояние заменяется, summary эмитится.
	# Подготовим другой валидный backup (из второго состояния) для проверки замены.
	var ctx2 = _setup("D07_ui_target_src", t)
	var other_text: String = str(ctx2.backup.build_export_text("0.1.0").text)
	ctx2.stats.free()
	ctx2.fc.free()
	ctx2.backup.free()
	fake.import_result = {"ok": true, "content": other_text}
	import_btn.emit_signal("pressed")
	await _await_frame()
	t.eq(modal.visible, true, "import: preview opened for confirm")
	confirm_btn.emit_signal("pressed")
	await _await_frame()
	t.eq(modal.visible, false, "import: confirm closes modal")
	t.ok(status.text.begins_with("Импорт завершён"), "import: success status", status.text)
	t.eq(imported_summaries.size(), 1, "import: import_completed signal emitted once")
	t.eq(repo.get_tree_count(), 1, "import: tree count matches imported state")
	t.eq(JSON.stringify(repo.get_history()), JSON.stringify(ctx2.repo.get_history()), "import: history replaced")
	t.eq(UiEquals(repo.get_settings(), ctx2.repo.get_settings()), true, "import: settings replaced")
	t.ok(status.text.contains("Импорт завершён"), "import: status contains confirmation")
	# 6) Ошибочный файл: понятное сообщение, состояние не меняется.
	var state_after_import: String = JSON.stringify(repo.get_state())
	fake.import_result = {"ok": true, "content": "{\"broken\""}
	import_btn.emit_signal("pressed")
	await _await_frame()
	t.eq(modal.visible, false, "import: invalid file does not open preview")
	t.ok(status.text.contains("JSON"), "import: invalid_json friendly message", status.text)
	t.eq(JSON.stringify(repo.get_state()), state_after_import, "import: invalid file leaves state unchanged")
	# 7) Активный фокус: кнопки disabled, пояснение, обработчик не вызывает bridge.
	fc.start_focus("pine", 25 * MIN, "")
	screen.refresh()
	await _await_frame()
	t.eq(export_btn.disabled, true, "focusing: export button disabled")
	t.eq(import_btn.disabled, true, "focusing: import button disabled")
	t.ok(info.text.contains("недоступны во время фокуса"), "focusing: explanation shown", info.text)
	var export_calls_before: int = fake.export_calls.size()
	var import_calls_before: int = fake.import_calls.size()
	screen._on_export_pressed()
	screen._on_import_pressed()
	await _await_frame()
	t.eq(fake.export_calls.size(), export_calls_before, "focusing: bridge export not called")
	t.eq(fake.import_calls.size(), import_calls_before, "focusing: bridge import not called")
	t.ok(status.text.contains("Сначала завершите"), "focusing: friendly active_session status", status.text)
	fc.cancel_focus()
	screen.refresh()
	await _await_frame()
	t.eq(export_btn.disabled, false, "after focus cancel: export button enabled again")
	t.eq(import_btn.disabled, false, "after focus cancel: import button enabled again")
	tree.root.remove_child(screen)
	screen.free()
	stats.free()
	fc.free()
	backup.free()
	t.end()


func UiEquals(a: Dictionary, b: Dictionary) -> bool:
	return JSON.stringify(JSON.parse_string(JSON.stringify(a))) == JSON.stringify(JSON.parse_string(JSON.stringify(b)))


func _saf_fallback(t) -> void:
	t.begin("D02-saf-fallback", "Реальный AndroidBridge на headless без плагина: SAF-методы возвращают unavailable без краша")
	var bridge = AndroidBridgeScript.new()
	t.eq(bridge.is_available(), false, "headless: plugin not available")
	var ex: Dictionary = bridge.pick_export_file("living-forest-backup-x.json", "application/json", "{}")
	t.eq(ex.get("ok", true), false, "bridge.pick_export_file no plugin -> ok=false")
	t.eq(ex.get("error", ""), "unavailable", "bridge.pick_export_file error unavailable")
	var im: Dictionary = bridge.pick_import_file("application/json")
	t.eq(im.get("ok", true), false, "bridge.pick_import_file no plugin -> ok=false")
	t.eq(im.get("error", ""), "unavailable", "bridge.pick_import_file error unavailable")
	var ctx = _setup("D07_saf_fallback", t)
	var bex: Dictionary = ctx.backup.export_via_bridge(bridge, "0.1.0")
	t.eq(bex.get("ok", true), false, "BackupController.export_via_bridge no plugin -> ok=false")
	t.eq(bex.get("error", ""), "unavailable", "export_via_bridge error unavailable")
	var bim: Dictionary = ctx.backup.import_via_bridge(bridge)
	t.eq(bim.get("ok", true), false, "BackupController.import_via_bridge no plugin -> ok=false")
	t.eq(bim.get("error", ""), "unavailable", "import_via_bridge error unavailable")
	ctx.fc.start_focus("pine", 25 * MIN, "")
	var bim_focus: Dictionary = ctx.backup.import_via_bridge(bridge)
	t.eq(bim_focus.get("error", ""), "active_session", "focusing blocks import_via_bridge before SAF")
	ctx.stats.free()
	ctx.fc.free()
	ctx.backup.free()
	t.end()
