extends SceneTree
## Stage 002 UI integration checks (headless, dev-2 zone).
## Run: <godot> --headless --path . --script res://tests/dev_ui/test_ui_flow.gd
## Uses the real main.tscn + FocusController with a deterministic clock and temp save dir.

const TestClock = preload("res://tests/dev_ui/test_clock.gd")
const FakeBridge = preload("res://tests/dev_ui/fake_android_bridge.gd")

const MIN := 60000

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		print("FAIL: ", message)


func _state(ui) -> String:
	return str(ui.controller.get_snapshot().get("state", ""))


func _trees(ui) -> int:
	return (ui.controller.get_snapshot().get("forest", {}).get("trees", []) as Array).size()


func _history(ui) -> Array:
	return ui.controller.get_history()


func _dir_for(tag: String) -> String:
	return "user://ui_test_%s_%d" % [tag, Time.get_ticks_usec()]


func _cleanup_dir(dir: String) -> void:
	var absolute := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(absolute):
		return
	for file_name in DirAccess.get_files_at(absolute):
		DirAccess.remove_absolute(absolute + "/" + file_name)
	DirAccess.remove_absolute(absolute)


func _make_app(clock: RefCounted, dir: String, bridge: RefCounted = null) -> Node:
	var main: Node = (load("res://src/presentation/main.tscn") as PackedScene).instantiate()
	var ui := main.get_node("UI")
	ui.clock_override = clock
	ui.store_dir_override = dir
	if bridge != null:
		ui.bridge_override = bridge
	root.add_child(main)
	return main


func _free_app(main: Node) -> void:
	main.queue_free()
	await process_frame
	await process_frame


func _run() -> void:
	await _test_home_focus_complete_rest()
	await _test_cancel_and_keep_focus()
	await _test_notification_denied_and_unavailable()
	await _test_recovery_and_stubs()
	await _test_lifecycle_resume_and_bridge_fallback()
	await _test_android_clock()
	await _test_format_mmss()
	if _failures.is_empty():
		print("UI TEST PASS: %d checks passed." % _checks)
		quit(0)
	else:
		for failure in _failures:
			print("UI TEST FAIL: ", failure)
		quit(1)


func _press(node: Node) -> void:
	(node as BaseButton).pressed.emit()


func _test_home_focus_complete_rest() -> void:
	var clock := TestClock.new()
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.status = "scheduled_exact"
	var dir := _dir_for("main")
	var main := _make_app(clock, dir, bridge)
	await process_frame

	var ui = main.get_node("UI")
	var home: Control = main.get_node("UI/Screen")
	var focus: Control = main.get_node("UI/FocusScreen")
	var complete: Control = main.get_node("UI/CompleteScreen")
	var rest: Control = main.get_node("UI/RestScreen")
	var species_list: Array = ui.controller.get_snapshot().get("species_list", [])

	var title := main.get_node_or_null("UI/Screen/Title") as Label
	_expect(title != null and title.text == "Living Forest", "title label must be 'Living Forest'")
	_expect(home.visible and not focus.visible and not complete.visible, "home must be the initial screen")

	var start_button := home.find_child("StartButton", true, false) as Button
	_expect(start_button != null and start_button.text.contains("Начать фокус"), "start focus button missing")
	_expect(start_button != null and start_button.size.y >= 96.0, "start button touch target must be >= 48dp (96px)")

	for minutes in [15, 25, 50, 90]:
		var chip := home.find_child("Duration%d" % minutes, true, false) as Button
		_expect(chip != null, "duration chip %d missing" % minutes)
	_expect(species_list.size() >= 3, "controller must expose at least the starting species")
	_expect(home.find_children("Species_*", "Button", true, false).size() == species_list.size(), "all available species must be shown")

	# All species available, none locked: every card enabled.
	for species in species_list:
		var card := home.find_child("Species_%s" % species, true, false) as Button
		_expect(card != null and not card.disabled and card.visible, "species %s must be available" % species)

	# Select 50 min + birch and verify settings persistence.
	_press(home.find_child("Duration50", true, false))
	_press(home.find_child("Species_birch", true, false))
	await process_frame
	var settings: Dictionary = ui.controller.get_settings()
	_expect(int(settings.focus_duration_ms) == 50 * MIN, "focus duration selection must persist")
	_expect(int(settings.rest_duration_ms) == 10 * MIN, "rest duration must follow preset 50/10")
	_expect(str(settings.selected_species) == "birch", "species selection must persist")

	# Start focus.
	_press(start_button)
	await process_frame
	_expect(_state(ui) == "focusing", "state must be focusing after start")
	_expect(focus.visible and not home.visible, "focus screen must be visible")
	var timer := focus.find_child("Timer", true, false) as Label
	_expect(timer != null and timer.text == "50:00", "timer must show 50:00, got %s" % (timer.text if timer else "<null>"))
	_expect(focus.find_child("CancelButton", true, false) is Button, "explicit cancel button missing")
	_expect(focus.find_children("*Pause*", "BaseButton", true, false).is_empty(), "no pause button allowed")
	_expect(focus.find_children("*Skip*", "BaseButton", true, false).is_empty(), "no skip button allowed")
	var notice := focus.find_child("NotificationNotice", true, false) as Label
	_expect(notice != null and not notice.visible, "no notification warning when scheduled_exact")
	_expect(bridge.scheduled.size() == 1, "notification must be scheduled on focus start")
	_expect(int(bridge.scheduled[0][1]) == clock.utc_value + 50 * MIN, "notification trigger must be the UTC deadline")

	# Mid-session: 25 minutes elapsed.
	clock.advance(25 * MIN)
	ui._process(0.3)
	_expect(_state(ui) == "focusing", "must still be focusing at half time")
	_expect((focus.find_child("Timer", true, false) as Label).text == "25:00", "timer must show 25:00 at half time")
	_expect((focus.find_child("GrowthLabel", true, false) as Label).text == "Рост: 50%", "growth must be 50% at half time")
	var progress := focus.find_child("FocusProgress", true, false) as ProgressBar
	_expect(progress != null and absf(progress.value - 50.0) < 0.01, "progress bar must be at 50%")
	var sapling := focus.find_child("Sapling", true, false)
	_expect(sapling != null and str(sapling.get("species_id")) == "birch", "sapling must use the selected species")

	# Deadline: completion and manual rest (F11).
	clock.advance(25 * MIN)
	ui._process(0.3)
	await process_frame
	_expect(_state(ui) == "completed", "state must be completed at deadline")
	_expect(complete.visible and not focus.visible, "complete screen must be visible")
	_expect(bridge.cancelled.size() == 1, "notification must be cancelled on completion")
	var minutes_label := complete.find_child("Minutes", true, false) as Label
	_expect(minutes_label != null and minutes_label.text == "50 мин", "completion must show 50 min, got %s" % (minutes_label.text if minutes_label else "<null>"))
	var reward_label := complete.find_child("RewardSummary", true, false) as Label
	_expect(reward_label != null and reward_label.text.contains("2 растения"), "reward summary must show 2 plants, got %s" % (reward_label.text if reward_label else "<null>"))
	_expect(_trees(ui) == 2, "R01: 50 min must add 2 trees")
	_expect(not rest.visible, "rest must not start automatically after completion")

	# Manual rest start.
	_press(complete.find_child("StartRestButton", true, false))
	await process_frame
	_expect(_state(ui) == "resting", "state must be resting after manual start")
	_expect(rest.visible and not complete.visible, "rest screen must be visible")
	var rest_timer := rest.find_child("RestTimer", true, false) as Label
	_expect(rest_timer != null and rest_timer.text == "10:00", "rest timer must show 10:00, got %s" % (rest_timer.text if rest_timer else "<null>"))
	var trees_before_rest := _trees(ui)
	var sessions_before_rest := _history(ui).size()
	clock.advance(10 * MIN)
	ui._process(0.3)
	await process_frame
	_expect(_state(ui) == "rest_finished", "rest must finish by itself at deadline without rewards")
	_expect(_trees(ui) == trees_before_rest, "rest must not give trees")
	_expect(_history(ui).size() == sessions_before_rest, "rest must not add history")
	var action := rest.find_child("RestActionButton", true, false) as Button
	_expect(action != null and action.text == "К выбору фокуса", "finished rest must offer manual continue")
	_press(action)
	await process_frame
	_expect(home.visible and not rest.visible, "rest finished action must return home")
	_expect(_state(ui) == "idle", "leaving finished rest must dismiss to idle")

	# Home is usable again after rest_finished.
	_press(home.find_child("StartButton", true, false))
	await process_frame
	_expect(_state(ui) == "focusing", "start from idle must work")

	await _free_app(main)
	_cleanup_dir(dir)


func _test_cancel_and_keep_focus() -> void:
	var clock := TestClock.new()
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.status = "unavailable"
	var dir := _dir_for("cancel")
	var main := _make_app(clock, dir, bridge)
	await process_frame
	var ui = main.get_node("UI")
	var home: Control = main.get_node("UI/Screen")
	var focus: Control = main.get_node("UI/FocusScreen")

	_press(home.find_child("Duration15", true, false))
	_press(home.find_child("StartButton", true, false))
	await process_frame
	_expect(_state(ui) == "focusing", "15 min focus must start")
	clock.advance(2 * MIN)
	ui._process(0.3)
	_expect((focus.find_child("Timer", true, false) as Label).text == "13:00", "timer must show 13:00 after 2 min")

	# Explicit cancel requires confirmation; "keep focus" returns without cancelling.
	_press(focus.find_child("CancelButton", true, false))
	await process_frame
	var modal := focus.find_child("CancelConfirmation", true, false) as Control
	_expect(modal != null and modal.visible, "cancel must open a confirmation dialog")
	_expect(_state(ui) == "focusing", "opening confirmation must not cancel the session")
	_press(focus.find_child("KeepFocusButton", true, false))
	await process_frame
	_expect(not modal.visible and _state(ui) == "focusing", "keep focus must resume timer")

	# Confirm cancel: session cancelled, wither animation, home banner, no reward.
	_press(focus.find_child("CancelButton", true, false))
	_press(focus.find_child("ConfirmCancelButton", true, false))
	await process_frame
	_expect(_state(ui) == "cancelled", "confirmed cancel must cancel the session")
	await create_timer(1.0).timeout
	await process_frame
	_expect(home.visible and not focus.visible, "after cancel wither animation home must be visible")
	var status := home.find_child("StatusLabel", true, false) as Label
	_expect(status != null and status.visible and status.text.contains("Сессия отменена"), "home must show cancelled notice")
	_expect(_trees(ui) == 0, "cancel must not add trees")
	var sessions: Array = _history(ui)
	_expect(sessions.size() == 1 and str(sessions[0].get("status", "")) == "cancelled", "cancel must be recorded in history")
	_expect(int(sessions[0].get("successful_ms", -1)) == 0, "cancelled session must have 0 successful minutes")

	# Second start must be possible after cancel.
	_press(home.find_child("StartButton", true, false))
	await process_frame
	_expect(_state(ui) == "focusing", "new focus must be possible after cancel")

	await _free_app(main)
	_cleanup_dir(dir)


func _test_notification_denied_and_unavailable() -> void:
	var clock := TestClock.new()
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.status = "no_permission"
	bridge.permission = false
	var dir := _dir_for("perm")
	var main := _make_app(clock, dir, bridge)
	await process_frame
	var ui = main.get_node("UI")
	var home: Control = main.get_node("UI/Screen")
	var focus: Control = main.get_node("UI/FocusScreen")
	var complete: Control = main.get_node("UI/CompleteScreen")

	_press(home.find_child("StartButton", true, false))
	await process_frame
	_expect(_state(ui) == "focusing", "session must start even without notification permission")
	var notice := focus.find_child("NotificationNotice", true, false) as Label
	_expect(notice != null and notice.visible and notice.text.contains("нет разрешения"), "permission warning must be shown, got %s" % (notice.text if notice else "<null>"))
	_expect(bridge.permission_requests == 1, "bridge must request the notification permission once")
	clock.advance(25 * MIN)
	ui._process(0.3)
	await process_frame
	_expect(_state(ui) == "completed", "session must complete without permission")
	_expect(complete.visible, "completion screen must show without permission")
	_expect(_trees(ui) == 1, "reward must be granted without permission")
	await _free_app(main)
	_cleanup_dir(dir)

	# Unavailable adapter (desktop / prebuilt template): visible warning, session works.
	var clock2 := TestClock.new()
	var dir2 := _dir_for("unavail")
	var main2 := _make_app(clock2, dir2, null)
	await process_frame
	var ui2 = main2.get_node("UI")
	_press(main2.get_node("UI/Screen").find_child("StartButton", true, false))
	await process_frame
	var notice2 := ui2.get_node("FocusScreen").find_child("NotificationNotice", true, false) as Label
	_expect(notice2 != null and notice2.visible and notice2.text.contains("недоступны"), "unavailable adapter warning must be shown")
	_expect(_state(ui2) == "focusing", "session must work without Android adapter")
	await _free_app(main2)
	_cleanup_dir(dir2)


func _test_recovery_and_stubs() -> void:
	var clock := TestClock.new()
	var dir := _dir_for("recover")
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.status = "scheduled_inexact"
	bridge.permission = true
	var main := _make_app(clock, dir, bridge)
	await process_frame
	var ui = main.get_node("UI")
	var home: Control = main.get_node("UI/Screen")
	_press(home.find_child("StartButton", true, false))
	await process_frame
	clock.advance(10 * MIN)
	ui._process(0.3)
	_expect((ui.get_node("FocusScreen").find_child("Timer", true, false) as Label).text == "15:00", "timer before restart must be 15:00")
	var notice := ui.get_node("FocusScreen").find_child("NotificationNotice", true, false) as Label
	_expect(notice.visible and notice.text.contains("задержкой"), "inexact alarm must show a delay warning")
	await _free_app(main)

	# "Kill" and relaunch: recovered focusing session must be restored in the UI.
	var main2 := _make_app(clock, dir, bridge)
	await process_frame
	var ui2 = main2.get_node("UI")
	_expect(_state(ui2) == "focusing", "recovered session must be focusing")
	_expect(ui2.get_node("FocusScreen").visible, "recovered session must open the focus screen")
	_expect((ui2.get_node("FocusScreen").find_child("Timer", true, false) as Label).text == "15:00", "recovered timer must show remaining 15:00")
	clock.advance(15 * MIN)
	ui2._process(0.3)
	await process_frame
	_expect(_state(ui2) == "completed", "recovered session must complete at deadline")
	_expect(_trees(ui2) == 1, "recovered session must grant exactly one tree")

	# Statistics / settings navigation (Stage 006 replaced the stubs with real screens).
	_press(ui2.get_node("CompleteScreen").find_child("CompleteHomeButton", true, false))
	await process_frame
	var home2: Control = ui2.get_node("Screen")
	_expect(home2.visible, "completion home action must return home")
	_press(home2.find_child("NavStatistics", true, false))
	await process_frame
	var stats_screen: Control = ui2.get_node("StatisticsScreen")
	_expect(stats_screen.visible and (stats_screen.find_child("ScreenTitle", true, false) as Label).text == "Статистика", "statistics screen must open")
	_expect(not ui2.get_node("StubScreen").visible, "statistics must use the dedicated screen")
	_press(stats_screen.find_child("NavHome", true, false))
	await process_frame
	_expect(home2.visible, "statistics nav home must return home")
	_press(home2.find_child("NavSettings", true, false))
	await process_frame
	var settings_screen: Control = ui2.get_node("SettingsScreen")
	_expect(settings_screen.visible and (settings_screen.find_child("ScreenTitle", true, false) as Label).text == "Настройки", "settings screen must open")
	_press(settings_screen.find_child("NavHome", true, false))
	await process_frame
	_expect(home2.visible, "settings nav home must return home")

	await _free_app(main2)
	_cleanup_dir(dir)


func _test_lifecycle_resume_and_bridge_fallback() -> void:
	# Real AndroidBridge on desktop/headless must be a safe no-op.
	var real_bridge = load("res://src/android/android_bridge.gd").new()
	_expect(not real_bridge.is_available(), "bridge must be unavailable without the Android plugin")
	_expect(real_bridge.get_elapsed_realtime_ms() == -1, "bridge elapsedRealtime fallback must be -1")
	_expect(real_bridge.get_boot_id() == "", "bridge boot id fallback must be empty")
	_expect(not real_bridge.has_notification_permission(), "bridge permission fallback must be false")
	_expect(not real_bridge.can_schedule_exact(), "bridge exact alarm fallback must be false")
	_expect(real_bridge.schedule_focus_end("s1", 1234, "t", "b") == "unavailable", "bridge schedule fallback must be unavailable")
	real_bridge.request_notification_permission()
	real_bridge.cancel_focus_end("s1")

	var clock := TestClock.new()
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.status = "no_permission"
	bridge.permission = false
	var dir := _dir_for("lifecycle")
	var main := _make_app(clock, dir, bridge)
	await process_frame
	var ui = main.get_node("UI")
	var focus: Control = main.get_node("UI/FocusScreen")
	var complete: Control = main.get_node("UI/CompleteScreen")
	_press(main.get_node("UI/Screen").find_child("StartButton", true, false))
	await process_frame
	_expect(bridge.permission_requests == 1, "permission requested on start without permission")
	# User grants permission in the system dialog; app resumes and reschedules.
	bridge.permission = true
	bridge.status = "scheduled_exact"
	ui.notification(NOTIFICATION_APPLICATION_PAUSED)
	ui.notification(NOTIFICATION_APPLICATION_RESUMED)
	await process_frame
	var notice := focus.find_child("NotificationNotice", true, false) as Label
	_expect(not notice.visible, "warning must clear after permission granted on resume")
	_expect(bridge.scheduled.size() == 2, "notification must be rescheduled after resume with permission")
	# Android back on focus screen opens the cancel confirmation, never cancels silently.
	ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	var modal := focus.find_child("CancelConfirmation", true, false) as Control
	_expect(modal.visible, "back on focus screen must open cancel confirmation")
	_expect(_state(ui) == "focusing", "back must not cancel without confirmation")
	_press(focus.find_child("KeepFocusButton", true, false))
	# Background pause then resume after the deadline: reconcile completes once (F07 headless).
	ui.notification(NOTIFICATION_APPLICATION_PAUSED)
	clock.advance(25 * MIN)
	ui.notification(NOTIFICATION_APPLICATION_RESUMED)
	await process_frame
	_expect(_state(ui) == "completed", "resume after deadline must complete the session")
	_expect(complete.visible, "resume completion must show the completion screen")
	_expect(_trees(ui) == 1, "resume after deadline must grant exactly one tree")
	ui.notification(NOTIFICATION_APPLICATION_RESUMED)
	await process_frame
	_expect(_trees(ui) == 1, "second resume must not duplicate the reward")
	await _free_app(main)
	_cleanup_dir(dir)


func _test_android_clock() -> void:
	var RealBridge = load("res://src/android/android_bridge.gd")
	var AndroidClock = load("res://src/android/android_clock.gd")
	var fallback_clock = AndroidClock.new(RealBridge.new())
	_expect(fallback_clock.mono_ms() >= 0, "AndroidClock fallback mono_ms must be non-negative")
	_expect(fallback_clock.wall_utc_ms() > 0, "AndroidClock wall clock must be positive")
	var live = FakeBridge.new()
	live.available = true
	live.elapsed_ms = 123456
	live.boot = "boot-xyz"
	var live_clock = AndroidClock.new(live)
	_expect(live_clock.mono_ms() == 123456, "AndroidClock must use plugin elapsedRealtime when available")
	_expect(live_clock.boot_id() == "boot-xyz", "AndroidClock must use plugin boot_id when available")


func _test_format_mmss() -> void:
	var FocusScreen = load("res://src/presentation/focus_screen.gd")
	_expect(FocusScreen.format_mmss(0) == "00:00", "mmss(0)")
	_expect(FocusScreen.format_mmss(-50) == "00:00", "mmss(negative)")
	_expect(FocusScreen.format_mmss(1500000) == "25:00", "mmss(25 min)")
	_expect(FocusScreen.format_mmss(1499000) == "24:59", "mmss(24:59)")
	_expect(FocusScreen.format_mmss(61000) == "01:01", "mmss(01:01)")
