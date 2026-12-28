class_name SpeciesShapes
extends RefCounted
## Procedural low-poly silhouettes for the three Stage 002/003 species: pine, oak, birch.
## Deterministic by variation_seed; flat shaded; current budget <= 260 triangles per tree.

const SPECIES_IDS := ["pine", "oak", "birch"]
const TREE_TRI_BUDGET := 260


static func add_tree(builder: LFLowPoly, species: String, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	match species:
		"oak":
			add_oak(builder, variation_seed, xform)
		"birch":
			add_birch(builder, variation_seed, xform)
		_:
			add_pine(builder, variation_seed, xform)


static func build_tree(species: String, variation_seed: int) -> ArrayMesh:
	var builder := LFLowPoly.begin()
	add_tree(builder, species, variation_seed)
	return builder.commit()


static func add_pine(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_pine_local(local, variation_seed)
	builder.append(local, xform)


static func add_oak(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_oak_local(local, variation_seed)
	builder.append(local, xform)


static func add_birch(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_birch_local(local, variation_seed)
	builder.append(local, xform)


static func build_pine(variation_seed: int) -> ArrayMesh:
	return build_tree("pine", variation_seed)


static func build_oak(variation_seed: int) -> ArrayMesh:
	return build_tree("oak", variation_seed)


static func build_birch(variation_seed: int) -> ArrayMesh:
	return build_tree("birch", variation_seed)


static func add_sapling(builder: LFLowPoly, species: String, variation_seed: int = 0, growth: float = 1.0, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var g := clampf(growth, 0.15, 1.0)
	var stem_h := lerpf(0.35, 0.95, g)
	match species:
		"oak":
			local.add_trunk(Vector3.ZERO, Vector3(0.0, stem_h * 0.55, 0.0), 0.035, 0.025, 5, LFPalette.OAK_TRUNK, 0.3, LFPalette.OAK_TRUNK.lightened(0.08), rng)
			local.add_faceted_blob(Vector3(0.0, stem_h * 0.62, 0.0), Vector3(0.20, 0.16, 0.20) * lerpf(0.7, 1.1, g), rng, LFPalette.OAK_DARK, LFPalette.OAK_LIGHT, rng.randf() * TAU, 0.14)
		"birch":
			local.add_trunk(Vector3.ZERO, Vector3(0.03, stem_h * 0.78, 0.0), 0.028, 0.018, 5, LFPalette.BIRCH_TRUNK, 0.3, LFPalette.BIRCH_TRUNK.darkened(0.08), rng)
			local.add_bark_band(Vector3(0.01, stem_h * 0.34, 0.0), 0.031, 0.035, 4, LFPalette.BIRCH_DASH, 0.5)
			local.add_faceted_blob(Vector3(0.03, stem_h * 0.8, 0.0), Vector3(0.17, 0.22, 0.17) * lerpf(0.7, 1.1, g), rng, LFPalette.BIRCH_MID, LFPalette.BIRCH_LIGHT, rng.randf() * TAU, 0.13)
		_:
			local.add_trunk(Vector3.ZERO, Vector3(0.0, stem_h * 0.45, 0.0), 0.03, 0.022, 5, LFPalette.PINE_TRUNK, 0.2, LFPalette.PINE_TRUNK.lightened(0.08), rng)
			local.add_cone_tier(Vector3(0.0, stem_h * 0.28, 0.0), 0.24 * lerpf(0.7, 1.0, g), stem_h * 0.45, 6, LFPalette.PINE_DARK, LFPalette.PINE_MID, rng.randf() * TAU)
			local.add_cone_tier(Vector3(0.0, stem_h * 0.56, 0.0), 0.17 * lerpf(0.7, 1.0, g), stem_h * 0.44, 6, LFPalette.PINE_MID, LFPalette.PINE_LIGHT, rng.randf() * TAU)
	builder.append(local, xform)


static func build_sapling(species: String, variation_seed: int = 0, growth: float = 1.0) -> ArrayMesh:
	var builder := LFLowPoly.begin()
	add_sapling(builder, species, variation_seed, growth)
	return builder.commit()


static func _add_pine_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height_base: float = [2.75, 3.25, 2.45][variant]
	var width_base: float = [1.25, 1.45, 1.15][variant]
	var height := height_base * rng.randf_range(0.95, 1.05)
	var width := width_base * rng.randf_range(0.94, 1.06)

	var trunk_top := height * 0.30
	var lean := Vector3(rng.randf_range(-0.03, 0.03), trunk_top, rng.randf_range(-0.03, 0.03))
	builder.add_trunk(Vector3.ZERO, lean, width * 0.075, width * 0.055, 5, LFPalette.PINE_TRUNK, rng.randf() * TAU, LFPalette.PINE_TRUNK.lightened(0.08), rng)

	var tiers := 4
	var base_rot := rng.randf() * TAU
	for i in tiers:
		var t := float(i) / float(tiers - 1)
		var base_y := height * (0.14 + 0.50 * t)
		var top_y := height * (0.62 + 0.38 * t)
		var tier_h := top_y - base_y
		var radius := width * 0.5 * (1.0 - 0.62 * t) * rng.randf_range(0.93, 1.07)
		var color := LFPalette.PINE_DARK.lerp(LFPalette.PINE_MID, 0.30 + 0.50 * t)
		var color_top := LFPalette.PINE_MID.lerp(LFPalette.PINE_LIGHT, 0.35 + 0.55 * t)
		var center := Vector3(rng.randf_range(-0.035, 0.035), base_y, rng.randf_range(-0.035, 0.035))
		var apex_offset := Vector3(rng.randf_range(-0.05, 0.05) * width, 0.0, rng.randf_range(-0.05, 0.05) * width)
		builder.add_cone_tier(center, radius, tier_h, 7 + (i % 2), color, color_top, base_rot + float(i) * 0.62 + rng.randf_range(-0.18, 0.18), apex_offset, 0.35 + 0.12 * float(i % 2))


static func _add_oak_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height_base: float = [2.15, 2.35, 1.95][variant]
	var width_base: float = [1.85, 2.05, 1.65][variant]
	var height := height_base * rng.randf_range(0.95, 1.05)
	var width := width_base * rng.randf_range(0.94, 1.06)

	var trunk_top := height * 0.42
	var top_lean := Vector3(rng.randf_range(-0.04, 0.04), trunk_top, rng.randf_range(-0.04, 0.04))
	builder.add_trunk(Vector3.ZERO, top_lean, width * 0.075, width * 0.056, 6, LFPalette.OAK_TRUNK, rng.randf() * TAU, LFPalette.OAK_TRUNK.lightened(0.08), rng)

	# Two short branches into the lower canopy.
	var branch_targets: Array[Vector3] = [
		Vector3(width * 0.20, height * 0.60, rng.randf_range(-0.05, 0.05) * width),
		Vector3(-width * 0.17, height * 0.57, width * rng.randf_range(-0.12, 0.12)),
	]
	for target in branch_targets:
		var start := Vector3(0.0, trunk_top * 0.72, 0.0)
		builder.add_trunk(start, target, width * 0.038, width * 0.022, 4, LFPalette.OAK_TRUNK.darkened(0.05), rng.randf() * TAU, Color(0, 0, 0, 0), rng)

	var swing := rng.randf() * TAU
	var blob_defs: Array = [
		[Vector3(0.0, height * 0.74, 0.0), Vector3(width * 0.30, height * 0.25, width * 0.30), 2],
		[Vector3(width * 0.26, height * 0.58, width * 0.06), Vector3(width * 0.24, height * 0.20, width * 0.24), 1],
		[Vector3(-width * 0.25, height * 0.57, width * 0.08), Vector3(width * 0.23, height * 0.19, width * 0.23), 1],
		[Vector3(width * 0.04, height * 0.55, -width * 0.25), Vector3(width * 0.23, height * 0.18, width * 0.23), 0],
		[Vector3(-width * 0.02, height * 0.56, width * 0.23), Vector3(width * 0.22, height * 0.18, width * 0.22), 1],
	]
	if variant != 0:
		blob_defs.append([Vector3(-width * 0.26, height * 0.48, -width * 0.12), Vector3(width * 0.19, height * 0.15, width * 0.19), 0])
	var shades := [LFPalette.OAK_DARK, LFPalette.OAK_MID, LFPalette.OAK_LIGHT]
	for def in blob_defs:
		var offset: Vector3 = def[0]
		var radii: Vector3 = def[1]
		var shade: int = int(def[2])
		offset += Vector3(rng.randf_range(-0.04, 0.04) * width, rng.randf_range(-0.04, 0.04) * height, rng.randf_range(-0.04, 0.04) * width)
		var jitter_scale := rng.randf_range(0.94, 1.06)
		var low: Color = shades[maxi(0, shade - 1)]
		var high: Color = shades[mini(shades.size() - 1, shade)]
		if shade == 2:
			low = LFPalette.OAK_MID
			high = LFPalette.OAK_LIGHT
		builder.add_faceted_blob(offset, radii * jitter_scale, rng, low, high, swing + float(shade), 0.12)


static func _add_birch_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height_base: float = [2.95, 3.15, 2.70][variant]
	var width_base: float = [1.20, 1.35, 1.10][variant]
	var height := height_base * rng.randf_range(0.95, 1.05)
	var width := width_base * rng.randf_range(0.94, 1.06)

	var trunk_top := height * 0.78
	var lean := Vector3(rng.randf_range(-0.05, 0.05), trunk_top, rng.randf_range(-0.05, 0.05))
	var r0 := width * 0.052
	var r1 := width * 0.036
	builder.add_trunk(Vector3.ZERO, lean, r0, r1, 5, LFPalette.BIRCH_TRUNK, rng.randf() * TAU, LFPalette.BIRCH_TRUNK.darkened(0.1), rng)

	var dash_fractions := [0.14, 0.36, 0.58]
	for i in dash_fractions.size():
		var f: float = float(dash_fractions[i])
		var c := Vector3(lean.x * f, trunk_top * f, lean.z * f)
		var r := lerpf(r0, r1, f)
		builder.add_bark_band(c, r * 1.07, height * 0.028, 4, LFPalette.BIRCH_DASH, rng.randf() * TAU)

	var swing := rng.randf() * TAU
	var blobs: Array = [
		[Vector3(lean.x, height * 0.80, lean.z), Vector3(width * 0.26, height * 0.155, width * 0.26), true],
		[Vector3(lean.x + width * 0.20, height * 0.68, lean.z + width * 0.03), Vector3(width * 0.21, height * 0.135, width * 0.21), false],
		[Vector3(lean.x - width * 0.19, height * 0.64, lean.z - width * 0.04), Vector3(width * 0.20, height * 0.125, width * 0.20), false],
		[Vector3(lean.x + width * 0.02, height * 0.61, lean.z + width * 0.20), Vector3(width * 0.19, height * 0.12, width * 0.19), false],
	]
	for def in blobs:
		var offset: Vector3 = def[0]
		var radii: Vector3 = def[1]
		var is_top: bool = bool(def[2])
		offset += Vector3(rng.randf_range(-0.03, 0.03) * width, rng.randf_range(-0.03, 0.03) * height, rng.randf_range(-0.03, 0.03) * width)
		var low := LFPalette.BIRCH_MID if is_top else LFPalette.BIRCH_DARK
		var high := LFPalette.BIRCH_LIGHT if is_top else LFPalette.BIRCH_MID
		builder.add_faceted_blob(offset, radii * rng.randf_range(0.94, 1.06), rng, low, high, swing, 0.13)
