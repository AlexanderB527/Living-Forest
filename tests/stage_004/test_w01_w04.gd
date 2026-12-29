extends RefCounted
## Приёмочные тесты этапа 004 (W01-W04): Forest & Vegetation, миграция v1→v2, сбой записи.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")

const DAY := 86_400_000
const MIN := 60_000
const SEED := 20261228
const BASE_UTC := 1_800_000_000_000


class FailingStore extends SaveStore:
	var fail: bool = false

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


func run(t) -> void:
	ForestField.clear_cache()
	Undergrowth.clear_cache()
	_w01a(t)
	_w01b(t)
	_w01c(t)
	_w01_seeds(t)
	_w01_repo(t)
	_w02(t)
	_w03(t)
	_w04(t)
	_migration(t)


func _path(t, case_id: String) -> String:
	return t.store_dir(case_id).path_join("state.json")


func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)))


func _validate_placement(t, forest: Dictionary, seed_value: int, label: String) -> void:
	var bounds: Dictionary = forest.bounds
	var margin: float = ForestConfig.BOUNDS_MARGIN_M
	var trees: Array = forest.trees
	var ids := {}
	var xs: Array = []
	var zs: Array = []
	var violations := 0
	for i in range(trees.size()):
		var tr: Dictionary = trees[i]
		if ids.has(str(tr.id)):
			violations += 1
		ids[str(tr.id)] = true
		var tx: float = float(tr.x)
		var tz: float = float(tr.z)
		if tx < float(bounds.min_x) + margin - 0.0001 or tx > float(bounds.max_x) - margin + 0.0001:
			violations += 1
		if tz < float(bounds.min_z) + margin - 0.0001 or tz > float(bounds.max_z) - margin + 0.0001:
			violations += 1
		var surf: Dictionary = ForestField.surface_at(tx, tz, seed_value, 2)
		if ForestField.is_water(tx, tz, seed_value, 2) or ForestField.is_rock(tx, tz, seed_value, 2):
			violations += 1
		if str(surf.kind) != "land":
			violations += 1
		if float(surf.slope) > ForestConfig.MAX_SLOPE + 0.000001:
			violations += 1
		if int(tr.growth_floor) != 0 or int(tr.planted_utc_ms) < 0:
			violations += 1
		for j in range(xs.size()):
			var dx: float = tx - float(xs[j])
			var dz: float = tz - float(zs[j])
			if dx * dx + dz * dz < ForestConfig.MIN_TREE_DISTANCE_M * ForestConfig.MIN_TREE_DISTANCE_M - 0.0001:
				violations += 1
		xs.append(tx)
		zs.append(tz)
	t.eq(violations, 0, "%s placement violations == 0 (trees=%d)" % [label, trees.size()])


func _w01a(t) -> void:
	t.begin("W01a", "1/10/100/500/1000 деревьев: bounds, вода/скалы, дистанции, детерминизм, reload")
	var expected := [
		[1, 1, {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0}],
		[10, 1, {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0}],
		[100, 3, {"min_x": -12.0, "max_x": 12.0, "min_z": -12.0, "max_z": 12.0}],
		[500, 7, {"min_x": -28.0, "max_x": 28.0, "min_z": -28.0, "max_z": 28.0}],
		[1000, 10, {"min_x": -40.0, "max_x": 40.0, "min_z": -40.0, "max_z": 40.0}],
	]
	for row in expected:
		var n: int = int(row[0])
		var ring: int = int(row[1])
		var want_bounds: Dictionary = row[2]
		var forest: Dictionary = ForestState.defaults(SEED)
		var added: Array = TreePlacement.place_trees(forest, n, "pine", BASE_UTC, "acc_w01")
		t.eq(added.size(), n, "W01a N=%d added count" % n)
		t.eq(forest.trees.size(), n, "W01a N=%d trees.size" % n)
		t.eq(ForestState.earned_count(forest), n, "W01a N=%d earned_count derived" % n)
		t.eq(forest.bounds, want_bounds, "W01a N=%d literal bounds ring %d" % [n, ring])
		t.eq(ForestConfig.ring_for_bounds(forest.bounds), ring, "W01a N=%d ring_for_bounds" % n)
		t.eq(ForestConfig.required_ring(n), ring, "W01a N=%d required_ring" % n)
		_validate_placement(t, forest, SEED, "W01a N=%d" % n)
		# Независимый повторный прогон.
		var forest2: Dictionary = ForestState.defaults(SEED)
		TreePlacement.place_trees(forest2, n, "pine", BASE_UTC, "acc_w01")
		t.eq(_norm(forest2.trees), _norm(forest.trees), "W01a N=%d deterministic id/x/z/variation_seed" % n)
		t.eq(forest2.bounds, forest.bounds, "W01a N=%d deterministic bounds" % n)
		# save + reload.
		var store := SaveStore.new(_path(t, "W01a_%d" % n))
		var st: Dictionary = SaveState.empty(SEED)
		st["forest"] = forest
		t.ok(store.save_state(st), "W01a N=%d save_state ok" % n)
		var loaded: Dictionary = store.load_state()
		t.ok(loaded.get("ok", false), "W01a N=%d load_state ok" % n)
		if loaded.get("ok", false):
			t.eq(_norm(loaded.state.forest.trees), _norm(forest.trees), "W01a N=%d trees identical after reload" % n)
			t.eq(loaded.state.forest.bounds, forest.bounds, "W01a N=%d bounds identical after reload" % n)
	t.end()


func _w01b(t) -> void:
	t.begin("W01b", "Рост 10→100→500→1000: старые деревья/координаты/ID неизменны, bounds только растёт")
	var forest: Dictionary = ForestState.defaults(7777)
	t.eq(TreePlacement.place_trees(forest, 10, "pine", BASE_UTC, "g10").size(), 10, "W01b place 10")
	var snap10: Array = forest.trees.duplicate(true)
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(1), "W01b 10 trees ring1")
	t.eq(TreePlacement.place_trees(forest, 90, "oak", BASE_UTC + 1000, "g90").size(), 90, "W01b place +90")
	t.eq(forest.trees.size(), 100, "W01b total 100")
	t.eq(_norm(forest.trees.slice(0, 10)), _norm(snap10), "W01b 10 old trees unchanged at 100")
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(3), "W01b bounds ring3 at 100")
	var snap100: Array = forest.trees.duplicate(true)
	t.eq(TreePlacement.place_trees(forest, 400, "birch", BASE_UTC + 2000, "g400").size(), 400, "W01b place +400")
	t.eq(_norm(forest.trees.slice(0, 100)), _norm(snap100), "W01b 100 old trees unchanged at 500")
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(7), "W01b bounds ring7 at 500")
	var snap500: Array = forest.trees.duplicate(true)
	t.eq(TreePlacement.place_trees(forest, 500, "pine", BASE_UTC + 3000, "g500").size(), 500, "W01b place +500")
	t.eq(forest.trees.size(), 1000, "W01b total 1000")
	t.eq(_norm(forest.trees.slice(0, 500)), _norm(snap500), "W01b 500 old trees unchanged at 1000")
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(10), "W01b bounds ring10 at 1000")
	var ids := {}
	for tr in forest.trees:
		ids[str(tr.id)] = true
	t.eq(ids.size(), 1000, "W01b all 1000 ids unique")
	t.eq(str(forest.trees[0].species), "pine", "W01b first 10 species preserved")
	t.eq(str(forest.trees[100].species), "birch", "W01b tree #101 species birch")
	t.eq(str(forest.trees[500].species), "pine", "W01b tree #501 species pine")
	t.end()


func _w01c(t) -> void:
	t.begin("W01c", "Границы ёмкости 12→13, кольца чанков, невалидные входы")
	t.eq(ForestConfig.required_ring(0), 1, "W01c required_ring(0)=1")
	t.eq(ForestConfig.required_ring(12), 1, "W01c required_ring(12)=1")
	t.eq(ForestConfig.required_ring(13), 2, "W01c required_ring(13)=2")
	for k in [1, 2, 3, 5, 10]:
		t.eq(ForestConfig.capacity(k), 12 * k * k, "W01c capacity(%d)=12k^2" % k)
		var ring_chunks: int = ForestConfig.chunks_in_ring(k).size()
		var expected_ring_chunks: int = 4 * k * k - 4 * (k - 1) * (k - 1)
		t.eq(ring_chunks, expected_ring_chunks, "W01c chunks_in_ring(%d)" % k)
	t.eq(ForestConfig.chunks_in_ring(2).size(), 12, "W01c ring2 = 12 chunks")
	t.eq(ForestConfig.chunks_up_to_ring(2).size(), 16, "W01c 4k^2 chunks in rings 1..2")
	t.eq(ForestConfig.ring_of_chunk(0, 0), 1, "W01c central chunk ring 1")
	t.eq(ForestConfig.ring_of_chunk(1, 0), 2, "W01c (1,0) ring 2")
	var f: Dictionary = ForestState.defaults(99)
	t.eq(TreePlacement.place_trees(f, 12, "oak", BASE_UTC, "cap").size(), 12, "W01c 12 trees placed")
	t.eq(f.bounds, ForestConfig.bounds_for_ring(1), "W01c 12 trees stay ring1")
	var snap12: Array = f.trees.duplicate(true)
	# Старые поля мира на старых координатах до расширения.
	var old_surface := ForestField.surface_at(1.5, -2.0, 99, 2)
	var old_under: Array = Undergrowth.items_for_chunk(99, 2, 0, 0)
	t.eq(TreePlacement.place_trees(f, 1, "oak", BASE_UTC, "cap").size(), 1, "W01c 13th tree placed")
	t.eq(f.bounds, ForestConfig.bounds_for_ring(2), "W01c 13th expands ring to 2")
	t.eq(_norm(f.trees.slice(0, 12)), _norm(snap12), "W01c 12 old trees unchanged after expansion")
	t.eq(ForestField.surface_at(1.5, -2.0, 99, 2), old_surface, "W01c old field surface unchanged after expansion")
	t.eq(Undergrowth.items_for_chunk(99, 2, 0, 0), old_under, "W01c old chunk undergrowth unchanged after expansion")
	# Невалидные входы не мутируют лес.
	var bad: Dictionary = ForestState.defaults(5)
	var bad_bounds: Dictionary = bad.bounds.duplicate(true)
	t.eq(TreePlacement.place_trees(bad, 5, "cactus", BASE_UTC, "x").size(), 0, "W01c invalid species rejected")
	t.eq(TreePlacement.place_trees(bad, -1, "pine", BASE_UTC, "x").size(), 0, "W01c negative count rejected")
	t.eq(TreePlacement.place_trees(bad, 3, "pine", -5, "x").size(), 0, "W01c negative planted time rejected")
	t.eq(TreePlacement.place_rewards(bad, "", "pine", 2, BASE_UTC).size(), 0, "W01c empty session id rejected")
	t.eq(bad.trees.size(), 0, "W01c invalid calls leave trees unchanged")
	t.eq(bad.bounds, bad_bounds, "W01c invalid calls leave bounds unchanged")
	t.eq(TreePlacement.place_rewards(bad, "sid-acc", "pine", 2, BASE_UTC).size(), 2, "W01c place_rewards ok")
	t.eq(TreePlacement.place_rewards(bad, "sid-acc", "pine", 2, BASE_UTC).size(), 0, "W01c duplicate session rejected without mutation")
	t.eq(bad.trees.size(), 2, "W01c duplicate place_rewards leaves trees untouched")
	t.eq(str(bad.trees[0].id), "tree:sid-acc:0", "W01c reward tree id format")
	t.ok(not TreePlacement.is_valid_position(bad, float(bad.trees[0].x), float(bad.trees[0].z), "pine"), "W01c occupied position rejected")
	t.ok(not TreePlacement.is_valid_position(bad, float(bad.trees[0].x) + 0.5, float(bad.trees[0].z), "pine"), "W01c distance < 1.1 rejected")
	t.ok(not TreePlacement.is_valid_position(bad, 999.0, 999.0, "pine"), "W01c out of bounds rejected")
	t.ok(TreePlacement.is_valid_position(ForestState.defaults(SEED), 0.0, 0.0, "pine"), "W01c central meadow spot accepted")
	t.end()


func _w01_seeds(t) -> void:
	t.begin("W01-seeds", "Нет деревьев в воде/скалах на 12 независимых seed (30 деревьев)")
	var total_water_rock := 0
	for s in range(1, 13):
		var seed_value: int = s * 131 + 17
		var forest: Dictionary = ForestState.defaults(seed_value)
		var placed: Array = TreePlacement.place_trees(forest, 30, "birch", BASE_UTC, "seed")
		if placed.size() != 30:
			t.ok(false, "seed %d placed %d != 30" % [seed_value, placed.size()])
		for tr in forest.trees:
			var x: float = float(tr.x)
			var z: float = float(tr.z)
			if ForestField.is_water(x, z, seed_value, 2) or ForestField.is_rock(x, z, seed_value, 2) or str(ForestField.surface_at(x, z, seed_value, 2).kind) != "land":
				total_water_rock += 1
	t.eq(total_water_rock, 0, "no tree in water/rock across 12 seeds")
	t.end()


func _w01_repo(t) -> void:
	t.begin("W01-repo", "Коммит сессии сажает деревья атомарно; сбой записи откатывает деревья и bounds")
	var path: String = _path(t, "W01_repo")
	var store := FailingStore.new(path)
	var repo := ForestRepository.new(store)
	repo.load()
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var c := FocusController.new(clock, repo, null)
	var s1: Dictionary = c.start_focus("oak", 25 * MIN)
	t.ok(s1.get("ok", false), "session start ok")
	store.fail = true
	clock.advance(25 * MIN)
	var failed: Dictionary = c.reconcile()
	t.eq(failed.get("changed", true), false, "failed completion not changed")
	t.eq(c.get_snapshot().tree_count, 0, "rollback: no trees in memory")
	t.eq(c.get_snapshot().forest.bounds, ForestConfig.bounds_for_ring(1), "rollback: bounds still ring1")
	t.eq(c.get_state_name(), "focusing", "rollback: session still focusing")
	store.fail = false
	var done: Dictionary = c.reconcile()
	t.eq(done.get("outcome", ""), "completed", "retry after storage recovers completes")
	var forest: Dictionary = c.get_snapshot().forest
	t.eq(forest.trees.size(), 1, "1 tree after completion")
	t.eq(str(forest.trees[0].species), "oak", "tree species = session species")
	t.eq(str(forest.trees[0].id), "tree:%s:0" % str(c.get_history()[0].id), "tree id deterministic")
	_validate_placement(t, forest, int(forest.seed), "W01-repo 1 tree")
	# Вторая сессия 50 мин → 2 дерева, старые не двигаются.
	var old_tree: Dictionary = forest.trees[0].duplicate(true)
	var s2: Dictionary = c.start_focus("birch", 50 * MIN)
	t.ok(s2.get("ok", false), "second session start ok")
	clock.advance(50 * MIN)
	c.reconcile()
	var forest2: Dictionary = c.get_snapshot().forest
	t.eq(forest2.trees.size(), 3, "3 trees total")
	t.eq(_norm(forest2.trees[0]), _norm(old_tree), "old tree unchanged after second session")
	t.eq(forest2.bounds, ForestConfig.bounds_for_ring(1), "3 trees still ring1")
	c.free()
	# Reload: bounds и деревья те же.
	var c2 := FocusController.new(TestClock.new(), ForestRepository.new(SaveStore.new(path)), null)
	t.eq(_norm(c2.get_snapshot().forest.trees), _norm(forest2.trees), "trees identical after reload")
	t.eq(c2.get_snapshot().forest.bounds, forest2.bounds, "bounds identical after reload")
	c2.free()
	t.end()


func _w02(t) -> void:
	t.begin("W02", "Все 9 видов доступны сразу, выбор сохраняется, вид/вариация/координаты стабильны")
	var species_list := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
	t.eq(FocusSession.SPECIES, species_list, "species list available from start")
	for sp in species_list:
		var path: String = _path(t, "W02_" + sp)
		var clock = TestClock.new()
		clock.wall_ms = BASE_UTC
		clock.mono_value = 0
		var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
		var start: Dictionary = c.start_focus(sp, 50 * MIN)
		t.ok(start.get("ok", false), "W02 %s start ok" % sp)
		clock.advance(50 * MIN)
		var rec: Dictionary = c.reconcile()
		t.eq(rec.get("outcome", ""), "completed", "W02 %s completed" % sp)
		t.eq(str(c.get_settings().get("selected_species", "")), sp, "W02 %s selected_species saved" % sp)
		var history: Array = c.get_history()
		t.eq(history.size(), 1, "W02 %s one session" % sp)
		var sid: String = str(history[0].id)
		t.eq(str(history[0].species), sp, "W02 %s session species" % sp)
		var snap: Dictionary = c.get_snapshot()
		t.eq(snap.tree_count, 2, "W02 %s 50m -> 2 trees" % sp)
		var variations := {}
		for tr in snap.forest.trees:
			t.eq(str(tr.species), sp, "W02 %s tree species" % sp)
			t.eq(str(tr.reward_session_id), sid, "W02 %s tree links session" % sp)
			t.eq(str(tr.id), "tree:%s:%d" % [sid, int(tr.ordinal)], "W02 %s tree id ordinal" % sp)
			var expected_var: int = ForestHash.hash_ints([int(snap.forest.seed), ForestHash.hash_string(sid), int(tr.ordinal), 77]) & 0x7FFFFFFF
			t.eq(int(tr.variation_seed), expected_var, "W02 %s variation deterministic" % sp)
			variations[int(tr.variation_seed)] = true
		t.eq(variations.size(), 2, "W02 %s variations differ between trees" % sp)
		var trees_before: String = _norm(snap.forest.trees)
		c.free()
		var c2 := FocusController.new(TestClock.new(), ForestRepository.new(SaveStore.new(path)), null)
		t.eq(_norm(c2.get_snapshot().forest.trees), trees_before, "W02 %s trees/variations/coords identical after reload" % sp)
		t.eq(str(c2.get_settings().get("selected_species", "")), sp, "W02 %s selected_species persisted" % sp)
		t.eq(str(c2.get_history()[0].species), sp, "W02 %s session species persisted" % sp)
		c2.free()
	# update_settings меняет выбор вида для следующего быстрого старта.
	var path_sel: String = _path(t, "W02_select")
	var csel := FocusController.new(TestClock.new(), ForestRepository.new(SaveStore.new(path_sel)), null)
	var upd: Dictionary = csel.update_settings({"selected_species": "oak"})
	t.ok(upd.get("ok", false), "W02 update_settings selected_species ok")
	var auto_start: Dictionary = csel.start_focus("", 25 * MIN)
	t.ok(auto_start.get("ok", false), "W02 start_focus('') uses selected species")
	t.eq(str(auto_start.session.species), "oak", "W02 default start uses selected oak")
	var bad_sp: Dictionary = csel.update_settings({"selected_species": "cactus"})
	t.eq(bad_sp.get("ok", true), false, "W02 invalid species rejected in settings")
	t.eq(str(csel.get_settings().selected_species), "oak", "W02 settings unchanged after invalid species")
	csel.free()
	t.note("Визуальная различимость 9 силуэтов (V01/W02) — зона визуальных скриншотов, в headless не проверяется")
	t.end()


func _w03(t) -> void:
	t.begin("W03", "Рост 0/1/7/30 дней, откат часов, монотонность, touch_growth, сбой записи")
	# Чистые функции ForestGrowth.
	var T: int = BASE_UTC
	for row in [[0, 0.0, 0], [DAY, 1.0 / 7.0, 1], [7 * DAY, 1.0, 3], [30 * DAY, 1.0, 3]]:
		var age_arg: int = int(row[0])
		var want_growth: float = float(row[1])
		var want_stage: int = int(row[2])
		t.eq(ForestGrowth.age_ms(T, T + age_arg, 0), age_arg, "W03 age_ms at %d days" % (age_arg / DAY))
		t.ok(absf(ForestGrowth.growth_value(age_arg) - want_growth) < 0.000001, "W03 growth_value at %d days" % (age_arg / DAY))
		t.eq(ForestGrowth.stage(age_arg), want_stage, "W03 stage at %d days" % (age_arg / DAY))
	var scale0: float = ForestGrowth.visual_scale(0, "pine")
	var scale1: float = ForestGrowth.visual_scale(DAY, "pine")
	var scale7: float = ForestGrowth.visual_scale(7 * DAY, "pine")
	t.ok(scale0 < scale1 and scale1 < scale7, "W03 visual scale monotonic")
	# Реальное дерево после сессии.
	var path: String = _path(t, "W03")
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	c.start_focus("pine", 25 * MIN)
	clock.advance(25 * MIN)
	c.reconcile()
	var repo: ForestRepository = c.repository
	var planted: int = BASE_UTC + 25 * MIN
	var forest0: Dictionary = repo.get_forest()
	t.eq(forest0.trees.size(), 1, "W03 one tree")
	t.eq(int(forest0.trees[0].planted_utc_ms), planted, "W03 planted_utc_ms = deadline")
	t.eq(int(forest0.trees[0].growth_floor), 0, "W03 growth_floor 0 at planting")
	var history0: Array = repo.get_history()
	var remainder0: int = repo.get_remainder_ms()
	var identity0: String = _norm([forest0.trees[0].id, forest0.trees[0].x, forest0.trees[0].z, forest0.trees[0].variation_seed])
	var r0: Dictionary = repo.touch_growth(planted)
	t.ok(r0.get("ok", false) and not r0.get("changed", true), "W03 touch at T no change")
	var r1: Dictionary = repo.touch_growth(planted + DAY)
	t.ok(r1.get("ok", false) and bool(r1.get("changed", false)), "W03 touch at T+1d updates floor")
	t.eq(int(repo.get_forest().trees[0].growth_floor), DAY, "W03 floor=1d")
	t.eq(ForestGrowth.stage(int(repo.get_forest().trees[0].growth_floor)), 1, "W03 stage sapling at 1d")
	var r1b: Dictionary = repo.touch_growth(planted + DAY)
	t.eq(r1b.get("changed", true), false, "W03 repeat touch idempotent changed=false")
	t.eq(int(r1b.get("updated", -1)), 0, "W03 repeat touch updated=0")
	# Пропуск сразу до 7 дней.
	var r7: Dictionary = repo.touch_growth(planted + 7 * DAY)
	t.ok(r7.get("ok", false) and bool(r7.get("changed", false)), "W03 touch at T+7d updates")
	t.eq(int(repo.get_forest().trees[0].growth_floor), 7 * DAY, "W03 floor=7d")
	t.eq(ForestGrowth.growth_value(7 * DAY), 1.0, "W03 growth 1.0 at 7d")
	# Перевод часов назад: рост не уменьшается.
	var back: Dictionary = repo.touch_growth(planted - DAY)
	t.eq(back.get("changed", true), false, "W03 clock rollback does not change floor")
	t.eq(int(repo.get_forest().trees[0].growth_floor), 7 * DAY, "W03 floor holds 7d after rollback")
	var age_back: int = ForestGrowth.age_ms(planted, planted - DAY, int(repo.get_forest().trees[0].growth_floor))
	t.eq(age_back, 7 * DAY, "W03 age not reduced on clock rollback")
	t.eq(ForestGrowth.stage(age_back), 3, "W03 stage not reduced")
	t.eq(ForestGrowth.visual_scale(age_back, "pine"), scale7, "W03 scale not reduced")
	# Пропуск 30 дней → сразу взрослое, затем откат держит 30 дней.
	repo.touch_growth(planted + 30 * DAY)
	t.eq(int(repo.get_forest().trees[0].growth_floor), 30 * DAY, "W03 floor 30d after long skip")
	repo.touch_growth(planted + DAY)
	t.eq(int(repo.get_forest().trees[0].growth_floor), 30 * DAY, "W03 floor holds 30d after rollback")
	var forest_after: Dictionary = repo.get_forest()
	t.eq(forest_after.trees.size(), 1, "W03 tree does not disappear")
	t.eq(_norm([forest_after.trees[0].id, forest_after.trees[0].x, forest_after.trees[0].z, forest_after.trees[0].variation_seed]), identity0, "W03 tree identity/coords unchanged")
	t.eq(_norm(repo.get_history()), _norm(history0), "W03 history unchanged by growth")
	t.eq(repo.get_remainder_ms(), remainder0, "W03 remainder unchanged by growth")
	c.free()
	# Персистентность floor.
	var repo2 := ForestRepository.new(SaveStore.new(path))
	repo2.load()
	t.eq(int(repo2.get_forest().trees[0].growth_floor), 30 * DAY, "W03 growth_floor persisted after reload")
	# Сбой записи при touch_growth.
	var fail_store := FailingStore.new(path)
	var repo_f := ForestRepository.new(fail_store)
	repo_f.load()
	fail_store.fail = true
	var failed: Dictionary = repo_f.touch_growth(planted + 60 * DAY)
	t.eq(failed.get("ok", true), false, "W03 touch fails on write error")
	t.eq(failed.get("error", ""), "persist_failed", "W03 touch error persist_failed")
	t.eq(int(repo_f.get_forest().trees[0].growth_floor), 30 * DAY, "W03 memory floor unchanged on failed write")
	fail_store.fail = false
	var repo_disk := ForestRepository.new(SaveStore.new(path))
	repo_disk.load()
	t.eq(int(repo_disk.get_forest().trees[0].growth_floor), 30 * DAY, "W03 disk floor unchanged on failed write")
	var ok_after: Dictionary = repo_f.touch_growth(planted + 60 * DAY)
	t.ok(ok_after.get("ok", false) and bool(ok_after.get("changed", false)), "W03 touch succeeds after storage recovers")
	t.end()


func _w04(t) -> void:
	t.begin("W04", "Подлесок: детерминизм, виды/биомы, лимиты, не награда и не влияет на лес")
	var configs := [[1, 1], [10, 1], [100, 3], [500, 7], [1000, 10]]
	var caps: Dictionary = Undergrowth.CAPS
	var valid_biomes := ["meadow", "forest", "shore", "rocky", "hill"]
	for cfg in configs:
		var n: int = int(cfg[0])
		var ring: int = int(cfg[1])
		var forest: Dictionary = ForestState.defaults(SEED)
		t.eq(TreePlacement.place_trees(forest, n, "pine", BASE_UTC, "w04").size(), n, "W04 N=%d placed" % n)
		t.eq(ForestConfig.ring_for_bounds(forest.bounds), ring, "W04 N=%d ring" % n)
		var forest_snapshot: String = _norm(forest.trees)
		var remainder_before: int = int(forest.reward_remainder_ms)
		var chunks: Array = ForestConfig.chunks_up_to_ring(ring)
		t.eq(chunks.size(), 4 * ring * ring, "W04 N=%d revealed chunks 4k^2" % n)
		var revealed := {}
		for ch in chunks:
			revealed[ch] = true
		var total_items := 0
		var biome_violations := 0
		for ch in chunks:
			var cx: int = ch.x
			var cz: int = ch.y
			var items: Array = Undergrowth.items_for_chunk(SEED, 2, cx, cz)
			if items.is_empty():
				t.ok(false, "W04 N=%d chunk %d,%d empty" % [n, cx, cz])
			if items.size() > Undergrowth.MAX_ITEMS_PER_CHUNK:
				t.ok(false, "W04 N=%d chunk %d,%d items>14" % [n, cx, cz])
			total_items += items.size()
			var counts := {}
			for item in items:
				var kind: String = str(item.get("kind", ""))
				if not caps.has(kind):
					biome_violations += 1
				counts[kind] = int(counts.get(kind, 0)) + 1
				if int(counts[kind]) > int(caps.get(kind, 0)):
					biome_violations += 1
				for key in ["kind", "x", "z", "rotation", "scale", "variation"]:
					if not item.has(key):
						biome_violations += 1
				var ix: float = float(item.x)
				var iz: float = float(item.z)
				if ix < float(cx) * 4.0 or ix >= float(cx + 1) * 4.0 or iz < float(cz) * 4.0 or iz >= float(cz + 1) * 4.0:
					biome_violations += 1
				var nature: Dictionary = ForestField.nature_at(ix, iz, SEED, 2)
				if not valid_biomes.has(str(nature.biome)) or str(nature.kind) == "water" or str(nature.kind) == "rock":
					biome_violations += 1
				if kind == "reed" and str(nature.kind) != "shore":
					biome_violations += 1
				elif kind == "flower" and not (str(nature.kind) == "land" and str(nature.biome) == "meadow"):
					biome_violations += 1
				elif (kind == "fern" or kind == "mushroom") and not (str(nature.kind) == "land" and str(nature.biome) == "forest"):
					biome_violations += 1
		t.eq(biome_violations, 0, "W04 N=%d undergrowth kinds/biomes/limits violations == 0" % n)
		t.ok(total_items > 0, "W04 N=%d total undergrowth > 0" % n)
		t.ok(total_items <= Undergrowth.MAX_ITEMS_PER_CHUNK * chunks.size(), "W04 N=%d instance budget" % n)
		# Подлесок не награда и не меняет лес.
		t.eq(_norm(forest.trees), forest_snapshot, "W04 N=%d undergrowth does not touch trees" % n)
		t.eq(ForestState.earned_count(forest), n, "W04 N=%d earned_count unchanged" % n)
		t.eq(int(forest.reward_remainder_ms), remainder_before, "W04 N=%d remainder unchanged" % n)
		# Детерминизм после сброса кэша.
		var sample: Vector2i = chunks[chunks.size() / 2]
		var first: Array = Undergrowth.items_for_chunk(SEED, 2, sample.x, sample.y)
		Undergrowth.clear_cache()
		var second: Array = Undergrowth.items_for_chunk(SEED, 2, sample.x, sample.y)
		t.eq(second, first, "W04 N=%d deterministic after cache clear" % n)
		# Нераскрытое кольцо k+1 не входит в раскрытые чанки.
		var outer: Array = ForestConfig.chunks_in_ring(ring + 1)
		t.ok(outer.size() > 0 and not revealed.has(outer[0]), "W04 N=%d outer ring k+1 not revealed" % n)
		t.eq(ForestConfig.ring_of_chunk(outer[0].x, outer[0].y), ring + 1, "W04 N=%d outer chunk ring k+1" % n)
		t.ok(Undergrowth.items_for_chunk(SEED, 2, outer[0].x, outer[0].y).size() > 0, "W04 N=%d generator for outer chunk is deterministic/pure but not in revealed set" % n)
	# Reload не меняет подлесок (генерируется от seed/version).
	var f_reload: Dictionary = ForestState.defaults(SEED)
	TreePlacement.place_trees(f_reload, 100, "pine", BASE_UTC, "w04_reload")
	var store := SaveStore.new(_path(t, "W04_reload"))
	var st: Dictionary = SaveState.empty(SEED)
	st["forest"] = f_reload
	t.ok(store.save_state(st), "W04 reload state saved")
	var loaded: Dictionary = store.load_state()
	if loaded.get("ok", false):
		Undergrowth.clear_cache()
		t.eq(Undergrowth.items_for_chunk(int(loaded.state.forest.seed), int(loaded.state.forest.generator_version), -1, -1), Undergrowth.items_for_chunk(SEED, 2, -1, -1), "W04 undergrowth identical after reload")
	t.end()


func _migration(t) -> void:
	t.begin("W01-migration", "Миграция generator_version 1→2 сохраняет старые деревья/координаты, future версия отвергается")
	var legacy_tree := {
		"id": "tree:legacy:0", "reward_session_id": "legacy", "ordinal": 0, "species": "oak",
		"x": 9.5, "z": 12.0, "variation_seed": 777001, "planted_utc_ms": 1_001_500_000, "growth_floor": 3 * DAY,
	}
	var legacy_session := {
		"id": "legacy", "planned_ms": 25 * MIN, "start_utc_ms": 1_000_000_000, "deadline_utc_ms": 1_001_500_000,
		"end_utc_ms": 1_001_500_000, "zone_id": "UTC", "species": "oak", "category_id": "", "status": "completed",
		"reward_ids": ["tree:legacy:0"], "reward_count": 1, "reward_policy_version": "R01@1", "monotonic_anchor_ms": 0,
		"boot_id": "boot-legacy", "cancel_reason": "",
	}
	var path: String = _path(t, "migration_v1")
	var legacy: Dictionary = SaveState.empty(4242)
	legacy["forest"] = {"seed": 4242, "generator_version": 1, "bounds": ForestConfig.bounds_for_ring(3), "reward_remainder_ms": 300_000, "trees": [legacy_tree]}
	legacy["sessions"] = [legacy_session]
	var store := SaveStore.new(path)
	t.ok(store.save_state(legacy), "legacy v1 state saved")
	var repo := ForestRepository.new(SaveStore.new(path))
	var info: Dictionary = repo.load()
	t.ok(info.get("ok", false), "legacy v1 state loads")
	var forest: Dictionary = repo.get_forest()
	t.eq(int(forest.generator_version), 2, "generator_version migrated 1→2")
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(3), "bounds ring3 covers legacy tree at z=12")
	t.eq(repo.get_tree_count(), 1, "legacy tree count preserved")
	var tr0: Dictionary = forest.trees[0]
	t.eq(str(tr0.id), "tree:legacy:0", "legacy id unchanged")
	t.eq(float(tr0.x), 9.5, "legacy x unchanged")
	t.eq(float(tr0.z), 12.0, "legacy z unchanged")
	t.eq(str(tr0.species), "oak", "legacy species unchanged")
	t.eq(int(tr0.variation_seed), 777001, "legacy variation_seed unchanged")
	t.eq(int(tr0.planted_utc_ms), 1_001_500_000, "legacy planted unchanged")
	t.eq(int(tr0.growth_floor), 3 * DAY, "legacy growth_floor preserved")
	t.eq(str(repo.get_session("legacy").status), "completed", "legacy session intact")
	t.eq(repo.get_remainder_ms(), 300_000, "legacy remainder intact")
	var raw: Dictionary = SaveStore.new(path).load_state()
	t.eq(int(raw.state.forest.generator_version), 2, "migration persisted on disk")
	# После миграции новые деревья добавляются, старое не двигается.
	t.eq(TreePlacement.place_trees(forest, 2, "pine", BASE_UTC, "post").size(), 2, "new trees placed after migration")
	t.eq(_norm(forest.trees[0]), _norm(tr0), "legacy tree not moved by new placement")
	t.ok(ForestConfig.ring_for_bounds(forest.bounds) >= 3, "bounds ring does not shrink after migration")
	# Будущая версия отвергается.
	var future: Dictionary = SaveState.empty(1)
	future["forest"]["generator_version"] = 99
	t.ok(not SaveState.validate(future).ok, "future generator_version rejected by SaveState.validate")
	t.ok(not SaveStore.new(_path(t, "migration_future")).save_state(future), "future generator_version not saved")
	# v2 bounds не по правилу кольца отвергается.
	var bad_bounds: Dictionary = SaveState.empty(1)
	bad_bounds["forest"]["bounds"] = {"min_x": -5.0, "max_x": 5.0, "min_z": -4.0, "max_z": 4.0}
	t.ok(not SaveState.validate(bad_bounds).ok, "non-ring bounds rejected for v2")
	t.end()
