extends SceneTree
## Stage 003 diorama geometry/camera/budget checks (headless, dev-2 zone).
## Run: <godot> --headless --path . --script res://tests/dev_ui/test_diorama.gd

const DioramaBuilderScript = preload("res://src/forest/visual/diorama_builder.gd")
const DioramaCameraScript = preload("res://src/forest/visual/diorama_camera.gd")
const SpeciesShapesScript = preload("res://src/forest/visual/species_shapes.gd")
const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")
const TreeMeshLibraryScript = preload("res://src/forest/visual/tree_mesh_library.gd")
const ForestBatchesScript = preload("res://src/forest/visual/forest_batches.gd")
const ForestViewScript = preload("res://src/forest/forest_view.gd")
const SPECIES_9 := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]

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
	_test_scene_budget_and_preview()
	_test_earned_forest_scene()
	await _test_main_scene_camera_and_materials()
	if _failures.is_empty():
		print("DIORAMA TEST PASS: %d checks passed." % _checks)
		quit(0)
	else:
		for failure in _failures:
			print("DIORAMA TEST FAIL: ", failure)
		quit(1)


func _tri_count(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var faces := mesh.get_faces()
	return faces.size() / 3


func _test_geometry_budgets() -> void:
	# Slab budget: <= 120 triangles.
	var slab_builder = LFLowPolyScript.begin()
	DioramaBuilderScript.add_slab(slab_builder, 4.0, DioramaBuilderScript.SHOWCASE_SEED)
	_expect(slab_builder.triangle_count() <= DioramaBuilderScript.SLAB_TRI_BUDGET, "slab must be <= 120 tris, got %d" % slab_builder.triangle_count())
	var slab_mesh: ArrayMesh = slab_builder.commit()
	var slab_aabb := slab_mesh.get_aabb()
	_expect(absf(slab_aabb.size.x - 8.0) < 0.01 and absf(slab_aabb.size.z - 8.0) < 0.01, "slab must be 8x8, got %s" % str(slab_aabb.size))
	_expect(absf(slab_aabb.position.y - (-1.2)) < 0.01, "slab bottom must be at y=-1.2, got %s" % str(slab_aabb.position.y))

	# Species budgets and heights/widths for all nine species.
	# Bounds cover the spec base sizes plus 0.95-1.05 height / 0.94-1.06 width jitter for any seed.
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
		# Size bounds must hold for every seed (3 variants x 4 different RNG draws), not only one lucky seed.
		for seed_v in 12:
			var probe: ArrayMesh = SpeciesShapesScript.build_tree(species, seed_v)
			var probe_aabb := probe.get_aabb()
			_expect(probe_aabb.size.y >= float(bounds[species][0]) and probe_aabb.size.y <= float(bounds[species][1]), "%s seed %d height out of range: %.2f" % [species, seed_v, probe_aabb.size.y])
			_expect(probe_aabb.size.x >= float(widths[species][0]) and probe_aabb.size.x <= float(widths[species][1]), "%s seed %d width out of range: %.2f" % [species, seed_v, probe_aabb.size.x])
		var mesh: ArrayMesh = SpeciesShapesScript.build_tree(species, 7)
		var tris := _tri_count(mesh)
		_expect(tris > 0 and tris <= 260, "%s must be <= 260 tris, got %d" % [species, tris])
		var aabb := mesh.get_aabb()
		_expect(aabb.size.y >= float(bounds[species][0]) and aabb.size.y <= float(bounds[species][1]), "%s height out of range: %.2f" % [species, aabb.size.y])
		_expect(aabb.size.x >= float(widths[species][0]) and aabb.size.x <= float(widths[species][1]), "%s width out of range: %.2f" % [species, aabb.size.x])
		# Every vertex must carry a color and a normal; no UVs/textures.
		var arrays := mesh.surface_get_arrays(0)
		_expect(arrays[Mesh.ARRAY_COLOR] != null and (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).size() == (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "%s must have per-vertex colors" % species)
		_expect(arrays[Mesh.ARRAY_NORMAL] != null and (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "%s must have normals" % species)
		# LOD1 for every variant stays within 60 triangles.
		for variant in 3:
			var lod1: ArrayMesh = TreeMeshLibraryScript.get_tree_mesh(species, variant, 1, 3)
			var lod_tris := _tri_count(lod1)
			_expect(lod_tris > 0 and lod_tris <= 60, "%s LOD1 variant %d must be <= 60 tris, got %d" % [species, variant, lod_tris])

	# Sapling variants for the focus scene / young trees.
	for species in SPECIES_9:
		var sapling: ArrayMesh = SpeciesShapesScript.build_sapling(species, 3, 0.5)
		_expect(sapling != null and _tri_count(sapling) > 0 and _tri_count(sapling) <= 80, "%s sapling mesh invalid" % species)

	# Rock <= 24 tris, grass tuft <= 12 tris.
	var rock_builder = LFLowPolyScript.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	DioramaBuilderScript.add_rock(rock_builder, Vector3.ZERO, 0.4, 0.3, rng)
	_expect(rock_builder.triangle_count() <= 24, "rock must be <= 24 tris, got %d" % rock_builder.triangle_count())
	var tuft_builder = LFLowPolyScript.begin()
	DioramaBuilderScript.add_grass_tuft(tuft_builder, Vector3.ZERO, rng, 0.3)
	_expect(tuft_builder.triangle_count() <= 12, "grass tuft must be <= 12 tris, got %d" % tuft_builder.triangle_count())


func _test_determinism() -> void:
	for species in SPECIES_9:
		var a: ArrayMesh = SpeciesShapesScript.build_tree(species, 12345)
		var b: ArrayMesh = SpeciesShapesScript.build_tree(species, 12345)
		var c: ArrayMesh = SpeciesShapesScript.build_tree(species, 54321)
		_expect(a.get_aabb().is_equal_approx(b.get_aabb()), "%s same seed must produce same mesh" % species)
		_expect(a.get_faces() == b.get_faces(), "%s same seed must produce identical vertices" % species)
		_expect(not a.get_aabb().is_equal_approx(c.get_aabb()), "%s different seeds should vary" % species)
	# Three variants per species exist through variation_seed % 3.
	for species in SPECIES_9:
		var heights := {}
		for i in 3:
			var mesh: ArrayMesh = SpeciesShapesScript.build_tree(species, i)
			heights[snappedf(mesh.get_aabb().size.y, 0.01)] = true
		_expect(heights.size() == 3, "%s must have 3 height variants, got %d" % [species, heights.size()])


func _test_forest_batches_all_species() -> void:
	# ForestBatches must batch all 9 species x 3 variants (LOD) and keep counts for every species.
	var now_ms := 1_800_000_000_000
	var root3d := Node3D.new()
	root.add_child(root3d)
	var trees: Array = []
	var idx := 0
	for sp in SPECIES_9:
		for variant in 3:
			var x := -3.0 + float(idx % 6)
			var z := -3.0 + float(idx / 6)
			trees.append({"id": "b%d" % idx, "species": sp, "x": x, "z": z, "variation_seed": variant, "planted_utc_ms": now_ms - 8 * 86400000, "growth_floor": 0})
			idx += 1
	var forest := {"seed": 4242, "generator_version": 2, "bounds": {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0}, "trees": trees}
	var stats: Dictionary = ForestBatchesScript.apply(root3d, trees, forest, now_ms, DioramaBuilderScript.make_material())
	var counts: Dictionary = stats.get("species_counts", {})
	_expect(int(stats.get("instance_count", 0)) == 27, "ForestBatches must instance all 27 trees")
	_expect(int(stats.get("batches", 0)) == 27, "ForestBatches must create a batch per species/variant/LOD, got %d" % int(stats.get("batches", 0)))
	for sp in SPECIES_9:
		_expect(int(counts.get(sp, 0)) == 3, "ForestBatches species_counts must count %s" % sp)
	_expect(root3d.get_child_count() == 27, "ForestBatches root must hold 27 MultiMesh nodes")
	root.remove_child(root3d)
	root3d.free()


func _test_forest_view_mixed_budget() -> void:
	# Stage 008 ruling: 1000 mixed trees over 9 species -> <=54 tree batches, <=70 draw calls, <=180k tris.
	var now_ms := 1_800_000_000_000
	var forest: Dictionary = ForestState.defaults(54321)
	var placed := 0
	for i in SPECIES_9.size():
		var want: int = 112 if i < 8 else 104
		placed += TreePlacement.place_trees(forest, want, SPECIES_9[i], now_ms - 30 * 86400000, "mix_" + SPECIES_9[i]).size()
	_expect(placed == 1000, "ForestView mixed budget: 1000 trees placed, got %d" % placed)
	var view = ForestViewScript.new()
	root.add_child(view)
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
	root.remove_child(view)
	view.free()


func _test_scene_budget_and_preview() -> void:
	var scene := DioramaBuilderScript.build_scene({})
	_expect(bool(scene["showcase"]), "empty forest must use showcase fixture")
	_expect(int(scene["tree_count"]) == 7, "showcase should contain 7 trees, got %d" % int(scene["tree_count"]))
	_expect(int(scene["triangles"]) <= DioramaBuilderScript.MAX_SCENE_TRIANGLES, "scene must be <= 8000 tris, got %d" % int(scene["triangles"]))
	var counts: Dictionary = scene["species_counts"]
	_expect(int(counts["pine"]) == 3 and int(counts["oak"]) == 2 and int(counts["birch"]) == 2, "showcase species mix must be 3/2/2")
	_expect(int(scene["triangles_base"]) <= 400, "base decorations too heavy: %d" % int(scene["triangles_base"]))
	var preview: Node3D = DioramaBuilderScript.build_preview()
	var base := preview.get_node_or_null("Base") as MeshInstance3D
	var trees := preview.get_node_or_null("Trees") as MeshInstance3D
	_expect(base != null and base.mesh != null, "preview Base mesh missing")
	_expect(trees != null and trees.mesh != null, "preview Trees mesh missing")
	_expect(base.material_override is StandardMaterial3D, "preview must use StandardMaterial3D")
	var material := base.material_override as StandardMaterial3D
	_expect(material.vertex_color_use_as_albedo, "material must use vertex colors as albedo")
	_expect(material.albedo_texture == null and material.normal_texture == null, "material must have no textures")
	_expect(preview.get_child_count() <= 2, "preview should use at most 2 mesh instances (draw-call budget)")
	preview.free()


func _test_earned_forest_scene() -> void:
	var now_ms := 1_800_000_000_000
	var forest := {
		"seed": 4242,
		"generator_version": 2,
		"bounds": {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0},
		"trees": [
			{"id": "t1", "species": "pine", "x": -1.5, "z": 0.5, "variation_seed": 7, "planted_utc_ms": now_ms - 7 * 86400000, "growth_floor": 0},
			{"id": "t2", "species": "oak", "x": 1.6, "z": -0.8, "variation_seed": 11, "planted_utc_ms": now_ms, "growth_floor": 0},
			{"id": "t3", "species": "birch", "x": 0.2, "z": 2.2, "variation_seed": 5, "planted_utc_ms": now_ms - 3 * 86400000, "growth_floor": 0},
		],
	}
	var scene := DioramaBuilderScript.build_scene(forest, now_ms)
	_expect(not bool(scene["showcase"]), "non-empty forest must not show the showcase fixture")
	_expect(int(scene["tree_count"]) == 3, "earned scene must show all saved trees")
	var counts: Dictionary = scene["species_counts"]
	_expect(int(counts["pine"]) == 1 and int(counts["oak"]) == 1 and int(counts["birch"]) == 1, "earned species counts must match state")
	_expect(int(scene["triangles"]) <= DioramaBuilderScript.MAX_SCENE_TRIANGLES, "earned scene must fit triangle budget")
	var trees_mesh: ArrayMesh = scene["trees_mesh"]
	var grown_scene := DioramaBuilderScript.build_scene(forest, now_ms + 7 * 86400000)
	var grown_mesh: ArrayMesh = grown_scene["trees_mesh"]
	_expect(grown_mesh.get_aabb().size.y > trees_mesh.get_aabb().size.y, "earned trees must grow in visual scale with calendar age")
	# All nine species render in the earned diorama within the scene triangle budget.
	var all_trees: Array = []
	var idx := 0
	for sp in SPECIES_9:
		all_trees.append({"id": "a%d" % idx, "species": sp, "x": -3.0 + float(idx % 3) * 3.0, "z": -3.0 + float(idx / 3) * 3.0, "variation_seed": idx, "planted_utc_ms": now_ms - 8 * 86400000, "growth_floor": 0})
		idx += 1
	var all_scene := DioramaBuilderScript.build_scene({"seed": 99, "generator_version": 2, "bounds": {"min_x": -4.0, "max_x": 4.0, "min_z": -4.0, "max_z": 4.0}, "trees": all_trees}, now_ms)
	var all_counts: Dictionary = all_scene["species_counts"]
	for sp in SPECIES_9:
		_expect(int(all_counts.get(sp, 0)) == 1, "earned all-species scene must count %s" % sp)
	_expect(int(all_scene["triangles"]) <= DioramaBuilderScript.MAX_SCENE_TRIANGLES, "nine-species scene must fit triangle budget, got %d" % int(all_scene["triangles"]))
	_expect(int(all_scene["tree_count"]) == 9, "nine-species scene must show 9 trees")


func _test_main_scene_camera_and_materials() -> void:
	var main: Node = (load("res://src/presentation/main.tscn") as PackedScene).instantiate()
	var ui := main.get_node("UI")
	var clock := preload("res://tests/dev_ui/test_clock.gd").new()
	ui.clock_override = clock
	ui.store_dir_override = "user://diorama_test_%d" % Time.get_ticks_usec()
	root.add_child(main)
	await process_frame
	await process_frame
	var diorama := main.get_node_or_null("Diorama")
	_expect(diorama != null, "Diorama node missing")
	var camera := main.get_node_or_null("Diorama/Camera") as Camera3D
	_expect(camera != null, "Diorama/Camera missing")
	_expect(camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "camera must be orthographic")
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

	var stats: Dictionary = diorama.get_render_stats() if diorama.has_method("get_render_stats") else {}
	_expect(int(stats.get("triangles", 99999)) <= DioramaBuilderScript.MAX_SCENE_TRIANGLES, "main scene triangle budget exceeded: %s" % str(stats.get("triangles")))
	_expect(int(stats.get("draw_calls_estimate", 999)) <= DioramaBuilderScript.MAX_DRAW_CALLS_BUDGET, "draw call budget exceeded")
	_expect(int(stats.get("textures", 1)) == 0, "no textures allowed")
	_expect(bool(stats.get("showcase", false)), "empty save must show the showcase fixture")

	# Auto-fit check: the actual projected geometry must fill and stay inside the effective rect.
	var viewport_size: Vector2 = main.get_viewport().get_visible_rect().size
	var frame_rect: Rect2 = diorama.get_frame_rect()
	var fit_bounds: Rect2 = diorama.get_fit_bounds()
	var projected := DioramaCameraScript.projected_bounds_pixel_rect(fit_bounds, camera, viewport_size)
	_expect(frame_rect.grow(1.0).encloses(projected), "home camera must fit geometry inside effective rect: frame=%s projected=%s" % [str(frame_rect), str(projected)])
	_expect(projected.size.x <= frame_rect.size.x * 0.95 and projected.size.y <= frame_rect.size.y * 0.95, "auto-fit should leave margin around diorama")
	var projected_center := projected.position + projected.size * 0.5
	var frame_center := frame_rect.position + frame_rect.size * 0.5
	_expect(absf(projected_center.x - frame_center.x) < 2.0 and absf(projected_center.y - frame_center.y) < 2.0, "home framing must center the diorama in its effective rect")
	var aabb_projected := DioramaCameraScript.projected_pixel_bounds(diorama.get_aabb(), camera, viewport_size)
	_expect(aabb_projected.size.x > 100.0 and aabb_projected.size.y > 100.0, "camera must actually frame the scene")

	# Auto-fit math across viewport sizes and rects: projected bounds must fit for each case.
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

	# Earned trees switch the diorama from showcase to saved forest and update the UI badge.
	var home: Control = main.get_node("UI/Screen")
	var badge := home.find_child("ForestBadge", true, false) as Label
	_expect(badge != null and badge.text == "Демо-участок", "showcase badge must be shown for an empty forest")
	var start_button := home.find_child("StartButton", true, false) as Button
	start_button.pressed.emit()
	await process_frame
	clock.advance(25 * 60 * 1000)
	ui._process(0.3)
	await process_frame
	_expect(diorama.get_tree_count() == 1 and not diorama.is_showcase(), "completed session must show the earned tree instead of showcase")
	_expect(badge.text.contains("Ваш лес"), "badge must switch to earned forest label, got %s" % badge.text)
	# "Мой лес" screen keeps the 3D diorama visible (no opaque cover) and uses full-area framing.
	(main.get_node("UI/CompleteScreen").find_child("CompleteHomeButton", true, false) as Button).pressed.emit()
	await process_frame
	start_button = home.find_child("StartButton", true, false)
	(home.find_child("NavForest", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	var stub := main.get_node("UI/StubScreen")
	var overlay := stub.find_child("Overlay", true, false) as ColorRect
	_expect(not overlay.visible, "forest screen must be transparent over the 3D diorama")
	_expect(diorama.get_view_mode() == "forest", "diorama must switch to forest framing")
	var forest_rect: Rect2 = diorama.get_frame_rect()
	_expect(forest_rect.size.y > frame_rect.size.y, "forest framing must use more vertical space than home framing")
	main.queue_free()
	await process_frame
