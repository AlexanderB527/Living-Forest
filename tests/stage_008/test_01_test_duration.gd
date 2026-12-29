extends RefCounted
## Stage 008: 1-minute test duration (60000 ms) acceptance on the real FocusController/RewardPolicy/storage API.
## Covers T01-duration, T03-ui-cancel (engine side), R01 remainder, persistence, idempotency and 25x1min -> 1 tree.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const StatisticsController = preload("res://src/controllers/statistics_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")

const MIN := 60_000
const TEST_MS := 60_000
const BASE_UTC := 1_800_000_000_000
const SEED := 808


func run(t) -> void:
	_validation_and_start(t)
	_growth_to_completion(t)
	_r01_and_repeat(t)
	_cancel_and_restart(t)
	_twenty_five_minutes(t)


func _new_ctx(t, case_id: String) -> Dictionary:
	var path: String = t.store_dir(case_id).path_join("state.json")
	var st: Dictionary = SaveState.empty(SEED)
	st["forest"] = ForestState.defaults(SEED)
	SaveStore.new(path).save_state(st)
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	repo = fc.repository
	var stats := StatisticsController.new(repo, fc)
	return {"path": path, "clock": clock, "repo": repo, "fc": fc, "stats": stats}


func _free(ctx: Dictionary) -> void:
	ctx.stats.free()
	ctx.fc.free()


func _validation_and_start(t) -> void:
	t.begin("T01-duration/validation+start", "60000 ms валиден; start_focus(sp,60000) -> planned_ms=60000, deadline=start+60000")
	var v: Dictionary = LFValidation.validate_duration_ms(TEST_MS)
	t.eq(v.ok, true, "validate_duration_ms(60000) ok")
	t.eq(v.value, TEST_MS, "validate_duration_ms(60000) value")
	t.eq(v.error, "", "validate_duration_ms(60000) no error")
	for bad in [0, -1, -60_000, 60_000.5, "60000", 86_400_001, null]:
		var r: Dictionary = LFValidation.validate_duration_ms(bad)
		t.eq(r.ok, false, "validate_duration_ms rejects %s" % str(bad))
		t.eq(r.error, "invalid_duration", "error code invalid_duration for %s" % str(bad))
	t.eq(FocusController.TEST_DURATION_MS, TEST_MS, "FocusController.TEST_DURATION_MS == 60000")
	var ctx = _new_ctx(t, "T01_start")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var res: Dictionary = fc.start_focus("pine", TEST_MS, "")
	t.eq(res.get("ok", false), true, "start_focus(pine, 60000) ok")
	var sess: Dictionary = res.get("session", {})
	t.eq(int(sess.get("planned_ms", 0)), TEST_MS, "session planned_ms 60000")
	t.eq(int(sess.get("start_utc_ms", 0)), BASE_UTC, "session start_utc_ms = clock now")
	t.eq(int(sess.get("deadline_utc_ms", 0)), BASE_UTC + TEST_MS, "session deadline = start + 60000")
	t.eq(str(sess.get("status", "")), "focusing", "session status focusing")
	t.eq(str(sess.get("species", "")), "pine", "session species pine")
	t.eq(bool(sess.get("is_test", false)), true, "60s session marked is_test=true")
	t.eq(fc.get_state_name(), "focusing", "controller focusing")
	var snap: Dictionary = fc.get_snapshot()
	t.eq(int(snap.get("planned_ms", 0)), TEST_MS, "snapshot planned_ms 60000")
	t.eq(int(snap.get("remaining_ms", -1)), TEST_MS, "snapshot remaining 60000")
	t.eq(float(snap.get("progress", -1.0)), 0.0, "snapshot progress 0 at start")
	# Повторный старт во время фокуса отклоняется.
	var again: Dictionary = fc.start_focus("oak", TEST_MS, "")
	t.eq(again.get("ok", true), false, "second start while focusing rejected")
	t.eq(str(again.get("error", "")), "already_focusing", "error already_focusing")
	# Невалидный вид при 60000 отклоняется без создания сессии.
	fc.cancel_focus()
	var bad_sp: Dictionary = fc.start_focus("cactus", TEST_MS, "")
	t.eq(bad_sp.get("ok", true), false, "invalid species rejected")
	t.eq(str(bad_sp.get("error", "")), "invalid_species", "error invalid_species")
	t.eq(fc.get_state_name(), "cancelled", "state unchanged after invalid species")
	_free(ctx)
	t.end()


func _growth_to_completion(t) -> void:
	t.begin("T01-duration/growth+completion", "Рост 0->100% за 60с (30с=50%), завершение в срок, R01 0 растений/remainder 60000, идемпотентность")
	var ctx = _new_ctx(t, "T01_growth")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var stats: StatisticsController = ctx.stats
	var repo: ForestRepository = ctx.repo
	fc.start_focus("oak", TEST_MS, "")
	clock.advance(15_000)
	var r15: Dictionary = fc.reconcile()
	t.eq(r15.get("changed", true), false, "15s: still focusing")
	t.eq(int(r15.get("remaining_ms", -1)), 45_000, "15s: remaining 45000")
	var s15: Dictionary = fc.get_snapshot()
	t.ok(abs(float(s15.progress) - 0.25) < 0.0001, "15s: progress 25%", str(s15.progress))
	clock.advance(15_000)
	var r30: Dictionary = fc.reconcile()
	t.eq(r30.get("changed", true), false, "30s: still focusing")
	t.eq(int(r30.get("remaining_ms", -1)), 30_000, "30s: remaining 30000")
	var s30: Dictionary = fc.get_snapshot()
	t.ok(abs(float(s30.progress) - 0.5) < 0.0001, "30s: progress 50%", str(s30.progress))
	t.eq(int(s30.get("remaining_ms", -1)), 30_000, "30s: snapshot remaining 30000")
	var completed_events: Array = []
	fc.session_completed.connect(func(payload): completed_events.append(payload))
	clock.advance(29_999)
	var r59999: Dictionary = fc.reconcile()
	t.eq(r59999.get("changed", true), false, "59999ms: not completed yet")
	t.eq(fc.get_state_name(), "focusing", "59999ms: still focusing")
	t.eq(completed_events.size(), 0, "59999ms: no completion emitted")
	clock.advance(1)
	var r60: Dictionary = fc.reconcile()
	t.eq(r60.get("changed", false), true, "60000ms: completion changed")
	t.eq(str(r60.get("outcome", "")), "completed", "60000ms: outcome completed")
	t.eq(fc.get_state_name(), "completed", "60000ms: state completed")
	t.eq(completed_events.size(), 1, "60000ms: session_completed emitted once")
	var hist: Array = repo.get_history()
	t.eq(hist.size(), 1, "history has 1 session")
	var h: Dictionary = hist[0]
	t.eq(str(h.status), "completed", "history status completed")
	t.eq(int(h.planned_ms), TEST_MS, "history planned_ms 60000")
	t.eq(int(h.successful_ms), TEST_MS, "history successful_ms 60000")
	t.eq(int(h.end_utc_ms), int(h.deadline_utc_ms), "history end == deadline")
	t.eq(int(h.deadline_utc_ms), BASE_UTC + TEST_MS, "history deadline = start + 60000")
	t.eq(int(h.reward_count), 1, "history reward_count 1 (test tree)")
	t.eq(h.reward_ids.size(), 1, "history reward_ids has tree id")
	t.eq(bool(h.get("is_test", false)), true, "history is_test=true")
	t.eq(str(h.species), "oak", "history species oak")
	t.eq(repo.get_tree_count(), 1, "1 fully grown tree after 1-minute test session")
	t.eq(int(repo.get_forest().trees[0].growth_floor), ForestGrowth.FULL_AGE_MS, "test tree fully grown (7-day floor)")
	t.eq(int(repo.get_forest().trees[0].planted_utc_ms), int(h.deadline_utc_ms), "test tree planted at deadline")
	t.eq(repo.get_remainder_ms(), 0, "test session does not change R01 remainder")
	var snap: Dictionary = fc.get_snapshot()
	t.eq(int(snap.remaining_ms), 0, "completed snapshot remaining 0")
	t.ok(abs(float(snap.progress) - 1.0) < 0.0001, "completed snapshot progress 100%", str(snap.progress))
	t.eq(SaveState.validate(repo.get_state()).ok, true, "state valid after 60s completion")
	# Повторный reconcile не начисляет остаток дважды.
	var again: Dictionary = fc.reconcile()
	t.eq(again.get("changed", true), false, "repeated reconcile no change")
	t.eq(repo.get_remainder_ms(), 0, "repeated reconcile keeps remainder 0")
	t.eq(repo.get_history().size(), 1, "repeated reconcile keeps history 1")
	t.eq(repo.get_tree_count(), 1, "repeated reconcile keeps 1 tree")
	# Статистика: 1 успешная минута, 1 тестовое дерево.
	var q: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.eq(int(q.get("total_success_ms", -1)), TEST_MS, "statistics total_success_ms = 60000")
	t.eq(int(q.get("plants_earned", -1)), 1, "statistics plants_earned = 1 (test tree)")
	# Переживает перезапуск (новый репозиторий/контроллер на том же state.json).
	var repo2 := ForestRepository.new(SaveStore.new(ctx.path))
	repo2.load()
	t.eq(repo2.get_remainder_ms(), 0, "reload: remainder persisted 0")
	t.eq(repo2.get_history().size(), 1, "reload: history persisted 1")
	t.eq(repo2.get_history()[0].species, "oak", "reload: species persisted oak")
	t.eq(int(repo2.get_history()[0].planned_ms), TEST_MS, "reload: planned_ms persisted 60000")
	t.eq(repo2.get_tree_count(), 1, "reload: test tree persisted")
	t.eq(int(repo2.get_forest().trees[0].growth_floor), ForestGrowth.FULL_AGE_MS, "reload: test tree stays fully grown")
	_free(ctx)
	t.end()


func _r01_and_repeat(t) -> void:
	t.begin("T01-duration/R01+repeat", "Повторный запуск 1 мин после завершения: новый id, ещё 1 взрослое дерево, остаток R01 не меняется; обычная 25 мин + тест 1 мин")
	var ctx = _new_ctx(t, "T01_repeat")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	fc.start_focus("birch", TEST_MS, "")
	clock.advance(TEST_MS)
	fc.reconcile()
	var first_id: String = str(repo.get_history()[0].id)
	t.eq(repo.get_remainder_ms(), 0, "first 60s test: remainder stays 0")
	t.eq(repo.get_tree_count(), 1, "first 60s test: 1 adult birch tree")
	var res2: Dictionary = fc.start_focus("birch", TEST_MS, "")
	t.eq(res2.get("ok", false), true, "restart 1-minute focus after completion ok")
	t.eq(fc.get_state_name(), "focusing", "restart: focusing")
	clock.advance(TEST_MS)
	var r2: Dictionary = fc.reconcile()
	t.eq(str(r2.get("outcome", "")), "completed", "second 60s completed")
	var hist: Array = repo.get_history()
	t.eq(hist.size(), 2, "history 2 sessions")
	t.ok(str(hist[0].id) != first_id, "new session id on restart", "%s vs %s" % [str(hist[0].id), first_id])
	t.eq(str(hist[1].id), first_id, "first session kept in history")
	t.eq(repo.get_remainder_ms(), 0, "second 60s test: remainder still 0")
	t.eq(repo.get_tree_count(), 2, "two 1-min test sessions -> 2 trees")
	# 25 мин полная сессия -> 1 обычное дерево, remainder 0; затем тест 1 мин -> +1 взрослое дерево, remainder 0.
	var ctx2 = _new_ctx(t, "T01_r01_mix")
	var fc2: FocusController = ctx2.fc
	var clock2 = ctx2.clock
	var repo2: ForestRepository = ctx2.repo
	fc2.start_focus("pine", 25 * MIN, "")
	clock2.advance(25 * MIN)
	fc2.reconcile()
	t.eq(repo2.get_tree_count(), 1, "25min session gives 1 tree")
	t.eq(repo2.get_remainder_ms(), 0, "25min session leaves remainder 0")
	var t1: Dictionary = fc2.start_focus("cherry", TEST_MS, "")
	t.eq(t1.get("ok", false), true, "1-min cherry session starts after 25min")
	clock2.advance(TEST_MS)
	fc2.reconcile()
	t.eq(repo2.get_tree_count(), 2, "1-min test session adds 1 tree")
	t.eq(repo2.get_remainder_ms(), 0, "1-min test session leaves remainder 0")
	t.eq(str(repo2.get_forest().trees[0].species), "pine", "25min tree keeps its species")
	t.eq(int(repo2.get_forest().trees[0].growth_floor), 0, "25min tree stays ordinary sprout")
	t.eq(str(repo2.get_forest().trees[1].species), "cherry", "test tree species cherry")
	t.eq(int(repo2.get_forest().trees[1].growth_floor), ForestGrowth.FULL_AGE_MS, "test tree fully grown")
	_free(ctx)
	_free(ctx2)
	t.end()


func _cancel_and_restart(t) -> void:
	t.begin("T03-cancel", "Отмена 1-мин сессии: cancelled, 0 растений, remainder не меняется, история/статистика; отмена на границе = completed")
	var ctx = _new_ctx(t, "T03_cancel")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	var stats: StatisticsController = ctx.stats
	fc.start_focus("maple", TEST_MS, "")
	clock.advance(30_000)
	var c: Dictionary = fc.cancel_focus()
	t.eq(c.get("ok", false), true, "cancel at 30s ok")
	t.eq(str(c.get("outcome", "")), "cancelled", "cancel outcome cancelled")
	t.eq(fc.get_state_name(), "cancelled", "state cancelled")
	t.eq(repo.get_remainder_ms(), 0, "cancel does not change remainder")
	t.eq(repo.get_tree_count(), 0, "cancel gives 0 trees")
	t.eq(repo.get_history().size(), 1, "cancelled session recorded in history")
	var h: Dictionary = repo.get_history()[0]
	t.eq(str(h.status), "cancelled", "history status cancelled")
	t.eq(int(h.planned_ms), TEST_MS, "cancelled planned_ms 60000")
	t.eq(int(h.successful_ms), 0, "cancelled successful_ms 0")
	t.eq(int(h.reward_count), 0, "cancelled reward_count 0")
	t.eq(str(h.species), "maple", "cancelled species maple")
	t.eq(str(h.cancel_reason), "user", "cancelled cancel_reason user")
	var q: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.eq(int(q.get("total_success_ms", -1)), 0, "cancelled adds 0 successful ms")
	t.eq(SaveState.validate(repo.get_state()).ok, true, "state valid after cancel")
	# Отмена на 59.999 с — без награды.
	var ctx2 = _new_ctx(t, "T03_cancel_59999")
	var fc2: FocusController = ctx2.fc
	var clock2 = ctx2.clock
	var repo2: ForestRepository = ctx2.repo
	fc2.start_focus("willow", TEST_MS, "")
	clock2.advance(59_999)
	var c2: Dictionary = fc2.cancel_focus()
	t.eq(str(c2.get("outcome", "")), "cancelled", "cancel at 59999ms is cancelled")
	t.eq(repo2.get_remainder_ms(), 0, "cancel at 59999ms keeps remainder 0")
	t.eq(repo2.get_tree_count(), 0, "cancel at 59999ms gives 0 trees")
	# Отмена на дедлайне: приоритет завершения (F05).
	var ctx3 = _new_ctx(t, "T03_cancel_deadline")
	var fc3: FocusController = ctx3.fc
	var clock3 = ctx3.clock
	var repo3: ForestRepository = ctx3.repo
	fc3.start_focus("rowan", TEST_MS, "")
	clock3.advance(TEST_MS)
	var c3: Dictionary = fc3.cancel_focus()
	t.eq(str(c3.get("outcome", "")), "completed", "cancel at deadline completes (F05 priority)")
	t.eq(fc3.get_state_name(), "completed", "state completed at deadline cancel")
	t.eq(repo3.get_remainder_ms(), 0, "deadline cancel test keeps remainder 0")
	t.eq(repo3.get_tree_count(), 1, "deadline cancel test plants 1 tree")
	t.eq(str(repo3.get_forest().trees[0].species), "rowan", "deadline test tree species rowan")
	t.eq(int(repo3.get_forest().trees[0].growth_floor), ForestGrowth.FULL_AGE_MS, "deadline test tree fully grown")
	t.eq(repo3.get_history().size(), 1, "deadline cancel records 1 completed session")
	# Повторный запуск после отмены работает.
	var ctx4 = _new_ctx(t, "T03_restart_after_cancel")
	var fc4: FocusController = ctx4.fc
	var clock4 = ctx4.clock
	var repo4: ForestRepository = ctx4.repo
	fc4.start_focus("spruce", TEST_MS, "")
	clock4.advance(10_000)
	fc4.cancel_focus()
	t.eq(repo4.get_remainder_ms(), 0, "cancelled: remainder 0")
	var restart: Dictionary = fc4.start_focus("spruce", TEST_MS, "")
	t.eq(restart.get("ok", false), true, "restart after cancel ok")
	clock4.advance(TEST_MS)
	fc4.reconcile()
	t.eq(fc4.get_state_name(), "completed", "restarted 1-min session completes")
	t.eq(repo4.get_remainder_ms(), 0, "restarted test session keeps remainder 0")
	t.eq(repo4.get_tree_count(), 1, "restarted test session plants 1 tree")
	t.eq(repo4.get_history().size(), 2, "history has cancelled + completed")
	_free(ctx)
	_free(ctx2)
	_free(ctx3)
	_free(ctx4)
	t.end()


func _twenty_five_minutes(t) -> void:
	t.begin("T01-duration/25x1min", "25 тестовых сессий по 1 минуте -> 25 взрослых деревьев выбранного вида, remainder 0; 26-я -> 26 деревьев")
	var ctx = _new_ctx(t, "T01_25x")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	var species := "larch"
	for i in range(25):
		var res: Dictionary = fc.start_focus(species, TEST_MS, "")
		if not bool(res.get("ok", false)):
			t.ok(false, "start #%d failed: %s" % [i + 1, str(res.get("error", ""))])
			break
		clock.advance(TEST_MS)
		fc.reconcile()
		var expected_trees: int = i + 1
		if i == 0 or i == 24:
			t.eq(repo.get_tree_count(), expected_trees, "session %d: %d trees" % [i + 1, expected_trees])
		t.eq(repo.get_remainder_ms(), 0, "session %d: remainder stays 0" % (i + 1))
	var trees: Array = repo.get_forest().trees
	t.eq(trees.size(), 25, "25x1min test: exactly 25 trees")
	for i in range(trees.size()):
		t.eq(str(trees[i].species), species, "25x1min: tree %d species larch" % i)
		t.eq(int(trees[i].growth_floor), ForestGrowth.FULL_AGE_MS, "25x1min: tree %d fully grown" % i)
	var first_session_id: String = str(repo.get_history()[24].id)
	t.eq(str(trees[0].id), "tree:%s:0" % first_session_id, "25x1min: first tree linked to first session")
	var res26: Dictionary = fc.start_focus(species, TEST_MS, "")
	t.eq(res26.get("ok", false), true, "session 26 starts")
	clock.advance(TEST_MS)
	fc.reconcile()
	t.eq(repo.get_tree_count(), 26, "session 26: 26 trees")
	t.eq(repo.get_remainder_ms(), 0, "session 26: remainder stays 0")
	t.eq(repo.get_history().size(), 26, "history 26 completed sessions")
	t.eq(SaveState.validate(repo.get_state()).ok, true, "state valid after 26x1min")
	var q: Dictionary = ctx.stats.get_statistics("day", clock.wall_ms, 0)
	t.eq(int(q.get("plants_earned", -1)), 26, "statistics plants_earned = 26")
	_free(ctx)
	t.end()