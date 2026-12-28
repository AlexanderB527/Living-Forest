extends SceneTree
## Stage 003 diorama geometry/camera/budget checks (headless, dev-2 zone).
## Run: <godot> --headless --path . --script res://tests/dev_ui/test_diorama.gd

const DioramaBuilderScript = preload("res://src/forest/visual/diorama_builder.gd")
const DioramaCameraScript = preload("res://src/forest/visual/diorama_camera.gd")
const SpeciesShapesScript = preload("res://src/forest/visual/species_shapes.gd")
const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")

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

	# Species budgets and heights (pine 2.4-3.4, oak 1.8-2.4, birch 2.6-3.2).
	var bounds := {"pine": [2.2, 3.5], "oak": [1.75, 2.55], "birch": [2.5, 3.35]}
	var widths := {"pine": [1.0, 1.65], "oak": [1.55, 2.25], "birch": [0.95, 1.5]}
	for species in ["pine", "oak", "birch"]:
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

	# Sapling variants for the focus scene / young trees.
	for species in ["pine", "oak", "birch"]:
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
	for species in ["pine", "oak", "birch"]:
		var a: ArrayMesh = SpeciesShapesScript.build_tree(species, 12345)
		var b: ArrayMesh = SpeciesShapesScript.build_tree(species, 12345)
		var c: ArrayMesh = SpeciesShapesScript.build_tree(species, 54321)
		_expect(a.get_aabb().is_equal_approx(b.get_aabb()), "%s same seed must produce same mesh" % species)
		_expect(a.get_faces() == b.get_faces(), "%s same seed must produce identical vertices" % species)
		_expect(not a.get_aabb().is_equal_approx(c.get_aabb()), "%s different seeds should vary" % species)
	# Three variants per species exist through variation_seed % 3.
	for species in ["pine", "oak", "birch"]:
		var heights := {}
		for i in 3:
			var mesh: ArrayMesh = SpeciesShapesScript.build_tree(species, i)
			heights[snappedf(mesh.get_aabb().size.y, 0.01)] = true
		_expect(heights.size() == 3, "%s must have 3 height variants, got %d" % [species, heights.size()])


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
