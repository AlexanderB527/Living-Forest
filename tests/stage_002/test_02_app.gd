extends RefCounted
## Интеграционные headless-тесты LFApp + FakeBridge: F10 отказ уведомлений и F07 lifecycle (UI-уровень).

const TestClock = preload("res://tests/harness/test_clock.gd")
const FakeBridge = preload("res://tests/harness/fake_bridge.gd")
const AppScript = preload("res://src/presentation/app.gd")


func run(t) -> void:
	await _f10_app(t)
	await _f07_app(t)


func _make_app(t, case_id: String, clock, fake):
	var dir: String = t.store_dir(case_id)
	var app = AppScript.new()
	app.store_dir_override = dir
	app.clock_override = clock
	app.bridge_override = fake
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(app)
	return app


func _f10_app(t) -> void:
	t.begin("F10-app", "LFApp: отказ в разрешении уведомлений — предупреждение, сессия завершается")
	var clock = TestClock.new()
	var fake := FakeBridge.new()
	fake.available = true
	fake.permission = false
	fake.schedule_status = "no_permission"
	var app = _make_app(t, "F10_app_no_permission", clock, fake)
	var controller = app.controller
	var start: Dictionary = controller.start_focus("pine", 1500000)
	t.ok(start.get("ok", false), "session starts with no notification permission")
	var sid: String = str(start.session.id)
	t.eq(fake.schedule_calls.size(), 1, "bridge.schedule_focus_end called once")
	t.eq(fake.schedule_calls[0].session_id, sid, "scheduled session id matches")
	t.eq(fake.request_calls, 1, "permission requested once after no_permission")
	t.eq(str(controller.get_snapshot().notification_status), "no_permission", "controller notification_status = no_permission")
	var notice = app.find_child("NotificationNotice", true, false)
	t.ok(notice != null and notice.visible and notice.text != "", "warning notice visible without crash", str(notice.text) if notice != null else "missing")
	if notice != null:
		t.ok(notice.text.contains("разрешения"), "warning explains missing permission", notice.text)
	clock.advance(1500000)
	app.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	t.eq(controller.get_state_name(), "completed", "session completes despite refused notifications")
	t.eq(controller.get_snapshot().tree_count, 1, "reward granted despite refused notifications")
	t.eq(fake.cancel_calls.size(), 1, "bridge.cancel_focus_end called once on completion")
	t.eq(fake.cancel_calls[0], sid, "cancel called with session id")
	t.eq(controller.get_history()[0].status, "completed", "history saved")
	app.free()

	# Недоступный адаптер (fallback без плагина): предупреждение, сессия работает.
	var clock2 = TestClock.new()
	var fake2 := FakeBridge.new()
	fake2.available = false
	var app2 = _make_app(t, "F10_app_unavailable", clock2, fake2)
	var s2: Dictionary = app2.controller.start_focus("oak", 1500000)
	t.ok(s2.get("ok", false), "session starts with unavailable bridge")
	t.eq(str(app2.controller.get_snapshot().notification_status), "unavailable", "controller notification_status = unavailable")
	var notice2 = app2.find_child("NotificationNotice", true, false)
	t.ok(notice2 != null and notice2.visible and notice2.text.contains("недоступны"), "unavailable warning visible", str(notice2.text) if notice2 != null else "missing")
	clock2.advance(1500000)
	app2.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	t.eq(app2.controller.get_state_name(), "completed", "session completes with unavailable bridge")
	t.eq(app2.controller.get_snapshot().tree_count, 1, "1 tree with unavailable bridge")
	t.eq(fake2.schedule_calls.size(), 1, "schedule called once, unavailable bridge degrades safely")
	app2.free()
	t.end()


func _f07_app(t) -> void:
	t.begin("F07-app", "LFApp: pause/resume lifecycle через уведомления, таймер без кадров")
	var clock = TestClock.new()
	var fake := FakeBridge.new()
	fake.available = true
	fake.permission = true
	fake.schedule_status = "scheduled_exact"
	var app = _make_app(t, "F07_app", clock, fake)
	var controller = app.controller
	var start: Dictionary = controller.start_focus("pine", 1500000)
	t.ok(start.get("ok", false), "start ok")
	var sid: String = str(start.session.id)
	t.eq(fake.schedule_calls.size(), 1, "exact alarm scheduled on start")
	t.eq(int(fake.schedule_calls[0].trigger), int(start.session.deadline_utc_ms), "alarm trigger = deadline_utc_ms")
	app.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	t.eq(controller.get_state_name(), "focusing", "pause does not cancel session")
	app.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	t.eq(controller.get_state_name(), "focusing", "resume before deadline keeps focusing")
	t.eq(int(controller.get_snapshot().remaining_ms), 1500000, "remaining unchanged without time passage")
	t.ok(fake.schedule_calls.size() >= 2, "alarm rescheduled on resume", "calls=%d" % fake.schedule_calls.size())
	# 25 минут без единого кадра _process
	clock.advance(1500000)
	app.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	t.eq(controller.get_state_name(), "completed", "resume after deadline completes")
	t.eq(controller.get_snapshot().tree_count, 1, "1 tree after resume")
	t.eq(fake.cancel_calls.size(), 1, "alarm cancelled on completion")
	t.eq(fake.cancel_calls[0], sid, "cancelled alarm session id")
	app.free()
	t.end()
