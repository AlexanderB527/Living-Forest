extends SceneTree
## Regression test: Settings layout must not overflow horizontally when an update is available,
## and the home Update banner must navigate to Settings without errors.

const AppScript = preload("res://src/presentation/app.gd")
const TestClock = preload("res://tests/dev_ui/test_clock.gd")

var _failures: Array[String] = []
var _checks := 0


class UpdateBridge extends RefCounted:
	func is_available() -> bool:
		return true

	func can_request_package_installs() -> bool:
		return true

	func open_install_permission_settings() -> void:
		pass

	func install_update(_path: String) -> Dictionary:
		return {"ok": true}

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


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		print("FAIL: ", message)


func _run() -> void:
	var app: CanvasLayer = AppScript.new()
	app.clock_override = TestClock.new()
	app.store_dir_override = "user://update_layout_%d" % Time.get_ticks_usec()
	app.offset_minutes_override = 0
	app.bridge_override = UpdateBridge.new()
	root.add_child(app)
	await process_frame
	await process_frame

	var state := {
		"status": "available",
		"current_version": "0.2.3",
		"latest_version": "9.9.9",
		"message": "Доступно обновление 9.9.9.",
		"error": "",
		"release_url": "https://example.invalid/release",
		"release_notes": "",
		"asset_name": "living-forest-debug-9.9.9.apk",
		"asset_url": "http://127.0.0.1:9/living-forest-debug-9.9.9.apk",
		"asset_size": 1,
		"asset_sha256": "",
		"progress": 0.0,
		"apk_path": "",
	}
	app._update_controller._checking = false
	if app._update_controller._check_http != null:
		app._update_controller._check_http.cancel_request()
	app._update_controller._state = state.duplicate(true)
	app._on_update_state_changed(state)
	await process_frame
	await process_frame

	var home: Control = app.get_node("Screen")
	var settings: Control = app.get_node("SettingsScreen")
	var banner := home.find_child("UpdateBanner", true, false) as Button
	_expect(banner != null and banner.visible, "home update banner visible when update available")
	var action := settings.find_child("UpdateActionButton", true, false) as Button
	_expect(action != null and action.visible, "settings update action button visible")
	# Same handler the home banner invokes (without starting a real HTTP download).
	app._update_controller._state["status"] = "ready"
	app._on_update_requested()
	await process_frame
	await process_frame
	_expect(settings.visible, "home update banner must open settings")
	app._on_update_state_changed(state)
	await process_frame
	_expect(action != null and action.visible, "available update action visible after navigation")
	var scroll := settings.find_child("Scroll", true, false) as Control
	var content := settings.find_child("Content", true, false) as Control
	_expect(scroll != null and content != null, "settings scroll/content exist")
	if scroll != null and content != null:
		_expect(content.size.x <= scroll.size.x + 1.0, "settings content must not overflow horizontally: content=%s scroll=%s" % [str(content.size.x), str(scroll.size.x)])
		for node in content.find_children("Update*", "Button", true, false):
			var btn := node as Control
			if btn != null and btn.visible:
				_expect(btn.size.x <= scroll.size.x + 1.0, "update button %s wider than scroll: %s" % [btn.name, str(btn.size.x)])
	app.queue_free()
	await process_frame
	await process_frame
	if _failures.is_empty():
		print("UPDATE LAYOUT TEST PASS: %d checks passed." % _checks)
		quit(0)
	else:
		for f in _failures:
			print("UPDATE LAYOUT FAIL: ", f)
		quit(1)
