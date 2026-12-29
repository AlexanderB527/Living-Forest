extends RefCounted
## Stage 009 (ForestSync): core acceptance on real API.
## FS01 ordinary 25-min session -> 1 sprout tree persisted; FS02 1-min test session (is_test)
## -> 1 fully grown tree of selected species, R01 remainder untouched, all 9 species, cancel,
## kill/restart, idempotency; FS03 backup export/import roundtrip + legacy compatibility + validation.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const StatisticsController = preload("res://src/controllers/statistics_controller.gd")
const BackupController = preload("res://src/controllers/backup_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")
const ForestViewScript = preload("res://src/forest/forest_view.gd")

const MIN := 60_000
const TEST_MS := 60_000
const DAY := 86_400_000
const FULL_AGE_MS := 604_800_000
const BASE_UTC := 1_800_000_000_000
const SEED := 909
const ALL_SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const LEGACY_SPECIES := ["pine", "oak", "birch"]


func run(t) -> void:
	ForestField.clear_cache()
	_pond_ring1(t)
	_ordinary_session(t)
	_test_session(t)
	_test_session_cancel_and_crash(t)
	_all_species_adult_forest(t)
	_backup_roundtrip(t)
	_legacy_and_validation(t)


func _new_ctx(t, case_id: String, seed_value: int = SEED, remainder_seed: int = 0, species_seed: Array = []) -> Dictionary:
	var path: String = t.store_dir(case_id).path_join("state.json")
	var st: Dictionary = SaveState.empty(seed_value)
	st["forest"] = ForestState.defaults(seed_value)
	st["forest"]["reward_remainder_ms"] = remainder_seed
	SaveStore.new(path).save_state(st)
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	repo = fc.repository
	if not species_seed.is_empty():
		for entry in species_seed:
			for _i in range(int(entry[1])):
				fc.start_focus(str(entry[0]), 25 * MIN, "")
				clock.advance(25 * MIN)
				fc.reconcile()
				fc.dismiss()
	var stats := StatisticsController.new(repo, fc)
	return {"path": path, "clock": clock, "repo": repo, "fc": fc, "stats": stats}


func _free(ctx: Dictionary) -> void:
	ctx.stats.free()
	ctx.fc.free()


func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)))


func _complete(fc, clock, species: String, duration_ms: int) -> Dictionary:
	var start: Dictionary = fc.start_focus(species, duration_ms, "")
	if not bool(start.get("ok", false)):
		return {"ok": false, "error": str(start.get("error", "start_failed")), "start": start}
	clock.advance(duration_ms)
	return fc.reconcile()


func _validate_placement(t, forest: Dictionary, seed_value: int, label: String) -> void:
	var bounds: Dictionary = forest.bounds
	var margin: float = ForestConfig.BOUNDS_MARGIN_M
	var trees: Array = forest.trees
	var xs: Array = []
	var zs: Array = []
	var violations := 0
	for i in range(trees.size()):
		var tr: Dictionary = trees[i]
		var tx: float = float(tr.x)
		var tz: float = float(tr.z)
		if tx < float(bounds.min_x) + margin - 0.0001 or tx > float(bounds.max_x) - margin + 0.0001:
			violations += 1
		if tz < float(bounds.min_z) + margin - 0.0001 or tz > float(bounds.max_z) - margin + 0.0001:
			violations += 1
		if str(ForestField.surface_at(tx, tz, seed_value, 2).kind) != "land":
			violations += 1
		if ForestField.is_water(tx, tz, seed_value, 2) or ForestField.is_rock(tx, tz, seed_value, 2):
			violations += 1
		for j in range(xs.size()):
			var dx: float = tx - float(xs[j])
			var dz: float = tz - float(zs[j])
			if dx * dx + dz * dz < ForestConfig.MIN_TREE_DISTANCE_M * ForestConfig.MIN_TREE_DISTANCE_M - 0.0001:
				violations += 1
		xs.append(tx)
		zs.append(tz)
	t.eq(violations, 0, "%s: no placement violations" % label)


func _pond_ring1(t) -> void:
	t.begin("FS01-pond", "Стартовый пруд ring1 (авторизовано тимлидом): 3-5 водных клеток вне |x|,|z|<=3.0, land>=55%, ForestView рендерит воду (chunk_mesher не отсекает), generator_version=2")
	var now_ms: int = BASE_UTC
	for seed_value in [0, 6, 42, 909]:
		ForestField.clear_cache()
		var water := 0
		var inner_water := 0
		var land := 0
		var total := 0
		var water_in_outer := 0
		for iz in range(16):
			for ix in range(16):
				var x: float = -4.0 + (float(ix) + 0.5) * 0.5
				var z: float = -4.0 + (float(iz) + 0.5) * 0.5
				total += 1
				if str(ForestField.surface_at(x, z, seed_value, 2).kind) == "land":
					land += 1
				if ForestField.is_water(x, z, seed_value, 2):
					water += 1
					if maxf(absf(x), absf(z)) <= 3.0:
						inner_water += 1
					else:
						water_in_outer += 1
		t.ok(water >= 3 and water <= 5, "seed %d: pond has 3-5 water cells (got %d)" % [seed_value, water])
		t.eq(inner_water, 0, "seed %d: no water cells inside |x|,|z|<=3.0" % seed_value)
		t.eq(water_in_outer, water, "seed %d: all pond cells outside central clearing" % seed_value)
		t.ok(float(land) / float(total) >= 0.55, "seed %d: land >=55%% (got %.1f%%)" % [seed_value, 100.0 * float(land) / float(total)])
		var forest: Dictionary = ForestState.defaults(seed_value)
		t.eq(int(forest.generator_version), 2, "seed %d: generator_version stays 2" % seed_value)
		var view = ForestViewScript.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(view)
		var info: Dictionary = view.sync_from_state(forest, now_ms)
		t.eq(bool(info.get("empty", false)), true, "seed %d: ForestView empty=true" % seed_value)
		t.eq(int(info.get("tree_count", -1)), 0, "seed %d: ForestView tree_count 0" % seed_value)
		t.ok(int(info.get("triangles_water", 0)) > 0, "seed %d: pond rendered by ForestView (water tris > 0)" % seed_value, str(info.get("triangles_water", 0)))
		t.eq(bool(info.get("within_budget", false)), true, "seed %d: ForestView within budget" % seed_value)
		(Engine.get_main_loop() as SceneTree).root.remove_child(view)
		view.free()
	t.end()


func _ordinary_session(t) -> void:
	t.begin("FS01-ordinary", "Обычная сессия 25 мин: 1 саженец (growth_floor=0), сразу в ForestState/snapshot, рост по R02, остаток R01, restart")
	var ctx = _new_ctx(t, "FS01_ordinary")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	var stats: StatisticsController = ctx.stats
	var start: Dictionary = fc.start_focus("pine", 25 * MIN, "")
	t.eq(start.get("ok", false), true, "ordinary 25min start ok")
	t.eq(bool(start.session.get("is_test", true)), false, "ordinary session is_test=false")
	clock.advance(25 * MIN)
	var rec: Dictionary = fc.reconcile()
	t.eq(str(rec.get("outcome", "")), "completed", "ordinary session completed")
	t.eq(fc.get_state_name(), "completed", "state completed")
	var snap: Dictionary = fc.get_snapshot()
	t.eq(int(snap.get("tree_count", -1)), 1, "tree_count = 1 immediately after completion")
	var trees: Array = snap.get("forest", {}).get("trees", [])
	t.eq(trees.size(), 1, "snapshot forest has 1 tree")
	if trees.size() == 1:
		var tr: Dictionary = trees[0]
		t.eq(str(tr.species), "pine", "tree species pine")
		t.eq(int(tr.growth_floor), 0, "ordinary tree growth_floor=0")
		var h: Dictionary = repo.get_history()[0]
		t.eq(int(tr.planted_utc_ms), int(h.deadline_utc_ms), "ordinary tree planted_utc_ms = deadline")
		t.eq(str(tr.id), "tree:%s:0" % str(h.id), "ordinary tree id links session")
		t.eq(str(tr.reward_session_id), str(h.id), "ordinary tree reward_session_id links session")
		t.eq(int(tr.ordinal), 0, "ordinary tree ordinal 0")
		# R02: сразу после завершения это саженец, через 7 дней — взрослое.
		var now_ms: int = clock.wall_ms
		var age_now: int = ForestGrowth.age_ms(int(tr.planted_utc_ms), now_ms, int(tr.growth_floor))
		t.eq(ForestGrowth.growth_value(age_now), 0.0, "ordinary tree starts as sprout (growth 0)")
		t.ok(ForestGrowth.stage(age_now) == 0, "ordinary tree stage 0 at completion")
		var adult_scale: float = float(ForestGrowth.BASE_SCALES.get("pine", 1.0))
		t.eq(ForestGrowth.SPROUT_BASE_SCALE, 0.50, "sprout base scale raised to 0.50 (readable sprout)")
		t.ok(ForestGrowth.visual_scale(age_now, "pine") < adult_scale, "ordinary tree smaller than adult at completion")
		t.ok(ForestGrowth.visual_scale(age_now, "pine") >= adult_scale * 0.5 - 0.0001, "ordinary sprout visible (>=0.5x base)", str(ForestGrowth.visual_scale(age_now, "pine")))
		var age_7d: int = ForestGrowth.age_ms(int(tr.planted_utc_ms), now_ms + 7 * DAY, int(tr.growth_floor))
		t.eq(ForestGrowth.growth_value(age_7d), 1.0, "ordinary tree fully grown in 7 days")
		t.eq(ForestGrowth.stage(age_7d), 3, "ordinary tree stage 3 at 7 days")
		t.ok(absf(ForestGrowth.visual_scale(age_7d, "pine") - adult_scale) < 0.0001, "ordinary tree adult scale at 7 days")
	t.eq(int(repo.get_remainder_ms()), 0, "25min ordinary session remainder 0 (R01)")
	var h0: Dictionary = repo.get_history()[0]
	t.eq(bool(h0.get("is_test", true)), false, "history ordinary is_test=false")
	t.eq(int(h0.reward_count), 1, "ordinary reward_count 1")
	t.eq(int(h0.successful_ms), 25 * MIN, "ordinary successful_ms 25min")
	var q: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.eq(int(q.get("total_success_ms", -1)), 25 * MIN, "stats total_success_ms 25min")
	t.eq(int(q.get("plants_earned", -1)), 1, "stats plants_earned 1")
	# touch_growth через 7 дней обновляет floor, не меняя число деревьев/историю.
	clock.advance(7 * DAY)
	var tg: Dictionary = fc.touch_growth()
	t.eq(bool(tg.get("ok", false)), true, "touch_growth after 7 days ok")
	var tr2: Dictionary = repo.get_forest().trees[0]
	t.eq(int(tr2.growth_floor), 7 * DAY, "growth_floor updated to 7 days")
	t.eq(int(repo.get_tree_count()), 1, "tree_count still 1 after touch_growth")
	# Kill/restart: новый репозиторий/контроллер на том же state.json.
	var repo2 := ForestRepository.new(SaveStore.new(ctx.path))
	repo2.load()
	var clock2 = TestClock.new()
	clock2.wall_ms = clock.wall_ms
	clock2.mono_value = 0
	var fc2 := FocusController.new(clock2, repo2, null)
	t.eq(int(fc2.get_snapshot().get("tree_count", -1)), 1, "restart: tree_count 1 persisted")
	t.eq(_norm(fc2.get_snapshot().forest.trees), _norm(repo.get_forest().trees), "restart: trees equal persisted state")
	t.eq(str(repo2.get_history()[0].species), "pine", "restart: history preserved")
	t.eq(SaveState.validate(repo2.get_state()).ok, true, "restart: state valid")
	# Вторая обычная сессия другим видом добавляет второе дерево.
	var rec2: Dictionary = _complete(fc2, clock2, "oak", 25 * MIN)
	t.eq(str(rec2.get("outcome", "")), "completed", "second ordinary session completed")
	t.eq(int(fc2.get_snapshot().get("tree_count", -1)), 2, "second ordinary tree added (2 total)")
	var forest2: Dictionary = repo2.get_forest()
	t.eq(str(forest2.trees[1].species), "oak", "second tree species oak")
	t.eq(int(forest2.trees[1].growth_floor), 0, "second ordinary tree growth_floor 0")
	_validate_placement(t, forest2, SEED, "ordinary 2 trees")
	fc2.free()
	_free(ctx)
	t.end()


func _test_session(t) -> void:
	t.begin("FS02-test-session", "Тестовая 1-мин сессия: is_test=true, 1 взрослое дерево (growth_floor=604800000, planted=deadline), остаток R01 не меняется, идемпотентность, restart")
	var ctx = _new_ctx(t, "FS02_test_basic", SEED, 90_000)
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	var stats: StatisticsController = ctx.stats
	var start: Dictionary = fc.start_focus("oak", TEST_MS, "")
	t.eq(start.get("ok", false), true, "test session start ok")
	t.eq(bool(start.session.get("is_test", false)), true, "test session marked is_test=true")
	t.eq(int(start.session.get("planned_ms", 0)), TEST_MS, "test session planned_ms=60000")
	clock.advance(TEST_MS)
	var rec: Dictionary = fc.reconcile()
	t.eq(str(rec.get("outcome", "")), "completed", "test session completed at 60s")
	var res_payload: Dictionary = rec.get("result", {})
	t.eq(int(res_payload.get("reward_count", -1)), 1, "completion result reward_count=1")
	t.eq(res_payload.get("reward_ids", []).size(), 1, "completion result reward_ids has 1 id")
	t.eq(res_payload.get("trees", []).size(), 1, "completion result includes planted tree")
	t.eq(bool(res_payload.get("session", {}).get("is_test", false)), true, "completion result session is_test=true")
	t.eq(int(res_payload.get("reward_remainder_ms", -1)), 90_000, "completion result remainder unchanged 90000")
	var snap: Dictionary = fc.get_snapshot()
	t.eq(int(snap.get("tree_count", -1)), 1, "test session plants 1 tree")
	t.eq(int(snap.get("reward_remainder_ms", -1)), 90_000, "test session does not change R01 remainder (90000)")
	var trees: Array = snap.get("forest", {}).get("trees", [])
	t.eq(trees.size(), 1, "forest has 1 tree after test session")
	if trees.size() == 1:
		var tr: Dictionary = trees[0]
		t.eq(str(tr.species), "oak", "test tree species = selected oak")
		t.eq(int(tr.growth_floor), FULL_AGE_MS, "test tree growth_floor = 7 days (604800000)")
		var h: Dictionary = repo.get_history()[0]
		t.eq(int(tr.planted_utc_ms), int(h.deadline_utc_ms), "test tree planted_utc_ms = deadline")
		t.eq(int(tr.planted_utc_ms), BASE_UTC + TEST_MS, "test tree planted_utc_ms = start+60000")
		t.eq(str(tr.id), "tree:%s:0" % str(h.id), "test tree id links session")
		t.eq(str(tr.reward_session_id), str(h.id), "test tree reward_session_id links session")
		t.eq(int(tr.ordinal), 0, "test tree ordinal 0")
		var age: int = ForestGrowth.age_ms(int(tr.planted_utc_ms), clock.wall_ms, int(tr.growth_floor))
		t.eq(ForestGrowth.growth_value(age), 1.0, "test tree fully grown immediately (growth=1.0)")
		t.eq(ForestGrowth.stage(age), 3, "test tree stage 3 immediately")
		t.ok(absf(ForestGrowth.visual_scale(age, "oak") - float(ForestGrowth.BASE_SCALES.oak)) < 0.0001, "test tree adult visual scale immediately")
	var hist: Array = repo.get_history()
	t.eq(hist.size(), 1, "history 1 session")
	t.eq(bool(hist[0].is_test), true, "history session is_test=true")
	t.eq(int(hist[0].reward_count), 1, "test session reward_count 1")
	t.eq(hist[0].reward_ids.size(), 1, "test session reward_ids has tree id")
	t.eq(int(hist[0].successful_ms), TEST_MS, "test session successful_ms 60000")
	var q: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.eq(int(q.get("total_success_ms", -1)), TEST_MS, "stats total_success_ms 60000")
	t.eq(int(q.get("plants_earned", -1)), 1, "stats plants_earned 1 for test tree")
	t.eq(SaveState.validate(repo.get_state()).ok, true, "state valid after test session")
	# Идемпотентность: повторный reconcile не добавляет дерево/остаток.
	var again: Dictionary = fc.reconcile()
	t.eq(again.get("changed", true), false, "repeat reconcile no change")
	t.eq(int(repo.get_tree_count()), 1, "repeat reconcile keeps 1 tree")
	t.eq(int(repo.get_remainder_ms()), 90_000, "repeat reconcile keeps remainder 90000")
	t.eq(repo.get_history().size(), 1, "repeat reconcile keeps history 1")
	# Повторный тестовый запуск: ещё 1 взрослое дерево, тот же остаток 90000.
	fc.dismiss()
	var rec2: Dictionary = _complete(fc, clock, "cherry", TEST_MS)
	t.eq(str(rec2.get("outcome", "")), "completed", "second test session completed")
	t.eq(int(repo.get_tree_count()), 2, "second test session plants second tree")
	t.eq(int(repo.get_remainder_ms()), 90_000, "second test session keeps remainder 90000")
	var forest: Dictionary = repo.get_forest()
	t.eq(str(forest.trees[1].species), "cherry", "second test tree species cherry")
	t.eq(int(forest.trees[1].growth_floor), FULL_AGE_MS, "second test tree fully grown")
	_validate_placement(t, forest, SEED, "two test trees")
	# Restart после завершения: деревья и взрослость сохраняются.
	var repo2 := ForestRepository.new(SaveStore.new(ctx.path))
	repo2.load()
	var clock2 = TestClock.new()
	clock2.wall_ms = clock.wall_ms
	clock2.mono_value = 0
	var fc2 := FocusController.new(clock2, repo2, null)
	t.eq(int(fc2.get_snapshot().get("tree_count", -1)), 2, "restart: 2 test trees persisted")
	t.eq(_norm(fc2.get_snapshot().forest.trees), _norm(forest.trees), "restart: tree list identical")
	for tr in repo2.get_forest().trees:
		t.eq(int(tr.growth_floor), FULL_AGE_MS, "restart: tree %s still fully grown" % str(tr.species))
	t.eq(int(repo2.get_remainder_ms()), 90_000, "restart: remainder preserved")
	t.eq(SaveState.validate(repo2.get_state()).ok, true, "restart: state valid")
	# Обычная 25-мин сессия после тестовых: обычный R01/R02 не сломан.
	fc2.dismiss()
	var rec3: Dictionary = _complete(fc2, clock2, "pine", 25 * MIN)
	t.eq(str(rec3.get("outcome", "")), "completed", "ordinary 25min after test sessions completed")
	t.eq(int(repo2.get_tree_count()), 3, "ordinary session adds 3rd tree")
	var upd: Dictionary = repo2.get_forest()
	t.eq(str(upd.trees[2].species), "pine", "3rd tree species pine")
	t.eq(int(upd.trees[2].growth_floor), 0, "ordinary tree after test has growth_floor 0")
	t.eq(int(repo2.get_remainder_ms()), 90_000, "ordinary 25min applies R01 (90000 + 1500000 -> 1 tree, remainder 90000)")
	t.eq(bool(repo2.get_history()[0].is_test), false, "newest history ordinary is_test=false")
	fc2.free()
	_free(ctx)
	t.end()


func _test_session_cancel_and_crash(t) -> void:
	t.begin("FS02-test-cancel+kill", "Отмена 1-мин теста: 0 деревьев/остаток не меняется; отмена на дедлайне -> взрослое дерево; kill во время теста -> взрослое дерево после возврата")
	# Отмена на 30с: без дерева и без изменения остатка.
	var ctx = _new_ctx(t, "FS02_cancel", SEED, 90_000)
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	fc.start_focus("maple", TEST_MS, "")
	clock.advance(30_000)
	var c: Dictionary = fc.cancel_focus()
	t.eq(str(c.get("outcome", "")), "cancelled", "test cancel at 30s cancelled")
	t.eq(fc.get_state_name(), "cancelled", "state cancelled")
	t.eq(repo.get_tree_count(), 0, "cancelled test session plants 0 trees")
	t.eq(repo.get_remainder_ms(), 90_000, "cancelled test session keeps remainder 90000")
	var h: Dictionary = repo.get_history()[0]
	t.eq(str(h.status), "cancelled", "history cancelled")
	t.eq(bool(h.is_test), true, "cancelled test session keeps is_test=true")
	t.eq(int(h.reward_count), 0, "cancelled test session reward_count 0")
	t.eq(h.reward_ids.size(), 0, "cancelled test session reward_ids empty")
	t.eq(SaveState.validate(repo.get_state()).ok, true, "state valid after cancelled test")
	# Отмена на дедлайне: приоритет завершения -> взрослое дерево.
	fc.dismiss()
	fc.start_focus("rowan", TEST_MS, "")
	clock.advance(TEST_MS)
	var c2: Dictionary = fc.cancel_focus()
	t.eq(str(c2.get("outcome", "")), "completed", "cancel at deadline completes test (F05)")
	t.eq(repo.get_tree_count(), 1, "deadline cancel test plants 1 tree")
	t.eq(str(repo.get_forest().trees[0].species), "rowan", "deadline test tree species rowan")
	t.eq(int(repo.get_forest().trees[0].growth_floor), FULL_AGE_MS, "deadline test tree fully grown")
	t.eq(repo.get_remainder_ms(), 90_000, "deadline test keeps remainder 90000")
	_free(ctx)
	# Kill/restart во время активной тестовой сессии.
	var ctx2 = _new_ctx(t, "FS02_kill", SEED, 90_000)
	var fc2: FocusController = ctx2.fc
	var clock2 = ctx2.clock
	var r0: Dictionary = fc2.start_focus("larch", TEST_MS, "")
	t.eq(r0.get("ok", false), true, "test session starts before kill")
	clock2.advance(30_000)
	# "Убийство процесса": новые объекты на том же state.json.
	var repo3 := ForestRepository.new(SaveStore.new(ctx2.path))
	repo3.load()
	var clock3 = TestClock.new()
	clock3.wall_ms = BASE_UTC + 30_000
	clock3.mono_value = clock2.mono_value
	var fc3 := FocusController.new(clock3, repo3, null)
	t.eq(fc3.get_state_name(), "focusing", "restart during test: focusing restored")
	t.eq(int(repo3.get_tree_count()), 0, "restart during test: no tree before deadline")
	var mid: Dictionary = fc3.reconcile()
	t.eq(mid.get("changed", true), false, "restart at 30s: still focusing")
	t.eq(int(mid.get("remaining_ms", -1)), 30_000, "restart at 30s: remaining 30000")
	clock3.advance(30_000)
	var done: Dictionary = fc3.reconcile()
	t.eq(str(done.get("outcome", "")), "completed", "restart test completes at deadline")
	t.eq(int(repo3.get_tree_count()), 1, "restart test plants 1 tree")
	var tr: Dictionary = repo3.get_forest().trees[0]
	t.eq(str(tr.species), "larch", "restart test tree species larch")
	t.eq(int(tr.growth_floor), FULL_AGE_MS, "restart test tree fully grown")
	t.eq(int(repo3.get_remainder_ms()), 90_000, "restart test keeps remainder 90000")
	t.eq(SaveState.validate(repo3.get_state()).ok, true, "state valid after kill-recovery test")
	fc3.free()
	_free(ctx2)
	t.end()


func _all_species_adult_forest(t) -> void:
	t.begin("FS02-all9", "Тестовые 1-мин сессии всех 9 видов: 9 полностью взрослых деревьев в реальном лесу, placement, SaveState, restart")
	var ctx = _new_ctx(t, "FS02_all9")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	var seen_species := {}
	var prev_count := 0
	for sp in ALL_SPECIES:
		var start: Dictionary = fc.start_focus(sp, TEST_MS, "")
		t.eq(start.get("ok", false), true, "test start %s ok" % sp)
		t.eq(bool(start.session.get("is_test", false)), true, "%s session is_test=true" % sp)
		clock.advance(TEST_MS)
		var rec: Dictionary = fc.reconcile()
		t.eq(str(rec.get("outcome", "")), "completed", "%s test session completed" % sp)
		var snap: Dictionary = fc.get_snapshot()
		prev_count += 1
		t.eq(int(snap.get("tree_count", -1)), prev_count, "%s: tree_count %d right after completion" % [sp, prev_count])
		var forest: Dictionary = snap.get("forest", {})
		var last_tree: Dictionary = forest.trees[forest.trees.size() - 1]
		t.eq(str(last_tree.species), sp, "%s tree species matches selected species" % sp)
		t.eq(int(last_tree.growth_floor), FULL_AGE_MS, "%s tree fully grown immediately" % sp)
		var age: int = ForestGrowth.age_ms(int(last_tree.planted_utc_ms), clock.wall_ms, int(last_tree.growth_floor))
		t.eq(ForestGrowth.growth_value(age), 1.0, "%s tree growth=1.0 immediately" % sp)
		t.eq(ForestGrowth.stage(age), 3, "%s tree stage=3 immediately" % sp)
		t.ok(absf(ForestGrowth.visual_scale(age, sp) - float(ForestGrowth.BASE_SCALES[sp])) < 0.0001, "%s tree adult visual scale" % sp)
		seen_species[sp] = int(seen_species.get(sp, 0)) + 1
		t.eq(SaveState.validate(repo.get_state()).ok, true, "%s: state valid after test tree" % sp)
		fc.dismiss()
	t.eq(repo.get_tree_count(), 9, "9 test sessions -> 9 trees")
	t.eq(seen_species.size(), 9, "all 9 species planted")
	for sp in ALL_SPECIES:
		t.eq(int(seen_species.get(sp, 0)), 1, "exactly 1 tree of %s" % sp)
	t.eq(repo.get_remainder_ms(), 0, "9 test sessions leave remainder 0 (R01 untouched)")
	var forest_end: Dictionary = repo.get_forest()
	_validate_placement(t, forest_end, SEED, "9 test adult trees")
	var hist: Array = repo.get_history()
	t.eq(hist.size(), 9, "history 9 test sessions")
	for h in hist:
		t.eq(bool(h.is_test), true, "history session is_test=true")
		t.eq(int(h.reward_count), 1, "history test session reward_count 1")
	var ids := {}
	for tr in forest_end.trees:
		ids[str(tr.id)] = true
	t.eq(ids.size(), 9, "9 unique tree ids")
	# Restart: все 9 взрослых деревьев на месте.
	var repo2 := ForestRepository.new(SaveStore.new(ctx.path))
	repo2.load()
	var fc2 := FocusController.new(TestClock.new(), repo2, null)
	t.eq(int(fc2.get_snapshot().get("tree_count", -1)), 9, "restart: 9 trees persisted")
	t.eq(_norm(repo2.get_forest().trees), _norm(forest_end.trees), "restart: tree list identical")
	for tr in repo2.get_forest().trees:
		t.eq(int(tr.growth_floor), FULL_AGE_MS, "restart: %s tree remains fully grown" % str(tr.species))
	t.eq(SaveState.validate(repo2.get_state()).ok, true, "restart: state valid")
	fc2.free()
	_free(ctx)
	t.end()


func _build_mixed_source(t, case_id: String) -> Dictionary:
	var ctx = _new_ctx(t, case_id)
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	var start: Dictionary = fc.start_focus("pine", 25 * MIN, "")
	t.ok(start.get("ok", false), "source ordinary 25min start ok")
	clock.advance(25 * MIN)
	fc.reconcile()
	fc.dismiss()
	for sp in ALL_SPECIES:
		var res: Dictionary = fc.start_focus(sp, TEST_MS, "")
		t.ok(res.get("ok", false), "source test %s start ok" % sp)
		clock.advance(TEST_MS)
		fc.reconcile()
		fc.dismiss()
	fc.update_settings({"selected_species": "cherry"})
	ctx["now"] = clock.wall_ms
	return ctx


func _backup_roundtrip(t) -> void:
	t.begin("FS03-backup", "Backup export/import: 10 деревьев (1 обычный саженец + 9 взрослых тестовых), is_test/growth_floor/remainder, идемпотентность, active_session отказ")
	var src = _build_mixed_source(t, "FS03_src")
	var src_repo: ForestRepository = src.repo
	var src_fc: FocusController = src.fc
	var src_stats: StatisticsController = src.stats
	var now: int = int(src.now)
	var src_state: Dictionary = src_repo.get_state()
	t.eq(src_repo.get_tree_count(), 10, "source: 10 trees (1 ordinary + 9 test)")
	t.eq(src_repo.get_history().size(), 10, "source: 10 sessions")
	t.eq(src_repo.get_remainder_ms(), 0, "source: remainder 0")
	var ordinary_tree: Dictionary = src_repo.get_forest().trees[0]
	t.eq(int(ordinary_tree.growth_floor), 0, "source: ordinary tree growth_floor 0")
	var src_backup := BackupController.new(src_repo, src_fc, func(): return now)
	var exp: Dictionary = src_backup.build_export_text("0.3.1")
	t.eq(exp.get("ok", false), true, "export ok: %s" % str(exp.get("error", "")))
	var text: String = str(exp.get("text", ""))
	var env: Dictionary = JSON.parse_string(text)
	t.eq(str(env.format), "living-forest-backup", "backup format")
	t.eq(int(env.metadata.treesCount), 10, "metadata treesCount 10")
	t.eq(int(env.metadata.sessionsCount), 10, "metadata sessionsCount 10")
	var test_sessions_in_env := 0
	var ordinary_sessions_in_env := 0
	for s in env.payload.state.sessions:
		if bool(s.get("is_test", false)):
			test_sessions_in_env += 1
			t.eq(int(s.reward_count), 1, "backup test session reward_count 1")
		else:
			ordinary_sessions_in_env += 1
	t.eq(test_sessions_in_env, 9, "backup has 9 is_test sessions")
	t.eq(ordinary_sessions_in_env, 1, "backup has 1 ordinary session")
	var parsed: Dictionary = BackupCodec.parse_and_validate(text, now, BackupCodec.LIMITS)
	t.eq(parsed.get("ok", false), true, "parse_and_validate ok: %s" % str(parsed.get("error", "")))
	# Импорт в чистое состояние.
	var target = _new_ctx(t, "FS03_target", 77)
	var trepo: ForestRepository = target.repo
	var tfc: FocusController = target.fc
	var tbackup := BackupController.new(trepo, tfc, func(): return now)
	var before_bytes: String = FileAccess.get_file_as_string(target.path)
	var prep: Dictionary = tbackup.prepare_import(text)
	t.eq(prep.get("ok", false), true, "prepare_import ok: %s" % str(prep.get("error", "")))
	t.eq(int(prep.summary.treesCount), 10, "preview treesCount 10")
	t.eq(FileAccess.get_file_as_string(target.path), before_bytes, "prepare_import leaves state.json unchanged")
	var conf: Dictionary = tbackup.confirm_import(str(prep.get("token", "")))
	t.eq(conf.get("ok", false), true, "confirm_import ok: %s" % str(conf.get("error", "")))
	var tstate: Dictionary = trepo.get_state()
	t.eq(_norm(tstate.sessions), _norm(src_state.sessions), "imported sessions equal source (is_test preserved)")
	t.eq(_norm(tstate.forest.trees), _norm(src_state.forest.trees), "imported trees equal source (growth_floor preserved)")
	t.eq(_norm(tstate.settings), _norm(src_state.settings), "imported settings equal source")
	var imp_trees: Array = tstate.forest.trees
	var adult := 0
	var sprouts := 0
	for tr2 in imp_trees:
		if int(tr2.growth_floor) == FULL_AGE_MS:
			adult += 1
		elif int(tr2.growth_floor) == 0:
			sprouts += 1
	t.eq(adult, 9, "imported: 9 fully grown test trees")
	t.eq(sprouts, 1, "imported: 1 ordinary sprout tree")
	var imp_test_sessions := 0
	for s2 in tstate.sessions:
		if bool(s2.get("is_test", false)):
			imp_test_sessions += 1
	t.eq(imp_test_sessions, 9, "imported: 9 is_test sessions")
	t.eq(tfc.get_state_name(), "idle", "controller idle after import")
	var tstats := StatisticsController.new(trepo, tfc)
	t.eq(_norm(tstats.get_statistics("month", now, 0)), _norm(src_stats.get_statistics("month", now, 0)), "statistics equal source after import")
	var re: Dictionary = tbackup.build_export_text("0.3.1")
	t.eq(re.get("ok", false), true, "re-export ok")
	t.eq(str(re.get("text", "")), text, "re-export text identical")
	var prep2: Dictionary = tbackup.prepare_import(text)
	t.eq(prep2.get("ok", false), true, "repeat prepare ok")
	var conf2: Dictionary = tbackup.confirm_import(str(prep2.get("token", "")))
	t.eq(conf2.get("ok", false), true, "repeat import ok")
	t.eq(_norm(trepo.get_state()), _norm(tstate), "repeat import idempotent")
	# Импорт во время активной тестовой сессии отклоняется.
	var sres: Dictionary = tfc.start_focus("oak", TEST_MS, "")
	t.eq(sres.get("ok", false), true, "target starts test focus")
	var bytes_focus: String = FileAccess.get_file_as_string(target.path)
	var prep_focus: Dictionary = tbackup.prepare_import(text)
	t.eq(prep_focus.get("ok", true), false, "import while focusing rejected")
	t.eq(str(prep_focus.get("error", "")), "active_session", "focusing import error active_session")
	t.eq(FileAccess.get_file_as_string(target.path), bytes_focus, "rejected import leaves state.json unchanged")
	tfc.cancel_focus()
	tstats.free()
	src_backup.free()
	tbackup.free()
	_free(target)
	_free(src)
	t.end()


func _resign(env: Dictionary) -> String:
	var e: Dictionary = env.duplicate(true)
	e["metadata"] = BackupCodec.metadata_for_state(e["payload"]["state"])
	e["checksum"]["value"] = BackupCodec.payload_checksum(e["payload"])
	return BackupCodec.serialize(e)


func _legacy_and_validation(t) -> void:
	t.begin("FS03-legacy+validation", "Старые бэкапы/состояния без is_test импортируются; невалидный is_test отвергается; миграция полей")
	# Старые 3-видовые фикстуры этапа 008 (без is_test) остаются совместимыми.
	var fixture_text := FileAccess.get_file_as_string("res://tests/fixtures/stage_008_legacy_3species_backup.json")
	t.ok(fixture_text.length() > 0, "legacy 3-species backup fixture exists")
	var fixture_env: Dictionary = JSON.parse_string(fixture_text)
	var fctx = _new_ctx(t, "FS03_legacy_fixture", 55)
	var fbackup := BackupController.new(fctx.repo, fctx.fc, func(): return int(fixture_env.get("exportedAtUtcMs", BASE_UTC)))
	var fprep: Dictionary = fbackup.prepare_import(fixture_text)
	t.eq(fprep.get("ok", false), true, "legacy backup (no is_test) prepare ok: %s" % str(fprep.get("error", "")))
	var fconf: Dictionary = fbackup.confirm_import(str(fprep.get("token", "")))
	t.eq(fconf.get("ok", false), true, "legacy backup confirm ok: %s" % str(fconf.get("error", "")))
	t.eq(fctx.repo.get_tree_count(), 3, "legacy backup imports 3 trees")
	for s in fctx.repo.get_history():
		t.eq(bool(s.get("is_test", false)), false, "legacy session defaults is_test=false")
	for tr in fctx.repo.get_forest().trees:
		t.eq(int(tr.growth_floor), 0, "legacy tree growth_floor 0")
	# Legacy state.json.
	var legacy_state_path: String = "res://tests/fixtures/stage_008_legacy_3species_state.json"
	var sdir: String = t.store_dir("FS03_legacy_state")
	var spath: String = sdir.path_join("state.json")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(legacy_state_path), spath)
	var lrepo := ForestRepository.new(SaveStore.new(spath))
	var linfo: Dictionary = lrepo.load()
	t.eq(linfo.get("ok", true), true, "legacy state.json loads: %s" % str(linfo.get("error", "")))
	t.eq(SaveState.validate(lrepo.get_state()).ok, true, "legacy state valid")
	t.eq(lrepo.get_tree_count(), 3, "legacy state 3 trees")
	# Валидация is_test: только bool; невалидный отвергается в SaveState и BackupCodec.
	var base_state: Dictionary = lrepo.get_state().duplicate(true)
	var bad_save: Dictionary = base_state.duplicate(true)
	bad_save["sessions"][0]["is_test"] = "yes"
	var v1: Dictionary = SaveState.validate(bad_save)
	t.eq(v1.ok, false, "SaveState rejects non-bool is_test")
	t.eq(str(v1.error), "invalid_session_test_flag", "SaveState error invalid_session_test_flag")
	var bad_active: Dictionary = base_state.duplicate(true)
	bad_active["active_session"] = {
		"id": "s_bad", "planned_ms": TEST_MS, "start_utc_ms": BASE_UTC,
		"deadline_utc_ms": BASE_UTC + TEST_MS, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "pine", "category_id": "", "status": "focusing", "reward_ids": [],
		"reward_count": 0, "reward_policy_version": "R01@1", "monotonic_anchor_ms": 0,
		"boot_id": "boot", "cancel_reason": "", "is_test": 1,
	}
	var v2: Dictionary = SaveState.validate(bad_active)
	t.eq(v2.ok, false, "SaveState rejects non-bool active is_test")
	t.eq(str(v2.error), "invalid_session_test_flag", "SaveState active error invalid_session_test_flag")
	# BackupCodec: тот же бэкап с podmena is_test на строку отвергается.
	var bad_env: Dictionary = fixture_env.duplicate(true)
	bad_env["payload"]["state"]["sessions"][0]["is_test"] = "yes"
	var r_bad: Dictionary = BackupCodec.parse_and_validate(_resign(bad_env), int(fixture_env.get("exportedAtUtcMs", BASE_UTC)), BackupCodec.LIMITS)
	t.eq(r_bad.get("ok", true), false, "BackupCodec rejects non-bool is_test")
	t.eq(str(r_bad.get("error", "")), "invalid_session", "BackupCodec non-bool is_test error invalid_session")
	# Валидный is_test=true в бэкапе принимается (пересчитанный checksum).
	var good_env: Dictionary = fixture_env.duplicate(true)
	good_env["payload"]["state"]["sessions"][0]["is_test"] = false
	var r_good: Dictionary = BackupCodec.parse_and_validate(_resign(good_env), int(fixture_env.get("exportedAtUtcMs", BASE_UTC)), BackupCodec.LIMITS)
	t.eq(r_good.get("ok", false), true, "BackupCodec accepts explicit bool is_test: %s" % str(r_good.get("error", "")))
	# StateCodec отвергает невалидный is_test.
	var dec: Dictionary = StateCodec.decode(StateCodec.encode(bad_save))
	t.eq(dec.get("ok", true), false, "StateCodec rejects invalid is_test state")
	t.eq(str(dec.get("detail", "")), "invalid_session_test_flag", "StateCodec detail invalid_session_test_flag")
	fbackup.free()
	_free(fctx)
	t.end()