class_name TreeMeshLibrary
extends RefCounted
## Stage 004: кэш мешей деревьев по (species, variant, lod). LOD0 — полный меш SpeciesShapes,
## LOD1 — упрощённый (<= 60 tris); оригинальные процедурные меши, без текстур.

const SpeciesShapesScript = preload("res://src/forest/visual/species_shapes.gd")
const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func variant_of(variation_seed: int) -> int:
	return absi(variation_seed) % 3


## stage: 0 sprout, 1 sapling, 2 young, 3 adult. Молодые/внешние используют упрощённый LOD1.
static func get_tree_mesh(species: String, variant: int, lod: int, stage: int = 3) -> ArrayMesh:
	var sp: String = species if ["pine", "oak", "birch"].has(species) else "pine"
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



