class_name SpeciesShapes
extends RefCounted
## Procedural low-poly silhouettes for all nine Living Forest species:
## pine, spruce, oak, birch, maple, willow, larch, rowan, cherry.
## Deterministic by variation_seed; flat shaded; budget <= 260 triangles per tree.

const SPECIES_IDS := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const TREE_TRI_BUDGET := 260


static func add_tree(builder: LFLowPoly, species: String, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	match species:
		"oak":
			add_oak(builder, variation_seed, xform)
		"birch":
			add_birch(builder, variation_seed, xform)
		"spruce":
			add_spruce(builder, variation_seed, xform)
		"maple":
			add_maple(builder, variation_seed, xform)
		"willow":
			add_willow(builder, variation_seed, xform)
		"larch":
			add_larch(builder, variation_seed, xform)
		"rowan":
			add_rowan(builder, variation_seed, xform)
		"cherry":
			add_cherry(builder, variation_seed, xform)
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


static func add_spruce(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_spruce_local(local, variation_seed)
	builder.append(local, xform)


static func add_maple(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_maple_local(local, variation_seed)
	builder.append(local, xform)


static func add_willow(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_willow_local(local, variation_seed)
	builder.append(local, xform)


static func add_larch(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_larch_local(local, variation_seed)
	builder.append(local, xform)


static func add_rowan(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_rowan_local(local, variation_seed)
	builder.append(local, xform)


static func add_cherry(builder: LFLowPoly, variation_seed: int, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var local := LFLowPoly.begin()
	_add_cherry_local(local, variation_seed)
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
		"spruce":
			_add_conifer_sapling(local, rng, g, stem_h, 0.27, LFPalette.SPRUCE_TRUNK, LFPalette.SPRUCE_DARK, LFPalette.SPRUCE_MID, LFPalette.SPRUCE_LIGHT)
		"larch":
			_add_conifer_sapling(local, rng, g, stem_h, 0.21, LFPalette.LARCH_TRUNK, LFPalette.LARCH_DARK, LFPalette.LARCH_MID, LFPalette.LARCH_LIGHT)
		"maple":
			_add_leafy_sapling(local, rng, g, stem_h, LFPalette.MAPLE_TRUNK, LFPalette.MAPLE_DARK, LFPalette.MAPLE_ACCENT, Vector3(0.20, 0.18, 0.20))
		"willow":
			_add_leafy_sapling(local, rng, g, stem_h, LFPalette.WILLOW_TRUNK, LFPalette.WILLOW_DARK, LFPalette.WILLOW_LIGHT, Vector3(0.15, 0.27, 0.15))
		"cherry":
			_add_leafy_sapling(local, rng, g, stem_h, LFPalette.CHERRY_TRUNK, LFPalette.CHERRY_DARK, LFPalette.CHERRY_LIGHT, Vector3(0.21, 0.17, 0.21))
		"rowan":
			local.add_trunk(Vector3.ZERO, Vector3(0.0, stem_h * 0.58, 0.0), 0.028, 0.019, 5, LFPalette.ROWAN_TRUNK, 0.3, LFPalette.ROWAN_TRUNK.lightened(0.08), rng)
			local.add_faceted_blob(Vector3(0.0, stem_h * 0.66, 0.0), Vector3(0.18, 0.15, 0.18) * lerpf(0.7, 1.1, g), rng, LFPalette.ROWAN_DARK, LFPalette.ROWAN_MID, rng.randf() * TAU, 0.13)
			_add_berry_octa(local, Vector3(0.10, stem_h * 0.54, 0.08), 0.055 * lerpf(0.7, 1.1, g), LFPalette.ROWAN_BERRY)
		_:
			local.add_trunk(Vector3.ZERO, Vector3(0.0, stem_h * 0.45, 0.0), 0.03, 0.022, 5, LFPalette.PINE_TRUNK, 0.2, LFPalette.PINE_TRUNK.lightened(0.08), rng)
			local.add_cone_tier(Vector3(0.0, stem_h * 0.28, 0.0), 0.24 * lerpf(0.7, 1.0, g), stem_h * 0.45, 6, LFPalette.PINE_DARK, LFPalette.PINE_MID, rng.randf() * TAU)
			local.add_cone_tier(Vector3(0.0, stem_h * 0.56, 0.0), 0.17 * lerpf(0.7, 1.0, g), stem_h * 0.44, 6, LFPalette.PINE_MID, LFPalette.PINE_LIGHT, rng.randf() * TAU)
	builder.append(local, xform)


static func _add_conifer_sapling(builder: LFLowPoly, rng: RandomNumberGenerator, g: float, stem_h: float, spread: float, trunk_color: Color, dark: Color, mid: Color, light: Color) -> void:
	builder.add_trunk(Vector3.ZERO, Vector3(0.0, stem_h * 0.32, 0.0), 0.03, 0.022, 5, trunk_color, 0.2, trunk_color.lightened(0.08), rng)
	builder.add_cone_tier(Vector3(0.0, stem_h * 0.12, 0.0), spread * lerpf(0.7, 1.0, g), stem_h * 0.48, 6, dark, mid, rng.randf() * TAU)
	builder.add_cone_tier(Vector3(0.0, stem_h * 0.42, 0.0), spread * 0.68 * lerpf(0.7, 1.0, g), stem_h * 0.56, 6, mid, light, rng.randf() * TAU)


static func _add_leafy_sapling(builder: LFLowPoly, rng: RandomNumberGenerator, g: float, stem_h: float, trunk_color: Color, dark: Color, light: Color, radii: Vector3) -> void:
	builder.add_trunk(Vector3.ZERO, Vector3(0.0, stem_h * 0.55, 0.0), 0.03, 0.02, 5, trunk_color, 0.3, trunk_color.lightened(0.08), rng)
	builder.add_faceted_blob(Vector3(0.0, stem_h * 0.64, 0.0), radii * lerpf(0.7, 1.1, g), rng, dark, light, rng.randf() * TAU, 0.13)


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


## Spruce: tall narrow pyramid of 5 dense tiers, darker and bluer than pine.
## 5-gon trunk (13) + 5 cones 6/7/6/7/6 (96) = 109 tris.
static func _add_spruce_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height: float = float([3.60, 3.95, 3.35][variant]) * rng.randf_range(0.95, 1.05)
	var width: float = float([1.55, 1.70, 1.45][variant]) * rng.randf_range(0.94, 1.06)
	var trunk_top := height * 0.30
	builder.add_trunk(Vector3.ZERO, Vector3(rng.randf_range(-0.03, 0.03), trunk_top, rng.randf_range(-0.03, 0.03)), width * 0.075, width * 0.055, 5, LFPalette.SPRUCE_TRUNK, rng.randf() * TAU, LFPalette.SPRUCE_TRUNK.lightened(0.08), rng)
	var sides := [6, 7, 6, 7, 6]
	var base_rot := rng.randf() * TAU
	for i in 5:
		var t := float(i) / 4.0
		var base_y := height * (0.10 + 0.56 * t)
		var tier_h := height * 0.34
		var radius := width * 0.5 * (1.0 - 0.64 * t) * rng.randf_range(0.97, 1.03)
		var color := LFPalette.SPRUCE_DARK.lerp(LFPalette.SPRUCE_MID, 0.25 + 0.55 * t)
		var color_top := LFPalette.SPRUCE_MID.lerp(LFPalette.SPRUCE_LIGHT, 0.30 + 0.55 * t)
		var center := Vector3(rng.randf_range(-0.015, 0.015) * width, base_y, rng.randf_range(-0.015, 0.015) * width)
		var apex_offset := Vector3(rng.randf_range(-0.015, 0.015) * width, 0.0, rng.randf_range(-0.015, 0.015) * width)
		builder.add_cone_tier(center, radius, tier_h, int(sides[i]), color, color_top, base_rot + float(i) * 0.55 + rng.randf_range(-0.10, 0.10), apex_offset, 0.30)


## Larch: light yellow-green conifer with 4 airy tiers and a visible trunk.
## 5-gon trunk (13) + 4 cones 6/7/6/7 (78) = 91 tris.
static func _add_larch_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height: float = float([3.45, 3.20, 3.70][variant]) * rng.randf_range(0.95, 1.05)
	var width: float = float([1.35, 1.25, 1.45][variant]) * rng.randf_range(0.94, 1.06)
	var trunk_top := height * 0.42
	builder.add_trunk(Vector3.ZERO, Vector3(rng.randf_range(-0.03, 0.03), trunk_top, rng.randf_range(-0.03, 0.03)), width * 0.068, width * 0.048, 5, LFPalette.LARCH_TRUNK, rng.randf() * TAU, LFPalette.LARCH_TRUNK.lightened(0.08), rng)
	var sides := [6, 7, 6, 7]
	var base_rot := rng.randf() * TAU
	for i in 4:
		var t := float(i) / 3.0
		var base_y := height * (0.24 + 0.50 * t)
		var tier_h := height * (0.30 - 0.04 * t)
		var radius := width * 0.5 * (1.0 - 0.68 * t) * rng.randf_range(0.97, 1.03)
		var color := LFPalette.LARCH_DARK.lerp(LFPalette.LARCH_MID, 0.25 + 0.55 * t)
		var color_top := LFPalette.LARCH_MID.lerp(LFPalette.LARCH_LIGHT, 0.35 + 0.55 * t)
		var center := Vector3(rng.randf_range(-0.015, 0.015) * width, base_y, rng.randf_range(-0.015, 0.015) * width)
		var apex_offset := Vector3(rng.randf_range(-0.015, 0.015) * width, 0.0, rng.randf_range(-0.015, 0.015) * width)
		builder.add_cone_tier(center, radius, tier_h, int(sides[i]), color, color_top, base_rot + float(i) * 0.62 + rng.randf_range(-0.12, 0.12), apex_offset, 0.28)


## Maple: taller bare trunk (0.50h) with 6 rounded blobs; upper crown has warm orange highlights.
## 6-gon trunk (16) + 5 blobs (100) = 116 for v0; 6 blobs = 136 for v1/v2.
static func _add_maple_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height: float = float([2.55, 2.80, 2.35][variant]) * rng.randf_range(0.95, 1.05)
	var width: float = float([2.10, 2.30, 1.95][variant]) * rng.randf_range(0.94, 1.06)
	var trunk_top := height * 0.50
	var lean := Vector3(rng.randf_range(-0.04, 0.04), trunk_top, rng.randf_range(-0.04, 0.04))
	builder.add_trunk(Vector3.ZERO, lean, width * 0.075, width * 0.052, 6, LFPalette.MAPLE_TRUNK, rng.randf() * TAU, LFPalette.MAPLE_TRUNK.lightened(0.08), rng)
	var swing := rng.randf() * TAU
	# Upper crown: 3 blobs MID -> ACCENT (warm orange top facets).
	for i in 3:
		var angle := PI * 0.5 + TAU * float(i) / 3.0 + rng.randf_range(-0.08, 0.08)
		var offset := Vector3(cos(angle) * width * 0.23 + rng.randf_range(-0.02, 0.02) * width, height * 0.80 + rng.randf_range(-0.02, 0.02) * height, sin(angle) * width * 0.23 + rng.randf_range(-0.02, 0.02) * width)
		var radii := Vector3(width * 0.28, height * 0.19, width * 0.28) * rng.randf_range(0.96, 1.04)
		builder.add_faceted_blob(offset, radii, rng, LFPalette.MAPLE_MID, LFPalette.MAPLE_ACCENT, swing + float(i), 0.12)
	# Lower crown: 3 blobs DARK -> MID (v0 skips the last one).
	var lower_count := 3 if variant != 0 else 2
	for i in lower_count:
		var angle := PI / 6.0 + TAU * float(i) / 3.0 + rng.randf_range(-0.08, 0.08)
		var offset := Vector3(cos(angle) * width * 0.24 + rng.randf_range(-0.02, 0.02) * width, height * 0.60 + rng.randf_range(-0.02, 0.02) * height, sin(angle) * width * 0.24 + rng.randf_range(-0.02, 0.02) * width)
		var radii := Vector3(width * 0.23, height * 0.15, width * 0.23) * rng.randf_range(0.96, 1.04)
		builder.add_faceted_blob(offset, radii, rng, LFPalette.MAPLE_DARK, LFPalette.MAPLE_MID, swing + 3.0 + float(i), 0.12)


## Willow: wide, weeping crown of elongated downward blobs around a tilted trunk.
## 5-gon trunk (13) + 2 branches (20) + 1 top blob (20) + 5 blobs (100) = 153 for v0; 6 hanging blobs = 173 for v1/v2.
static func _add_willow_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height: float = float([2.30, 2.50, 2.10][variant]) * rng.randf_range(0.95, 1.05)
	var width: float = float([2.60, 2.85, 2.35][variant]) * rng.randf_range(0.94, 1.06)
	var trunk_top := height * 0.38
	var lean := Vector3(rng.randf_range(-0.04, 0.04) * width, trunk_top, rng.randf_range(-0.04, 0.04) * width)
	builder.add_trunk(Vector3.ZERO, lean, width * 0.075, width * 0.05, 5, LFPalette.WILLOW_TRUNK, rng.randf() * TAU, LFPalette.WILLOW_TRUNK.lightened(0.08), rng)
	var branch_targets: Array[Vector3] = [
		Vector3(width * 0.18, height * 0.47, rng.randf_range(-0.03, 0.03) * width),
		Vector3(-width * 0.17, height * 0.45, width * rng.randf_range(-0.04, 0.04)),
	]
	for target in branch_targets:
		builder.add_trunk(Vector3(0.0, trunk_top * 0.82, 0.0), target, width * 0.034, width * 0.02, 4, LFPalette.WILLOW_TRUNK.darkened(0.04), rng.randf() * TAU, Color(0, 0, 0, 0), rng)
	var swing := rng.randf() * TAU
	# Top crown blob.
	builder.add_faceted_blob(Vector3(lean.x * 0.7, height * 0.80, lean.z * 0.7), Vector3(width * 0.24, height * 0.17, width * 0.24) * rng.randf_range(0.96, 1.04), rng, LFPalette.WILLOW_MID, LFPalette.WILLOW_LIGHT, swing, 0.10)
	# Weeping ring: 6 elongated blobs (v0 uses 5) centered at 0.37-0.50h.
	var hanging_count := 6 if variant != 0 else 5
	for i in hanging_count:
		var angle := swing + TAU * float(i) / float(hanging_count) + rng.randf_range(-0.10, 0.10)
		var center := Vector3(cos(angle) * width * 0.34, height * (0.46 + rng.randf_range(-0.04, 0.03)), sin(angle) * width * 0.34)
		var hr := width * 0.17 * rng.randf_range(0.95, 1.05)
		var radii := Vector3(hr, hr * 1.6, hr)
		var low := LFPalette.WILLOW_DARK if i % 2 == 0 else LFPalette.WILLOW_MID
		var high := LFPalette.WILLOW_MID if i % 2 == 0 else LFPalette.WILLOW_LIGHT
		builder.add_faceted_blob(center, radii, rng, low, high, swing + float(i), 0.10)


## Small faceted berry (octahedron, 8 tris) used for saplings.
static func _add_berry_octa(builder: LFLowPoly, center: Vector3, radius: float, color: Color) -> void:
	var v := [Vector3(radius, 0, 0), Vector3(-radius, 0, 0), Vector3(0, radius, 0), Vector3(0, -radius, 0), Vector3(0, 0, radius), Vector3(0, 0, -radius)]
	var faces := [[2, 0, 4], [2, 4, 1], [2, 1, 5], [2, 5, 0], [3, 4, 0], [3, 1, 4], [3, 5, 1], [3, 0, 5]]
	for f in faces:
		var a: Vector3 = center + v[int(f[0])]
		var b: Vector3 = center + v[int(f[1])]
		var c: Vector3 = center + v[int(f[2])]
		builder.add_tri(a, b, c, color, (a + b + c) / 3.0 - center)


## Rowan: small slender tree, 3 light canopy blobs + 2-3 red berry blobs (v1 has 3).
## 5-gon trunk (13) + 3 blobs (60) + 2 berry blobs (40) = 113; +3 berry blobs = 133.
static func _add_rowan_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height: float = float([1.95, 2.15, 1.80][variant]) * rng.randf_range(0.95, 1.05)
	var width: float = float([1.25, 1.35, 1.15][variant]) * rng.randf_range(0.94, 1.06)
	var trunk_top := height * 0.55
	var lean := Vector3(rng.randf_range(-0.03, 0.03) * width, trunk_top, rng.randf_range(-0.03, 0.03) * width)
	builder.add_trunk(Vector3.ZERO, lean, width * 0.065, width * 0.045, 5, LFPalette.ROWAN_TRUNK, rng.randf() * TAU, LFPalette.ROWAN_TRUNK.lightened(0.08), rng)
	var swing := rng.randf() * TAU
	# Three small light canopy umbrellas (radii 0.30-0.34 of width).
	var canopy: Array = [
		[Vector3(lean.x * 0.6, height * 0.80, lean.z * 0.6), Vector3(width * 0.34, height * 0.16, width * 0.34), true],
		[Vector3(width * 0.19, height * 0.66, width * 0.04), Vector3(width * 0.30, height * 0.13, width * 0.30), false],
		[Vector3(-width * 0.19, height * 0.65, -width * 0.03), Vector3(width * 0.30, height * 0.13, width * 0.30), false],
	]
	for def in canopy:
		var offset: Vector3 = def[0] + Vector3(rng.randf_range(-0.025, 0.025) * width, rng.randf_range(-0.025, 0.025) * height, rng.randf_range(-0.025, 0.025) * width)
		var radii: Vector3 = def[1] * rng.randf_range(0.96, 1.04)
		var is_top: bool = bool(def[2])
		var low := LFPalette.ROWAN_MID if is_top else LFPalette.ROWAN_DARK
		var high := LFPalette.ROWAN_LIGHT if is_top else LFPalette.ROWAN_MID
		builder.add_faceted_blob(offset, radii, rng, low, high, swing, 0.11)
	# Red berry blobs on the lower canopy edge (radius >= 0.11 * width, ~0.14 m).
	var berry_r := width * 0.12
	var berries: Array = [
		Vector3(width * 0.32, height * 0.58, width * 0.08),
		Vector3(-width * 0.29, height * 0.60, -width * 0.10),
	]
	if variant == 1:
		berries.append(Vector3(width * 0.02, height * 0.55, width * 0.31))
	for i in berries.size():
		var pos: Vector3 = berries[i] + Vector3(rng.randf_range(-0.02, 0.02) * width, rng.randf_range(-0.02, 0.02) * height, rng.randf_range(-0.02, 0.02) * width)
		var br := berry_r * rng.randf_range(0.92, 1.08)
		builder.add_faceted_blob(pos, Vector3(br, br, br), rng, LFPalette.ROWAN_BERRY.darkened(0.08), LFPalette.ROWAN_BERRY.lightened(0.12), swing + float(i), 0.10)


## Cherry: low dark trunk with 2 branches and a wide flat cap of pink blossom blobs.
## 5-gon trunk (13) + 2 branches (20) + 4 blobs (80) = 113 for v0; 5 blobs = 133 for v1/v2.
static func _add_cherry_local(builder: LFLowPoly, variation_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var variant := absi(variation_seed) % 3
	var height: float = float([2.05, 2.25, 1.90][variant]) * rng.randf_range(0.95, 1.05)
	var width: float = float([2.20, 2.40, 2.00][variant]) * rng.randf_range(0.94, 1.06)
	var trunk_top := height * 0.45
	var lean := Vector3(rng.randf_range(-0.04, 0.04) * width, trunk_top, rng.randf_range(-0.04, 0.04) * width)
	builder.add_trunk(Vector3.ZERO, lean, width * 0.075, width * 0.05, 5, LFPalette.CHERRY_TRUNK, rng.randf() * TAU, LFPalette.CHERRY_TRUNK.lightened(0.08), rng)
	var branch_targets: Array[Vector3] = [
		Vector3(width * 0.21, height * 0.60, rng.randf_range(-0.04, 0.04) * width),
		Vector3(-width * 0.20, height * 0.59, width * rng.randf_range(-0.05, 0.05)),
	]
	for target in branch_targets:
		builder.add_trunk(Vector3(0.0, trunk_top * 0.82, 0.0), target, width * 0.036, width * 0.022, 4, LFPalette.CHERRY_TRUNK.darkened(0.04), rng.randf() * TAU, Color(0, 0, 0, 0), rng)
	var swing := rng.randf() * TAU
	var blobs: Array = [
		[Vector3(lean.x * 0.6, height * 0.78, lean.z * 0.6), Vector3(width * 0.34, height * 0.18, width * 0.34), LFPalette.CHERRY_MID, LFPalette.CHERRY_LIGHT],
		[Vector3(width * 0.25, height * 0.62, width * 0.04), Vector3(width * 0.27, height * 0.15, width * 0.27), LFPalette.CHERRY_DARK, LFPalette.CHERRY_MID],
		[Vector3(-width * 0.25, height * 0.61, -width * 0.03), Vector3(width * 0.27, height * 0.15, width * 0.27), LFPalette.CHERRY_DARK, LFPalette.CHERRY_MID],
		[Vector3(0.0, height * 0.52, 0.0), Vector3(width * 0.30, height * 0.14, width * 0.30), LFPalette.CHERRY_CORE, LFPalette.CHERRY_DARK],
	]
	if variant != 0:
		blobs.append([Vector3(width * 0.02, height * 0.66, -width * 0.24), Vector3(width * 0.24, height * 0.13, width * 0.24), LFPalette.CHERRY_DARK, LFPalette.CHERRY_MID])
	for i in blobs.size():
		var def: Array = blobs[i]
		var offset: Vector3 = def[0] + Vector3(rng.randf_range(-0.025, 0.025) * width, rng.randf_range(-0.025, 0.025) * height, rng.randf_range(-0.025, 0.025) * width)
		var radii: Vector3 = def[1] * rng.randf_range(0.96, 1.04)
		builder.add_faceted_blob(offset, radii, rng, def[2], def[3], swing + float(i), 0.11)
