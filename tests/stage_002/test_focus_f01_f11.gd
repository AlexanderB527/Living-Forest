extends RefCounted
## Приёмочные тесты этапа 002 (F01-F11) против реального API (контракт docs/STAGE_002_CONTRACTS.md).

const TestClock = preload("res://tests/harness/test_clock.gd")
const FakeBridge = preload("res://tests/harness/fake_bridge.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")

var fixture: Dictionary = {}


func run(t) -> void:
	fixture = t.fixture("focus_stage002.json")
	if fixture == null:
		t.begin("F01", "fixture load")
		t.ok(false, "focus_stage002.json fixture missing or invalid")
		t.end()
		return
	_f01(t)
	_f02(t)
	_f03(t)
	_f04(t)
	_f05(t)
	_f06(t)
	_f07(t)
	_f08(t)
	_f09(t)
	_f10(t)
	_f11(t)


func _t25() -> int:
	return int(fixture.timings_ms.focus_25)


func _t5() -> int:
	return int(fixture.timings_ms.rest_5)


func _min(n: int) -> int:
	return n * int(fixture.timings_ms.minute)


func _state_file(dir: String) -> String:
	return dir.path_join("state.json")


func _new_repo(dir: String) -> ForestRepository:
	return ForestRepository.new(SaveStore.new(_state_file(dir)))


func _new_controller(dir: String, clock, bridge = null) -> FocusController:
	return FocusController.new(clock, _new_repo(dir), bridge)


func _complete_session(t, c, clock, duration_ms: int, label: String = "") -> Dictionary:
	var res: Dictionary = c.start_focus("pine", duration_ms)
	t.ok(res.get("ok", false), "%s start_focus(%d) ok" % [label, duration_ms], str(res.get("error", "")))
	clock.advance(duration_ms)
	var rec: Dictionary = c.reconcile()
	t.eq(rec.get("outcome", ""), "completed", "%s reconcile completed" % label)
	return rec


func _successful_ms(history: Array) -> int:
	var total := 0
	for s in history:
		if str(s.get("status", "")) == "completed":
			total += int(s.get("successful_ms", 0))
	return total


func _norm(value: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(value)))


func _f01(t) -> void:
	t.begin("F01", "25 мин успешного таймера: completed, ровно 1 дерево, история")
	var clock = TestClock.new()
	var dir: String = t.store_dir("F01")
	var c = _new_controller(dir, clock)
	var start: Dictionary = c.start_focus("pine", _t25())
	t.ok(start.get("ok", false), "start_focus 25m ok", str(start.get("error", "")))
	t.eq(c.get_state_name(), "focusing", "state focusing after start")
	var active: Dictionary = c.get_snapshot().active_session
	t.eq(int(active.get("planned_ms", 0)), _t25(), "planned_ms stored")
	t.eq(int(active.get("deadline_utc_ms", 0)), int(active.get("start_utc_ms", 0)) + _t25(), "deadline = start + planned")
	t.eq(str(active.get("zone_id", "")), "Europe/Moscow", "zone_id recorded")

	clock.advance(_t25() - 1)
	var before: Dictionary = c.reconcile()
	t.eq(c.get_state_name(), "focusing", "1 ms before deadline still focusing")
	t.eq(before.get("changed", true), false, "reconcile not changed before deadline")
	t.eq(int(before.get("remaining_ms", -1)), 1, "remaining_ms = 1 before deadline")
	t.eq(c.get_snapshot().tree_count, 0, "no tree before deadline")

	clock.advance(1)
	var at: Dictionary = c.reconcile()
	t.eq(c.get_state_name(), "completed", "state completed at deadline")
	t.eq(at.get("outcome", ""), "completed", "reconcile outcome completed")
	var snap: Dictionary = c.get_snapshot()
	t.eq(snap.tree_count, 1, "exactly 1 tree for 25m (R01)")
	t.eq(snap.reward_remainder_ms, 0, "remainder 0 after 25m")
	t.ok(snap.active_session == null, "active_session cleared")
	var history: Array = c.get_history()
	t.eq(history.size(), 1, "history has 1 session")
	t.eq(str(history[0].status), "completed", "session status completed")
	t.eq(int(history[0].successful_ms), _t25(), "successful_ms = 1500000")
	t.eq(int(history[0].end_utc_ms), int(active.deadline_utc_ms), "end_utc_ms = deadline")
	t.eq(history[0].reward_ids.size(), 1, "one reward_id recorded")
	t.eq(str(history[0].reward_ids[0]), "tree:%s:0" % str(active.id), "tree id = tree:<sid>:0")
	var forest: Dictionary = snap.forest
	t.eq(forest.trees.size(), 1, "forest has 1 tree")
	t.eq(str(forest.trees[0].species), "pine", "tree species = session species")
	t.eq(int(forest.trees[0].planted_utc_ms), int(active.deadline_utc_ms), "tree planted at deadline")
	t.ok(FileAccess.file_exists(_state_file(dir)), "state.json persisted")
	var last: Dictionary = snap.last_result
	t.eq(int(last.get("reward_count", -1)), 1, "last_result reward_count = 1")
	t.ok(last.has("trees") and typeof(last.trees) == TYPE_ARRAY and last.trees.size() == 1, "last_result contains awarded tree")

	# Перезагрузка с диска: состояние то же, повторной награды нет.
	var c2 = _new_controller(dir, clock)
	t.eq(c2.get_state_name(), "idle", "reload: no active session -> idle")
	t.eq(c2.get_snapshot().tree_count, 1, "reload: 1 tree")
	t.eq(c2.get_history().size(), 1, "reload: history still 1 session")
	t.eq(c2.get_snapshot().reward_remainder_ms, 0, "reload: remainder 0")
	c.free()
	c2.free()
	t.end()


func _f02(t) -> void:
	t.begin("F02", "50 мин, 15+10, 40+10: награды R01 и остаток")
	for seq in fixture.reward_r01:
		var clock = TestClock.new()
		var dir: String = t.store_dir("F02_" + str(seq.name))
		var c = _new_controller(dir, clock)
		var prev_trees: Array = []
		for i in range(seq.sessions_ms.size()):
			var dur: int = int(seq.sessions_ms[i])
			_complete_session(t, c, clock, dur, "%s step %d" % [seq.name, i])
			var expected_trees: int = int(seq.expected_trees[i])
			var expected_rem: int = int(seq.expected_remainders_ms[i])
			var snap: Dictionary = c.get_snapshot()
			t.eq(snap.tree_count, expected_trees, "%s step %d tree_count" % [seq.name, i])
			t.eq(snap.reward_remainder_ms, expected_rem, "%s step %d remainder" % [seq.name, i])
			var trees: Array = snap.forest.trees
			if not prev_trees.is_empty():
				t.eq(_norm(trees.slice(0, prev_trees.size())), _norm(prev_trees), "%s step %d old trees unchanged" % [seq.name, i])
			prev_trees = trees.duplicate(true)
			var completed: Array = c.get_history().filter(func(s): return s.status == "completed")
			t.eq(completed.size(), i + 1, "%s step %d completed history count" % [seq.name, i])
		var all_trees: Array = c.get_snapshot().forest.trees
		var ids := {}
		for tree in all_trees:
			ids[str(tree.id)] = true
		t.eq(ids.size(), all_trees.size(), "%s tree ids unique" % seq.name)
		if str(seq.name) == "40_plus_10":
			var hist: Array = c.get_history()
			var total_rewards := 0
			for s in hist:
				total_rewards += int(s.reward_count)
			t.eq(total_rewards, 2, "40+10: total rewards across sessions = 2")
			for s in hist:
				t.eq(int(s.reward_count), 1, "40+10: each session rewarded 1 tree")
		if str(seq.name) == "15_plus_10":
			var hist2: Array = c.get_history()
			t.eq(int(hist2[1].reward_count), 0, "15m session granted 0 rewards")
			t.eq(int(hist2[0].reward_count), 1, "10m session with 15m remainder granted 1 reward")
			t.eq(int(hist2[0].successful_ms), 600000, "10m session successful_ms = 600000")
		c.free()
	t.end()


func _f03(t) -> void:
	t.begin("F03", "Отмена до дедлайна: cancelled, 0 наград, лес/остаток неизменны")
	var clock = TestClock.new()
	var dir: String = t.store_dir("F03")
	var c = _new_controller(dir, clock)
	# Сначала заработаем старый лес и остаток: 40 мин -> 1 дерево, остаток 15 мин.
	_complete_session(t, c, clock, _min(40), "F03 seed")
	var forest_before: String = _norm(c.get_snapshot().forest)
	var tree_count_before: int = c.get_snapshot().tree_count
	var remainder_before: int = c.get_snapshot().reward_remainder_ms
	var success_minutes_before: int = _successful_ms(c.get_history())
	t.eq(tree_count_before, 1, "seed tree count 1")
	t.eq(remainder_before, _min(15), "seed remainder 15m")

	var start: Dictionary = c.start_focus("oak", _t25())
	t.ok(start.get("ok", false), "second session start ok")
	clock.advance(_min(10))
	var cancel: Dictionary = c.cancel_focus()
	t.ok(cancel.get("ok", false), "cancel ok", str(cancel.get("error", "")))
	t.eq(cancel.get("outcome", ""), "cancelled", "cancel outcome cancelled")
	t.eq(c.get_state_name(), "cancelled", "state cancelled")
	var snap: Dictionary = c.get_snapshot()
	t.eq(snap.tree_count, tree_count_before, "tree count unchanged")
	t.eq(_norm(snap.forest), forest_before, "forest unchanged (old trees + remainder)")
	t.eq(snap.reward_remainder_ms, remainder_before, "remainder unchanged")
	t.eq(_successful_ms(c.get_history()), success_minutes_before, "successful minutes unchanged")
	var history: Array = c.get_history()
	t.eq(history.size(), 2, "history has 2 entries (seed completed + cancelled)")
	t.eq(str(history[0].status), "cancelled", "newest history entry is cancelled")
	t.eq(str(history[0].cancel_reason), "user", "cancel_reason user")
	t.eq(int(history[0].successful_ms), 0, "cancelled session successful_ms = 0")
	t.eq(history[0].reward_ids.size(), 0, "cancelled session reward_ids empty")
	t.eq(int(history[0].reward_count), 0, "cancelled session reward_count = 0")
	t.eq(int(history[0].end_utc_ms), clock.wall_ms, "cancelled end_utc_ms = now")
	t.ok(snap.active_session == null, "active_session cleared")

	# Повторные reconcile/cancel — no-op без изменений.
	c.reconcile()
	t.eq(c.get_state_name(), "cancelled", "reconcile after cancel keeps cancelled")
	var cancel2: Dictionary = c.cancel_focus()
	t.eq(cancel2.get("ok", true), false, "second cancel rejected")
	t.eq(cancel2.get("error", ""), "not_focusing", "second cancel error not_focusing")
	t.eq(_norm(c.get_snapshot().forest), forest_before, "forest unchanged after repeated reconcile/cancel")
	t.eq(c.get_history().size(), 2, "history count unchanged after repeated reconcile/cancel")

	# История отмены сохраняется на диске.
	var c2 = _new_controller(dir, clock)
	t.eq(c2.get_history().size(), 2, "reload: history persists cancelled session")
	t.eq(str(c2.get_history()[0].status), "cancelled", "reload: cancelled status persisted")
	t.eq(str(c2.get_history()[0].cancel_reason), "user", "reload: cancel_reason persisted")
	t.eq(c2.get_snapshot().tree_count, tree_count_before, "reload: old forest intact")
	t.eq(c2.get_snapshot().reward_remainder_ms, remainder_before, "reload: remainder intact")
	c.free()
	c2.free()
	t.end()


func _f04(t) -> void:
	t.begin("F04", "Двойное завершение и повторный запуск после commit: нет повторной награды")
	var clock = TestClock.new()
	var dir: String = t.store_dir("F04")
	var c = _new_controller(dir, clock)
	_complete_session(t, c, clock, _t25(), "F04")
	var sid: String = str(c.get_history()[0].id)
	var forest_after: String = _norm(c.get_snapshot().forest)
	var rem_after: int = c.get_snapshot().reward_remainder_ms
	t.eq(c.get_snapshot().tree_count, 1, "1 tree after completion")

	var rec2: Dictionary = c.reconcile()
	t.eq(c.get_state_name(), "completed", "repeat reconcile keeps completed")
	t.eq(rec2.get("changed", true), false, "repeat reconcile changed=false")
	t.eq(c.get_snapshot().tree_count, 1, "repeat reconcile no extra tree")
	t.eq(_norm(c.get_snapshot().forest), forest_after, "repeat reconcile forest unchanged")

	var repo_res: Dictionary = c.repository.commit_completed(sid, clock.wall_ms + 1000)
	t.ok(repo_res.get("ok", false), "repeat commit_completed ok")
	t.eq(repo_res.get("idempotent", false), true, "repeat commit_completed idempotent=true")
	t.eq(int(repo_res.get("reward_count", -1)), 1, "idempotent summary returns original reward_count=1")
	t.eq(repo_res.get("trees", []).size(), 0, "idempotent summary adds 0 trees")
	t.eq(c.get_snapshot().tree_count, 1, "idempotent commit no extra tree")
	t.eq(c.get_snapshot().reward_remainder_ms, rem_after, "remainder unchanged")
	t.eq(_norm(c.get_snapshot().forest), forest_after, "forest unchanged after direct commit")

	var start1: Dictionary = c.start_focus("oak", _t25())
	t.ok(start1.get("ok", false), "new start after completed ok")
	var new_sid: String = str(start1.session.id)
	t.ok(new_sid != sid, "new session has new id", "%s vs %s" % [new_sid, sid])
	var start2: Dictionary = c.start_focus("pine", _t25())
	t.eq(start2.get("ok", true), false, "second start while focusing rejected")
	t.eq(start2.get("error", ""), "already_focusing", "error already_focusing")
	t.eq(c.get_history().size(), 1, "active session not in terminal history")
	t.eq(c.get_snapshot().tree_count, 1, "old forest still 1 tree")

	clock.advance(_t25())
	c.reconcile()
	t.eq(c.get_snapshot().tree_count, 2, "new completed session adds second tree")
	var old_tree: Variant = null
	var new_tree: Variant = null
	for tree in c.get_snapshot().forest.trees:
		if str(tree.reward_session_id) == sid:
			old_tree = tree
		elif str(tree.reward_session_id) == new_sid:
			new_tree = tree
	t.ok(old_tree != null, "old tree preserved")
	t.ok(new_tree != null, "new tree belongs to new session")
	if old_tree != null:
		var old_from_first: Variant = JSON.parse_string(forest_after).trees[0]
		t.eq(_norm(old_tree), _norm(old_from_first), "old tree unchanged after second session")
	t.eq(c.get_history().size(), 2, "history has 2 completed sessions")
	c.free()
	t.end()


func _f05(t) -> void:
	t.begin("F05", "Отмена на/после дедлайна: приоритет завершения, один результат")
	# (a) ровно на дедлайне
	var clock_a = TestClock.new()
	var ca = _new_controller(t.store_dir("F05_a"), clock_a)
	ca.start_focus("pine", _t25())
	clock_a.advance(_t25())
	var res_a: Dictionary = ca.cancel_focus()
	t.ok(res_a.get("ok", false), "a: cancel at deadline ok", str(res_a.get("error", "")))
	t.eq(res_a.get("outcome", ""), "completed", "a: outcome completed")
	t.eq(ca.get_state_name(), "completed", "a: state completed")
	t.eq(ca.get_snapshot().tree_count, 1, "a: 1 tree")
	t.eq(ca.get_history().size(), 1, "a: exactly 1 history entry")
	t.eq(str(ca.get_history()[0].status), "completed", "a: entry completed (no cancelled)")
	t.eq(int(ca.get_history()[0].successful_ms), _t25(), "a: successful_ms = planned")
	ca.reconcile()
	t.eq(ca.get_snapshot().tree_count, 1, "a: reconcile after no duplicate")
	ca.free()

	# (b) за 1 мс до дедлайна
	var clock_b = TestClock.new()
	var cb = _new_controller(t.store_dir("F05_b"), clock_b)
	cb.start_focus("pine", _t25())
	clock_b.advance(_t25() - 1)
	var res_b: Dictionary = cb.cancel_focus()
	t.ok(res_b.get("ok", false), "b: cancel before deadline ok")
	t.eq(res_b.get("outcome", ""), "cancelled", "b: outcome cancelled")
	t.eq(cb.get_state_name(), "cancelled", "b: state cancelled")
	t.eq(cb.get_snapshot().tree_count, 0, "b: 0 rewards")
	t.eq(str(cb.get_history()[0].status), "cancelled", "b: cancelled recorded")
	cb.free()

	# (c) после дедлайна
	var clock_c = TestClock.new()
	var cc = _new_controller(t.store_dir("F05_c"), clock_c)
	cc.start_focus("pine", _t25())
	clock_c.advance(_t25() + _min(5))
	var res_c: Dictionary = cc.cancel_focus()
	t.ok(res_c.get("ok", false), "c: cancel after deadline ok")
	t.eq(res_c.get("outcome", ""), "completed", "c: outcome completed")
	t.eq(cc.get_state_name(), "completed", "c: state completed")
	t.eq(cc.get_snapshot().tree_count, 1, "c: 1 tree only")
	t.eq(cc.get_history().size(), 1, "c: exactly 1 history entry")
	t.eq(str(cc.get_history()[0].status), "completed", "c: entry completed")
	t.eq(int(cc.get_history()[0].end_utc_ms), int(cc.get_history()[0].deadline_utc_ms), "c: overshoot does not extend end_utc")
	var cancel_again: Dictionary = cc.cancel_focus()
	t.eq(cancel_again.get("ok", true), false, "c: cancel after completion rejected")
	cc.reconcile()
	t.eq(cc.get_snapshot().tree_count, 1, "c: repeated reconcile/cancel no duplicate")
	t.eq(cc.get_history().size(), 1, "c: still 1 history entry")
	cc.free()
	t.end()


func _f06(t) -> void:
	t.begin("F06", "Повторный start и недопустимые длительности/вид/отдых")
	var clock = TestClock.new()
	var dir: String = t.store_dir("F06")
	var c = _new_controller(dir, clock)
	var bad_durations: Array = fixture.invalid_focus_durations_ms.duplicate()
	bad_durations.append_array([NAN, "abc", null, 1.5 * 60000.0 + 0.5])
	for bad in bad_durations:
		var res: Dictionary = c.start_focus("pine", bad)
		t.eq(res.get("ok", true), false, "invalid duration rejected: %s" % str(bad))
		t.eq(res.get("error", ""), "invalid_duration", "error invalid_duration for %s" % str(bad))
	t.eq(c.get_state_name(), "idle", "state idle after invalid starts")
	t.ok(c.get_snapshot().active_session == null, "no active session created")
	t.eq(c.get_history().size(), 0, "no history entries created")
	t.ok(not FileAccess.file_exists(_state_file(dir)), "no state file written for invalid starts")

	var res_species: Dictionary = c.start_focus("banana", _t25())
	t.eq(res_species.get("error", ""), "invalid_species", "invalid species rejected")
	var res_species2: Dictionary = c.start_focus(123, _t25())
	t.eq(res_species2.get("error", ""), "invalid_species", "non-string species rejected")
	var res_cat: Dictionary = c.start_focus("pine", _t25(), 123)
	t.eq(res_cat.get("error", ""), "invalid_category", "non-string category rejected")

	var ok_start: Dictionary = c.start_focus("oak", _t25(), "study")
	t.ok(ok_start.get("ok", false), "valid start ok (category study)", str(ok_start.get("error", "")))
	t.eq(str(c.get_snapshot().active_session.category_id), "study", "category stored")
	var dup: Dictionary = c.start_focus("birch", _t25())
	t.eq(dup.get("ok", true), false, "second start rejected")
	t.eq(dup.get("error", ""), "already_focusing", "error already_focusing")
	var active_count := 1 if c.get_snapshot().active_session != null else 0
	t.eq(active_count, 1, "one active session")

	# Недопустимые длительности отдыха (из completed состояния).
	clock.advance(_t25())
	c.reconcile()
	var bad_rests: Array = fixture.invalid_rest_durations_ms.duplicate()
	bad_rests.append_array([NAN, "abc"])
	for bad_rest in bad_rests:
		var r: Dictionary = c.start_rest(bad_rest)
		t.eq(r.get("ok", true), false, "invalid rest duration rejected: %s" % str(bad_rest))
		t.eq(r.get("error", ""), "invalid_duration", "error invalid_duration for rest %s" % str(bad_rest))
	t.eq(c.get_state_name(), "completed", "state still completed after invalid rests")
	c.free()

	# Валидные границы длительности принимаются (1 мс и 24 ч).
	for bound in fixture.valid_boundary_focus_ms:
		var clock2 = TestClock.new()
		var c2 = _new_controller(t.store_dir("F06_bound_%d" % int(bound)), clock2)
		var rb: Dictionary = c2.start_focus("pine", int(bound))
		t.ok(rb.get("ok", false), "boundary duration accepted: %d ms" % int(bound), str(rb.get("error", "")))
		t.eq(int(c2.get_snapshot().active_session.planned_ms), int(bound), "boundary planned_ms stored")
		c2.free()
	t.end()


func _f07(t) -> void:
	t.begin("F07", "Lifecycle pause/resume без кадров + уведомления (headless)")
	var clock = TestClock.new()
	var fake := FakeBridge.new()
	fake.available = true
	fake.permission = true
	fake.schedule_status = "scheduled_exact"
	var c = _new_controller(t.store_dir("F07"), clock, fake)
	var start: Dictionary = c.start_focus("pine", _t25())
	t.ok(start.get("ok", false), "start ok")
	var sid: String = str(start.session.id)
	t.eq(fake.schedule_calls.size(), 1, "schedule_focus_end called once on start")
	t.eq(fake.schedule_calls[0].session_id, sid, "scheduled session id matches")
	t.eq(int(fake.schedule_calls[0].trigger), int(start.session.deadline_utc_ms), "alarm trigger = deadline_utc_ms")
	t.eq(c.get_snapshot().notification_status, "scheduled_exact", "notification_status scheduled_exact")
	# pause/resume без изменения часов
	c.reconcile()
	t.eq(c.get_state_name(), "focusing", "still focusing on immediate resume")
	t.eq(c.get_snapshot().remaining_ms, _t25(), "remaining unchanged")
	# 25 минут без промежуточных кадров
	clock.advance(_t25())
	var rec: Dictionary = c.reconcile()
	t.eq(rec.get("outcome", ""), "completed", "completed after 25m without frames")
	t.eq(c.get_snapshot().tree_count, 1, "1 tree after resume")
	t.eq(fake.cancel_calls.size(), 1, "cancel_focus_end called once on completion")
	t.eq(fake.cancel_calls[0], sid, "cancelled notification session id matches")
	c.free()
	t.note("headless: таймер и уведомления (schedule/cancel) не зависят от кадров; Android-доставка — F07-android")

	t.begin("F07-android", "Android: уведомление при блокировке/сворачивании/Doze")
	t.blocked("Требует Android-плагина и устройства/эмулятора (adb dumpsys notification/alarm); adb devices пусто")


func _f08(t) -> void:
	t.begin("F08", "Убийство процесса/перезапуск до и после дедлайна: recovery и single completion")
	# (a) kill до дедлайна (осталось 15 мин)
	var clock = TestClock.new()
	var dir_a: String = t.store_dir("F08_a")
	var c1 = _new_controller(dir_a, clock)
	var s: Dictionary = c1.start_focus("oak", _t25())
	t.ok(s.get("ok", false), "a: start ok")
	var sid: String = str(s.session.id)
	var start_a: int = int(s.session.start_utc_ms)
	var deadline_a: int = int(s.session.deadline_utc_ms)
	clock.advance(_min(10))
	c1.free() # процесс убит

	var clock2 = TestClock.new()
	clock2.boot = "boot-2"
	clock2.mono_value = 0
	clock2.wall_ms = clock.wall_ms
	var c2 = _new_controller(dir_a, clock2)
	t.eq(c2.get_state_name(), "focusing", "a: restored focusing after restart")
	t.eq(str(c2.get_snapshot().active_session.id), sid, "a: same active session restored")
	t.eq(c2.get_snapshot().remaining_ms, _min(15), "a: remaining 15m after restart")
	t.eq(c2.get_snapshot().tree_count, 0, "a: no tree before deadline")
	var rec_a: Dictionary = c2.reconcile()
	t.eq(rec_a.get("changed", true), false, "a: reconcile before deadline no completion")
	t.eq(str(c2.get_snapshot().active_session.boot_id), "boot-2", "a: anchor reanchored to new boot")
	clock2.advance(_min(15))
	var rec_a2: Dictionary = c2.reconcile()
	t.eq(c2.get_state_name(), "completed", "a: completed at deadline after restart")
	t.eq(rec_a2.get("outcome", ""), "completed", "a: outcome completed")
	t.eq(c2.get_snapshot().tree_count, 1, "a: exactly 1 tree")
	t.eq(c2.get_history().size(), 1, "a: history 1 completed")
	t.eq(str(c2.get_history()[0].status), "completed", "a: session completed")
	t.eq(int(c2.get_history()[0].successful_ms), _t25(), "a: successful_ms planned")
	t.eq(int(c2.get_history()[0].end_utc_ms), deadline_a, "a: end_utc = deadline")
	c2.free()

	# (b) kill после дедлайна (просрочка 5 мин)
	var clock_b = TestClock.new()
	var dir_b: String = t.store_dir("F08_b")
	var cb1 = _new_controller(dir_b, clock_b)
	var sb: Dictionary = cb1.start_focus("pine", _t25())
	t.ok(sb.get("ok", false), "b: start ok")
	var deadline_b: int = int(sb.session.deadline_utc_ms)
	clock_b.advance(_t25() + _min(5))
	cb1.free()

	var clock_b2 = TestClock.new()
	clock_b2.boot = "boot-2"
	clock_b2.mono_value = 0
	clock_b2.wall_ms = clock_b.wall_ms
	var cb2 = _new_controller(dir_b, clock_b2)
	t.eq(cb2.get_state_name(), "focusing", "b: restored focusing before startup reconcile")
	var rec_b: Dictionary = cb2.reconcile()
	t.eq(rec_b.get("outcome", ""), "completed", "b: startup reconcile completes expired session")
	t.eq(cb2.get_state_name(), "completed", "b: state completed")
	t.eq(cb2.get_snapshot().tree_count, 1, "b: exactly 1 tree")
	t.eq(cb2.get_history().size(), 1, "b: history 1 entry")
	t.eq(str(cb2.get_history()[0].status), "completed", "b: completed status")
	t.eq(int(cb2.get_history()[0].successful_ms), _t25(), "b: successful_ms = planned (no extra minutes)")
	t.eq(int(cb2.get_history()[0].end_utc_ms), deadline_b, "b: end_utc_ms = deadline (overshoot not counted)")
	t.ok(cb2.get_snapshot().active_session == null, "b: no active session after recovery")
	cb2.free()

	# (c) повторный reload после коммита
	var clock_b3 = TestClock.new()
	clock_b3.boot = "boot-2"
	clock_b3.mono_value = 0
	clock_b3.wall_ms = clock_b2.wall_ms
	var cb3 = _new_controller(dir_b, clock_b3)
	t.eq(cb3.get_state_name(), "idle", "c: idle after reload without active session")
	t.eq(cb3.get_snapshot().tree_count, 1, "c: tree count stable after reload")
	t.eq(cb3.get_history().size(), 1, "c: history stable after reload")
	cb3.reconcile()
	cb3.reconcile()
	t.eq(cb3.get_snapshot().tree_count, 1, "c: repeated reconcile/reload no double reward")
	t.eq(cb3.get_snapshot().reward_remainder_ms, 0, "c: remainder stable")
	cb3.free()
	t.end()


func _f09(t) -> void:
	t.begin("F09", "Reboot, смена времени/таймзоны: документированная политика без двойной награды")
	# (a1) та же загрузка: часы вперёд +2ч, mono +10м -> не завершается раньше
	var clock = TestClock.new()
	var ca = _new_controller(t.store_dir("F09_a1"), clock)
	var sa: Dictionary = ca.start_focus("pine", _t25())
	var deadline_a: int = int(sa.session.deadline_utc_ms)
	clock.advance_mono(_min(10))
	clock.advance_wall(2 * 3600 * 1000)
	var ra: Dictionary = ca.reconcile()
	t.eq(ca.get_state_name(), "focusing", "a1: wall +2h same boot does not complete early")
	t.eq(int(ra.get("remaining_ms", -1)), _min(15), "a1: remaining by monotonic 15m")
	clock.advance_mono(_min(15))
	ca.reconcile()
	t.eq(ca.get_state_name(), "completed", "a1: completes at monotonic deadline")
	t.eq(int(ca.get_history()[0].end_utc_ms), deadline_a, "a1: end_utc_ms = logical deadline, not shifted wall")
	t.eq(ca.get_snapshot().tree_count, 1, "a1: 1 tree")
	ca.free()

	# (a2) та же загрузка: часы назад -2ч, mono +10м -> не продлевает
	var clock2 = TestClock.new()
	var ca2 = _new_controller(t.store_dir("F09_a2"), clock2)
	var sa2: Dictionary = ca2.start_focus("pine", _t25())
	var deadline_a2: int = int(sa2.session.deadline_utc_ms)
	clock2.advance_mono(_min(10))
	clock2.advance_wall(-2 * 3600 * 1000)
	var ra3: Dictionary = ca2.reconcile()
	t.eq(ca2.get_state_name(), "focusing", "a2: wall -2h same boot keeps focusing")
	t.eq(int(ra3.get("remaining_ms", -1)), _min(15), "a2: remaining by monotonic 15m")
	clock2.advance_mono(_min(15))
	ca2.reconcile()
	t.eq(ca2.get_state_name(), "completed", "a2: completes at monotonic deadline despite wall rollback")
	t.eq(int(ca2.get_history()[0].end_utc_ms), deadline_a2, "a2: end_utc_ms = logical deadline")
	t.eq(ca2.get_snapshot().tree_count, 1, "a2: 1 tree")
	ca2.free()

	# (b) reboot, wall = deadline + 5m -> один completed, без лишних минут
	var clock_b = TestClock.new()
	var dir_b: String = t.store_dir("F09_b")
	var cb = _new_controller(dir_b, clock_b)
	var sb: Dictionary = cb.start_focus("oak", _t25())
	var deadline_b: int = int(sb.session.deadline_utc_ms)
	cb.free()
	var clock_b2 = TestClock.new()
	clock_b2.boot = "boot-2"
	clock_b2.mono_value = 0
	clock_b2.wall_ms = deadline_b + _min(5)
	var cb2 = _new_controller(dir_b, clock_b2)
	var rb: Dictionary = cb2.reconcile()
	t.eq(cb2.get_state_name(), "completed", "b: reboot after deadline completes")
	t.eq(rb.get("outcome", ""), "completed", "b: outcome completed")
	t.eq(cb2.get_snapshot().tree_count, 1, "b: 1 tree only")
	t.eq(int(cb2.get_history()[0].successful_ms), _t25(), "b: successful_ms = planned, no +5m")
	t.eq(int(cb2.get_history()[0].end_utc_ms), deadline_b, "b: end_utc_ms = deadline, no +5m")
	t.eq(cb2.get_history().size(), 1, "b: single history entry")
	cb2.free()
	var cb3 = _new_controller(dir_b, clock_b2)
	t.eq(cb3.get_snapshot().tree_count, 1, "b: reload no double reward")
	cb3.free()

	# (c) reboot, wall = start + 10m -> consolidate по UTC deadline + reanchor
	var clock_c = TestClock.new()
	var dir_c: String = t.store_dir("F09_c")
	var cc = _new_controller(dir_c, clock_c)
	var sc: Dictionary = cc.start_focus("birch", _t25())
	var start_c: int = int(sc.session.start_utc_ms)
	var deadline_c: int = int(sc.session.deadline_utc_ms)
	cc.free()
	var clock_c2 = TestClock.new()
	clock_c2.boot = "boot-2"
	clock_c2.mono_value = 0
	clock_c2.wall_ms = start_c + _min(10)
	var cc2 = _new_controller(dir_c, clock_c2)
	var rc: Dictionary = cc2.reconcile()
	t.eq(cc2.get_state_name(), "focusing", "c: reboot before wall deadline keeps focusing")
	t.eq(rc.get("remaining_ms", -1), _min(15), "c: remaining = deadline - wall 15m")
	t.eq(cc2.get_snapshot().tree_count, 0, "c: no early reward")
	t.eq(str(cc2.get_snapshot().active_session.boot_id), "boot-2", "c: anchor reanchored on new boot")
	clock_c2.advance(_min(15))
	var rc2: Dictionary = cc2.reconcile()
	t.eq(cc2.get_state_name(), "completed", "c: completes at new monotonic deadline")
	t.eq(rc2.get("outcome", ""), "completed", "c: outcome completed")
	t.eq(cc2.get_snapshot().tree_count, 1, "c: 1 tree")
	t.eq(int(cc2.get_history()[0].successful_ms), _t25(), "c: successful_ms = planned")
	t.eq(int(cc2.get_history()[0].end_utc_ms), deadline_c, "c: end_utc_ms = deadline")
	cc2.free()

	# (d) reboot, wall < start -> cancelled clock_anomaly, без награды
	var clock_d = TestClock.new()
	var dir_d: String = t.store_dir("F09_d")
	var cd = _new_controller(dir_d, clock_d)
	var sd: Dictionary = cd.start_focus("pine", _t25())
	var start_d: int = int(sd.session.start_utc_ms)
	cd.free()
	var clock_d2 = TestClock.new()
	clock_d2.boot = "boot-2"
	clock_d2.mono_value = 0
	clock_d2.wall_ms = start_d - _min(30)
	var cd2 = _new_controller(dir_d, clock_d2)
	var rd: Dictionary = cd2.reconcile()
	t.eq(cd2.get_state_name(), "cancelled", "d: wall rollback across reboot cancels (clock anomaly)")
	t.eq(rd.get("outcome", ""), "cancelled", "d: outcome cancelled")
	t.eq(cd2.get_snapshot().tree_count, 0, "d: 0 trees")
	t.eq(cd2.get_snapshot().reward_remainder_ms, 0, "d: remainder untouched")
	t.eq(cd2.get_history().size(), 1, "d: cancelled fact recorded in history")
	if cd2.get_history().size() == 1:
		t.eq(str(cd2.get_history()[0].status), "cancelled", "d: history status cancelled")
		t.eq(str(cd2.get_history()[0].cancel_reason), "clock_anomaly", "d: cancel_reason clock_anomaly")
		t.eq(int(cd2.get_history()[0].successful_ms), 0, "d: successful_ms = 0")
		t.eq(cd2.get_history()[0].reward_ids.size(), 0, "d: no reward_ids")
		t.eq(int(cd2.get_history()[0].end_utc_ms), start_d, "d: end_utc = start (no invented minutes)")
	cd2.reconcile()
	t.eq(cd2.get_history().size(), 1, "d: repeated reconcile idempotent")
	cd2.free()

	# (e) смена таймзоны на той же загрузке: на таймер не влияет, zone_id сохранён
	var clock_e = TestClock.new()
	var ce = _new_controller(t.store_dir("F09_e"), clock_e)
	var se: Dictionary = ce.start_focus("pine", _t25())
	var deadline_e: int = int(se.session.deadline_utc_ms)
	clock_e.zone = "Asia/Tokyo"
	clock_e.advance_mono(_min(10))
	clock_e.advance_wall(3 * 3600 * 1000)
	var re: Dictionary = ce.reconcile()
	t.eq(ce.get_state_name(), "focusing", "e: zone change does not alter timer")
	t.eq(int(re.get("remaining_ms", -1)), _min(15), "e: remaining by monotonic")
	t.eq(str(ce.get_snapshot().active_session.zone_id), "Europe/Moscow", "e: original zone_id preserved in session")
	clock_e.advance_mono(_min(15))
	ce.reconcile()
	t.eq(ce.get_state_name(), "completed", "e: completes at monotonic deadline")
	t.eq(int(ce.get_history()[0].end_utc_ms), deadline_e, "e: end_utc_ms = deadline")
	t.eq(str(ce.get_history()[0].zone_id), "Europe/Moscow", "e: zone_id preserved on completed session")
	ce.free()
	t.end()


func _f10(t) -> void:
	t.begin("F10", "Отказ уведомлений: сессия работает, предупреждение без краша")
	# no_permission
	var clock = TestClock.new()
	var fake := FakeBridge.new()
	fake.available = true
	fake.schedule_status = "no_permission"
	var c = _new_controller(t.store_dir("F10_no_permission"), clock, fake)
	var warnings: Array = []
	c.notification_warning.connect(func(code): warnings.append(code))
	var s: Dictionary = c.start_focus("pine", _t25())
	var sid: String = str(s.session.id)
	t.ok(s.get("ok", false), "no_permission: session starts")
	t.eq(c.get_snapshot().notification_status, "no_permission", "no_permission: snapshot notification_status")
	t.eq(c.get_snapshot().notification_warning, "no_permission", "no_permission: snapshot notification_warning")
	t.eq(warnings, ["no_permission"], "no_permission: notification_warning signal emitted")
	t.eq(fake.schedule_calls.size(), 1, "no_permission: bridge schedule called once")
	t.eq(c.get_state_name(), "focusing", "no_permission: state focusing")
	clock.advance(_t25())
	var r: Dictionary = c.reconcile()
	t.eq(r.get("outcome", ""), "completed", "no_permission: session completes")
	t.eq(c.get_snapshot().tree_count, 1, "no_permission: 1 tree awarded")
	t.eq(c.get_history()[0].status, "completed", "no_permission: history completed")
	t.eq(fake.cancel_calls.size(), 1, "no_permission: cancel_focus_end called")
	t.eq(fake.cancel_calls[0], sid, "no_permission: cancel session id")
	c.free()

	# unavailable bridge
	var clock2 = TestClock.new()
	var fake2 := FakeBridge.new()
	fake2.available = false
	var c2 = _new_controller(t.store_dir("F10_unavailable"), clock2, fake2)
	var warnings2: Array = []
	c2.notification_warning.connect(func(code): warnings2.append(code))
	var s2: Dictionary = c2.start_focus("oak", _t25())
	t.ok(s2.get("ok", false), "unavailable: session starts")
	t.eq(c2.get_snapshot().notification_status, "unavailable", "unavailable: notification_status")
	t.eq(warnings2, ["unavailable"], "unavailable: warning signal emitted")
	clock2.advance(_t25())
	c2.reconcile()
	t.eq(c2.get_state_name(), "completed", "unavailable: session completes")
	t.eq(c2.get_snapshot().tree_count, 1, "unavailable: 1 tree")
	c2.free()

	# no bridge at all (null)
	var clock3 = TestClock.new()
	var c3 = _new_controller(t.store_dir("F10_no_bridge"), clock3)
	t.eq(c3.get_snapshot().notification_status, "", "no bridge: status empty before start")
	var s3: Dictionary = c3.start_focus("pine", _t25())
	t.ok(s3.get("ok", false), "no bridge: session starts")
	t.eq(c3.get_snapshot().notification_status, "unavailable", "no bridge: status unavailable")
	t.eq(c3.get_snapshot().notification_warning, "unavailable", "no bridge: warning unavailable")
	clock3.advance(_t25())
	c3.reconcile()
	t.eq(c3.get_state_name(), "completed", "no bridge: session completes")
	t.eq(c3.get_snapshot().tree_count, 1, "no bridge: 1 tree")
	c3.free()

	# notifications disabled in settings
	var clock4 = TestClock.new()
	var fake4 := FakeBridge.new()
	fake4.available = true
	fake4.schedule_status = "scheduled_exact"
	var c4 = _new_controller(t.store_dir("F10_disabled"), clock4, fake4)
	var warnings4: Array = []
	c4.notification_warning.connect(func(code): warnings4.append(code))
	var set_res: Dictionary = c4.update_settings({"notifications_enabled": false})
	t.ok(set_res.get("ok", false), "disabled: update_settings ok")
	c4.start_focus("pine", _t25())
	t.eq(c4.get_snapshot().notification_status, "disabled", "disabled: status disabled")
	t.eq(warnings4.size(), 0, "disabled: no warning")
	t.eq(fake4.schedule_calls.size(), 0, "disabled: bridge schedule not called")
	clock4.advance(_t25())
	c4.reconcile()
	t.eq(c4.get_state_name(), "completed", "disabled: session completes")
	t.eq(c4.get_snapshot().tree_count, 1, "disabled: 1 tree")
	c4.free()

	t.begin("F10-android", "Android: отказ в POST_NOTIFICATIONS, предупреждение без краша")
	t.blocked("Требует Android-плагина разрешений и устройства/эмулятора (adb pm revoke POST_NOTIFICATIONS / dumpsys notification); adb devices пусто")


func _f11(t) -> void:
	t.begin("F11", "После фокуса: отдых не автостартует, не даёт награды; ручной старт/стоп/фокус")
	var clock = TestClock.new()
	var dir: String = t.store_dir("F11")
	var c = _new_controller(dir, clock)
	_complete_session(t, c, clock, _t25(), "F11")
	var forest_after_focus: String = _norm(c.get_snapshot().forest)
	t.eq(c.get_state_name(), "completed", "completed after focus")
	clock.advance(3600 * 1000)
	var idle_rec: Dictionary = c.reconcile()
	t.eq(c.get_state_name(), "completed", "1h later no auto rest start")
	t.eq(idle_rec.get("changed", true), false, "reconcile after completion no change")
	t.eq(_norm(c.get_snapshot().forest), forest_after_focus, "forest unchanged during idle after completion")

	var rest: Dictionary = c.start_rest(_t5())
	t.ok(rest.get("ok", false), "manual start_rest(5m) ok", str(rest.get("error", "")))
	t.eq(c.get_state_name(), "resting", "state resting")
	t.eq(c.get_snapshot().remaining_ms, _t5(), "rest remaining 5m")
	clock.advance(_min(1))
	var mid: Dictionary = c.reconcile()
	t.eq(c.get_state_name(), "resting", "rest still running after 1m")
	t.eq(int(mid.get("remaining_ms", -1)), _min(4), "rest remaining 4m")
	clock.advance(_t5() - _min(1))
	var fin: Dictionary = c.reconcile()
	t.eq(c.get_state_name(), "rest_finished", "rest_finished at rest deadline")
	t.eq(fin.get("outcome", ""), "rest_finished", "rest reconcile outcome rest_finished")
	t.eq(c.get_snapshot().remaining_ms, 0, "rest remaining 0")
	t.eq(c.get_snapshot().tree_count, 1, "rest gave no trees")
	t.eq(_norm(c.get_snapshot().forest), forest_after_focus, "rest did not change forest/remainder")
	t.eq(c.get_history().size(), 1, "rest did not add history")
	t.eq(str(c.get_snapshot().active_rest.status), "rest_finished", "active_rest marked rest_finished")

	# start_focus из resting прерывает отдых без награды
	var rest2: Dictionary = c.start_rest(_t5())
	t.ok(rest2.get("ok", false), "second start_rest from rest_finished ok")
	t.eq(c.get_state_name(), "resting", "resting again")
	var focus_from_rest: Dictionary = c.start_focus("oak", _t25())
	t.ok(focus_from_rest.get("ok", false), "start_focus from resting ok")
	t.eq(c.get_state_name(), "focusing", "focusing from resting")
	t.eq(_norm(c.get_snapshot().forest), forest_after_focus, "interrupted rest gave no reward/forest change")
	t.eq(c.get_snapshot().tree_count, 1, "still 1 tree")
	t.eq(c.get_snapshot().reward_remainder_ms, 0, "remainder still 0")
	t.ok(c.get_snapshot().active_rest == null, "active_rest cleared on focus start")
	c.cancel_focus()
	t.eq(c.get_state_name(), "cancelled", "cancel new focus ok")
	t.eq(c.get_snapshot().tree_count, 1, "cancel gave no reward")
	t.eq(_norm(c.get_snapshot().forest), forest_after_focus, "cancel new focus did not change old forest")
	t.eq(c.get_history().size(), 2, "cancelled focus added to history")

	# stop_rest (ручное завершение отдыха)
	var rest3: Dictionary = c.start_rest(_t5())
	t.ok(rest3.get("ok", false), "start_rest from cancelled ok")
	t.eq(c.get_state_name(), "resting", "resting for manual stop")
	var stop: Dictionary = c.stop_rest()
	t.ok(stop.get("ok", false), "stop_rest ok")
	t.eq(c.get_state_name(), "rest_finished", "state rest_finished after stop_rest")
	t.eq(stop.get("remaining_ms", -1), 0, "stop_rest remaining 0")
	t.eq(_norm(c.get_snapshot().forest), forest_after_focus, "manual rest stop gave no reward")
	t.eq(c.get_history().size(), 2, "stop_rest did not add history")
	var stop2: Dictionary = c.stop_rest()
	t.eq(stop2.get("ok", true), false, "second stop_rest rejected")
	t.eq(stop2.get("error", ""), "not_resting", "error not_resting")
	c.dismiss()
	t.eq(c.get_state_name(), "idle", "dismiss from rest_finished -> idle")
	t.eq(_norm(c.get_snapshot().forest), forest_after_focus, "dismiss keeps forest")
	c.free()
	t.end()
