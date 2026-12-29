extends RefCounted
## Headless-проверки визуальной интеграции этапов 004–005 (src/forest/**): меши, батчи, бюджеты,
## LOD, старые координаты, скрытые чанки, животные/анимации/лимиты, интеграция Diorama.

const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const DioramaScene = preload("res://src/forest/diorama.tscn")
const BASE_UTC := 1_700_000_000_000
const DAY := 86_400_000
const MIN := 60_000


static func run(t) -> void:
	run_tree_meshes_and_chunks(t)
	run_undergrowth_and_rocks(t)
	run_forest_view_budgets(t)
	run_wildlife_visuals(t)
	run_diorama_integration(t)


static func _mesh_tris(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	return mesh.get_faces().size() / 3


static func _make_forest(seed_value: int, tree_count: int) -> Dictionary:
	var forest: Dictionary = ForestState.defaults(seed_value)
	if tree_count > 0:
		TreePlacement.place_trees(forest, tree_count, "pine", BASE_UTC, "vis")
	return forest


static func run_tree_meshes_and_chunks(t) -> void:
	t.begin("visual/tree mesh library LOD0/LOD1 and budgets")
	TreeMeshLibrary.clear_cache()
	for sp in ["pine", "oak", "birch"]:
		for variant in range(3):
			var lod0: ArrayMesh = TreeMeshLibrary.get_tree_mesh(sp, variant, 0, 3)
			var lod1: ArrayMesh = TreeMeshLibrary.get_tree_mesh(sp, variant, 1, 3)
			t.check(lod0 != null, "%s v%d lod0 mesh" % [sp, variant])
			t.check(lod1 != null, "%s v%d lod1 mesh" % [sp, variant])
			t.check(_mesh_tris(lod0) > 0 and _mesh_tris(lod0) <= 260, "%s v%d lod0 tris <=260 (got %d)" % [sp, variant, _mesh_tris(lod0)])
			t.check(_mesh_tris(lod1) > 0 and _mesh_tris(lod1) <= 60, "%s v%d lod1 tris <=60 (got %d)" % [sp, variant, _mesh_tris(lod1)])
			t.check(_mesh_tris(lod1) < _mesh_tris(lod0), "%s v%d lod1 lighter than lod0" % [sp, variant])
			var sapling: ArrayMesh = TreeMeshLibrary.get_tree_mesh(sp, variant, 0, 0)
			t.check(sapling == lod1, "%s stage<=1 uses simplified LOD1 mesh" % sp)
			var again: ArrayMesh = TreeMeshLibrary.get_tree_mesh(sp, variant, 0, 3)
			t.check(again == lod0, "%s v%d mesh cached/reused" % [sp, variant])
	var arrays: Array = TreeMeshLibrary.get_tree_mesh("pine", 0, 0, 3).surface_get_arrays(0)
	t.check(arrays[Mesh.ARRAY_COLOR] != null, "tree mesh has vertex colors")
	t.check(arrays[Mesh.ARRAY_NORMAL] != null, "tree mesh has normals")
	t.check(TreeMeshLibrary.get_tree_mesh("cactus", 0, 0, 3) != null, "unknown species falls back to pine")

	t.begin("visual/chunk mesher ground/water/rocks")
	var g0: ArrayMesh = ChunkMesher.build_ground_mesh(12345, 2, 0, 0, 0)
	var g1: ArrayMesh = ChunkMesher.build_ground_mesh(12345, 2, 0, 0, 1)
	t.eq(_mesh_tris(g0), 512, "ground chunk LOD0 = 16x16 cells = 512 tris")
	t.eq(_mesh_tris(g1), 32, "ground chunk LOD1 = 4x4 cells = 32 tris")
	t.check(g0.get_aabb().size.x > 3.99 and g0.get_aabb().size.x < 4.01, "ground chunk 4m width")
	t.check(g0.get_aabb().size.z > 3.99 and g0.get_aabb().size.z < 4.01, "ground chunk 4m depth")
	var g0_again: ArrayMesh = ChunkMesher.build_ground_mesh(12345, 2, 0, 0, 0)
	t.check(g0.get_faces() == g0_again.get_faces(), "ground mesh deterministic")
	var inner: Array = [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]
	var merged: ArrayMesh = ChunkMesher.build_ground_mesh_for_chunks(12345, 2, inner, 0)
	t.eq(_mesh_tris(merged), 4 * 512, "merged ground 4 chunks = 2048 tris")
	var water: ArrayMesh = ChunkMesher.build_water_mesh(1, 2, ForestConfig.bounds_for_ring(3), 1.0)
	t.check(water != null, "seed 1 ring3 has water mesh")
	if water != null:
		t.check(_mesh_tris(water) > 0 and _mesh_tris(water) <= 2000, "water mesh tris within budget (got %d)" % _mesh_tris(water))
		var warrs: Array = water.surface_get_arrays(0)
		var verts: PackedVector3Array = warrs[Mesh.ARRAY_VERTEX]
		var flat := true
		for v in verts:
			if absf(v.y - (ForestField.WATER_LEVEL + 0.008)) > 0.001:
				flat = false
				break
		t.check(flat, "water mesh flat at WATER_LEVEL")
		t.check(warrs[Mesh.ARRAY_COLOR] != null, "water has vertex colors")
	var dry_water: ArrayMesh = ChunkMesher.build_water_mesh(6, 2, ForestConfig.bounds_for_ring(3), 1.0)
	t.check(dry_water == null, "seed 6 ring3 dry -> no water mesh")
	var rock_mesh: ArrayMesh = ChunkMesher.build_rock_mesh()
	t.check(rock_mesh != null and _mesh_tris(rock_mesh) <= 24, "rock mesh <= 24 tris")
	var rchunks: Array = ForestConfig.chunks_up_to_ring(3)
	var rocks_a: Array = ChunkMesher.build_rock_instances(1, 2, rchunks, 200)
	var rocks_b: Array = ChunkMesher.build_rock_instances(1, 2, rchunks, 200)
	t.check(rocks_a.size() > 0 and rocks_a.size() <= 200, "rock instances <= 200")
	t.eq(rocks_a.size(), rocks_b.size(), "rock instances deterministic count")
	if rocks_a.size() > 0:
		t.check((rocks_a[0] as Transform3D).origin.is_equal_approx((rocks_b[0] as Transform3D).origin), "rock instances deterministic transform")
	var rocks_small: Array = ChunkMesher.build_rock_instances(1, 2, rchunks, 5)
	t.check(rocks_small.size() <= 5, "rock max_instances respected")


static func run_undergrowth_and_rocks(t) -> void:
	t.begin("visual/undergrowth meshes <=12 tris and transforms")
	UndergrowthMesher.clear_cache()
	var total_kind_tris := 0
	for kind in UndergrowthMesher.KINDS:
		var mesh: ArrayMesh = UndergrowthMesher.get_mesh(kind)
		var tris: int = UndergrowthMesher.mesh_triangles(kind)
		t.check(mesh != null and tris > 0 and tris <= 12, "undergrowth %s tris 1..12 (got %d)" % [kind, tris])
		total_kind_tris += tris
	var forest: Dictionary = _make_forest(12345, 10)
	var chunks: Array = ForestConfig.chunks_up_to_ring(1)
	var batches_a: Dictionary = UndergrowthMesher.batch_transforms(12345, 2, chunks)
	var batches_b: Dictionary = UndergrowthMesher.batch_transforms(12345, 2, chunks)
	t.eq(batches_a.keys(), batches_b.keys(), "undergrowth batch kinds deterministic")
	var count_items := 0
	for kind in batches_a:
		var xforms: Array = batches_a[kind]
		count_items += xforms.size()
		t.eq(xforms.size(), (batches_b[kind] as Array).size(), "undergrowth %s count deterministic" % kind)
		for xf in xforms:
			var o: Vector3 = (xf as Transform3D).origin
			t.check(o.x >= -4.0 and o.x < 4.0 and o.z >= -4.5 and o.z <= 4.5, "undergrowth instance near ring1 bounds")
	t.check(count_items > 0, "ring1 chunks have undergrowth instances")
	# Внешние кольца разрежены: один чанк ring 10 даёт <= 3 предметов.
	var outer_chunks: Array = [Vector2i(9, 9)]
	var outer_batches: Dictionary = UndergrowthMesher.batch_transforms(12345, 2, outer_chunks)
	var outer_count := 0
	for kind in outer_batches:
		outer_count += (outer_batches[kind] as Array).size()
	t.check(outer_count <= 3, "outer ring chunk undergrowth sparse <=3 (got %d)" % outer_count)


static func run_forest_view_budgets(t) -> void:
	t.begin("visual/ForestView showcase/earned, chunks, budgets")
	ForestField.clear_cache()
	TreeMeshLibrary.clear_cache()
	UndergrowthMesher.clear_cache()
	var view := ForestView.new()
	add_child_safe(view)
	var empty_info: Dictionary = view.sync_from_state({}, BASE_UTC)
	t.eq(empty_info.get("showcase", true), false, "empty forest -> not showcase")
	t.eq(view.visible, true, "empty forest view visible")
	t.eq(int(empty_info.get("tree_count", -1)), 0, "empty forest tree_count 0")
	t.check(int(empty_info.get("triangles", 0)) > 0, "empty forest builds real terrain")

	var f3: Dictionary = _make_forest(4242, 3)
	var info3: Dictionary = view.sync_from_state(f3, BASE_UTC + 7 * DAY)
	t.eq(info3.get("showcase", true), false, "earned forest not showcase")
	t.eq(int(info3.get("tree_count", 0)), 3, "earned tree_count 3")
	t.eq(int(info3.get("chunks_built", 0)), 4, "ring1 builds 4 chunks only (hidden chunks not built)")
	t.eq(int(info3.get("built_ring", 0)), 1, "built ring 1")
	t.check(int(info3.get("draw_calls_estimate", 999)) <= 70, "earned small draw calls <=70")
	t.check(int(info3.get("triangles", 999999)) <= 180000, "earned small triangles <=180k")
	var species_counts: Dictionary = info3.get("species_counts", {})
	t.eq(int(species_counts.get("pine", 0)), 3, "species counts pine 3")
	t.check(view.get_node_or_null("GroundLod0").mesh != null, "ground LOD0 mesh built")
	t.check(view.get_node_or_null("Trees") != null, "tree batches container exists")
	var batch_nodes: Array = view.get_node_or_null("Trees").get_children()
	t.check(batch_nodes.size() > 0 and batch_nodes.size() <= 18, "tree batches <=18")
	for node in batch_nodes:
		t.check(node is MultiMeshInstance3D, "tree batch is MultiMeshInstance3D")
		t.check(node.multimesh is MultiMesh and node.multimesh.instance_count > 0, "tree batch has instances")
	# Determinism / повторный вызов не меняет координаты.
	var info3b: Dictionary = view.sync_from_state(f3, BASE_UTC + 7 * DAY)
	t.eq(int(info3b.get("tree_count", 0)), 3, "repeat sync tree count")
	t.eq(int(info3b.get("chunks_built", 0)), 4, "repeat sync chunks")
	t.eq(int(info3b.get("triangles", 0)), int(info3.get("triangles", 0)), "repeat sync same triangles")
	# Рост: старые деревья увеличивают масштаб, координаты x/z не меняются.
	var f_grow := {
		"seed": 4242, "generator_version": 2, "bounds": ForestConfig.bounds_for_ring(1),
		"trees": [{"id": "t1", "species": "pine", "x": -1.5, "z": 0.5, "variation_seed": 7, "planted_utc_ms": BASE_UTC, "growth_floor": 0}],
	}
	var g_young: Dictionary = view.sync_from_state(f_grow, BASE_UTC)
	var scale_young: float = _first_tree_scale(view)
	var pos_young: Vector3 = _first_tree_origin(view)
	var g_old: Dictionary = view.sync_from_state(f_grow, BASE_UTC + 7 * DAY)
	var scale_old: float = _first_tree_scale(view)
	var pos_old: Vector3 = _first_tree_origin(view)
	t.check(scale_old > scale_young, "tree visual scale grows with calendar age")
	t.check(absf(pos_old.x - (-1.5)) < 0.001 and absf(pos_old.z - 0.5) < 0.001, "tree x/z coordinate stays stable")
	t.check(absf(pos_old.x - pos_young.x) < 0.001 and absf(pos_old.z - pos_young.z) < 0.001, "tree does not move while growing")
	t.check(int(g_old.get("tree_count", 0)) == 1, "growth sync keeps tree count")
	# LOD: внутреннее кольцо LOD0, внешнее LOD1.
	var f_lod := {
		"seed": 7, "generator_version": 2, "bounds": ForestConfig.bounds_for_ring(6),
		"trees": [
			{"id": "in", "species": "oak", "x": 0.5, "z": 0.5, "variation_seed": 11, "planted_utc_ms": BASE_UTC - 9 * DAY, "growth_floor": 0},
			{"id": "out", "species": "oak", "x": 19.5, "z": 0.5, "variation_seed": 23, "planted_utc_ms": BASE_UTC - 9 * DAY, "growth_floor": 0},
		],
	}
	var lod_info: Dictionary = view.sync_from_state(f_lod, BASE_UTC)
	var lods := {}
	for bn in view.get_node_or_null("Trees").get_children():
		lods[int(bn.get_meta("lod", -1))] = true
		t.check(bn.get_meta("species", "") == "oak", "batch species oak")
	t.check(lods.has(0) and lods.has(1), "inner and outer trees use different LOD batches")
	t.eq(int(lod_info.get("built_ring", 0)), ForestConfig.required_ring(2) if false else ForestConfig.ring_for_bounds(f_lod.bounds), "ring follows bounds")
	t.check(int(lod_info.get("chunks_built", 0)) == 4 * 36, "ring6 has 4*6^2 = 144 chunks")
	# При расширении листаются только раскрытые чанки, старые координаты не меняются.
	var f10: Dictionary = _make_forest(12345, 10)
	var info10: Dictionary = view.sync_from_state(f10, BASE_UTC + DAY)
	t.eq(int(info10.get("chunks_built", 0)), 4, "10 trees ring1 -> 4 chunks")
	var old_origins: Array = _all_tree_origins(view)
	var f11: Dictionary = f10.duplicate(true)
	TreePlacement.place_trees(f11, 1, "pine", BASE_UTC, "vis2")
	var info11: Dictionary = view.sync_from_state(f11, BASE_UTC + DAY)
	t.eq(int(info11.get("chunks_built", 0)), 4, "11 trees still ring1")
	var new_origins: Array = _all_tree_origins(view)
	var preserved := true
	for o in old_origins:
		var found := false
		for n in new_origins:
			if (n as Vector3).distance_to(o as Vector3) < 0.001:
				found = true
				break
		if not found:
			preserved = false
			break
	t.check(preserved, "old tree transforms preserved after adding a tree")
	view.free()

	# 1000 деревьев: бюджеты всех компонентов и скрытые чанки.
	ForestField.clear_cache()
	TreeMeshLibrary.clear_cache()
	UndergrowthMesher.clear_cache()
	var f1000: Dictionary = ForestState.defaults(12345)
	var placed: Array = TreePlacement.place_trees(f1000, 1000, "pine", BASE_UTC, "vis")
	t.eq(placed.size(), 1000, "1000 trees placed for visual budget")
	var big_view := ForestView.new()
	add_child_safe(big_view)
	var info1000: Dictionary = big_view.sync_from_state(f1000, BASE_UTC + 30 * DAY)
	t.eq(int(info1000.get("tree_count", 0)), 1000, "1000 visual trees")
	t.eq(int(info1000.get("built_ring", 0)), 10, "ring10 built")
	t.eq(int(info1000.get("chunks_built", 0)), 400, "ring10 builds exactly 400 revealed chunks (no ring11)")
	t.check(int(info1000.get("draw_calls_estimate", 999)) <= 70, "1000 trees draw calls <=70 (got %d)" % int(info1000.get("draw_calls_estimate", 999)))
	t.check(int(info1000.get("triangles", 999999)) <= 180000, "1000 trees total tris <=180k (got %d)" % int(info1000.get("triangles", 999999)))
	t.check(int(info1000.get("triangles_ground", 999999)) <= 25000, "ground tris <=25k (got %d)" % int(info1000.get("triangles_ground", 999999)))
	t.check(int(info1000.get("triangles_water", 999999)) <= 2000, "water tris <=2k (got %d)" % int(info1000.get("triangles_water", 999999)))
	t.check(int(info1000.get("triangles_rocks", 999999)) <= 5000, "rocks tris <=5k (got %d)" % int(info1000.get("triangles_rocks", 999999)))
	t.check(int(info1000.get("triangles_undergrowth", 999999)) <= 25000, "undergrowth tris <=25k (got %d)" % int(info1000.get("triangles_undergrowth", 999999)))
	t.check(int(info1000.get("triangles_trees", 999999)) <= 120000, "tree tris <=120k (got %d)" % int(info1000.get("triangles_trees", 999999)))
	t.check(int(info1000.get("tree_batches", 999)) <= 18, "tree batches <=18")
	t.check(int(info1000.get("undergrowth_batches", 999)) <= 7, "undergrowth batches <=7")
	t.check(int(info1000.get("rocks_instances", 999)) <= 200, "rock instances <=200")
	t.check(bool(info1000.get("within_budget", false)), "within_budget true")
	# Детерминизм визуала: повторный независимый просмотр даёт те же координаты/бюджеты.
	var big_view2 := ForestView.new()
	add_child_safe(big_view2)
	var info1000b: Dictionary = big_view2.sync_from_state(f1000, BASE_UTC + 30 * DAY)
	t.eq(int(info1000b.get("triangles", 0)), int(info1000.get("triangles", 0)), "1000 trees triangles deterministic")
	t.eq(int(info1000b.get("draw_calls_estimate", 0)), int(info1000.get("draw_calls_estimate", 0)), "1000 trees draw calls deterministic")
	t.eq(_all_tree_origins(big_view2), _all_tree_origins(big_view), "1000 tree transforms deterministic")
	big_view.free()
	big_view2.free()

	# Stage 008: 1000 mixed trees across all 9 species — budget is <=54 tree batches and <=70 draw calls.
	ForestField.clear_cache()
	TreeMeshLibrary.clear_cache()
	UndergrowthMesher.clear_cache()
	var f_mix: Dictionary = ForestState.defaults(54321)
	var mix_species := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
	var placed_mix := 0
	for i in mix_species.size():
		var want: int = 112 if i < 8 else 104
		placed_mix += TreePlacement.place_trees(f_mix, want, mix_species[i], BASE_UTC, "mix_" + mix_species[i]).size()
	t.eq(placed_mix, 1000, "1000 mixed 9-species trees placed")
	var mix_view := ForestView.new()
	add_child_safe(mix_view)
	var info_mix: Dictionary = mix_view.sync_from_state(f_mix, BASE_UTC + 30 * DAY)
	t.eq(int(info_mix.get("tree_count", 0)), 1000, "1000 mixed visual trees")
	t.eq(int(ForestView.MAX_DRAW_CALLS), 70, "ForestView draw-call budget is 70")
	t.check(int(info_mix.get("draw_calls_estimate", 999)) <= 70, "9-species 1000 trees draw calls <=70 (got %d)" % int(info_mix.get("draw_calls_estimate", 999)))
	t.check(int(info_mix.get("tree_batches", 999)) <= 54, "9-species tree batches <=54 (got %d)" % int(info_mix.get("tree_batches", 999)))
	t.check(int(info_mix.get("triangles", 999999)) <= 180000, "9-species 1000 trees total tris <=180k (got %d)" % int(info_mix.get("triangles", 999999)))
	t.check(int(info_mix.get("triangles_trees", 999999)) <= 120000, "9-species tree tris <=120k (got %d)" % int(info_mix.get("triangles_trees", 999999)))
	t.check(bool(info_mix.get("within_budget", false)), "9-species 1000 trees within_budget true")
	var mix_counts: Dictionary = info_mix.get("species_counts", {})
	var mix_sum := 0
	for sp in mix_species:
		var sp_count := int(mix_counts.get(sp, 0))
		t.check(sp_count > 0, "9-species counts include %s (%d)" % [sp, sp_count])
		mix_sum += sp_count
	t.eq(mix_sum, 1000, "9-species species_counts sum to 1000")
	mix_view.free()


static func add_child_safe(node: Node) -> void:
	# В тестах узлы не обязаны быть в дереве; для MultiMesh/MeshInstance достаточно владения.
	pass


static func _batch_transforms(bn: Node) -> Array:
	# В headless dummy-рендерере MultiMesh не хранит трансформы, поэтому читаем метаданные батча.
	if bn.has_meta("instance_transforms"):
		return bn.get_meta("instance_transforms")
	var result: Array = []
	if bn is MultiMeshInstance3D and bn.multimesh != null:
		for i in range(bn.multimesh.instance_count):
			result.append(bn.multimesh.get_instance_transform(i))
	return result


static func _first_tree_origin(view: Node) -> Vector3:
	var trees := view.get_node_or_null("Trees")
	if trees == null:
		return Vector3.ZERO
	for bn in trees.get_children():
		var xs: Array = _batch_transforms(bn)
		if not xs.is_empty():
			return (xs[0] as Transform3D).origin
	return Vector3.ZERO


static func _first_tree_scale(view: Node) -> float:
	var trees := view.get_node_or_null("Trees")
	if trees == null:
		return 0.0
	for bn in trees.get_children():
		var xs: Array = _batch_transforms(bn)
		if not xs.is_empty():
			return (xs[0] as Transform3D).basis.get_scale().y
	return 0.0


static func _all_tree_origins(view: Node) -> Array:
	var result: Array = []
	var trees := view.get_node_or_null("Trees")
	if trees == null:
		return result
	for bn in trees.get_children():
		for xf_v in _batch_transforms(bn):
			result.append((xf_v as Transform3D).origin)
	result.sort_custom(func(a, b):
		if absf((a as Vector3).x - (b as Vector3).x) > 0.0001:
			return (a as Vector3).x < (b as Vector3).x
		return (a as Vector3).z < (b as Vector3).z
	)
	return result


static func run_wildlife_visuals(t) -> void:
	t.begin("visual/AnimalShapes 13 species budgets/determinism")
	AnimalShapes.clear_cache()
	t.eq(AnimalShapes.COLORS.size(), 13, "13 species shapes")
	for sp in WildlifeConfig.SPECIES_ORDER:
		var lower: Dictionary = AnimalShapes.build(sp, 0)
		t.check(lower.body != null, "%s body mesh" % sp)
		var tris: int = int(lower.triangles)
		t.check(tris > 0 and tris <= AnimalShapes.budget_for(sp), "%s tris <= budget %d (got %d)" % [sp, AnimalShapes.budget_for(sp), tris])
		t.check(float(lower.size_m) > 0.0, "%s size positive" % sp)
		var lower2: Dictionary = AnimalShapes.build(sp, 0)
		t.check(lower2 == lower, "%s cached/deterministic" % sp)
	var rabbit_tris: int = int(AnimalShapes.build("rabbit", 1).triangles)
	var fox_tris: int = int(AnimalShapes.build("fox", 1).triangles)
	var deer_tris: int = int(AnimalShapes.build("deer", 1).triangles)
	t.check(rabbit_tris <= 180 and fox_tris <= 260 and deer_tris <= 380, "base species budgets rabbit<=180 fox<=260 deer<=380")
	t.check(rabbit_tris != fox_tris or int(AnimalShapes.build("rabbit", 0).size_m) != int(AnimalShapes.build("fox", 0).size_m) or AnimalShapes.COLORS.rabbit != AnimalShapes.COLORS.fox, "rabbit/fox distinct")
	t.check(AnimalShapes.COLORS.rabbit != AnimalShapes.COLORS.deer and AnimalShapes.COLORS.fox != AnimalShapes.COLORS.deer, "base species colors distinct")
	t.check(AnimalShapes.build("unknown_species", 0).body != null, "unknown species falls back safely")

	t.begin("visual/AnimalAnimator states, no sliding, no death")
	var body := Node3D.new()
	var head := Node3D.new()
	var legs := Node3D.new()
	var parts := {"body": body, "head": head, "legs": legs, "size_m": 0.85}
	var anim := AnimalAnimator.new()
	anim.update("idle", Vector2.ZERO, 0.25, parts)
	t.check(body.position.length() > 0.0 or head.position.length() > 0.0, "idle breathing moves parts")
	body.position = Vector3.ZERO; head.position = Vector3.ZERO; legs.position = Vector3.ZERO; body.scale = Vector3.ONE; body.rotation = Vector3.ZERO; legs.rotation = Vector3.ZERO
	anim = AnimalAnimator.new()
	anim.update("roam", Vector2.ZERO, 0.25, parts)
	var phase_still: float = anim.get_phase()
	anim.update("roam", Vector2.ZERO, 0.25, parts)
	t.eq(anim.get_phase(), phase_still, "no movement/speed -> phase does not advance (no sliding)")
	t.check(absf(legs.rotation.x) < 0.0001, "legs not swinging when speed zero")
	body.position = Vector3.ZERO; head.position = Vector3.ZERO; legs.position = Vector3.ZERO; body.scale = Vector3.ONE; body.rotation = Vector3.ZERO; legs.rotation = Vector3.ZERO
	anim = AnimalAnimator.new()
	anim.update("roam", Vector2(0.8, 0.0), 0.25, parts)
	var phase_walk: float = anim.get_phase()
	anim.update("roam", Vector2(0.8, 0.0), 0.25, parts)
	t.check(anim.get_phase() > phase_walk and phase_walk > 0.0, "walk cycle advances with distance")
	t.check(absf(legs.rotation.x) > 0.01, "legs swing while moving")
	body.position = Vector3.ZERO; head.position = Vector3.ZERO; legs.position = Vector3.ZERO; body.scale = Vector3.ONE; body.rotation = Vector3.ZERO; legs.rotation = Vector3.ZERO
	anim = AnimalAnimator.new()
	anim.update("flee", Vector2(2.2, 0.0), 0.25, parts)
	t.check(anim.get_phase() > 0.0 and absf(legs.rotation.x) > 0.05, "run state animates faster")
	body.position = Vector3.ZERO; head.position = Vector3.ZERO; legs.position = Vector3.ZERO; body.scale = Vector3.ONE; body.rotation = Vector3.ZERO; legs.rotation = Vector3.ZERO
	anim = AnimalAnimator.new()
	anim.update("rest", Vector2.ZERO, 0.25, parts)
	t.check(body.position.y < -0.01, "rest lowers body")
	t.check(body.scale.y < 1.0, "rest compresses body")
	body.position = Vector3.ZERO; head.position = Vector3.ZERO; legs.position = Vector3.ZERO; body.scale = Vector3.ONE; body.rotation = Vector3.ZERO; legs.rotation = Vector3.ZERO
	anim = AnimalAnimator.new()
	anim.update("feed", Vector2.ZERO, 0.25, parts)
	t.check(head.position.y < -0.01, "feed lowers head")
	body.position = Vector3.ZERO; head.position = Vector3.ZERO; legs.position = Vector3.ZERO; body.scale = Vector3.ONE; body.rotation = Vector3.ZERO; legs.rotation = Vector3.ZERO
	anim = AnimalAnimator.new()
	anim.update("drink", Vector2.ZERO, 0.25, parts)
	t.check(head.position.y < -0.01, "drink lowers head")
	body.position = Vector3.ZERO; head.position = Vector3.ZERO; legs.position = Vector3.ZERO; body.scale = Vector3.ONE; body.rotation = Vector3.ZERO; legs.rotation = Vector3.ZERO
	anim = AnimalAnimator.new()
	anim.update("shelter", Vector2.ZERO, 0.25, parts)
	t.check(body.position.y < -0.01 and body.scale.y < 1.0, "shelter lowers/hides body")
	anim.update("dead", Vector2.ZERO, 0.25, parts)
	anim.update("hurt", Vector2.ZERO, 0.25, {"body": null, "head": null, "legs": null, "size_m": 0.5})
	t.check(true, "unknown/death state and null parts handled without crash")
	body.free()
	head.free()
	legs.free()

	t.begin("visual/AnimalVisual heading/height and parts")
	var vis := AnimalVisual.new()
	vis.setup("fox", 7, null)
	t.check(vis.get_mesh_instance_count() >= 1 and vis.get_mesh_instance_count() <= 3, "animal uses <=3 mesh instances")
	t.check(vis.get_triangles() > 0 and vis.get_triangles() <= 260, "fox visual within tris budget")
	vis.apply({"id": 1, "species": "fox", "x": 1.0, "z": 2.0, "prev_x": 1.0, "prev_z": 2.0, "state": "idle", "heading_x": 1.0, "heading_z": 0.0}, 1.0, 0.25, 12345, 2)
	t.check(absf(vis.rotation.y) < 0.001, "heading +X -> yaw 0")
	var expected_y: float = ForestField.height_at(1.0, 2.0, 12345, 2)
	t.check(absf(vis.position.y - (expected_y + 0.015)) < 0.01, "animal sits on ForestField height")
	vis.apply({"id": 1, "species": "fox", "x": 1.0, "z": 2.0, "prev_x": 1.0, "prev_z": 2.0, "state": "idle", "heading_x": 0.0, "heading_z": 1.0}, 1.0, 0.25, 12345, 2)
	t.check(absf(vis.rotation.y - (-PI / 2.0)) < 0.001, "heading +Z -> yaw -90deg")
	vis.free()
	var duck_vis := AnimalVisual.new()
	duck_vis.setup("duck", 1, null)
	duck_vis.apply({"id": 2, "species": "duck", "x": 0.25, "z": 0.25, "prev_x": 0.25, "prev_z": 0.25, "state": "idle"}, 1.0, 0.25, 1, 2)
	t.check(duck_vis.position.y >= ForestField.WATER_LEVEL, "duck floats at water level or above")
	duck_vis.free()
	var air_vis := AnimalVisual.new()
	air_vis.setup("butterfly", 1, null)
	air_vis.apply({"id": 3, "species": "butterfly", "x": 0.25, "z": 0.25, "prev_x": 0.25, "prev_z": 0.25, "state": "roam"}, 1.0, 0.25, 1, 2)
	var ground_y: float = ForestField.height_at(0.25, 0.25, 1, 2)
	t.check(air_vis.position.y > ground_y + 0.2, "air species renders above ground")
	air_vis.free()

	t.begin("visual/WildlifeView snapshot, profile limit, pooling, budgets")
	var wv := WildlifeView.new()
	add_child_safe(wv)
	var forest: Dictionary = _make_forest(1, 50)
	# Строим снимок из реального контроллера (логика этапа 005).
	var clock := preload("res://tests/unit/fake_clock.gd").new()
	clock.wall_ms = BASE_UTC
	var repo := ForestRepository.new(SaveStore.new("user://_lf_vis_%d/state.json" % OS.get_process_id()))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	var wc := WildlifeController.new(repo, clock, Callable())
	# Сохраним лес 50 деревьев в состоянии репозитория (bulk-деревья допустимы).
	var st: Dictionary = SaveState.empty(1)
	st["forest"] = forest
	SaveStore.new("user://_lf_vis_%d/state.json" % OS.get_process_id()).save_state(st)
	repo = ForestRepository.new(SaveStore.new("user://_lf_vis_%d/state.json" % OS.get_process_id()))
	repo.load()
	wc = WildlifeController.new(repo, clock, Callable())
	wc.reconcile(BASE_UTC)
	var snap: Dictionary = wc.get_snapshot()
	t.check(int(snap.active_agents) > 0, "controller snapshot has active agents")
	wv.sync_from_snapshot(snap, forest, 1.0, 0.25)
	var stats: Dictionary = wv.get_render_stats()
	t.eq(int(stats.active_agents), int(snap.active_agents), "WildlifeView renders all snapshot agents")
	t.eq(wv.get_active_count(), int(snap.active_agents), "get_active_count matches")
	t.check(int(stats.mesh_instances) <= 3 * int(snap.active_agents), "<=3 mesh instances per agent")
	t.check(int(stats.draw_calls_estimate) <= 160, "wildlife draw calls <=160")
	t.check(int(stats.triangles) <= 20000, "wildlife triangles <=20k")
	t.eq(int(stats.textures), 0, "wildlife no textures")
	t.check(bool(stats.within_budget), "within_budget flag")
	# Повторный синк не плодит узлы (переиспользование/пул).
	var child_count_before := wv.get_child_count()
	wv.sync_from_snapshot(snap, forest, 1.0, 0.25)
	t.eq(wv.get_active_count(), int(snap.active_agents), "repeat sync keeps same active visuals")
	t.check(wv.get_child_count() <= child_count_before + 24, "repeat sync reuses pool (no unbounded growth)")
	# Лимит профиля saver: 15 агентов, profile saver -> не более 10.
	var many: Array = []
	for i in range(15):
		many.append({
			"id": i + 1, "species": "rabbit", "x": 0.25 + 0.1 * (i % 3), "z": 0.25,
			"prev_x": 0.25 + 0.1 * (i % 3), "prev_z": 0.25, "state": "idle",
			"heading_x": 1.0, "heading_z": 0.0, "variation_seed": i,
		})
	var saver_snap := {"agents": many, "profile": "saver", "last_sim_utc_ms": BASE_UTC}
	wv.sync_from_snapshot(saver_snap, forest, 1.0, 0.25)
	t.check(wv.get_active_count() <= 10, "saver profile limits visible agents <=10 (got %d)" % wv.get_active_count())
	# Меньше агентов -> лишние скрыты/убраны в пул.
	var two_snap := {"agents": many.slice(0, 2), "profile": "balanced", "last_sim_utc_ms": BASE_UTC}
	wv.sync_from_snapshot(two_snap, forest, 1.0, 0.25)
	t.eq(wv.get_active_count(), 2, "removed agents are hidden/released")
	var visible_count := 0
	for v in wv.get_visuals():
		if v.visible:
			visible_count += 1
	t.eq(visible_count, 2, "only active agents visible")
	wv.advance(0.25)
	wv.sync_from_snapshot({}, forest, 1.0, 0.25)
	t.eq(wv.get_active_count(), 0, "empty snapshot clears active visuals")
	# Полный WildlifeState через sync_from_state.
	var w_state: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	var wv2 := WildlifeView.new()
	add_child_safe(wv2)
	wv2.sync_from_state(w_state, forest, 1, 2, BASE_UTC, 1.0)
	var expected_count: int = WildlifeState.all_agents(w_state).size()
	t.eq(wv2.get_active_count(), expected_count, "sync_from_state renders all active wildlife agents")
	t.check(int(wv2.get_render_stats().triangles) <= 20000, "full state wildlife tris <=20k")
	wv.free()
	wv2.free()
	wc.free()
	fc.free()
	var test_dir := "user://_lf_vis_%d" % OS.get_process_id()
	DirAccess.remove_absolute(test_dir + "/state.json")
	DirAccess.remove_absolute(test_dir + "/state.json.bak")
	DirAccess.remove_absolute(test_dir)


static func run_diorama_integration(t) -> void:
	t.begin("visual/Diorama empty/earned ForestView + wildlife API")
	var diorama = (DioramaScene as PackedScene).instantiate()
	diorama.call("_ready")
	t.check(not diorama.is_showcase(), "diorama never showcase (real empty forest)")
	t.eq(diorama.get_tree_count(), 0, "empty start has 0 earned trees")
	t.eq(diorama.get_node_or_null("DioramaRoot") != null, true, "DioramaRoot preserved")
	t.eq(diorama.get_node_or_null("Camera") is Camera3D, true, "Diorama/Camera preserved")
	var stats_show: Dictionary = diorama.get_render_stats()
	t.check(not bool(stats_show.showcase), "empty forest stats showcase=false")
	t.eq(int(stats_show.textures), 0, "empty forest no textures")
	t.check(int(stats_show.draw_calls_estimate) <= 70, "empty forest draw calls <=70")
	t.check(int(stats_show.triangles) > 0 and int(stats_show.triangles) <= 180000, "empty forest real terrain within budget")
	var empty_view := diorama.get_node_or_null("DioramaRoot/ForestView") as Node3D
	t.check(empty_view != null and empty_view.visible, "ForestView visible for empty forest")
	# Заработанный лес: тот же ForestView из реального состояния.
	var f3: Dictionary = _make_forest(4242, 3)
	diorama.set_forest_state(f3, BASE_UTC + 3 * DAY)
	t.check(not diorama.is_showcase(), "earned state uses ForestView")
	t.eq(diorama.get_tree_count(), 3, "diorama reports earned tree count 3")
	var stats_earned: Dictionary = diorama.get_render_stats()
	t.check(not bool(stats_earned.showcase), "earned stats showcase=false")
	t.check(int(stats_earned.draw_calls_estimate) <= 70, "earned forest draw calls <=70")
	t.check(int(stats_earned.triangles) <= 180000, "earned forest triangles <=180k")
	t.eq(int(stats_earned.textures), 0, "earned no textures")
	t.eq(int(stats_earned.built_ring), 1, "earned ring1")
	t.eq(int(stats_earned.chunks_built), 4, "earned 4 revealed chunks")
	t.check(diorama.get_node_or_null("DioramaRoot/ForestView") != null, "ForestView attached under DioramaRoot")
	# Пустой лес: тот же ForestView с 0 деревьев (не showcase).
	diorama.set_forest_state({}, BASE_UTC)
	t.check(not diorama.is_showcase(), "empty forest stays out of showcase")
	t.eq(diorama.get_tree_count(), 0, "empty forest 0 earned trees")
	var empty_view2 := diorama.get_node_or_null("DioramaRoot/ForestView") as Node3D
	t.check(empty_view2 != null and empty_view2.visible, "ForestView visible again for empty forest")
	# Снова earned + wildlife snapshot API.
	diorama.set_forest_state(f3, BASE_UTC + 3 * DAY)
	var agents: Array = []
	for i in range(4):
		agents.append({
			"id": i + 1, "species": ["rabbit", "fox", "deer", "duck"][i],
			"x": 0.25 + 0.2 * i, "z": 0.25, "prev_x": 0.25 + 0.2 * i, "prev_z": 0.25,
			"state": "roam", "heading_x": 1.0, "heading_z": 0.0, "variation_seed": i,
		})
	diorama.set_wildlife_snapshot({"agents": agents, "profile": "balanced", "last_sim_utc_ms": BASE_UTC}, 1.0, 0.25)
	var wstats: Dictionary = diorama.get_wildlife_render_stats()
	t.eq(int(wstats.active_agents), 4, "wildlife view renders 4 agents through Diorama API")
	t.check(int(wstats.draw_calls_estimate) <= 160 and int(wstats.triangles) <= 20000, "wildlife budgets through Diorama")
	var stats_all: Dictionary = diorama.get_render_stats()
	t.check(int(stats_all.draw_calls_wildlife) >= 4, "diorama stats include wildlife draw calls")
	diorama.advance_wildlife(0.25)
	diorama.clear_wildlife()
	t.eq(int(diorama.get_wildlife_render_stats().active_agents), 0, "clear_wildlife clears active agents")
	t.check(diorama.get_wildlife_view() != null, "get_wildlife_view returns node")
	diorama.free()
