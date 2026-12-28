class_name ChunkMesher
extends RefCounted
## Stage 004: meshes for the earned forest from ForestField/ForestConfig (chunks 4x4, rings).
## Ground: seamless world-field heights, flat-shaded vertex colors. Water: flat faceted mesh at WATER_LEVEL.
## Rocks: MultiMesh-ready transforms from ForestField rock clusters. No textures, no external assets.

const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")

const WATER_DEEP := Color("3E7C8C")
const WATER_MID := Color("4C94A0")
const WATER_LIGHT := Color("63B0B4")
const SAND := Color("B7A77A")
const SAND_DARK := Color("9E8F66")
const MEADOW := Color("6FA653")
const MEADOW_LIGHT := Color("7FB75C")
const HILL := Color("8D8A5A")
const UNDERWATER := Color("3A5648")
const ROCK_DEAD := Color("6C7C70")
const MAX_ROCKS := 200

static var _rock_mesh: ArrayMesh = null
static var _material: StandardMaterial3D = null


static func make_material() -> StandardMaterial3D:
	if _material != null:
		return _material
	var material := StandardMaterial3D.new()
	material.resource_name = "LivingForestLowPoly"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.9
	material.metallic = 0.0
	material.metallic_specular = 0.15
	_material = material
	return material


static func _ground_color(seed_value: int, version: int, ix: int, iz: int, h: float) -> Color:
	var shade: float = float(ForestHash.hash_ints([seed_value, version, ix, iz, 41]) % 100) / 100.0
	if h < ForestField.WATER_LEVEL - 0.03:
		return UNDERWATER.lerp(ROCK_DEAD, shade * 0.35)
	if h < ForestField.WATER_LEVEL + 0.035:
		return SAND.lerp(SAND_DARK, shade * 0.5)
	if h < 0.045:
		return MEADOW.lerp(MEADOW_LIGHT, shade)
	if h > 0.35:
		return HILL.lerp(LFPaletteScript.GRASS_DARK, shade * 0.5)
	return LFPaletteScript.GRASS_MID.lerp(LFPaletteScript.GRASS_LIGHT, shade)


static func _add_ground_chunk(builder, seed_value: int, version: int, cx: int, cz: int, lod: int) -> void:
	var size: float = ForestConfig.CHUNK_SIZE_M
	var cells: int = 8 if lod <= 0 else 4
	var step: float = size / float(cells)
	var x0: float = float(cx) * size
	var z0: float = float(cz) * size
	var heights: Array = []
	for iz in range(cells + 1):
		var row: Array = []
		for ix in range(cells + 1):
			var wx: float = x0 + float(ix) * step
			var wz: float = z0 + float(iz) * step
			row.append(ForestField.height_at(wx, wz, seed_value, version))
		heights.append(row)
	for iz in range(cells):
		for ix in range(cells):
			var p00 := Vector3(x0 + float(ix) * step, float(heights[iz][ix]), z0 + float(iz) * step)
			var p10 := Vector3(x0 + float(ix + 1) * step, float(heights[iz][ix + 1]), z0 + float(iz) * step)
			var p01 := Vector3(x0 + float(ix) * step, float(heights[iz + 1][ix]), z0 + float(iz + 1) * step)
			var p11 := Vector3(x0 + float(ix + 1) * step, float(heights[iz + 1][ix + 1]), z0 + float(iz + 1) * step)
			var h_mid: float = (p00.y + p10.y + p01.y + p11.y) * 0.25
			var color: Color = _ground_color(seed_value, version, int(x0 * 2.0) + ix, int(z0 * 2.0) + iz, h_mid)
			builder.add_tri(p00, p10, p11, color, Vector3.UP)
			builder.add_tri(p00, p11, p01, color.lightened(0.025), Vector3.UP)


static func build_ground_mesh(seed_value: int, version: int, cx: int, cz: int, lod: int = 0) -> ArrayMesh:
	var builder = LFLowPolyScript.begin()
	_add_ground_chunk(builder, seed_value, version, cx, cz, lod)
	return builder.commit()


static func build_ground_mesh_for_chunks(seed_value: int, version: int, chunks: Array, lod: int) -> ArrayMesh:
	var builder = LFLowPolyScript.begin()
	for chunk in chunks:
		if chunk is Vector2i:
			_add_ground_chunk(builder, seed_value, version, chunk.x, chunk.y, lod)
	return builder.commit()


## Один плоский гранёный меш воды по раскрытой территории. step: 0.5 (inner) / 1.0 (outer).
static func build_water_mesh(seed_value: int, version: int, bounds: Dictionary, step: float) -> ArrayMesh:
	if typeof(bounds) != TYPE_DICTIONARY or not bounds.has("min_x"):
		return null
	var builder = LFLowPolyScript.begin()
	var min_x: float = float(bounds.min_x)
	var min_z: float = float(bounds.min_z)
	var nx: int = int(round((float(bounds.max_x) - min_x) / step))
	var nz: int = int(round((float(bounds.max_z) - min_z) / step))
	var y_water: float = ForestField.WATER_LEVEL + 0.008
	var heights: Array = []
	for iz in range(nz + 1):
		var row: Array = []
		for ix in range(nx + 1):
			row.append(ForestField.height_at(min_x + float(ix) * step, min_z + float(iz) * step, seed_value, version))
		heights.append(row)
	for ix in range(nx):
		var x: float = min_x + (float(ix) + 0.5) * step
		for iz in range(nz):
			var z: float = min_z + (float(iz) + 0.5) * step
			if maxf(absf(x), absf(z)) <= 3.0:
				continue
			var h00: float = float(heights[iz][ix])
			var h10: float = float(heights[iz][ix + 1])
			var h01: float = float(heights[iz + 1][ix])
			var h11: float = float(heights[iz + 1][ix + 1])
			var h_mid: float = (h00 + h10 + h01 + h11) * 0.25
			if h_mid >= ForestField.WATER_LEVEL:
				continue
			var depth: float = clampf((ForestField.WATER_LEVEL - h_mid) / 0.18, 0.0, 1.0)
			var color: Color = WATER_LIGHT.lerp(WATER_DEEP, depth)
			var p00 := Vector3(min_x + float(ix) * step, y_water, min_z + float(iz) * step)
			var p10 := Vector3(min_x + float(ix + 1) * step, y_water, min_z + float(iz) * step)
			var p01 := Vector3(min_x + float(ix) * step, y_water, min_z + float(iz + 1) * step)
			var p11 := Vector3(min_x + float(ix + 1) * step, y_water, min_z + float(iz + 1) * step)
			builder.add_tri(p00, p10, p11, color, Vector3.UP)
			builder.add_tri(p00, p11, p01, color.lightened(0.04), Vector3.UP)
	return builder.commit()


static func build_rock_mesh() -> ArrayMesh:
	if _rock_mesh != null:
		return _rock_mesh
	var builder = LFLowPolyScript.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7701
	LFLowPolyScript.add_icosahedron(builder, Vector3(0.0, 0.26, 0.0), Vector3(0.5, 0.30, 0.44), rng, LFPaletteScript.ROCK_DARK, LFPaletteScript.ROCK_LIGHT, 0.16, 0.4, LFPaletteScript.ROCK_MOSS)
	_rock_mesh = builder.commit()
	return _rock_mesh


## Детерминированные трансформы скал (≤ max_instances) для раскрытых чанков.
static func build_rock_instances(seed_value: int, version: int, chunks: Array, max_instances: int = MAX_ROCKS) -> Array:
	var transforms: Array = []
	var limit: int = min(max_instances, MAX_ROCKS)
	for chunk in chunks:
		if transforms.size() >= limit:
			break
		if not (chunk is Vector2i):
			continue
		var clusters: Array = ForestField.rock_clusters_for_chunk(seed_value, version, chunk.x, chunk.y)
		for cluster in clusters:
			if transforms.size() >= limit:
				break
			var cx: float = float(cluster.x)
			var cz: float = float(cluster.z)
			var radius: float = float(cluster.radius)
			var h: float = ForestField.height_at(cx, cz, seed_value, version)
			var yaw: float = float(abs(ForestHash.hash_ints([seed_value, version, int(round(cx * 10.0)), int(round(cz * 10.0)), 53])) % 628) / 100.0
			var scale_f: float = radius / 0.5
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_f * 1.15, scale_f * 0.95, scale_f * 1.05))
			transforms.append(Transform3D(basis, Vector3(cx, h - 0.03, cz)))
	return transforms
