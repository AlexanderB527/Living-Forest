class_name DioramaBuilder
extends RefCounted
## Procedural Stage 003 diorama: 8x8 slab with soil cross-section, low-poly rocks and grass,
## showcase fixture (only when the real forest is empty) and saved trees from the forest snapshot.
## Deterministic, original code; no textures, no external assets.

const DioramaCameraScript = preload("res://src/forest/visual/diorama_camera.gd")

const SLAB_SIZE := 8.0
const SLAB_DEPTH := 1.2
const SHOWCASE_SEED := 20261228
const TOP_SEGMENTS := 3
const SLAB_TRI_BUDGET := 120
const MAX_SCENE_TRIANGLES := 8000
const MAX_DRAW_CALLS_BUDGET := 30

const PREVIEW_TREES := [
	{"species": "pine", "x": -2.35, "z": -1.90, "seed": 7},
	{"species": "pine", "x": -0.25, "z": -2.95, "seed": 19},
	{"species": "pine", "x": -3.05, "z": 0.35, "seed": 31},
	{"species": "oak", "x": 0.95, "z": -1.05, "seed": 11},
	{"species": "oak", "x": 2.25, "z": 1.15, "seed": 23},
	{"species": "birch", "x": -1.35, "z": 1.65, "seed": 5},
	{"species": "birch", "x": 1.85, "z": -2.45, "seed": 17},
]

const ROCKS := [
	{"nx": -0.78, "nz": 0.66, "radius": 0.50, "height": 0.44},
	{"nx": 0.75, "nz": -0.32, "radius": 0.40, "height": 0.33},
	{"nx": 0.08, "nz": 0.70, "radius": 0.33, "height": 0.27},
	{"nx": -0.20, "nz": -0.48, "radius": 0.29, "height": 0.23},
]

const TUFTS := [
	{"nx": -0.48, "nz": 0.10},
	{"nx": 0.02, "nz": 0.40},
	{"nx": 0.60, "nz": 0.05},
	{"nx": -0.66, "nz": -0.18},
	{"nx": -0.25, "nz": 0.55},
]

static var _phase_cache: Dictionary = {}


static func make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "LivingForestLowPoly"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.9
	material.metallic = 0.0
	material.metallic_specular = 0.15
	return material


static func _phases(seed_value: int) -> Vector3:
	if _phase_cache.has(seed_value):
		return _phase_cache[seed_value]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var p := Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
	_phase_cache[seed_value] = p
	return p


static func terrain_height(x: float, z: float, seed_value: int) -> float:
	var p := _phases(seed_value)
	var h := 0.09 * sin(x * 0.82 + p.x) * cos(z * 0.74 + p.y)
	h += 0.045 * sin((x + z) * 1.25 + p.z)
	return clampf(h, -0.12, 0.12)


static func add_slab(builder: LFLowPoly, half_size: float, seed_value: int) -> void:
	var segments := TOP_SEGMENTS
	var size := half_size * 2.0
	var step := size / float(segments)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x5A17

	var grid: Array = []
	for iz in segments + 1:
		var row: Array = []
		for ix in segments + 1:
			var x := -half_size + float(ix) * step
			var z := -half_size + float(iz) * step
			row.append(Vector3(x, terrain_height(x, z, seed_value), z))
		grid.append(row)

	var grass_shades := [LFPalette.GRASS_MID, LFPalette.GRASS_LIGHT, LFPalette.GRASS_DARK, LFPalette.GRASS_MID, LFPalette.GRASS_LIT]
	for iz in segments:
		for ix in segments:
			var p00: Vector3 = grid[iz][ix]
			var p10: Vector3 = grid[iz][ix + 1]
			var p01: Vector3 = grid[iz + 1][ix]
			var p11: Vector3 = grid[iz + 1][ix + 1]
			var color: Color = grass_shades[(ix * 2 + iz + rng.randi_range(0, 2)) % grass_shades.size()]
			# two flat triangles so each facet keeps its own normal
			builder.add_tri(p00, p10, p11, color, Vector3.UP)
			builder.add_tri(p00, p11, p01, color.lightened(0.02), Vector3.UP)

	var y_turf := -0.16
	var y_mid := -0.66
	var y_bottom := -SLAB_DEPTH
	# Four perimeter sides, each split into segments matching the top grid.
	var sides: Array = []
	for ix in segments + 1:
		sides.append({"a": grid[segments][ix], "b": grid[segments][min(ix + 1, segments)], "out": Vector3(0, 0, 1), "valid": ix < segments})
	for iz in segments + 1:
		sides.append({"a": grid[iz][segments], "b": grid[min(iz + 1, segments)][segments], "out": Vector3(1, 0, 0), "valid": iz < segments})
	for ix in segments + 1:
		sides.append({"a": grid[0][segments - ix], "b": grid[0][segments - min(ix + 1, segments)], "out": Vector3(0, 0, -1), "valid": ix < segments})
	for iz in segments + 1:
		sides.append({"a": grid[segments - iz][0], "b": grid[segments - min(iz + 1, segments)][0], "out": Vector3(-1, 0, 0), "valid": iz < segments})

	for item in sides:
		if not bool(item["valid"]):
			continue
		var a: Vector3 = item["a"]
		var b: Vector3 = item["b"]
		var out: Vector3 = item["out"]
		var a_turf := Vector3(a.x, y_turf, a.z)
		var b_turf := Vector3(b.x, y_turf, b.z)
		var a_mid := Vector3(a.x, y_mid, a.z)
		var b_mid := Vector3(b.x, y_mid, b.z)
		var a_bot := Vector3(a.x, y_bottom, a.z)
		var b_bot := Vector3(b.x, y_bottom, b.z)
		var shade := rng.randf_range(-0.03, 0.03)
		var turf_color := LFPalette.TURF_SIDE.lightened(shade) if shade > 0.0 else LFPalette.TURF_SIDE.darkened(-shade)
		var soil_color := LFPalette.SOIL_UPPER if rng.randf() > 0.5 else LFPalette.SOIL_MID
		soil_color = soil_color.lightened(shade * 0.6) if shade > 0.0 else soil_color.darkened(-shade * 0.6)
		var deep_color := LFPalette.SOIL_DEEP if rng.randf() > 0.5 else LFPalette.SOIL_BOTTOM
		builder.add_quad(a, b, b_turf, a_turf, turf_color, out)
		builder.add_quad(a_turf, b_turf, b_mid, a_mid, soil_color, out)
		builder.add_quad(a_mid, b_mid, b_bot, a_bot, deep_color, out)


static func add_rock(builder: LFLowPoly, ground: Vector3, radius: float, height: float, rng: RandomNumberGenerator) -> void:
	var center := Vector3(ground.x, ground.y + height * 0.40, ground.z)
	var radii := Vector3(radius * rng.randf_range(0.88, 1.12), height * 0.62, radius * rng.randf_range(0.82, 1.05))
	LFLowPoly.add_icosahedron(builder, center, radii, rng, LFPalette.ROCK_DARK, LFPalette.ROCK_LIGHT, 0.16, rng.randf() * TAU, LFPalette.ROCK_MOSS)


static func add_grass_tuft(builder: LFLowPoly, ground: Vector3, rng: RandomNumberGenerator, height: float) -> void:
	var blades := 3
	for i in blades:
		var angle := rng.randf() * TAU
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(0.02, 0.07)
		var base := ground + offset
		var h := height * rng.randf_range(0.78, 1.12)
		var tip := base + Vector3(cos(angle) * h * 0.28, h, sin(angle) * h * 0.28)
		var r := 0.04
		var p0 := base + Vector3(cos(angle), 0.0, sin(angle)) * r
		var p1 := base + Vector3(cos(angle + 2.094), 0.0, sin(angle + 2.094)) * r
		var p2 := base + Vector3(cos(angle + 4.189), 0.0, sin(angle + 4.189)) * r
		var color := LFPalette.TUFT_DARK if i % 2 == 0 else LFPalette.TUFT_LIGHT
		var center := base
		builder.add_tri(p0, p1, tip, color, ((p0 + p1) * 0.5 - center) + Vector3(0, 0.3, 0))
		builder.add_tri(p1, p2, tip, color.lightened(0.06), ((p1 + p2) * 0.5 - center) + Vector3(0, 0.3, 0))
		builder.add_tri(p2, p0, tip, color.darkened(0.08), ((p2 + p0) * 0.5 - center) + Vector3(0, 0.3, 0))
		builder.add_tri(p0, p1, p2, color.darkened(0.12), Vector3.DOWN)


static func add_base_decor(builder: LFLowPoly, half_size: float, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x2DE0
	for rock in ROCKS:
		var x: float = float(rock["nx"]) * half_size
		var z: float = float(rock["nz"]) * half_size
		var ground := Vector3(x, terrain_height(x, z, seed_value) - 0.04, z)
		add_rock(builder, ground, float(rock["radius"]) * (half_size / 4.0), float(rock["height"]) * (half_size / 4.0), rng)
	for tuft in TUFTS:
		var x: float = float(tuft["nx"]) * half_size + rng.randf_range(-0.12, 0.12)
		var z: float = float(tuft["nz"]) * half_size + rng.randf_range(-0.12, 0.12)
		var ground := Vector3(x, terrain_height(x, z, seed_value) - 0.01, z)
		add_grass_tuft(builder, ground, rng, 0.34)
	add_pond(builder, Vector2(2.15, 2.35) * (half_size / 4.0), 0.95 * (half_size / 4.0), seed_value)


static func add_pond(builder: LFLowPoly, center_xz: Vector2, radius: float, seed_value: int) -> void:
	# Small static faceted pond (no animation/waterfall) for the showcase fixture.
	var sides := 8
	var rim: Array[Vector3] = []
	var max_y := terrain_height(center_xz.x, center_xz.y, seed_value) + 0.055
	for i in sides:
		var angle := TAU * float(i) / float(sides) + 0.22
		var x := center_xz.x + cos(angle) * radius
		var z := center_xz.y + sin(angle) * radius
		max_y = maxf(max_y, terrain_height(x, z, seed_value) + 0.035)
		rim.append(Vector3(x, max_y, z))
	var center := Vector3(center_xz.x, max_y + 0.012, center_xz.y)
	var up := Vector3.UP
	for i in sides:
		var a := rim[i]
		var b := rim[(i + 1) % sides]
		var shade := LFPalette.WATER_MID.lerp(LFPalette.WATER_DARK, 0.35 if i % 2 == 0 else 0.6)
		builder.add_tri(center, a, b, shade, up)
		var inner := center.lerp(a, 0.42)
		var inner2 := center.lerp(b, 0.42)
		builder.add_tri(inner, inner2, center, LFPalette.WATER_LIGHT.lerp(LFPalette.WATER_MID, 0.35), up)


static func _tree_transform(x: float, z: float, terrain_seed: int, scale_v: float, variation_seed: int) -> Transform3D:
	var y := terrain_height(x, z, terrain_seed) - 0.025 * maxf(scale_v, 0.3)
	var yaw := float(absi(variation_seed) % 360) * PI / 180.0
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_v, scale_v, scale_v))
	return Transform3D(basis, Vector3(x, y, z))


## Tight projected extents (camera right/up plane) from actual mesh vertices, used for camera auto-fit.
static func _visual_projected_bounds(base_mesh: ArrayMesh, trees_mesh: ArrayMesh) -> Rect2:
	var basis := DioramaCameraScript.iso_basis()
	var right := basis.x
	var up := basis.y
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for raw_mesh in [base_mesh, trees_mesh]:
		if raw_mesh == null:
			continue
		var mesh: ArrayMesh = raw_mesh
		var arrays: Array = mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for v in verts:
			var px := v.dot(right)
			var py := v.dot(up)
			min_x = minf(min_x, px)
			max_x = maxf(max_x, px)
			min_y = minf(min_y, py)
			max_y = maxf(max_y, py)
	if min_x == INF:
		return Rect2()
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)


static func _scene_half_size(forest: Dictionary, showcase: bool) -> float:
	if showcase:
		return SLAB_SIZE * 0.5
	var bounds = forest.get("bounds", null)
	if typeof(bounds) != TYPE_DICTIONARY:
		return SLAB_SIZE * 0.5
	var half := 4.0
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if bounds.has(key):
			half = maxf(half, absf(float(bounds[key])))
	return clampf(half + 0.2, SLAB_SIZE * 0.5, 20.0)


## Builds both meshes for either the real forest snapshot or the deterministic showcase fixture.
static func build_scene(forest: Dictionary, now_utc_ms: int = -1, showcase_seed: int = SHOWCASE_SEED) -> Dictionary:
	var trees_raw = forest.get("trees", []) if typeof(forest) == TYPE_DICTIONARY else []
	var has_trees: bool = typeof(trees_raw) == TYPE_ARRAY and not (trees_raw as Array).is_empty()
	var showcase := not has_trees
	var half_size := _scene_half_size(forest, showcase)
	var terrain_seed := showcase_seed
	var now_ms := now_utc_ms
	if now_ms <= 0:
		now_ms = int(Time.get_unix_time_from_system() * 1000.0)

	var base_builder := LFLowPoly.begin()
	add_slab(base_builder, half_size, terrain_seed)
	add_base_decor(base_builder, half_size, terrain_seed)

	var trees_builder := LFLowPoly.begin()
	var species_counts := {"pine": 0, "spruce": 0, "oak": 0, "birch": 0, "maple": 0, "willow": 0, "larch": 0, "rowan": 0, "cherry": 0}
	var tree_count := 0
	if showcase:
		for entry in PREVIEW_TREES:
			var species := str(entry["species"])
			var seed_v := int(entry["seed"])
			var xform := _tree_transform(float(entry["x"]), float(entry["z"]), terrain_seed, 1.0, seed_v)
			SpeciesShapes.add_tree(trees_builder, species, seed_v, xform)
			species_counts[species] = int(species_counts.get(species, 0)) + 1
			tree_count += 1
	else:
		for raw in trees_raw:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var tree: Dictionary = raw
			var species := str(tree.get("species", "pine"))
			if not SpeciesShapes.SPECIES_IDS.has(species):
				species = "pine"
			var x := clampf(float(tree.get("x", 0.0)), -half_size + 0.35, half_size - 0.35)
			var z := clampf(float(tree.get("z", 0.0)), -half_size + 0.35, half_size - 0.35)
			var variation_seed := int(tree.get("variation_seed", 0))
			var planted := int(tree.get("planted_utc_ms", 0))
			var floor_ms := int(tree.get("growth_floor", 0))
			var scale_v := 1.0
			if planted > 0:
				var age := ForestGrowth.age_ms(planted, now_ms, floor_ms)
				scale_v = clampf(ForestGrowth.visual_scale(age, species), 0.22, 1.35)
			var xform := _tree_transform(x, z, terrain_seed, scale_v, variation_seed)
			SpeciesShapes.add_tree(trees_builder, species, variation_seed, xform)
			species_counts[species] = int(species_counts.get(species, 0)) + 1
			tree_count += 1

	var base_mesh := base_builder.commit()
	var trees_mesh := trees_builder.commit()
	var aabb := base_mesh.get_aabb() if base_mesh != null else AABB()
	if trees_mesh != null:
		aabb = base_mesh.get_aabb().merge(trees_mesh.get_aabb()) if base_mesh != null else trees_mesh.get_aabb()
	var fit_bounds := _visual_projected_bounds(base_mesh, trees_mesh)
	return {
		"base_mesh": base_mesh,
		"trees_mesh": trees_mesh,
		"aabb": aabb,
		"fit_bounds": fit_bounds,
		"triangles_base": base_builder.triangle_count(),
		"triangles_trees": trees_builder.triangle_count(),
		"triangles": base_builder.triangle_count() + trees_builder.triangle_count(),
		"showcase": showcase,
		"tree_count": tree_count,
		"species_counts": species_counts,
		"half_size": half_size,
		"terrain_seed": terrain_seed,
	}


## Creates/updates "Base" and "Trees" MeshInstance3D children under root.
static func sync_from_state(root: Node3D, forest_state: Dictionary, material: Material = null, now_utc_ms: int = -1, showcase_seed: int = SHOWCASE_SEED) -> Dictionary:
	if root == null:
		return {}
	var info := build_scene(forest_state, now_utc_ms, showcase_seed)
	var mat := material if material != null else make_material()
	var base_node := root.get_node_or_null("Base") as MeshInstance3D
	if base_node == null:
		base_node = MeshInstance3D.new()
		base_node.name = "Base"
		root.add_child(base_node)
	base_node.mesh = info["base_mesh"]
	base_node.material_override = mat
	base_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var trees_node := root.get_node_or_null("Trees") as MeshInstance3D
	if trees_node == null:
		trees_node = MeshInstance3D.new()
		trees_node.name = "Trees"
		root.add_child(trees_node)
	trees_node.mesh = info["trees_mesh"]
	trees_node.material_override = mat
	trees_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	trees_node.visible = info["trees_mesh"] != null
	info["base_node"] = base_node
	info["trees_node"] = trees_node
	info["material"] = mat
	return info


## Deterministic showcase fixture node (temporary visual baseline, not earned forest).
static func build_preview(showcase_seed: int = SHOWCASE_SEED) -> Node3D:
	var node := Node3D.new()
	node.name = "DioramaPreview"
	var material := make_material()
	var info := sync_from_state(node, {}, material, -1, showcase_seed)
	node.set_meta("diorama_info", info)
	return node
