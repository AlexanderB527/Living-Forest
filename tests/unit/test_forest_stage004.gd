extends RefCounted
## Этап 004: ForestConfig/Hash/Field/Growth, TreePlacement, Undergrowth, W01-W04, миграция v1→v2.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const MIN := 60_000
const DAY := 86_400_000
const BASE_UTC := 1_700_000_000_000
const SEED := 12345


class FailingStore extends SaveStore:
	var fail: bool = false

	func _init(path: String) -> void:
		super(path)

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


static func _state_file(t, name: String) -> String:
	var dir: String = t.unique_dir(name)
	t.remove_dir_recursive(dir)
	return dir + "/state.json"


static func _repo_for(path: String, store = null) -> ForestRepository:
	var s = store if store != null else SaveStore.new(path)
	var repo := ForestRepository.new(s)
	repo.load()
	return repo


static func run(t) -> void:
	run_hash_config_growth_field(t)
	run_w01(t)
	run_w01_repo_integration(t)
	run_w02(t)
	run_w03(t)
	run_w04(t)
	run_migration(t)


static func run_hash_config_growth_field(t) -> void:
	t.begin("forest/hash stability vectors")
	t.eq(ForestHash.hash_ints([1, 2, 3]), 1044708531, "hash_ints vector [1,2,3]")
	t.eq(ForestHash.hash_ints([12345, 2, 0, 0, 77]), 1153961087, "hash_ints vector seed/ordinal")
	t.eq(ForestHash.hash_ints([-1, 1700000000000, 42], 7), 2024452761, "hash_ints vector negative/salt")
	t.eq(ForestHash.hash_string("tree:sid:0"), 655603578, "hash_string vector")
	t.eq(ForestHash.hash_ints5(12345, 2, -3, 4, 21), 726933007, "hash_ints5 vector")
	t.eq(ForestHash.hash_ints([1, 2, 3]), ForestHash.hash_ints([1, 2, 3]), "hash deterministic")
	t.check(ForestHash.hash_ints([1, 2, 3]) >= 0, "hash non-negative")
	t.check(ForestHash.hash_ints([1, 2, 4]) != ForestHash.hash_ints([1, 2, 3]), "hash changes with input")
	var rng_a: RandomNumberGenerator = ForestHash.rng_for([1, 2, 3])
	var rng_b: RandomNumberGenerator = ForestHash.rng_for([1, 2, 3])
	t.check(absf(rng_a.randf() - 0.24081175029278) < 0.0000001, "rng_for seed stable")
	rng_b.randf()
	t.eq(rng_b.randi_range(0, 100), 22, "rng_for sequence stable")

	t.begin("forest/config rings and capacity")
	t.eq(ForestConfig.CHUNK_SIZE_M, 4.0, "chunk 4m")
	t.eq(ForestConfig.CELL_SIZE_M, 0.5, "cell 0.5m")
	t.eq(ForestConfig.TREES_PER_CHUNK, 3, "3 trees per chunk")
	t.eq(ForestConfig.GENERATOR_VERSION, 2, "generator version 2")
	t.eq(ForestConfig.ring_of_chunk(0, 0), 1, "chunk 0,0 ring 1")
	t.eq(ForestConfig.ring_of_chunk(-1, -1), 1, "chunk -1,-1 ring 1")
	t.eq(ForestConfig.ring_of_chunk(1, 0), 2, "chunk 1,0 ring 2")
	t.eq(ForestConfig.ring_of_chunk(-2, 1), 2, "chunk -2,1 ring 2")
	t.eq(ForestConfig.capacity(1), 12, "capacity ring1")
	t.eq(ForestConfig.capacity(2), 48, "capacity ring2")
	t.eq(ForestConfig.capacity(10), 1200, "capacity ring10")
	t.eq(ForestConfig.required_ring(0), 1, "required_ring(0)=1")
	t.eq(ForestConfig.required_ring(1), 1, "1 tree ring1")
	t.eq(ForestConfig.required_ring(12), 1, "12 trees ring1")
	t.eq(ForestConfig.required_ring(13), 2, "13 trees ring2")
	t.eq(ForestConfig.required_ring(48), 2, "48 trees ring2")
	t.eq(ForestConfig.required_ring(100), 3, "100 trees ring3")
	t.eq(ForestConfig.required_ring(500), 7, "500 trees ring7")
	t.eq(ForestConfig.required_ring(1000), 10, "1000 trees ring10")
	t.eq(ForestConfig.bounds_for_ring(1), {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0}, "bounds ring1 8x8")
	t.eq(ForestConfig.bounds_for_ring(3), {"min_x": -12.0, "max_x": 12.0, "min_z": -12.0, "max_z": 12.0}, "bounds ring3 24x24")
	t.eq(ForestConfig.bounds_for_ring(10), {"min_x": -40.0, "max_x": 40.0, "min_z": -40.0, "max_z": 40.0}, "bounds ring10 80x80")
	t.eq(ForestConfig.ring_for_bounds(ForestConfig.bounds_for_ring(7)), 7, "ring_for_bounds roundtrip")
	t.eq(ForestConfig.ring_for_bounds({"min_x": -5.0, "max_x": 5.0, "min_z": -4.0, "max_z": 4.0}), 0, "non-ring bounds -> 0")
	t.eq(ForestConfig.chunks_in_ring(1).size(), 4, "ring1 has 4 chunks")
	t.eq(ForestConfig.chunks_in_ring(2).size(), 12, "ring2 adds 12 chunks (16-4)")
	t.eq(ForestConfig.chunks_in_ring(3).size(), 20, "ring3 adds 20 chunks (36-16)")
	t.eq(ForestConfig.chunks_up_to_ring(2).size(), 16, "rings <=2 total 16 chunks (4k^2)")
	t.eq(ForestConfig.chunks_up_to_ring(3).size(), 36, "rings <=3 total 36 chunks")
	t.check(ForestConfig.chunks_in_ring(2).has(Vector2i(1, 0)), "ring2 contains chunk (1,0)")
	t.check(not ForestConfig.chunks_in_ring(2).has(Vector2i(0, 0)), "ring2 excludes inner chunks")

	t.begin("forest/growth W03 formulas")
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC), 0, "age at T = 0")
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC + DAY), DAY, "age at T+1d")
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC + 7 * DAY), 7 * DAY, "age at T+7d")
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC + 30 * DAY), 30 * DAY, "age at T+30d")
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC - DAY), 0, "negative delta clamps to 0")
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC - DAY, 7 * DAY), 7 * DAY, "floor clamps age on clock rollback")
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC + 2 * DAY, 7 * DAY), 7 * DAY, "floor holds max age")
	t.eq(ForestGrowth.growth_value(0), 0.0, "growth value at 0")
	t.check(absf(ForestGrowth.growth_value(DAY) - 1.0 / 7.0) < 0.000001, "growth value 1d = 1/7")
	t.eq(ForestGrowth.growth_value(7 * DAY), 1.0, "growth value 7d = 1.0")
	t.eq(ForestGrowth.growth_value(30 * DAY), 1.0, "growth value 30d clamped 1.0")
	t.eq(ForestGrowth.growth_value(-5), 0.0, "negative age value 0")
	t.eq(ForestGrowth.stage(0), 0, "stage 0d sprout")
	t.eq(ForestGrowth.stage(DAY), 1, "stage 1d sapling")
	t.eq(ForestGrowth.stage(3 * DAY), 2, "stage 3d young")
	t.eq(ForestGrowth.stage(5 * DAY), 3, "stage 5d adult")
	t.eq(ForestGrowth.stage(7 * DAY), 3, "stage 7d adult")
	t.eq(ForestGrowth.stage(30 * DAY), 3, "stage 30d adult")
	t.eq(ForestGrowth.stage(DAY / 2 - 1), 0, "stage just before 0.5d sprout")
	t.eq(ForestGrowth.stage(DAY / 2), 1, "stage at 0.5d sapling")
	t.eq(ForestGrowth.updated_floor_ms(BASE_UTC, BASE_UTC + 7 * DAY, 0), 7 * DAY, "updated floor grows")
	t.eq(ForestGrowth.updated_floor_ms(BASE_UTC, BASE_UTC + 2 * DAY, 7 * DAY), 7 * DAY, "updated floor never decreases")
	t.eq(ForestGrowth.updated_floor_ms(BASE_UTC, BASE_UTC - DAY, 0), 0, "updated floor stays >= 0")
	var scale0: float = ForestGrowth.visual_scale(0, "pine")
	var scale1: float = ForestGrowth.visual_scale(DAY, "pine")
	var scale7: float = ForestGrowth.visual_scale(7 * DAY, "pine")
	var scale30: float = ForestGrowth.visual_scale(30 * DAY, "pine")
	t.check(scale0 < scale1 and scale1 < scale7, "visual scale monotonic")
	t.eq(scale7, scale30, "visual scale clamps at 7d")
	t.check(absf(scale0 - 0.50) < 0.0001, "sprout base scale 0.50")
	t.check(ForestGrowth.visual_scale(7 * DAY, "oak") > ForestGrowth.visual_scale(7 * DAY, "pine"), "oak scale > pine")
	t.check(ForestGrowth.visual_scale(7 * DAY, "birch") < ForestGrowth.visual_scale(7 * DAY, "pine"), "birch scale < pine")

	t.begin("forest/field deterministic and seamless")
	t.check(absf(ForestField.height_at(1.5, -2.0, SEED, 2) - 0.06720683187257) < 0.000000001, "height vector stable")
	t.eq(ForestField.height_at(1.5, -2.0, SEED, 2), ForestField.height_at(1.5, -2.0, SEED, 2), "height deterministic")
	var surf_a: Dictionary = ForestField.surface_at(10.5, 5.5, SEED, 2)
	t.eq(surf_a.kind, "land", "sample point land")
	t.eq(surf_a.biome, "forest", "sample point forest")
	t.eq(surf_a, ForestField.surface_at(10.5, 5.5, SEED, 2), "surface deterministic")
	for key in ["height", "kind", "biome", "slope"]:
		t.check(surf_a.has(key), "surface has %s" % key)
	t.check(not ForestField.is_water(10.5, 5.5, SEED, 2), "sample not water")
	t.check(not ForestField.is_rock(10.5, 5.5, SEED, 2), "sample not rock")
	# Бесшовность: непрерывность высоты на границах чанков (x=4k и z=4k).
	for k in range(-4, 5):
		var bx: float = 4.0 * float(k)
		var bz: float = 4.0 * float(k)
		for s in range(-2, 3):
			var coord: float = float(s) * 1.37 + 0.11
			var hl: float = ForestField.height_at(bx - 0.001, coord, SEED, 2)
			var hr: float = ForestField.height_at(bx + 0.001, coord, SEED, 2)
			t.check(absf(hl - hr) < 0.02, "height continuous across x chunk border k=%d s=%d" % [k, s])
			var hd: float = ForestField.height_at(coord, bz - 0.001, SEED, 2)
			var hu: float = ForestField.height_at(coord, bz + 0.001, SEED, 2)
			t.check(absf(hd - hu) < 0.02, "height continuous across z chunk border k=%d s=%d" % [k, s])
			t.eq(ForestField.surface_at(bx, coord, SEED, 2).kind, ForestField.surface_at(bx, coord, SEED, 2).kind, "surface kind well-defined at border")

	t.begin("forest/field central meadow no water/rocks")
	for ix in range(-10, 11):
		for iz in range(-10, 11):
			var mx: float = float(ix) * 0.25
			var mz: float = float(iz) * 0.25
			if max(absf(mx), absf(mz)) > 2.5:
				continue
			var mh: float = ForestField.height_at(mx, mz, SEED, 2)
			t.check(mh >= 0.0 and mh <= 0.150001, "meadow height 0..0.15 at %.2f,%.2f" % [mx, mz])
			t.check(not ForestField.is_water(mx, mz, SEED, 2), "no water in meadow")
	for ix in range(-6, 7):
		for iz in range(-6, 7):
			var cx0: float = float(ix) * 0.25
			var cz0: float = float(iz) * 0.25
			if max(absf(cx0), absf(cz0)) <= 1.5:
				t.check(not ForestField.is_rock(cx0, cz0, SEED, 2), "no rocks in central 1.5 square")

	t.begin("forest/field water/rock/biome invariants over seeds")
	var valid_kinds := ["land", "water", "shore", "rock"]
	var valid_biomes := ["meadow", "forest", "shore", "rocky", "hill"]
	var water_found := 0
	var rock_found := 0
	for seed_i in range(1, 6):
		for ix in range(-24, 25):
			for iz in range(-24, 25):
				if (ix + iz) % 2 != 0:
					continue
				var px: float = float(ix) * 1.0 + 0.37
				var pz: float = float(iz) * 1.0 + 0.21
				var s: Dictionary = ForestField.surface_at(px, pz, seed_i * 101, 2)
				t.check(valid_kinds.has(s.kind), "valid surface kind")
				t.check(valid_biomes.has(s.biome), "valid biome")
				t.check(is_finite(float(s.slope)) and float(s.slope) >= 0.0, "finite non-negative slope")
				if s.kind == "water":
					water_found += 1
					t.check(float(s.height) < ForestConfig.WATER_LEVEL, "water height < WATER_LEVEL")
					t.check(ForestField.is_water(px, pz, seed_i * 101, 2), "water matches is_water")
					t.check(not ForestField.is_rock(px, pz, seed_i * 101, 2), "no rock on water")
				elif s.kind == "rock":
					rock_found += 1
					t.check(ForestField.is_rock(px, pz, seed_i * 101, 2), "rock matches is_rock")
					t.check(not ForestField.is_water(px, pz, seed_i * 101, 2), "rock not on water")
					t.check(not (absf(px) <= 1.5 and absf(pz) <= 1.5), "no rock in central square")
	t.check(water_found > 0, "water exists in generated world samples")
	t.check(rock_found > 0, "rocks exist in generated world samples")

	t.begin("forest/field deterministic start pond in ring1 corner for any seed")
	for seed_p in [0, 1, 6, 42, 99, 777, 4242, 12345]:
		var pond_cells := 0
		for ix in range(16):
			for iz in range(16):
				var px: float = -4.0 + (float(ix) + 0.5) * 0.5
				var pz: float = -4.0 + (float(iz) + 0.5) * 0.5
				if max(absf(px), absf(pz)) <= 3.0:
					continue
				if ForestField.is_water(px, pz, seed_p, 2):
					pond_cells += 1
		t.check(pond_cells >= 3 and pond_cells <= 5, "seed %d ring1 pond has 3..5 water cells (got %d)" % [seed_p, pond_cells])
		t.check(not ForestField.is_water(0.0, 0.0, seed_p, 2), "seed %d pond not in central meadow" % seed_p)
		var f_pond: Dictionary = ForestState.defaults(seed_p)
		t.eq(TreePlacement.place_trees(f_pond, 12, "pine", BASE_UTC, "pond").size(), 12, "seed %d 12 trees still fit ring1 with pond" % seed_p)
		for tr in f_pond.trees:
			t.check(not ForestField.is_water(float(tr.x), float(tr.z), seed_p, 2), "seed %d tree avoids pond" % seed_p)
		t.check(float(ForestField.height_at(3.25, 3.25, seed_p, 2)) < ForestField.WATER_LEVEL or not ForestField.is_water(3.25, 3.25, seed_p, 2), "seed %d pond cell water height below level" % seed_p)

	t.begin("forest/field land fraction >=55% per ring, no all-water chunk")
	for seed_i in [SEED, 1, 777]:
		for ring in [1, 2, 3]:
			var bounds: Dictionary = ForestConfig.bounds_for_ring(ring)
			var step: float = 1.0
			var total := 0
			var water := 0
			var x: float = float(bounds.min_x) + 0.5
			while x < float(bounds.max_x):
				var z: float = float(bounds.min_z) + 0.5
				while z < float(bounds.max_z):
					total += 1
					if ForestField.is_water(x, z, seed_i, 2):
						water += 1
					z += step
				x += step
			var land_fraction: float = 1.0 - float(water) / float(max(1, total))
			t.check(land_fraction >= 0.55, "seed %d ring %d land fraction %.3f >= 0.55" % [seed_i, ring, land_fraction])
			for chunk in ForestConfig.chunks_in_ring(ring):
				var all_water := true
				for cix in range(8):
					for ciz in range(8):
						var qx: float = float(chunk.x) * 4.0 + (float(cix) + 0.5) * 0.5
						var qz: float = float(chunk.y) * 4.0 + (float(ciz) + 0.5) * 0.5
						if not ForestField.is_water(qx, qz, seed_i, 2):
							all_water = false
							break
					if not all_water:
						break
				t.check(not all_water, "chunk %s ring %d is not all water (seed %d)" % [str(chunk), ring, seed_i])


static func _forest_state(seed_value: int, forest: Dictionary) -> Dictionary:
	var st: Dictionary = SaveState.empty(seed_value)
	st["forest"] = forest
	return st


static func _validate_trees(t, forest: Dictionary, seed_value: int, label: String) -> void:
	var trees: Array = forest.trees
	var bounds: Dictionary = forest.bounds
	var margin: float = ForestConfig.BOUNDS_MARGIN_M
	var ids := {}
	var xs: Array = []
	var zs: Array = []
	for i in range(trees.size()):
		var tr: Dictionary = trees[i]
		t.check(not ids.has(str(tr.id)), "%s unique id %d" % [label, i])
		ids[str(tr.id)] = true
		var tx: float = float(tr.x)
		var tz: float = float(tr.z)
		t.check(tx >= float(bounds.min_x) + margin - 0.0001 and tx <= float(bounds.max_x) - margin + 0.0001, "%s x margin tree %d" % [label, i])
		t.check(tz >= float(bounds.min_z) + margin - 0.0001 and tz <= float(bounds.max_z) - margin + 0.0001, "%s z margin tree %d" % [label, i])
		t.check(not ForestField.is_water(tx, tz, seed_value, 2), "%s not water tree %d" % [label, i])
		t.check(not ForestField.is_rock(tx, tz, seed_value, 2), "%s not rock tree %d" % [label, i])
		var surf: Dictionary = ForestField.surface_at(tx, tz, seed_value, 2)
		t.check(surf.kind == "land", "%s land tree %d" % [label, i])
		t.check(float(surf.slope) <= ForestConfig.MAX_SLOPE + 0.000001, "%s slope tree %d" % [label, i])
		for j in range(xs.size()):
			var dx: float = tx - xs[j]
			var dz: float = tz - zs[j]
			var d2: float = dx * dx + dz * dz
			if d2 < ForestConfig.MIN_TREE_DISTANCE_M * ForestConfig.MIN_TREE_DISTANCE_M - 0.0001:
				t.check(false, "%s min distance violated pair %d/%d: %.4f" % [label, j, i, sqrt(d2)])
				return
		xs.append(tx)
		zs.append(tz)


static func run_w01(t) -> void:
	t.begin("W01a placements 1/10/100/500/1000")
	var configs := [[1, 1], [10, 1], [100, 3], [500, 7], [1000, 10]]
	var determinism_snapshots := {}
	for cfg in configs:
		var n: int = cfg[0]
		var expected_ring: int = cfg[1]
		var planted: int = BASE_UTC
		var forest: Dictionary = ForestState.defaults(SEED)
		var added: Array = TreePlacement.place_trees(forest, n, "pine", planted, "w01")
		t.eq(added.size(), n, "W01 N=%d placed count" % n)
		t.eq(forest.trees.size(), n, "W01 N=%d tree count" % n)
		t.eq(forest.bounds, ForestConfig.bounds_for_ring(expected_ring), "W01 N=%d bounds ring %d" % [n, expected_ring])
		t.eq(ForestConfig.ring_for_bounds(forest.bounds), expected_ring, "W01 N=%d bounds matches ring" % n)
		t.eq(ForestState.earned_count(forest), n, "W01 N=%d earned_count derived" % n)
		if n <= 100:
			_validate_trees(t, forest, SEED, "W01 N=%d" % n)
		else:
			# Для 500/1000 — полная проверка без вывода на каждую пару.
			var xs: Array = []
			var zs: Array = []
			for tr in forest.trees:
				xs.append(float(tr.x))
				zs.append(float(tr.z))
				t.check(not ForestField.is_water(float(tr.x), float(tr.z), SEED, 2), "W01 N=%d tree not water" % n)
				t.check(not ForestField.is_rock(float(tr.x), float(tr.z), SEED, 2), "W01 N=%d tree not rock" % n)
				t.check(ForestField.surface_at(float(tr.x), float(tr.z), SEED, 2).kind == "land", "W01 N=%d tree on land" % n)
				t.check(float(ForestField.surface_at(float(tr.x), float(tr.z), SEED, 2).slope) <= ForestConfig.MAX_SLOPE + 0.000001, "W01 N=%d slope ok" % n)
				t.check(float(tr.x) >= float(forest.bounds.min_x) + 0.35 - 0.0001 and float(tr.x) <= float(forest.bounds.max_x) - 0.35 + 0.0001, "W01 N=%d x margin" % n)
				t.check(float(tr.z) >= float(forest.bounds.min_z) + 0.35 - 0.0001 and float(tr.z) <= float(forest.bounds.max_z) - 0.35 + 0.0001, "W01 N=%d z margin" % n)
			for i in range(xs.size()):
				for j in range(i + 1, xs.size()):
					var dx: float = float(xs[i]) - float(xs[j])
					var dz: float = float(zs[i]) - float(zs[j])
					if dx * dx + dz * dz < ForestConfig.MIN_TREE_DISTANCE_M * ForestConfig.MIN_TREE_DISTANCE_M - 0.0001:
						t.check(false, "W01 N=%d min distance violated pair %d/%d" % [n, i, j])
						break
		var ids := {}
		for tr in forest.trees:
			ids[str(tr.id)] = true
			t.eq(tr.growth_floor, 0, "W01 N=%d growth_floor 0" % n)
			t.eq(int(tr.planted_utc_ms), planted, "W01 N=%d planted_utc" % n)
		t.eq(ids.size(), n, "W01 N=%d ids unique" % n)
		# Детерминизм: независимый прогон.
		var forest2: Dictionary = ForestState.defaults(SEED)
		var added2: Array = TreePlacement.place_trees(forest2, n, "pine", planted, "w01")
		t.eq(added2.size(), n, "W01 N=%d second run count" % n)
		t.eq(forest2.bounds, forest.bounds, "W01 N=%d deterministic bounds" % n)
		var same := true
		for i in range(n):
			var a: Dictionary = forest.trees[i]
			var b: Dictionary = forest2.trees[i]
			if a.id != b.id or float(a.x) != float(b.x) or float(a.z) != float(b.z) or int(a.variation_seed) != int(b.variation_seed):
				same = false
				break
		t.check(same, "W01 N=%d deterministic id/x/z/variation_seed" % n)
		# save+reload через SaveStore (bulk-деревья допустимы в SaveState).
		var path: String = _state_file(t, "w01_save_%d" % n)
		var store := SaveStore.new(path)
		var st: Dictionary = _forest_state(SEED, forest)
		t.check(store.save_state(st), "W01 N=%d state valid and saved" % n)
		var loaded: Dictionary = store.load_state()
		t.check(loaded.ok, "W01 N=%d reload ok" % n)
		t.eq(loaded.state.forest.bounds, forest.bounds, "W01 N=%d bounds after reload" % n)
		t.eq(loaded.state.forest.trees, forest.trees, "W01 N=%d trees identical after reload" % n)
		if n == 100:
			determinism_snapshots["trees100"] = forest.trees.duplicate(true)
		if n == 500:
			determinism_snapshots["trees500"] = forest.trees.duplicate(true)
		t.remove_dir_recursive(t.unique_dir("w01_save_%d" % n))

	t.begin("W01b old trees preserved while growing 10 -> 100 -> 500 -> 1000")
	var forest: Dictionary = ForestState.defaults(777)
	t.eq(TreePlacement.place_trees(forest, 10, "pine", BASE_UTC, "grow").size(), 10, "grow 10")
	var snap10: Array = forest.trees.duplicate(true)
	var ids10 := {}
	for tr in snap10:
		ids10[str(tr.id)] = true
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(1), "10 trees ring1")
	t.eq(TreePlacement.place_trees(forest, 90, "oak", BASE_UTC + 1000, "grow").size(), 90, "grow +90 = 100")
	t.eq(forest.trees.size(), 100, "total 100")
	t.eq(forest.trees.slice(0, 10), snap10, "10 old trees unchanged after 100")
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(3), "bounds ring3 at 100")
	var snap100: Array = forest.trees.duplicate(true)
	t.eq(TreePlacement.place_trees(forest, 400, "birch", BASE_UTC + 2000, "grow").size(), 400, "grow +400 = 500")
	t.eq(forest.trees.size(), 500, "total 500")
	t.eq(forest.trees.slice(0, 100), snap100, "100 old trees unchanged after 500")
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(7), "bounds ring7 at 500")
	var snap500: Array = forest.trees.duplicate(true)
	t.eq(TreePlacement.place_trees(forest, 500, "pine", BASE_UTC + 3000, "grow").size(), 500, "grow +500 = 1000")
	t.eq(forest.trees.size(), 1000, "total 1000")
	t.eq(forest.trees.slice(0, 500), snap500, "500 old trees unchanged after 1000")
	t.eq(forest.bounds, ForestConfig.bounds_for_ring(10), "bounds ring10 at 1000")
	# Новые деревья добавляются в конец (порядок сохраняется), id уникальны.
	var unique := {}
	for tr in forest.trees:
		unique[str(tr.id)] = true
	t.eq(unique.size(), 1000, "grow ids unique")
	for i in range(10):
		t.eq(forest.trees[i].species, "pine", "first 10 keep species pine")
	for i in range(10, 100):
		t.eq(forest.trees[i].species, "oak", "next 90 keep species oak")
	t.check(determinism_snapshots.has("trees100") and determinism_snapshots.has("trees500"), "snapshots captured")

	t.begin("W01c capacity boundaries 12 -> 13 and chunk rings")
	var f13: Dictionary = ForestState.defaults(99)
	t.eq(TreePlacement.place_trees(f13, 12, "oak", BASE_UTC, "cap").size(), 12, "12 trees placed")
	t.eq(ForestConfig.required_ring(12), 1, "required ring 12 = 1")
	t.eq(f13.bounds, ForestConfig.bounds_for_ring(1), "12 trees stay ring1")
	t.eq(ForestConfig.capacity(1), 12, "ring1 capacity 12")
	var snap12: Array = f13.trees.duplicate(true)
	t.eq(TreePlacement.place_trees(f13, 1, "oak", BASE_UTC, "cap").size(), 1, "13th tree placed")
	t.eq(ForestConfig.required_ring(13), 2, "required ring 13 = 2")
	t.eq(f13.bounds, ForestConfig.bounds_for_ring(2), "13th tree expands ring to 2")
	t.eq(f13.trees.slice(0, 12), snap12, "12 old trees unchanged after expansion")
	t.eq(ForestConfig.chunks_in_ring(2).size(), 12, "ring2 new chunks = 12")
	t.eq(ForestConfig.capacity(2), 48, "ring2 capacity 48")
	# Невалидные входы не меняют лес.
	var bad_forest: Dictionary = ForestState.defaults(5)
	var bad_bounds: Dictionary = bad_forest.bounds.duplicate(true)
	t.eq(TreePlacement.place_trees(bad_forest, 5, "cactus", 0, "x").size(), 0, "invalid species rejected")
	t.eq(TreePlacement.place_trees(bad_forest, -1, "pine", 0, "x").size(), 0, "negative count rejected")
	t.eq(TreePlacement.place_trees(bad_forest, 3, "pine", -5, "x").size(), 0, "negative planted time rejected")
	t.eq(bad_forest.trees.size(), 0, "invalid calls leave trees untouched")
	t.eq(bad_forest.bounds, bad_bounds, "invalid calls leave bounds untouched")
	t.eq(TreePlacement.place_rewards(bad_forest, "", "pine", 2, 1).size(), 0, "empty session id rejected")
	var placed_once: Array = TreePlacement.place_rewards(bad_forest, "sess-1", "pine", 2, BASE_UTC)
	t.eq(placed_once.size(), 2, "place_rewards ok")
	t.eq(bad_forest.trees.size(), 2, "place_rewards appends to forest")
	t.eq(TreePlacement.place_rewards(bad_forest, "sess-1", "pine", 2, BASE_UTC).size(), 0, "duplicate session ids rejected without mutation")
	t.eq(bad_forest.trees.size(), 2, "duplicate call leaves trees untouched")
	var t0: Dictionary = bad_forest.trees[0]
	t.check(not TreePlacement.is_valid_position(bad_forest, float(t0.x), float(t0.z), "pine"), "is_valid_position rejects occupied spot")
	t.check(not TreePlacement.is_valid_position(bad_forest, float(t0.x) + 0.5, float(t0.z), "pine"), "is_valid_position rejects min distance < 1.1")
	t.check(not TreePlacement.is_valid_position(bad_forest, 999.0, 0.0, "pine"), "is_valid_position rejects out of bounds")
	t.check(not TreePlacement.is_valid_position(bad_forest, float(t0.x), float(t0.z), "cactus"), "is_valid_position rejects invalid species")
	var bounds_only: Dictionary = ForestState.defaults(SEED)
	t.check(TreePlacement.is_valid_position(bounds_only, 0.0, 0.0, "pine"), "is_valid_position accepts valid central meadow spot")

	t.begin("W01 no trees in water/rocks on 20 random seeds")
	for seed_i in range(1, 21):
		var forest_s: Dictionary = ForestState.defaults(seed_i * 37 + 5)
		var placed_s: Array = TreePlacement.place_trees(forest_s, 30, "pine", BASE_UTC, "seed")
		t.eq(placed_s.size(), 30, "seed %d placed 30" % seed_i)
		t.eq(forest_s.bounds, ForestConfig.bounds_for_ring(ForestConfig.required_ring(30)), "seed %d bounds ring2" % seed_i)
		for tr in forest_s.trees:
			if ForestField.is_water(float(tr.x), float(tr.z), int(forest_s.seed), 2) or ForestField.is_rock(float(tr.x), float(tr.z), int(forest_s.seed), 2):
				t.check(false, "seed %d tree in water/rock" % seed_i)
				break


static func run_w01_repo_integration(t) -> void:
	t.begin("forest/repository commit uses new placement; bounds atomic; write failure rolls back")
	var path: String = _state_file(t, "forest_repo_commit")
	var store := FailingStore.new(path)
	var repo: ForestRepository = _repo_for(path, store)
	t.eq(repo.get_forest().bounds, ForestConfig.bounds_for_ring(1), "fresh bounds ring1")
	t.eq(repo.get_forest().generator_version, 2, "fresh generator version 2")
	var start: Dictionary = repo.begin_session({
		"id": "s_reward_1", "planned_ms": 25 * MIN, "start_utc_ms": BASE_UTC,
		"deadline_utc_ms": BASE_UTC + 25 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "oak", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 1000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	})
	t.check(start.ok, "begin session ok")
	store.fail = true
	var failed: Dictionary = repo.commit_completed("s_reward_1", BASE_UTC + 25 * MIN)
	t.check(not failed.ok, "completion fails on write error")
	t.eq(failed.error, "persist_failed", "persist_failed code")
	t.eq(repo.get_tree_count(), 0, "no trees in memory after failed write")
	t.eq(repo.get_forest().bounds, ForestConfig.bounds_for_ring(1), "bounds unchanged after failed write")
	t.eq(repo.get_active_session().id, "s_reward_1", "active session still focusing")
	store.fail = false
	var done: Dictionary = repo.commit_completed("s_reward_1", BASE_UTC + 25 * MIN)
	t.check(done.ok, "completion succeeds after storage recovers")
	t.eq(done.reward_count, 1, "1 tree awarded")
	t.eq(done.reward_ids, ["tree:s_reward_1:0"], "reward id format")
	t.eq(repo.get_tree_count(), 1, "1 tree in forest")
	t.eq(repo.get_forest().bounds, ForestConfig.bounds_for_ring(1), "bounds ring1 after 1 tree")
	var tree: Dictionary = repo.get_forest().trees[0]
	t.eq(tree.species, "oak", "tree species matches session")
	t.eq(ForestField.surface_at(float(tree.x), float(tree.z), int(repo.get_forest().seed), 2).kind, "land", "tree on land")
	t.check(not ForestField.is_water(float(tree.x), float(tree.z), int(repo.get_forest().seed), 2), "tree not water")
	t.check(not ForestField.is_rock(float(tree.x), float(tree.z), int(repo.get_forest().seed), 2), "tree not rock")
	var reloaded: ForestRepository = _repo_for(path)
	t.eq(reloaded.get_tree_count(), 1, "tree persisted")
	t.eq(reloaded.get_forest().trees, repo.get_forest().trees, "tree identical after reload")
	t.eq(reloaded.get_forest().bounds, ForestConfig.bounds_for_ring(1), "bounds persisted")
	# Новая сессия после completed: старые деревья не меняются, координаты не пересекаются.
	var old_trees: Array = reloaded.get_forest().trees.duplicate(true)
	reloaded.begin_session({
		"id": "s_reward_2", "planned_ms": 50 * MIN, "start_utc_ms": BASE_UTC + 100 * MIN,
		"deadline_utc_ms": BASE_UTC + 150 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "birch", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 1000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	})
	var done2: Dictionary = reloaded.commit_completed("s_reward_2", BASE_UTC + 150 * MIN)
	t.check(done2.ok, "second completion ok")
	t.eq(done2.reward_count, 2, "50 min -> 2 trees")
	t.eq(reloaded.get_tree_count(), 3, "3 trees total")
	t.eq(reloaded.get_forest().trees.slice(0, 1), old_trees, "old tree unchanged after second session")
	t.eq(reloaded.get_forest().bounds, ForestConfig.bounds_for_ring(1), "3 trees still ring1")
	var ids := {}
	for tr in reloaded.get_forest().trees:
		ids[str(tr.id)] = true
	t.eq(ids.size(), 3, "ids unique")
	t.remove_dir_recursive(t.unique_dir("forest_repo_commit"))


static func run_w02(t) -> void:
	t.begin("W02 species available, selected persisted, tree species/variation deterministic")
	for species in ["pine", "oak", "birch"]:
		var path: String = _state_file(t, "w02_%s" % species)
		var clock := FakeClock.new()
		var controller := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
		var s: Dictionary = controller.start_focus(species, 50 * MIN)
		t.check(s.ok, "W02 %s start ok (%s)" % [species, str(s.get("error", ""))])
		clock.advance(50 * MIN)
		var rec: Dictionary = controller.reconcile()
		t.eq(rec.get("outcome", ""), "completed", "W02 %s completed (%s)" % [species, str(rec.get("error", ""))])
		t.eq(controller.get_settings().selected_species, species, "W02 %s selected species saved" % species)
		var history: Array = controller.get_history()
		t.eq(history.size(), 1, "W02 %s one session" % species)
		var session: Dictionary = history[0]
		t.eq(session.species, species, "W02 %s session species" % species)
		var snap: Dictionary = controller.get_snapshot()
		t.eq(snap.tree_count, 2, "W02 %s 50 min -> 2 trees" % species)
		var forest_seed: int = int(snap.forest.seed)
		var sid: String = str(session.id)
		var variations := {}
		for tr in snap.forest.trees:
			t.eq(tr.species, species, "W02 %s tree species" % species)
			t.eq(tr.reward_session_id, sid, "W02 %s tree links session" % species)
			var expected_id: String = "tree:%s:%d" % [sid, int(tr.ordinal)]
			t.eq(tr.id, expected_id, "W02 %s tree id ordinal" % species)
			var expected_var: int = ForestHash.hash_ints([forest_seed, ForestHash.hash_string(sid), int(tr.ordinal), 77]) & 0x7FFFFFFF
			t.eq(int(tr.variation_seed), expected_var, "W02 %s variation deterministic" % species)
			variations[int(tr.variation_seed)] = true
		t.eq(variations.size(), 2, "W02 %s variation differs between trees" % species)
		var trees_before: Array = snap.forest.trees.duplicate(true)
		controller.free()
		var reloaded := FocusController.new(FakeClock.new(), ForestRepository.new(SaveStore.new(path)), null)
		t.eq(reloaded.get_snapshot().tree_count, 2, "W02 %s trees after reload" % species)
		t.eq(reloaded.get_snapshot().forest.trees, trees_before, "W02 %s trees/variations/coords identical after reload" % species)
		t.eq(reloaded.get_settings().selected_species, species, "W02 %s selected species persisted" % species)
		t.eq(reloaded.get_history()[0].species, species, "W02 %s session species persisted" % species)
		reloaded.free()
		t.remove_dir_recursive(t.unique_dir("w02_%s" % species))


static func run_w03(t) -> void:
	t.begin("W03 growth_floor monotonic, touch_growth idempotent, rewards unchanged")
	var path: String = _state_file(t, "w03_growth")
	var store := SaveStore.new(path)
	var repo: ForestRepository = _repo_for(path, store)
	repo.begin_session({
		"id": "s_w03", "planned_ms": 25 * MIN, "start_utc_ms": BASE_UTC,
		"deadline_utc_ms": BASE_UTC + 25 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "pine", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 1000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	})
	repo.commit_completed("s_w03", BASE_UTC + 25 * MIN)
	var planted: int = BASE_UTC + 25 * MIN
	var forest0: Dictionary = repo.get_forest()
	t.eq(forest0.trees.size(), 1, "one tree for W03")
	t.eq(int(forest0.trees[0].planted_utc_ms), planted, "planted at deadline")
	t.eq(int(forest0.trees[0].growth_floor), 0, "growth_floor 0 at planting")
	var history0: Array = repo.get_sessions()
	var remainder0: int = repo.get_remainder_ms()
	var tree_identity0: Array = [forest0.trees[0].id, forest0.trees[0].x, forest0.trees[0].z, forest0.trees[0].variation_seed, forest0.trees[0].planted_utc_ms]
	# T+0
	var r0: Dictionary = repo.touch_growth(planted)
	t.check(r0.ok, "touch at T ok")
	t.eq(r0.changed, false, "touch at T no change")
	t.eq(ForestGrowth.age_ms(planted, planted, 0), 0, "age T = 0")
	# T+1d
	var r1: Dictionary = repo.touch_growth(planted + DAY)
	t.check(r1.ok, "touch T+1d ok")
	t.eq(r1.changed, true, "floor updated at T+1d")
	var floor1: int = int(repo.get_forest().trees[0].growth_floor)
	t.eq(floor1, DAY, "floor = 1 day")
	t.eq(ForestGrowth.growth_value(ForestGrowth.age_ms(planted, planted + DAY, floor1)) == 1.0 / 7.0, true, "growth 1/7")
	t.eq(ForestGrowth.stage(floor1), 1, "stage sapling at 1d")
	# Повторный вызов идемпотентен.
	var r1b: Dictionary = repo.touch_growth(planted + DAY)
	t.check(r1b.ok, "repeat touch ok")
	t.eq(r1b.changed, false, "repeat touch changed=false")
	t.eq(r1b.updated, 0, "repeat touch updated 0")
	# T+7d
	var r7: Dictionary = repo.touch_growth(planted + 7 * DAY)
	t.check(r7.ok and r7.changed, "touch T+7d updates")
	var floor7: int = int(repo.get_forest().trees[0].growth_floor)
	t.eq(floor7, 7 * DAY, "floor = 7 days")
	t.eq(ForestGrowth.growth_value(floor7), 1.0, "growth 1.0 at 7d")
	t.eq(ForestGrowth.stage(floor7), 3, "adult at 7d")
	# Перевод часов назад: floor держит максимум.
	var back: Dictionary = repo.touch_growth(planted - DAY)
	t.check(back.ok, "touch with clock rollback ok")
	t.eq(back.changed, false, "clock rollback does not lower floor")
	t.eq(int(repo.get_forest().trees[0].growth_floor), 7 * DAY, "floor still 7 days")
	var age_back: int = ForestGrowth.age_ms(planted, planted - DAY, int(repo.get_forest().trees[0].growth_floor))
	t.eq(age_back, 7 * DAY, "age holds max on clock rollback")
	t.eq(ForestGrowth.growth_value(age_back), 1.0, "growth value not reduced")
	t.eq(ForestGrowth.stage(age_back), 3, "stage not reduced")
	var scale_before: float = ForestGrowth.visual_scale(7 * DAY, "pine")
	var scale_after: float = ForestGrowth.visual_scale(age_back, "pine")
	t.eq(scale_after, scale_before, "visual scale not reduced after clock rollback")
	# Дерево не исчезло, награды/история/остаток не изменились.
	var forest_after: Dictionary = repo.get_forest()
	t.eq(forest_after.trees.size(), 1, "tree count unchanged by growth")
	t.eq(repo.get_sessions(), history0, "history unchanged by growth")
	t.eq(repo.get_remainder_ms(), remainder0, "remainder unchanged by growth")
	t.eq([forest_after.trees[0].id, forest_after.trees[0].x, forest_after.trees[0].z, forest_after.trees[0].variation_seed, forest_after.trees[0].planted_utc_ms], tree_identity0, "tree identity/coords unchanged")
	# Пропуск 30 дней: сразу взрослое, floor=30d, затем перевод назад держит 30d.
	var r30: Dictionary = repo.touch_growth(planted + 30 * DAY)
	t.check(r30.ok and r30.changed, "touch T+30d updates")
	t.eq(int(repo.get_forest().trees[0].growth_floor), 30 * DAY, "floor 30 days after skip")
	t.eq(ForestGrowth.growth_value(30 * DAY), 1.0, "no intermediate ticks needed, 1.0 cap")
	var rback30: Dictionary = repo.touch_growth(planted + DAY)
	t.eq(rback30.changed, false, "rollback after 30d skip keeps floor")
	t.eq(int(repo.get_forest().trees[0].growth_floor), 30 * DAY, "floor holds 30 days")
	# Персистентность.
	var reloaded: ForestRepository = _repo_for(path)
	t.eq(int(reloaded.get_forest().trees[0].growth_floor), 30 * DAY, "growth_floor persisted")
	t.eq(reloaded.get_tree_count(), 1, "tree persisted")
	t.eq(reloaded.get_sessions(), history0, "history persisted unchanged")
	# Сбой записи: память и диск не меняются.
	var fail_store := FailingStore.new(path)
	var repo_f: ForestRepository = _repo_for(path, fail_store)
	fail_store.fail = true
	var fail_touch: Dictionary = repo_f.touch_growth(planted + 60 * DAY)
	t.check(not fail_touch.ok, "touch fails on write error")
	t.eq(fail_touch.error, "persist_failed", "persist_failed code")
	t.eq(int(repo_f.get_forest().trees[0].growth_floor), 30 * DAY, "memory floor unchanged on failed write")
	fail_store.fail = false
	var disk_reload: ForestRepository = _repo_for(path)
	t.eq(int(disk_reload.get_forest().trees[0].growth_floor), 30 * DAY, "disk floor unchanged on failed write")
	var ok_after: Dictionary = repo_f.touch_growth(planted + 60 * DAY)
	t.check(ok_after.ok and ok_after.changed, "touch succeeds after storage recovers")
	t.eq(int(disk_reload.get_forest().trees[0].growth_floor), 30 * DAY, "disk unchanged before new reload")
	t.remove_dir_recursive(t.unique_dir("w03_growth"))


static func run_w04(t) -> void:
	t.begin("W04 undergrowth deterministic, non-reward, biome-correct, limits")
	var configs := [[1, 1], [10, 1], [100, 3], [500, 7], [1000, 10]]
	var caps: Dictionary = Undergrowth.CAPS
	var valid_biomes := ["meadow", "forest", "shore", "rocky", "hill"]
	for cfg in configs:
		var n: int = cfg[0]
		var ring: int = cfg[1]
		var forest: Dictionary = ForestState.defaults(SEED)
		t.eq(TreePlacement.place_trees(forest, n, "pine", BASE_UTC, "w04").size(), n, "W04 N=%d trees placed" % n)
		t.eq(ForestConfig.ring_for_bounds(forest.bounds), ring, "W04 N=%d ring %d" % [n, ring])
		var forest_snapshot: Array = forest.trees.duplicate(true)
		var remaining_before: int = int(forest.reward_remainder_ms)
		var chunks: Array = ForestConfig.chunks_up_to_ring(ring)
		t.eq(chunks.size(), 4 * ring * ring, "W04 N=%d revealed chunk count" % n)
		var revealed := {}
		for chunk in chunks:
			revealed[chunk] = true
		var total_items := 0
		for chunk in chunks:
			var cx: int = chunk.x
			var cz: int = chunk.y
			var items: Array = Undergrowth.items_for_chunk(SEED, 2, cx, cz)
			t.check(not items.is_empty(), "W04 N=%d chunk %d,%d has undergrowth" % [n, cx, cz])
			t.check(items.size() <= Undergrowth.MAX_ITEMS_PER_CHUNK, "W04 N=%d chunk items <=14" % n)
			total_items += items.size()
			var counts := {}
			for item in items:
				var kind: String = str(item.kind)
				t.check(caps.has(kind), "W04 valid kind %s" % kind)
				counts[kind] = int(counts.get(kind, 0)) + 1
				t.check(int(counts[kind]) <= int(caps.get(kind, 0)), "W04 %s cap respected in chunk %d,%d" % [kind, cx, cz])
				for key in ["kind", "x", "z", "rotation", "scale", "variation"]:
					t.check(item.has(key), "W04 item has %s" % key)
				var ix: float = float(item.x)
				var iz: float = float(item.z)
				t.check(ix >= float(cx) * 4.0 and ix < float(cx + 1) * 4.0, "W04 item x within chunk %d,%d" % [cx, cz])
				t.check(iz >= float(cz) * 4.0 and iz < float(cz + 1) * 4.0, "W04 item z within chunk %d,%d" % [cx, cz])
				var nature: Dictionary = ForestField.nature_at(ix, iz, SEED, 2)
				t.check(nature.kind != "water" and nature.kind != "rock", "W04 item on dry non-rock ground")
				t.check(valid_biomes.has(nature.biome), "W04 item valid biome")
				t.check(not ForestField.is_water(ix, iz, SEED, 2), "W04 item not in water")
				t.check(not ForestField.is_rock(ix, iz, SEED, 2), "W04 item not in rock")
				if kind == "reed":
					t.eq(nature.kind, "shore", "W04 reed only on shore")
				elif kind == "flower":
					t.check(nature.kind == "land" and nature.biome == "meadow", "W04 flower only on meadow")
				elif kind == "fern" or kind == "mushroom":
					t.check(nature.kind == "land" and nature.biome == "forest", "W04 %s only in forest" % kind)
				else:
					t.check(nature.kind == "land" or nature.kind == "shore", "W04 %s only on land/shore" % kind)
				t.check(float(item.rotation) >= 0.0 and float(item.rotation) <= TAU + 0.001, "W04 rotation range")
				t.check(float(item.scale) > 0.0, "W04 scale positive")
				t.check(int(item.variation) >= 0 and int(item.variation) <= 3, "W04 variation range")
		t.check(total_items > 0, "W04 N=%d total undergrowth > 0" % n)
		t.check(total_items <= Undergrowth.MAX_ITEMS_PER_CHUNK * chunks.size(), "W04 N=%d instance budget respected" % n)
		# Подлесок не влияет на деревья/награды/остаток.
		t.eq(forest.trees, forest_snapshot, "W04 N=%d undergrowth does not touch trees" % n)
		t.eq(ForestState.earned_count(forest), n, "W04 N=%d earned_count unchanged" % n)
		t.eq(int(forest.reward_remainder_ms), remaining_before, "W04 N=%d remainder unchanged" % n)
		# Детерминизм и кэш.
		if n == 10 or n == 1000:
			var sample_chunk: Vector2i = chunks[chunks.size() / 2]
			var first_items: Array = Undergrowth.items_for_chunk(SEED, 2, sample_chunk.x, sample_chunk.y)
			Undergrowth.clear_cache()
			var second_items: Array = Undergrowth.items_for_chunk(SEED, 2, sample_chunk.x, sample_chunk.y)
			t.eq(second_items, first_items, "W04 N=%d deterministic after cache clear" % n)
			# reload через SaveStore не меняет подлесок.
			var path: String = _state_file(t, "w04_reload_%d" % n)
			var st: Dictionary = _forest_state(SEED, forest)
			var store := SaveStore.new(path)
			t.check(store.save_state(st), "W04 N=%d state saved" % n)
			var loaded: Dictionary = store.load_state()
			t.eq(loaded.state.forest.trees, forest_snapshot, "W04 N=%d trees identical after reload" % n)
			Undergrowth.clear_cache()
			# После reload (иной seed в state? seed тот же) подлесок тот же.
			var after_reload: Array = Undergrowth.items_for_chunk(int(loaded.state.forest.seed), int(loaded.state.forest.generator_version), sample_chunk.x, sample_chunk.y)
			t.eq(after_reload, first_items, "W04 N=%d undergrowth identical after reload" % n)
			t.remove_dir_recursive(t.unique_dir("w04_reload_%d" % n))
		# Нераскрытое кольцо ring+1 не входит в раскрытые чанки.
		var outer_chunks: Array = ForestConfig.chunks_in_ring(ring + 1)
		t.check(outer_chunks.size() > 0, "W04 outer ring exists")
		t.check(not revealed.has(outer_chunks[0]), "W04 outer ring chunk not revealed")
		t.eq(ForestConfig.ring_of_chunk(outer_chunks[0].x, outer_chunks[0].y), ring + 1, "W04 outer chunk ring k+1")
		# Вода/камни: reed только shore проверено выше; сумма подлеска не зависит от деревьев.
	Undergrowth.clear_cache()
	t.remove_dir_recursive(t.unique_dir("w04_reload_10"))
	t.remove_dir_recursive(t.unique_dir("w04_reload_1000"))


static func run_migration(t) -> void:
	t.begin("migration generator_version 1 -> 2 preserves old trees/bounds cover")
	var path: String = _state_file(t, "migration_v1")
	var legacy_tree := {
		"id": "tree:legacy1:0",
		"reward_session_id": "legacy1",
		"ordinal": 0,
		"species": "oak",
		"x": 9.5,
		"z": 12.0,
		"variation_seed": 123456,
		"planted_utc_ms": 1_001_500_000,
		"growth_floor": 3 * DAY,
	}
	var legacy_session := {
		"id": "legacy1",
		"planned_ms": 25 * MIN,
		"start_utc_ms": 1_000_000_000,
		"deadline_utc_ms": 1_001_500_000,
		"end_utc_ms": 1_001_500_000,
		"zone_id": "UTC",
		"species": "oak",
		"category_id": "",
		"status": "completed",
		"reward_ids": ["tree:legacy1:0"],
		"reward_count": 1,
		"reward_policy_version": "R01@1",
		"monotonic_anchor_ms": 0,
		"boot_id": "boot-legacy",
		"cancel_reason": "",
	}
	var legacy_state: Dictionary = SaveState.empty(4242)
	legacy_state["forest"] = {
		"seed": 4242,
		"generator_version": 1,
		"bounds": ForestConfig.bounds_for_ring(3),
		"reward_remainder_ms": 300_000,
		"trees": [legacy_tree],
	}
	legacy_state["sessions"] = [legacy_session]
	var store := SaveStore.new(path)
	t.check(store.save_state(legacy_state), "legacy v1 state accepted by storage")
	var repo: ForestRepository = _repo_for(path)
	t.eq(repo.get_forest().generator_version, 2, "migrated generator_version to 2")
	t.eq(repo.get_forest().bounds, ForestConfig.bounds_for_ring(3), "bounds ring3 covers legacy z=12 tree")
	t.eq(repo.get_tree_count(), 1, "legacy tree count preserved")
	var migrated_tree: Dictionary = repo.get_forest().trees[0]
	t.eq(migrated_tree.id, legacy_tree.id, "legacy tree id unchanged")
	t.eq(float(migrated_tree.x), 9.5, "legacy tree x unchanged")
	t.eq(float(migrated_tree.z), 12.0, "legacy tree z unchanged")
	t.eq(migrated_tree.species, "oak", "legacy tree species unchanged")
	t.eq(int(migrated_tree.variation_seed), 123456, "legacy tree variation_seed unchanged")
	t.eq(int(migrated_tree.planted_utc_ms), 1_001_500_000, "legacy tree planted unchanged")
	t.eq(int(migrated_tree.growth_floor), 3 * DAY, "legacy growth_floor preserved")
	t.eq(repo.get_session("legacy1").status, "completed", "legacy session intact")
	t.eq(repo.get_remainder_ms(), 300_000, "legacy remainder intact")
	# Миграция персистится: в файле уже generator_version 2.
	var raw_disk: Dictionary = SaveStore.new(path).load_state()
	t.eq(int(raw_disk.state.forest.generator_version), 2, "migration persisted on disk")
	# После миграции новые деревья добавляются, старые не двигаются.
	var forest: Dictionary = repo.get_forest()
	var added: Array = TreePlacement.place_trees(forest, 2, "pine", BASE_UTC, "post")
	t.eq(added.size(), 2, "new trees placed after migration")
	t.eq(forest.trees.slice(0, 1), [migrated_tree], "legacy tree not moved by new placement")
	t.check(ForestConfig.ring_for_bounds(forest.bounds) >= 3, "bounds ring does not shrink")
	var check_state: Dictionary = repo.get_state()
	check_state["forest"] = forest
	t.check(SaveState.validate(check_state).ok, "state with migrated and new trees valid")
	# Реальная сессия после миграции: награда коммитится и валидируется.
	var begin_after: Dictionary = repo.begin_session({
		"id": "after_mig", "planned_ms": 25 * MIN, "start_utc_ms": BASE_UTC + DAY,
		"deadline_utc_ms": BASE_UTC + DAY + 25 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "pine", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 5, "boot_id": "boot-b", "reward_policy_version": "R01@1",
	})
	t.check(begin_after.ok, "begin after migration ok")
	var done_after: Dictionary = repo.commit_completed("after_mig", BASE_UTC + DAY + 25 * MIN)
	t.check(done_after.ok, "commit after migration ok")
	t.eq(repo.get_tree_count(), 2, "legacy tree + new reward tree")
	t.eq(repo.get_forest().trees[0], migrated_tree, "legacy tree still first and unchanged after new commit")
	# Legacy без деревьев: bounds нормализуется к кольцу 1.
	var legacy_empty := ForestState.from_dict({"seed": 1, "generator_version": 1, "bounds": ForestConfig.bounds_for_ring(3), "trees": []})
	t.eq(legacy_empty.generator_version, 2, "empty legacy migrated")
	t.eq(legacy_empty.bounds, ForestConfig.bounds_for_ring(1), "empty legacy bounds ring1")
	# Неизвестная будущая версия отвергается.
	var future_state: Dictionary = SaveState.empty(1)
	future_state["forest"]["generator_version"] = 99
	t.check(not SaveState.validate(future_state).ok, "future generator_version rejected")
	t.check(not SaveStore.new(_state_file(t, "migration_future")).save_state(future_state), "future version not saved")
	# v2 bounds не по правилу кольца отвергается.
	var bad_bounds: Dictionary = SaveState.empty(1)
	bad_bounds["forest"]["bounds"] = {"min_x": -5.0, "max_x": 5.0, "min_z": -4.0, "max_z": 4.0}
	t.check(not SaveState.validate(bad_bounds).ok, "non-ring bounds rejected for v2")
	# v2 bounds меньше требуемого кольца отвергается.
	var small_ring: Dictionary = SaveState.empty(1)
	small_ring["forest"]["trees"] = []
	for i in range(13):
		var tr: Dictionary = ForestTree.from_dict({"id": "bulk:x:%d" % i, "reward_session_id": "bulk:x:%d" % i, "ordinal": 0, "species": "pine", "x": 0.0, "z": 0.0, "variation_seed": i, "planted_utc_ms": 1, "growth_floor": 0}).to_dict()
		small_ring["forest"]["trees"].append(tr)
	t.check(not SaveState.validate(small_ring).ok, "bounds ring1 rejected for 13 trees")
	t.remove_dir_recursive(t.unique_dir("migration_v1"))
	t.remove_dir_recursive(t.unique_dir("migration_future"))
