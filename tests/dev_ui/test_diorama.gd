extends SceneTree
## Stage 009 diorama checks (headless, dev_ui zone):
## единый ForestView из реального ForestState (пустой старт = декор из поля, без showcase-деревьев),
## плита-срез, пруд из ForestField, рост/саженцы, тестовое взрослое дерево, auto-fit и бюджеты.
## Run: <godot> --headless --path . --script res://tests/dev_ui/test_diorama.gd

const DioramaCameraScript = preload("res://src/forest/visual/diorama_camera.gd")
const SpeciesShapesScript = preload("res://src/forest/visual/species_shapes.gd")
const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const ChunkMesherScript = preload("res://src/forest/visual/chunk_mesher.gd")
const TreeMeshLibraryScript = preload("res://src/forest/visual/tree_mesh_library.gd")
const ForestBatchesScript = preload("res://src/forest/visual/forest_batches.gd")
const ForestViewScript = preload("res://src/forest/forest_view.gd")
const TestClock = preload("res://tests/dev_ui/test_clock.gd")
const FakeBridge = preload("res://tests/dev_ui/fake_android_bridge.gd")
const SPECIES_9 := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const LABELS := {"pine": "Сосна", "spruce": "Ель", "oak": "Дуб", "birch": "Берёза", "maple": "Клён", "willow": "Ива", "larch": "Лиственница", "rowan": "Рябина", "cherry": "Вишня"}
const DAY := 86_400_000
const NOW_MS := 1_800_000_000_000
const MIN := 60_000

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		print("FAIL: ", message)


func _run() -> void:
	_test_geometry_budgets()
	_test_determinism()
	_test_forest_batches_all_species()
	_test_forest_view_mixed_budget()
	_test_empty_forest_decor_and_plinth()
	_test_earned_forest_render_and_growth()
	await _test_main_scene_sync_and_camera()
	await _test_test_mode_all_species()
	await _test_restart_and_expansion()
	if _failures.is_empty():
		print("DIORAMA TEST PASS: %d checks passed." % _checks)
		quit(0)
	else:
		for failure in _failures:
			print("DIORAMA TEST FAIL: ", failure)
		quit(1)


func _field_has_water(seed_value: int, version: int, half: float) -> bool:
	var step := 0.25
	var steps: int = int(round(half * 2.0 / step))
	for iz in steps:
		for ix in steps:
			var x: float = -half + (float(ix) + 0.5) * step
			var z: float = -half + (float(iz) + 0.5) * step
			if ForestField.is_water(x, z, seed_value, version):
				return true
	return false


func _tri_count(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var faces := mesh.get_faces()
	return faces.size() / 3


func _make_view() -> Node3D:
	var view = ForestViewScript.new()
	root.add_child(view)
	return view


func _free_view(view: Node) -> void:
	root.remove_child(view)
	view.free()


func _tree_scales_by_species(view: Node3D) -> Dictionary:
	var result := {}
	var trees_root := view.get_node_or_null("Trees")
	if trees_root == null:
		return result
	for child in trees_root.get_children():
		if child is MultiMeshInstance3D:
			var sp := str(child.get_meta("species", "?"))
			var lod := int(child.get_meta("lod", -1))
			var xforms = child.get_meta("instance_transforms", [])
			for xf in xforms:
				if not result.has(sp):
					result[sp] = []
				result[sp].append({"scale": (xf as Transform3D).basis.get_scale().y, "lod": lod, "origin": (xf as Transform3D).origin})
	return result


func _tree_instances(view: Node3D) -> int:
	var total := 0
	var trees_root := view.get_node_or_null("Trees")
	if trees_root == null:
		return 0
	for child in trees_root.get_children():
		if child is MultiMeshInstance3D:
			var mm: MultiMesh = (child as MultiMeshInstance3D).multimesh
			if mm != null:
				total += mm.instance_count
	return total


func _tree_batch_count(view: Node3D) -> int:
	var trees_root := view.get_node_or_null("Trees")
	if trees_root == null:
		return 0
	var n := 0
	for child in trees_root.get_children():
		if child is MultiMeshInstance3D:
			n += 1
	return n


func _all_label_texts(node: Node) -> String:
	var out := ""
	for child in node.find_children("*", "Label", true, false):
		out += (child as Label).text + "\n"
	return out


func _dir_for(tag: String) -> String:
	return "user://diorama_test_%s_%d" % [tag, Time.get_ticks_usec()]


func _cleanup_dir(dir: String) -> void:
	var absolute := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(absolute):
		return
	for file_name in DirAccess.get_files_at(absolute):
		DirAccess.remove_absolute(absolute + "/" + file_name)
	DirAccess.remove_absolute(absolute)


func _make_app(clock: RefCounted, dir: String) -> Node:
	var main: Node = (load("res://src/presentation/main.tscn") as PackedScene).instantiate()
	var ui := main.get_node("UI")
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	ui.clock_override = clock
	ui.store_dir_override = dir
	ui.bridge_override = bridge
	root.add_child(main)
	return main


func _test_geometry_budgets() -> void:
	# Species budgets and heights/widths for all nine species.
	var bounds := {
		"pine": [2.3, 3.5], "spruce": [3.1, 4.2], "oak": [1.7, 2.5], "birch": [2.3, 3.25],
		"maple": [2.1, 2.95], "willow": [1.85, 2.6], "larch": [3.0, 3.95], "rowan": [1.55, 2.25], "cherry": [1.65, 2.35],
	}
	var widths := {
		"pine": [1.0, 1.6], "spruce": [1.2, 1.95], "oak": [1.35, 2.25], "birch": [0.7, 1.3],
		"maple": [1.6, 2.5], "willow": [2.0, 3.1], "larch": [0.95, 1.6], "rowan": [0.9, 1.55], "cherry": [1.8, 2.75],
	}
	var expected_tris := {
		"pine": [103, 103, 103], "spruce": [109, 109, 109], "oak": [136, 156, 156], "birch": [123, 123, 123],
		"maple": [116, 136, 136], "willow": [153, 173, 173], "larch": [91, 91, 91], "rowan": [113, 133, 113], "cherry": [113, 133, 133],
	}
	_expect(SpeciesShapesScript.SPECIES_IDS == SPECIES_9, "SpeciesShapes must expose all nine species in canonical order")
	for species in SPECIES_9:
		for variant in 3:
			_expect(_tri_count(SpeciesShapesScript.build_tree(species, variant)) == int(expected_tris[species][variant]), "%s v%d triangle budget per spec" % [species, variant])
		for seed_v in 12:
			var probe: ArrayMesh = SpeciesShapesScript.build_tree(species, seed_v)
			var probe_aabb := probe.get_aabb()
			_expect(probe_aabb.size.y >= float(bounds[species][0]) and probe_aabb.size.y <= float(bounds[species][1]), "%s seed %d height out of range: %.2f" % [species, seed_v, probe_aabb.size.y])
			_expect(probe_aabb.size.x >= float(widths[species][0]) and probe_aabb.size.x <= float(widths[species][1]), "%s seed %d width out of range: %.2f" % [species, seed_v, probe_aabb.size.x])
		var mesh: ArrayMesh = SpeciesShapesScript.build_tree(species, 7)
		var tris := _tri_count(mesh)
		_expect(tris > 0 and tris <= 260, "%s must be <= 260 tris, got %d" % [species, tris])
		var arrays := mesh.surface_get_arrays(0)
		_expect(arrays[Mesh.ARRAY_COLOR] != null and (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).size() == (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "%s must have per-vertex colors" % species)
		_expect(arrays[Mesh.ARRAY_NORMAL] != null and (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "%s must have normals" % species)
		for variant in 3:
			var lod1: ArrayMesh = TreeMeshLibraryScript.get_tree_mesh(species, variant, 1, 3)
			var lod_tris := _tri_count(lod1)
			_expect(lod_tris > 0 and lod_tris <= 60, "%s LOD1 variant %d must be <= 60 tris, got %d" % [species, variant, lod_tris])
		var sapling: ArrayMesh = SpeciesShapesScript.build_sapling(species, 3, 0.5)
		_expect(sapling != null and _tri_count(sapling) > 0 and _tri_count(sapling) <= 80, "%s sapling mesh invalid" % species)


func _test_determinism() -> void:
	for species in SPECIES_9:
		var a: ArrayMesh = SpeciesShapesScript.build_tree(species, 12345)
		var b: ArrayMesh = SpeciesShapesScript.build_tree(species, 12345)
		var c: ArrayMesh = SpeciesShapesScript.build_tree(species, 54321)
		_expect(a.get_aabb().is_equal_approx(b.get_aabb()), "%s same seed must produce same mesh" % species)
		_expect(a.get_faces() == b.get_faces(), "%s same seed must produce identical vertices" % species)
		_expect(not a.get_aabb().is_equal_approx(c.get_aabb()), "%s different seeds should vary" % species)
	for species in SPECIES_9:
		var heights := {}
		for i in 3:
			var mesh: ArrayMesh = SpeciesShapesScript.build_tree(species, i)
			heights[snappedf(mesh.get_aabb().size.y, 0.01)] = true
		_expect(heights.size() == 3, "%s must have 3 height variants, got %d" % [species, heights.size()])


func _test_forest_batches_all_species() -> void:
	var now_ms := NOW_MS
	var root3d := Node3D.new()
	root.add_child(root3d)
	var trees: Array = []
	var idx := 0
	for sp in SPECIES_9:
		for variant in 3:
			var x := -3.0 + float(idx % 6)
			var z := -3.0 + float(idx / 6)
			trees.append({"id": "b%d" % idx, "species": sp, "x": x, "z": z, "variation_seed": variant, "planted_utc_ms": now_ms - 8 * DAY, "growth_floor": 0})
			idx += 1
	var forest := {"seed": 4242, "generator_version": 2, "bounds": {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0}, "trees": trees}
	var material = ChunkMesherScript.make_material()
	var stats: Dictionary = ForestBatchesScript.apply(root3d, trees, forest, now_ms, material)
	var counts: Dictionary = stats.get("species_counts", {})
	_expect(int(stats.get("instance_count", 0)) == 27, "ForestBatches must instance all 27 trees")
	_expect(int(stats.get("batches", 0)) == 27, "ForestBatches must create a batch per species/variant/LOD, got %d" % int(stats.get("batches", 0)))
	for sp in SPECIES_9:
		_expect(int(counts.get(sp, 0)) == 3, "ForestBatches species_counts must count %s" % sp)
	_expect(root3d.get_child_count() == 27, "ForestBatches root must hold 27 MultiMesh nodes")
	root.remove_child(root3d)
	root3d.free()


func _test_forest_view_mixed_budget() -> void:
	var now_ms := NOW_MS
	var forest: Dictionary = ForestState.defaults(54321)
	var placed := 0
	for i in SPECIES_9.size():
		var want: int = 112 if i < 8 else 104
		placed += TreePlacement.place_trees(forest, want, SPECIES_9[i], now_ms - 30 * DAY, "mix_" + SPECIES_9[i]).size()
	_expect(placed == 1000, "ForestView mixed budget: 1000 trees placed, got %d" % placed)
	var view = _make_view()
	var info: Dictionary = view.sync_from_state(forest, now_ms)
	_expect(int(ForestViewScript.MAX_DRAW_CALLS) == 70, "ForestView.MAX_DRAW_CALLS must be 70")
	_expect(int(ForestViewScript.MAX_TRIANGLES) == 180000, "ForestView.MAX_TRIANGLES must stay 180000")
	_expect(int(info.get("tree_count", 0)) == 1000, "ForestView mixed budget: 1000 instances")
	_expect(int(info.get("tree_batches", 999)) <= 54, "ForestView mixed tree batches <=54, got %d" % int(info.get("tree_batches", 999)))
	_expect(int(info.get("draw_calls_estimate", 999)) <= 70, "ForestView mixed draw calls <=70, got %d" % int(info.get("draw_calls_estimate", 999)))
	_expect(int(info.get("triangles", 999999)) <= 180000, "ForestView mixed total tris <=180k, got %d" % int(info.get("triangles", 999999)))
	_expect(int(info.get("triangles_trees", 999999)) <= 120000, "ForestView mixed tree tris <=120k, got %d" % int(info.get("triangles_trees", 999999)))
	_expect(bool(info.get("within_budget", false)), "ForestView mixed forest must be within_budget")
	var counts: Dictionary = info.get("species_counts", {})
	var sum := 0
	for sp in SPECIES_9:
		var n := int(counts.get(sp, 0))
		_expect(n > 0, "ForestView mixed counts include %s" % sp)
		sum += n
	_expect(sum == 1000, "ForestView mixed species_counts sum to 1000, got %d" % sum)
	_free_view(view)


func _test_empty_forest_decor_and_plinth() -> void:
	var forest: Dictionary = ForestState.defaults(0)
	var view = _make_view()
	var info: Dictionary = view.sync_from_state(forest, NOW_MS)
	_expect(view.visible, "empty forest ForestView must stay visible")
	_expect(not bool(info.get("showcase", true)), "empty forest must not be showcase")
	_expect(bool(info.get("empty", false)), "empty forest info.empty=true")
	_expect(int(info.get("tree_count", -1)) == 0, "empty forest tree_count=0")
	_expect(_tree_instances(view) == 0 and _tree_batch_count(view) == 0, "empty forest must draw 0 trees (no fake trees)")
	var counts: Dictionary = info.get("species_counts", {})
	var sum := 0
	for sp in SPECIES_9:
		sum += int(counts.get(sp, 0))
	_expect(sum == 0, "empty forest species_counts all zero")
	_expect(int(info.get("triangles", 0)) > 0, "empty forest must build real terrain decor")
	_expect(int(info.get("triangles", 0)) <= ForestViewScript.MAX_TRIANGLES, "empty forest tris within budget")
	_expect(int(info.get("draw_calls_estimate", 999)) <= ForestViewScript.MAX_DRAW_CALLS, "empty forest draw calls within budget")
	_expect(bool(info.get("within_budget", false)), "empty forest within_budget")
	# Плита-срез почвы: 1 меш, замкнутый по периметру, ring1 <= 200 tris.
	var plinth := view.get_node_or_null("Plinth") as MeshInstance3D
	_expect(plinth != null and plinth.mesh != null and plinth.visible, "plinth mesh must exist and be visible")
	_expect(int(info.get("triangles_plinth", 0)) > 0, "plinth triangles counted in info")
	_expect(int(info.get("triangles_plinth", 999)) <= 200, "ring1 plinth tris <=200, got %d" % int(info.get("triangles_plinth", 999)))
	if plinth != null and plinth.mesh != null:
		var paabb: AABB = plinth.mesh.get_aabb()
		_expect(absf(paabb.position.y - (-1.2)) < 0.05, "plinth bottom at y=-1.2, got %.2f" % paabb.position.y)
		var covers_ring: bool = paabb.position.x <= -4.0 + 0.05 and paabb.end.x >= 4.0 - 0.05 and paabb.position.z <= -4.0 + 0.05 and paabb.end.z >= 4.0 - 0.05
		_expect(covers_ring, "ring1 plinth covers 8x8 perimeter, got %s" % str(paabb))
		_expect(paabb.size.x <= 9.4 and paabb.size.z <= 9.4, "plinth rock outcrops stay near perimeter, got %s" % str(paabb.size))
	# Вода — только из ForestField (без фейковых прудов): рендер совпадает с наличием воды в поле.
	var water := view.get_node_or_null("Water") as MeshInstance3D
	var field_water: bool = _field_has_water(0, 2, 4.0)
	_expect(field_water, "ForestField ring1 provides the pond (contract §2.6)")
	_expect((int(info.get("triangles_water", 0)) > 0) == field_water, "water mesh must match ForestField water presence on ring1")
	if field_water:
		_expect(water != null and water.visible and water.mesh != null, "water mesh visible where ForestField gives water")
	else:
		_expect(int(info.get("triangles_water", -1)) == 0, "no fake water when ForestField has none in ring1")
		_expect(water == null or not water.visible, "water hidden when ForestField has no water")
	# Плотность декора ring1: камни поля + мелкие камни по кромке (без деревьев-обманок).
	_expect(int(info.get("rocks_instances", 0)) >= 5, "ring1 decor densified with rim stones, got %d" % int(info.get("rocks_instances", 0)))
	# Подлесок/камни/земля из поля.
	_expect(int(info.get("triangles_undergrowth", 0)) > 0, "undergrowth decor present on empty start")
	_expect(int(info.get("triangles_rocks", 0)) > 0, "rocks decor present on empty start")
	_expect(int(info.get("triangles_ground", 0)) > 0, "ground terrain present on empty start")
	_expect(int(info.get("built_ring", 0)) == 1, "empty start shows ring1")
	# Детерминизм декора: тот же seed -> тот же участок.
	var view_b = _make_view()
	var info_b: Dictionary = view_b.sync_from_state(ForestState.defaults(0), NOW_MS)
	_expect(int(info_b.get("triangles", -1)) == int(info.get("triangles", -2)), "same seed decor is deterministic")
	_expect(int(info_b.get("triangles_plinth", -1)) == int(info.get("triangles_plinth", -2)), "same seed plinth is deterministic")
	_free_view(view_b)
	# Вода рисуется, когда её реально даёт ForestField (синтетический участок ring2 seed 1).
	if _field_has_water(1, 2, 8.0):
		var view_w = _make_view()
		var water_forest := {"seed": 1, "generator_version": 2, "bounds": ForestConfig.bounds_for_ring(2), "trees": []}
		var info_w: Dictionary = view_w.sync_from_state(water_forest, NOW_MS)
		_expect(int(info_w.get("triangles_water", 0)) > 0, "field water renders when ForestField has water (seed 1 ring2)")
		var water_w := view_w.get_node_or_null("Water") as MeshInstance3D
		_expect(water_w != null and water_w.visible and water_w.mesh != null, "water mesh visible for seed 1 ring2")
		_free_view(view_w)
	_free_view(view)


func _test_earned_forest_render_and_growth() -> void:
	var forest := {
		"seed": 0,
		"generator_version": 2,
		"bounds": {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0},
		"trees": [
			{"id": "adult_pine", "species": "pine", "x": -2.2, "z": 1.4, "variation_seed": 7, "planted_utc_ms": NOW_MS - 8 * DAY, "growth_floor": 0},
			{"id": "sapling_oak", "species": "oak", "x": 1.8, "z": -1.6, "variation_seed": 11, "planted_utc_ms": NOW_MS, "growth_floor": 0},
			{"id": "test_cherry", "species": "cherry", "x": -0.6, "z": -2.4, "variation_seed": 5, "planted_utc_ms": NOW_MS, "growth_floor": ForestGrowth.FULL_AGE_MS},
		],
	}
	var view = _make_view()
	var info: Dictionary = view.sync_from_state(forest, NOW_MS)
	_expect(not bool(info.get("showcase", true)) and not bool(info.get("empty", true)), "earned forest is non-empty, not showcase")
	_expect(int(info.get("tree_count", 0)) == 3, "earned forest shows all 3 trees")
	var counts: Dictionary = info.get("species_counts", {})
	_expect(int(counts.get("pine", 0)) == 1 and int(counts.get("oak", 0)) == 1 and int(counts.get("cherry", 0)) == 1, "earned species counts match state")
	_expect(bool(info.get("within_budget", false)), "earned forest within budget")
	var scales: Dictionary = _tree_scales_by_species(view)
	# Взрослая сосна: base 1.0; саженец дуба: 0.50 * base 1.1 = 0.55; тестовая вишня: взрослая 0.90.
	var pine_scale: float = float(scales["pine"][0]["scale"])
	var oak_scale: float = float(scales["oak"][0]["scale"])
	var cherry_scale: float = float(scales["cherry"][0]["scale"])
	_expect(pine_scale >= 1.0 * 0.94 - 0.001 and pine_scale <= 1.0 * 1.06 + 0.001, "adult pine scale = base 1.0 × variation 0.94–1.06, got %.3f" % pine_scale)
	var oak_base: float = 1.1
	var oak_sprout: float = oak_base * ForestGrowth.SPROUT_BASE_SCALE
	_expect(oak_scale >= oak_sprout - 0.001 and oak_scale <= oak_base * (ForestGrowth.SPROUT_BASE_SCALE + 0.03) + 0.001, "new oak sapling scale ≈ 0.5*base with variation floor 0.5×base (%.3f), got %.3f" % [oak_sprout, oak_scale])
	_expect(oak_scale >= 0.5, "sapling is noticeably visible (>=0.5x pine base)")
	_expect(cherry_scale >= 0.90 * 0.94 - 0.001 and cherry_scale <= 0.90 * 1.06 + 0.001, "test cherry tree is fully adult at once (0.90 × variation), got %.3f" % cherry_scale)
	_expect(int(scales["cherry"][0]["lod"]) == 0, "adult test tree uses full LOD0 mesh")
	_expect(int(scales["oak"][0]["lod"]) == 1, "young sapling uses simplified LOD1 mesh")
	# Рост по календарному времени: та же view, +3 дня и +7 дней.
	var info3: Dictionary = view.sync_from_state(forest, NOW_MS + 3 * DAY)
	_expect(int(info3.get("tree_count", 0)) == 3, "growth refresh keeps 3 trees")
	var scales3: Dictionary = _tree_scales_by_species(view)
	var oak3: float = float(scales3["oak"][0]["scale"])
	_expect(oak3 > oak_scale, "oak sapling grows over calendar time: %.3f -> %.3f" % [oak_scale, oak3])
	var oak3_expected: float = oak_base * lerpf(ForestGrowth.SPROUT_BASE_SCALE, 1.0, 3.0 / 7.0)
	_expect(oak3 >= oak3_expected * 0.94 - 0.001 and oak3 <= oak3_expected * 1.06 + 0.001, "oak scale follows R02 at 3 days × variation, got %.3f" % oak3)
	view.sync_from_state(forest, NOW_MS + 8 * DAY)
	var scales7: Dictionary = _tree_scales_by_species(view)
	var oak7: float = float(scales7["oak"][0]["scale"])
	_expect(oak7 >= oak_base * 0.94 - 0.001 and oak7 <= oak_base * 1.06 + 0.001, "oak reaches full base scale × variation at 7 days, got %.3f" % oak7)
	# Вариативность: разные variation_seed дают разные масштаб/поворот, но в пределах 0.94–1.06.
	var var_forest := {
		"seed": 0, "generator_version": 2, "bounds": ForestConfig.bounds_for_ring(1),
		"trees": [
			{"id": "v1", "species": "pine", "x": -2.0, "z": 1.5, "variation_seed": 17, "planted_utc_ms": NOW_MS - 8 * DAY, "growth_floor": 0},
			{"id": "v2", "species": "pine", "x": 2.0, "z": 1.5, "variation_seed": 23, "planted_utc_ms": NOW_MS - 8 * DAY, "growth_floor": 0},
		],
	}
	view.sync_from_state(var_forest, NOW_MS)
	var var_scales: Dictionary = _tree_scales_by_species(view)
	var pine_variants: Array = var_scales.get("pine", [])
	_expect(pine_variants.size() == 2, "two pine variation trees instanced")
	if pine_variants.size() == 2:
		var s_a: float = float(pine_variants[0]["scale"])
		var s_b: float = float(pine_variants[1]["scale"])
		_expect(s_a >= 0.94 - 0.001 and s_a <= 1.06 + 0.001 and s_b >= 0.94 - 0.001 and s_b <= 1.06 + 0.001, "variation scale stays within 0.94–1.06, got %.3f/%.3f" % [s_a, s_b])
		var o_a: Vector3 = pine_variants[0]["origin"]
		var o_b: Vector3 = pine_variants[1]["origin"]
		_expect(absf(o_a.x - (-2.0)) < 0.001 and absf(o_b.x - 2.0) < 0.001, "variation trees keep their positions")
	# Все 9 видов в заработанном лесу: читаемы, в бюджете.
	var all_trees: Array = []
	for i in SPECIES_9.size():
		all_trees.append({"id": "a%d" % i, "species": SPECIES_9[i], "x": -2.6 + float(i % 3) * 2.6, "z": -2.6 + float(i / 3) * 2.4, "variation_seed": i, "planted_utc_ms": NOW_MS - 8 * DAY, "growth_floor": 0})
	var all_forest := {"seed": 99, "generator_version": 2, "bounds": {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0}, "trees": all_trees}
	var info_all: Dictionary = view.sync_from_state(all_forest, NOW_MS)
	var counts_all: Dictionary = info_all.get("species_counts", {})
	for sp in SPECIES_9:
		_expect(int(counts_all.get(sp, 0)) == 1, "nine-species forest counts %s" % sp)
	_expect(int(info_all.get("tree_count", 0)) == 9, "nine-species forest has 9 trees")
	_expect(int(info_all.get("tree_batches", 999)) <= 9, "nine adult species use <=9 tree batches (LOD0), got %d" % int(info_all.get("tree_batches", 999)))
	_expect(bool(info_all.get("within_budget", false)), "nine-species forest within budget")
	# Возврат к пустому лесу очищает батчи деревьев, но оставляет декор.
	var info_empty: Dictionary = view.sync_from_state(ForestState.defaults(0), NOW_MS)
	_expect(int(info_empty.get("tree_count", -1)) == 0 and _tree_instances(view) == 0, "returning to empty forest removes old trees")
	_expect(bool(info_empty.get("empty", false)) and view.visible, "returning to empty forest keeps decor visible")
	_free_view(view)


func _check_fit(diorama: Node3D, camera: Camera3D, viewport_size: Vector2, label: String) -> void:
	var frame_rect: Rect2 = diorama.get_frame_rect()
	var fit_bounds: Rect2 = diorama.get_fit_bounds()
	var projected := DioramaCameraScript.projected_bounds_pixel_rect(fit_bounds, camera, viewport_size)
	_expect(frame_rect.grow(1.0).encloses(projected), "%s camera must fit geometry inside effective rect: frame=%s projected=%s" % [label, str(frame_rect), str(projected)])
	_expect(projected.size.x <= frame_rect.size.x * 0.96 and projected.size.y <= frame_rect.size.y * 0.96, "%s auto-fit leaves margin (<=96%%): proj=%s frame=%s" % [label, str(projected.size), str(frame_rect.size)])
	var projected_center := projected.position + projected.size * 0.5
	var frame_center := frame_rect.position + frame_rect.size * 0.5
	_expect(absf(projected_center.x - frame_center.x) < 2.5 and absf(projected_center.y - frame_center.y) < 2.5, "%s framing must center diorama: center=%s frame_center=%s" % [label, str(projected_center), str(frame_center)])


func _test_main_scene_sync_and_camera() -> void:
	var clock := TestClock.new()
	clock.utc_value = NOW_MS
	var dir := _dir_for("main")
	var main := _make_app(clock, dir)
	await process_frame
	await process_frame
	await process_frame
	var ui = main.get_node("UI")
	var diorama := main.get_node_or_null("Diorama")
	_expect(diorama != null, "Diorama node missing")
	var camera := main.get_node_or_null("Diorama/Camera") as Camera3D
	_expect(camera != null and camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "camera must be orthographic")
	var basis := camera.transform.basis
	var expected := DioramaCameraScript.iso_basis()
	_expect(basis.x.is_equal_approx(expected.x) and basis.y.is_equal_approx(expected.y) and basis.z.is_equal_approx(expected.z), "camera must keep fixed iso yaw/pitch")
	_expect(main.get_node_or_null("Diorama/DioramaRoot") != null, "DioramaRoot missing")
	var env := main.get_node_or_null("Diorama/WorldEnvironment") as WorldEnvironment
	_expect(env != null and env.environment != null, "WorldEnvironment missing")
	_expect(env.environment.background_mode == Environment.BG_COLOR, "environment must use solid background color")
	_expect(env.environment.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR, "ambient source must be color")
	_expect(env.environment.tonemap_mode == Environment.TONE_MAPPER_FILMIC, "tonemap must be FILMIC")
	var sun := main.get_node_or_null("Diorama/Sun") as DirectionalLight3D
	_expect(sun != null and sun.shadow_enabled, "warm key light with shadows required")
	_expect(sun != null and sun.light_color.r > 0.9 and sun.light_color.b < sun.light_color.r, "key light must be warm")
	_expect(sun != null and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL, "orthogonal shadow mode expected")
	var lights := main.find_children("*", "DirectionalLight3D", true, false)
	var shadow_lights := 0
	for light in lights:
		if (light as DirectionalLight3D).shadow_enabled:
			shadow_lights += 1
	_expect(shadow_lights == 1, "exactly one shadow-casting light allowed, got %d" % shadow_lights)

	# Пустой старт: реальный ForestView, 0 деревьев, без showcase/«Демо-участок».
	var forest_view := diorama.get_node_or_null("DioramaRoot/ForestView") as Node3D
	_expect(forest_view != null and forest_view.visible, "ForestView attached and visible for empty forest")
	_expect(not diorama.is_showcase(), "diorama must never be showcase")
	_expect(diorama.get_tree_count() == 0, "empty save must show 0 earned trees")
	_expect(_tree_instances(forest_view) == 0, "empty save must not draw any trees in the forest view")
	var stats: Dictionary = diorama.get_render_stats()
	_expect(int(stats.get("triangles", 0)) > 0 and int(stats.get("triangles", 999999)) <= 180000, "empty scene uses real terrain within 180k tris")
	_expect(int(stats.get("draw_calls_estimate", 999)) <= 70, "empty scene draw calls <=70, got %d" % int(stats.get("draw_calls_estimate", 999)))
	_expect(int(stats.get("textures", 1)) == 0, "no textures allowed")
	_expect(not bool(stats.get("showcase", true)), "empty scene stats showcase=false")
	_expect(int(stats.get("triangles_water", 0)) > 0, "empty start shows the field pond (ring1, from ForestField)")
	var home: Control = main.get_node("UI/Screen")
	var badge := home.find_child("ForestBadge", true, false) as Label
	_expect(badge != null and badge.text == "Ваш лес · 0", "empty badge must be 'Ваш лес · 0', got %s" % (badge.text if badge else "<null>"))
	_expect(not _all_label_texts(home).contains("Демо-участок"), "home must not contain stale 'Демо-участок'")
	var home_diorama_rect: Rect2 = home.get_diorama_rect()
	var panel := home.find_child("FocusSetupPanel", true, false) as Control
	_expect(panel != null and home_diorama_rect.end.y <= panel.get_global_rect().position.y + 0.5, "setup panel must not overlap the diorama area")
	var viewport_size: Vector2 = main.get_viewport().get_visible_rect().size
	await process_frame
	_check_fit(diorama, camera, viewport_size, "home-empty")
	var forest_view_id := forest_view.get_instance_id()

	# Auto-fit математика по размерам экрана.
	for case in [
		{"vp": Vector2(720, 1280), "rect": Rect2(12, 116, 696, 629)},
		{"vp": Vector2(720, 1600), "rect": Rect2(16, 120, 688, 900)},
		{"vp": Vector2(1080, 1920), "rect": Rect2(20, 140, 1040, 1100)},
	]:
		var cam := Camera3D.new()
		DioramaCameraScript.setup_camera(cam)
		var aabb: AABB = diorama.get_aabb()
		var rect: Rect2 = case["rect"]
		var vp: Vector2 = case["vp"]
		DioramaCameraScript.fit_to_aabb(cam, aabb, rect, vp, 1.08)
		var proj := DioramaCameraScript.projected_pixel_bounds(aabb, cam, vp)
		_expect(rect.grow(1.0).encloses(proj), "auto-fit failed for %s: rect=%s proj=%s" % [str(vp), str(rect), str(proj)])
		var center := proj.position + proj.size * 0.5
		var rect_center := rect.position + rect.size * 0.5
		_expect(absf(center.x - rect_center.x) < 2.0 and absf(center.y - rect_center.y) < 2.0, "camera must center AABB in effective rect for %s" % str(vp))
		cam.free()

	# Обычная сессия 25 мин: дерево видно в диораме сразу после завершения (до перехода домой).
	var start_button := home.find_child("StartButton", true, false) as Button
	start_button.pressed.emit()
	await process_frame
	clock.advance(25 * MIN)
	ui._process(0.3)
	await process_frame
	await process_frame
	_expect(diorama.get_tree_count() == 1 and _tree_instances(forest_view) == 1, "completed session must add the earned tree to the diorama immediately")
	_expect(badge.text == "Ваш лес · 1", "home badge updates to 'Ваш лес · 1' on completion, got %s" % badge.text)
	_expect(not bool(diorama.get_render_stats().get("showcase", true)), "earned forest is not showcase")
	_expect(int(diorama.get_render_stats().get("triangles_water", 0)) > 0, "1 tree keeps the field pond visible")
	var scales: Dictionary = _tree_scales_by_species(forest_view)
	var pine_scales: Array = scales.get("pine", [])
	_expect(pine_scales.size() == 1 and float(pine_scales[0]["scale"]) >= 0.5 * 0.94 - 0.001 and float(pine_scales[0]["scale"]) <= 0.5 * 1.06 + 0.001, "new ordinary pine sapling rendered ≈0.5×base (variation 0.94–1.06), got %s" % str(pine_scales))
	_expect(pine_scales.size() == 1 and float(pine_scales[0]["scale"]) >= 0.5 - 0.001, "new ordinary sapling is at least 0.5×base")
	# Возврат домой: тот же узел/деревья, ничего не пересоздаётся.
	(main.get_node("UI/CompleteScreen").find_child("CompleteHomeButton", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_expect((diorama.get_node_or_null("DioramaRoot/ForestView") as Node3D).get_instance_id() == forest_view_id, "returning home must not recreate ForestView")
	_expect(diorama.get_tree_count() == 1 and badge.text == "Ваш лес · 1", "home after completion keeps 1 tree and badge")
	_check_fit(diorama, camera, viewport_size, "home-1-sapling")

	# «Мой лес»: прозрачный оверлей, тот же лес, полный viewport, бейдж совпадает.
	var home_frame: Rect2 = diorama.get_frame_rect()
	(home.find_child("NavForest", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	var stub := main.get_node("UI/StubScreen")
	var overlay := stub.find_child("Overlay", true, false) as ColorRect
	_expect(not overlay.visible, "forest screen must be transparent over the 3D diorama")
	_expect(diorama.get_view_mode() == "forest", "diorama must switch to forest framing")
	_expect((diorama.get_node_or_null("DioramaRoot/ForestView") as Node3D).get_instance_id() == forest_view_id, "'Мой лес' must reuse the same ForestView")
	_expect(diorama.get_tree_count() == 1, "'Мой лес' must report the same 1 tree")
	var stub_badge := stub.find_child("ForestBadge", true, false) as Label
	_expect(stub_badge != null and stub_badge.text == "Ваш лес · 1", "'Мой лес' badge must be 'Ваш лес · 1', got %s" % (stub_badge.text if stub_badge else "<null>"))
	_expect(not _all_label_texts(stub).contains("Демо-участок"), "'Мой лес' must not contain stale 'Демо-участок'")
	var forest_frame: Rect2 = diorama.get_frame_rect()
	_expect(forest_frame.size.y > home_frame.size.y, "forest framing must use more vertical space than home framing")
	_check_fit(diorama, camera, viewport_size, "forest-1-sapling")
	(stub.find_child("BackButton", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	_expect(home.visible and badge.text == "Ваш лес · 1", "back to home keeps forest and badge")
	_check_fit(diorama, camera, viewport_size, "home-after-back")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup_dir(dir)


func _test_test_mode_all_species() -> void:
	var clock := TestClock.new()
	clock.utc_value = NOW_MS
	var dir := _dir_for("testmode")
	var main := _make_app(clock, dir)
	await process_frame
	await process_frame
	var ui = main.get_node("UI")
	var home: Control = main.get_node("UI/Screen")
	var complete: Control = main.get_node("UI/CompleteScreen")
	var stub: Control = main.get_node("UI/StubScreen")
	var diorama := main.get_node("Diorama")
	var forest_view := diorama.get_node("DioramaRoot/ForestView") as Node3D
	var badge := home.find_child("ForestBadge", true, false) as Label
	for i in range(SPECIES_9.size()):
		var sp: String = SPECIES_9[i]
		(home.find_child("Species_%s" % sp, true, false) as Button).pressed.emit()
		await process_frame
		(home.find_child("Duration1Test", true, false) as Button).pressed.emit()
		await process_frame
		(home.find_child("StartButton", true, false) as Button).pressed.emit()
		await process_frame
		clock.advance(MIN)
		ui._process(0.3)
		await process_frame
		await process_frame
		_expect(str(ui.controller.get_snapshot().get("state", "")) == "completed", "%s test 1-min session completes" % sp)
		_expect(diorama.get_tree_count() == i + 1 and _tree_instances(forest_view) == i + 1, "%s test 1-min adds 1 tree immediately (%d)" % [sp, i + 1])
		_expect(badge.text == "Ваш лес · %d" % (i + 1), "badge after %s test = 'Ваш лес · %d', got %s" % [sp, i + 1, badge.text])
		var counts: Dictionary = diorama.get_render_stats().get("species_counts", {})
		_expect(int(counts.get(sp, 0)) == 1, "species_counts includes adult test %s" % sp)
		var scales: Dictionary = _tree_scales_by_species(forest_view)
		var sp_scales: Array = scales.get(sp, [])
		var base_scale: float = float(ForestGrowth.BASE_SCALES[sp])
		var all_adult := sp_scales.size() >= 1
		for entry in sp_scales:
			var sc: float = float(entry["scale"])
			if sc < base_scale * 0.94 - 0.001 or sc > base_scale * 1.06 + 0.001 or int(entry["lod"]) != 0:
				all_adult = false
		_expect(all_adult, "%s test tree rendered fully adult (scale=base×variation 0.94–1.06, LOD0)" % sp)
		# Экран завершения: 1 мин, вид, +1 дерево, пометка тестового режима.
		_expect(complete.visible, "complete screen visible after %s test" % sp)
		_expect((complete.find_child("Minutes", true, false) as Label).text == "1 мин", "complete shows 1 min")
		_expect((complete.find_child("SpeciesName", true, false) as Label).text == str(LABELS[sp]), "complete shows species %s" % sp)
		var reward_text := (complete.find_child("RewardSummary", true, false) as Label).text
		_expect(reward_text.contains("1 дерево"), "test reward summary shows 1 tree, got %s" % reward_text)
		_expect((complete.find_child("TestModeNote", true, false) as Label).visible, "test mode note visible for test session")
		var grown := complete.find_child("GrownSapling", true, false)
		_expect(grown != null and str(grown.get("species_id")) == sp, "GrownSapling shows species %s" % sp)
		(complete.find_child("CompleteHomeButton", true, false) as Button).pressed.emit()
		await process_frame
		await process_frame
		(home.find_child("NavForest", true, false) as Button).pressed.emit()
		await process_frame
		await process_frame
		_expect(diorama.get_tree_count() == i + 1 and _tree_instances(forest_view) == i + 1, "'Мой лес' shows %d tree(s)" % (i + 1))
		_expect((stub.find_child("ForestBadge", true, false) as Label).text == "Ваш лес · %d" % (i + 1), "'Мой лес' badge matches on %s" % sp)
		(stub.find_child("BackButton", true, false) as Button).pressed.emit()
		await process_frame
		await process_frame
	_expect(badge.text == "Ваш лес · 9", "final badge 'Ваш лес · 9', got %s" % badge.text)
	var viewport_size: Vector2 = main.get_viewport().get_visible_rect().size
	_check_fit(diorama, main.get_node("Diorama/Camera"), viewport_size, "home-9-adult")
	var stats9: Dictionary = diorama.get_render_stats()
	_expect(bool(stats9.get("within_budget", false)) and int(stats9.get("triangles", 999999)) <= 180000 and int(stats9.get("draw_calls_forest", 999)) <= 70, "9 adult trees within budgets: %s" % str(stats9.get("triangles")))
	_expect(int(stats9.get("triangles_water", 0)) > 0, "9 trees keep the field pond visible")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup_dir(dir)


func _test_restart_and_expansion() -> void:
	# Рестарт: обычная сессия (25 мин) → дерево сохраняется и показывается из state.json; бейдж совпадает.
	var clock := TestClock.new()
	clock.utc_value = NOW_MS
	var dir := _dir_for("restart")
	var main := _make_app(clock, dir)
	await process_frame
	await process_frame
	var ui = main.get_node("UI")
	var home: Control = main.get_node("UI/Screen")
	(home.find_child("Species_oak", true, false) as Button).pressed.emit()
	await process_frame
	(home.find_child("Duration25", true, false) as Button).pressed.emit()
	await process_frame
	(home.find_child("StartButton", true, false) as Button).pressed.emit()
	await process_frame
	clock.advance(25 * MIN)
	ui._process(0.3)
	await process_frame
	await process_frame
	var diorama := main.get_node("Diorama")
	var first_scales: Dictionary = _tree_scales_by_species(diorama.get_node("DioramaRoot/ForestView"))
	var first_origin: Vector3 = first_scales["oak"][0]["origin"]
	_expect(diorama.get_tree_count() == 1, "ordinary 25-min session yields 1 oak tree")
	main.queue_free()
	await process_frame
	await process_frame
	var clock2 := TestClock.new()
	clock2.utc_value = clock.utc_value
	var main2 := _make_app(clock2, dir)
	await process_frame
	await process_frame
	await process_frame
	var diorama2 := main2.get_node("Diorama")
	var home2: Control = main2.get_node("UI/Screen")
	_expect(diorama2.get_tree_count() == 1 and _tree_instances(diorama2.get_node("DioramaRoot/ForestView")) == 1, "restart restores 1 oak tree into the diorama")
	_expect((home2.find_child("ForestBadge", true, false) as Label).text == "Ваш лес · 1", "restart restores badge 'Ваш лес · 1'")
	var restored: Dictionary = _tree_scales_by_species(diorama2.get_node("DioramaRoot/ForestView"))
	_expect(restored.has("oak") and (restored["oak"][0]["origin"] as Vector3).distance_to(first_origin) < 0.001, "restart keeps tree coordinates")

	# Расширение до 100 деревьев: auto-fit и бюджеты на кольце >= 3.
	var forest := {
		"seed": 0, "generator_version": 2,
		"bounds": {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0},
		"trees": [
			{"id": "t0", "species": "pine", "x": -2.0, "z": 1.5, "variation_seed": 3, "planted_utc_ms": NOW_MS - 8 * DAY, "growth_floor": 0},
		],
	}
	for i in SPECIES_9.size():
		TreePlacement.place_trees(forest, 11, SPECIES_9[i], NOW_MS - 30 * DAY, "exp_" + SPECIES_9[i])
	_expect((forest.trees as Array).size() == 100, "expansion fixture has 100 trees")
	diorama2.set_forest_state(forest, clock2.utc_value)
	await process_frame
	await process_frame
	var stats100: Dictionary = diorama2.get_render_stats()
	_expect(int(stats100.get("built_ring", 0)) >= 3, "100 trees expand territory to ring>=3, got %d" % int(stats100.get("built_ring", 0)))
	_expect(int(stats100.get("tree_count", 0)) == 100, "expanded diorama shows all 100 trees")
	_expect(bool(stats100.get("within_budget", false)), "100-tree forest within budget")
	_expect(int(stats100.get("draw_calls_forest", 999)) <= 70, "100-tree forest forest draw calls <=70")
	await process_frame
	_check_fit(diorama2, main2.get_node("Diorama/Camera"), main2.get_viewport().get_visible_rect().size, "home-100-trees")
	(home2.find_child("NavForest", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	_check_fit(diorama2, main2.get_node("Diorama/Camera"), main2.get_viewport().get_visible_rect().size, "forest-100-trees")
	main2.queue_free()
	await process_frame
	await process_frame
	_cleanup_dir(dir)
