class_name TreeMeshLibrary
extends RefCounted
## Stage 004: кэш мешей деревьев по (species, variant, lod). LOD0 — полный меш SpeciesShapes,
## LOD1 — упрощённый (<= 60 tris); оригинальные процедурные меши, без текстур.

const SpeciesShapesScript = preload("res://src/forest/visual/species_shapes.gd")
const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")
const SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func variant_of(variation_seed: int) -> int:
	return absi(variation_seed) % 3


## stage: 0 sprout, 1 sapling, 2 young, 3 adult. Молодые/внешние используют упрощённый LOD1.
static func get_tree_mesh(species: String, variant: int, lod: int, stage: int = 3) -> ArrayMesh:
	var sp: String = species if SPECIES.has(species) else "pine"
	var v: int = clampi(variant, 0, 2)
	var use_lod: int = 1 if (lod >= 1 or stage <= 1) else 0
	if use_lod == 1 and stage <= 1:
		# Саженец: упрощённый силуэт (LOD1) масштабируется через ForestGrowth.visual_scale.
		pass
	var key := "%s:%d:%d" % [sp, v, use_lod]
	if _cache.has(key):
		return _cache[key]
	var mesh: ArrayMesh
	if use_lod == 0:
		mesh = SpeciesShapesScript.build_tree(sp, v)
	else:
		mesh = _build_lod1(sp, v)
	_cache[key] = mesh
	return mesh


static func _build_lod1(species: String, variant: int) -> ArrayMesh:
	var builder = LFLowPolyScript.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + variant * 17 + species.hash() % 97
	match species:
		"oak":
			var trunk_h: float = [1.05, 1.18, 0.96][variant]
			builder.add_trunk(Vector3.ZERO, Vector3(rng.randf_range(-0.03, 0.03), trunk_h, rng.randf_range(-0.03, 0.03)), 0.14, 0.10, 4, LFPaletteScript.OAK_TRUNK, rng.randf() * TAU, LFPaletteScript.OAK_TRUNK.lightened(0.08), rng)
			builder.add_faceted_blob(Vector3(0.0, trunk_h + 0.30, 0.0), Vector3(0.80, 0.54, 0.74), rng, LFPaletteScript.OAK_DARK, LFPaletteScript.OAK_LIGHT, rng.randf() * TAU, 0.14)
			builder.add_faceted_blob(Vector3(0.42, trunk_h + 0.04, 0.06), Vector3(0.56, 0.42, 0.52), rng, LFPaletteScript.OAK_MID, LFPaletteScript.OAK_LIGHT, rng.randf() * TAU, 0.14)
		"spruce":
			# 4-gon trunk (10) + 2 narrow 5-gon cones (30) = 40 tris.
			var full_h_sp: float = [3.40, 3.72, 3.15][variant]
			var half_w_sp: float = [0.55, 0.61, 0.50][variant]
			var trunk_h_sp := full_h_sp * 0.22
			builder.add_trunk(Vector3.ZERO, Vector3(0.0, trunk_h_sp, 0.0), 0.11, 0.08, 4, LFPaletteScript.SPRUCE_TRUNK, rng.randf() * TAU, LFPaletteScript.SPRUCE_TRUNK.lightened(0.08), rng)
			var rot_sp: float = rng.randf() * TAU
			builder.add_cone_tier(Vector3(0.0, full_h_sp * 0.08, 0.0), half_w_sp, full_h_sp * 0.55, 5, LFPaletteScript.SPRUCE_DARK, LFPaletteScript.SPRUCE_MID, rot_sp, Vector3.ZERO, 0.30)
			builder.add_cone_tier(Vector3(0.0, full_h_sp * 0.40, 0.0), half_w_sp * 0.66, full_h_sp * 0.58, 5, LFPaletteScript.SPRUCE_MID, LFPaletteScript.SPRUCE_LIGHT, rot_sp + 0.5, Vector3.ZERO, 0.30)
		"larch":
			# 4-gon trunk (10) + 2 light 5-gon cones (30) = 40 tris.
			var full_h_la: float = [3.45, 3.20, 3.70][variant]
			var half_w_la: float = [0.52, 0.48, 0.56][variant]
			var trunk_h_la := full_h_la * 0.42
			builder.add_trunk(Vector3.ZERO, Vector3(0.0, trunk_h_la, 0.0), 0.09, 0.06, 4, LFPaletteScript.LARCH_TRUNK, rng.randf() * TAU, LFPaletteScript.LARCH_TRUNK.lightened(0.08), rng)
			var rot_la: float = rng.randf() * TAU
			builder.add_cone_tier(Vector3(0.0, full_h_la * 0.28, 0.0), half_w_la, full_h_la * 0.40, 5, LFPaletteScript.LARCH_DARK, LFPaletteScript.LARCH_MID, rot_la, Vector3.ZERO, 0.28)
			builder.add_cone_tier(Vector3(0.0, full_h_la * 0.60, 0.0), half_w_la * 0.66, full_h_la * 0.40, 5, LFPaletteScript.LARCH_MID, LFPaletteScript.LARCH_LIGHT, rot_la + 0.5, Vector3.ZERO, 0.28)
		"maple":
			# 4-gon trunk (10) + 2 round blobs (40) = 50 tris.
			var h_ma: float = [2.55, 2.80, 2.35][variant]
			var trunk_h_ma := h_ma * 0.50
			builder.add_trunk(Vector3.ZERO, Vector3(rng.randf_range(-0.03, 0.03), trunk_h_ma, rng.randf_range(-0.03, 0.03)), 0.13, 0.09, 4, LFPaletteScript.MAPLE_TRUNK, rng.randf() * TAU, LFPaletteScript.MAPLE_TRUNK.lightened(0.08), rng)
			builder.add_faceted_blob(Vector3(0.0, trunk_h_ma + h_ma * 0.30, 0.0), Vector3(0.72, 0.50, 0.68), rng, LFPaletteScript.MAPLE_MID, LFPaletteScript.MAPLE_LIGHT, rng.randf() * TAU, 0.14)
			builder.add_faceted_blob(Vector3(0.42, trunk_h_ma + h_ma * 0.08, 0.06), Vector3(0.52, 0.40, 0.50), rng, LFPaletteScript.MAPLE_DARK, LFPaletteScript.MAPLE_ACCENT, rng.randf() * TAU, 0.14)
		"willow":
			# 4-gon trunk (10) + 2 elongated blobs (40) = 50 tris.
			var h_wi: float = [2.30, 2.50, 2.10][variant]
			var trunk_h_wi := h_wi * 0.38
			builder.add_trunk(Vector3.ZERO, Vector3(rng.randf_range(-0.04, 0.04), trunk_h_wi, rng.randf_range(-0.04, 0.04)), 0.12, 0.08, 4, LFPaletteScript.WILLOW_TRUNK, rng.randf() * TAU, LFPaletteScript.WILLOW_TRUNK.lightened(0.08), rng)
			builder.add_faceted_blob(Vector3(0.0, h_wi * 0.74, 0.0), Vector3(0.95, 0.42, 0.88), rng, LFPaletteScript.WILLOW_MID, LFPaletteScript.WILLOW_LIGHT, rng.randf() * TAU, 0.12)
			builder.add_faceted_blob(Vector3(0.36, h_wi * 0.42, 0.08), Vector3(0.48, 0.62, 0.46), rng, LFPaletteScript.WILLOW_DARK, LFPaletteScript.WILLOW_MID, rng.randf() * TAU, 0.12)
		"rowan":
			# 4-gon trunk (10) + canopy blob (20) + berry blob (20) = 50 tris.
			var h_ro: float = [1.95, 2.15, 1.80][variant]
			var trunk_h_ro := h_ro * 0.55
			builder.add_trunk(Vector3.ZERO, Vector3(rng.randf_range(-0.03, 0.03), trunk_h_ro, rng.randf_range(-0.03, 0.03)), 0.10, 0.07, 4, LFPaletteScript.ROWAN_TRUNK, rng.randf() * TAU, LFPaletteScript.ROWAN_TRUNK.lightened(0.08), rng)
			builder.add_faceted_blob(Vector3(0.0, trunk_h_ro + h_ro * 0.23, 0.0), Vector3(0.56, 0.40, 0.54), rng, LFPaletteScript.ROWAN_DARK, LFPaletteScript.ROWAN_LIGHT, rng.randf() * TAU, 0.13)
			builder.add_faceted_blob(Vector3(0.36, trunk_h_ro + h_ro * 0.12, 0.08), Vector3(0.17, 0.17, 0.17), rng, LFPaletteScript.ROWAN_BERRY.darkened(0.08), LFPaletteScript.ROWAN_BERRY.lightened(0.12), rng.randf() * TAU, 0.10)
		"cherry":
			# 4-gon trunk (10) + 2 pink blobs (40) = 50 tris.
			var h_ch: float = [2.05, 2.25, 1.90][variant]
			var trunk_h_ch := h_ch * 0.45
			builder.add_trunk(Vector3.ZERO, Vector3(rng.randf_range(-0.03, 0.03), trunk_h_ch, rng.randf_range(-0.03, 0.03)), 0.13, 0.09, 4, LFPaletteScript.CHERRY_TRUNK, rng.randf() * TAU, LFPaletteScript.CHERRY_TRUNK.lightened(0.08), rng)
			builder.add_faceted_blob(Vector3(0.0, trunk_h_ch + h_ch * 0.31, 0.0), Vector3(0.76, 0.46, 0.72), rng, LFPaletteScript.CHERRY_MID, LFPaletteScript.CHERRY_LIGHT, rng.randf() * TAU, 0.13)
			builder.add_faceted_blob(Vector3(-0.40, trunk_h_ch + h_ch * 0.10, 0.06), Vector3(0.50, 0.38, 0.48), rng, LFPaletteScript.CHERRY_DARK, LFPaletteScript.CHERRY_MID, rng.randf() * TAU, 0.13)
		"birch":
			var trunk_h2: float = [2.15, 2.30, 1.95][variant]
			var lean := Vector3(rng.randf_range(-0.04, 0.04), trunk_h2, rng.randf_range(-0.04, 0.04))
			builder.add_trunk(Vector3.ZERO, lean, 0.075, 0.05, 4, LFPaletteScript.BIRCH_TRUNK, rng.randf() * TAU, LFPaletteScript.BIRCH_TRUNK.darkened(0.1), rng)
			builder.add_bark_band(Vector3(lean.x * 0.4, trunk_h2 * 0.4, lean.z * 0.4), 0.07, 0.09, 4, LFPaletteScript.BIRCH_DASH, rng.randf() * TAU)
			builder.add_faceted_blob(Vector3(lean.x, trunk_h2 + 0.02, lean.z), Vector3(0.50, 0.48, 0.50), rng, LFPaletteScript.BIRCH_MID, LFPaletteScript.BIRCH_LIGHT, rng.randf() * TAU, 0.13)
			builder.add_faceted_blob(Vector3(lean.x + 0.34, trunk_h2 - 0.30, lean.z + 0.05), Vector3(0.36, 0.34, 0.36), rng, LFPaletteScript.BIRCH_DARK, LFPaletteScript.BIRCH_MID, rng.randf() * TAU, 0.13)
		_:
			var trunk_h3: float = [0.70, 0.80, 0.62][variant]
			builder.add_trunk(Vector3.ZERO, Vector3(0.0, trunk_h3, 0.0), 0.11, 0.08, 4, LFPaletteScript.PINE_TRUNK, rng.randf() * TAU, LFPaletteScript.PINE_TRUNK.lightened(0.08), rng)
			var base_rot: float = rng.randf() * TAU
			builder.add_cone_tier(Vector3(0.0, trunk_h3 * 0.55, 0.0), 0.72, 1.35, 5, LFPaletteScript.PINE_DARK, LFPaletteScript.PINE_MID, base_rot, Vector3.ZERO, 0.35)
			builder.add_cone_tier(Vector3(0.0, trunk_h3 * 0.55 + 0.78, 0.0), 0.50, 1.30, 5, LFPaletteScript.PINE_MID, LFPaletteScript.PINE_LIGHT, base_rot + 0.5, Vector3.ZERO, 0.35)
	return builder.commit()