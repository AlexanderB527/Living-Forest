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
const PLINTH_BOTTOM_Y := -1.2
const PLINTH_TURF_Y := -0.16
const PLINTH_MID_Y := -0.66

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
	var shade: float = float(ForestHash.hash_ints([seed_value, version, ix / 2, iz / 2, 41]) % 100) / 100.0
	var fine: float = float(ForestHash.hash_ints([seed_value, version, ix, iz, 43]) % 100) / 100.0
	if h < ForestField.WATER_LEVEL - 0.03:
		return UNDERWATER.lerp(ROCK_DEAD, shade * 0.3 + fine * 0.1)
	if h < ForestField.WATER_LEVEL + 0.045:
		return SAND.lerp(SAND_DARK, shade * 0.5 + fine * 0.2)
	if h > 0.34:
		return HILL.lerp(LFPaletteScript.GRASS_DARK, shade * 0.55 + fine * 0.15)
	var base: Color = LFPaletteScript.GRASS_MID.lerp(LFPaletteScript.GRASS_LIGHT, clampf((h + 0.02) / 0.22, 0.0, 1.0) * 0.75 + shade * 0.2)
	if h > 0.2:
		base = base.lerp(LFPaletteScript.GRASS_LIT, (h - 0.2) * 1.4)
	elif h < 0.05:
		base = base.lerp(MEADOW, (0.05 - h) * 6.0)
	return base.lightened((fine - 0.5) * 0.07)


static func _add_ground_chunk(builder, seed_value: int, version: int, cx: int, cz: int, lod: int) -> void:
	var size: float = ForestConfig.CHUNK_SIZE_M
	# LOD0: 0.25 м (читаемый рельеф и чаша пруда ring1); LOD1: 1 м для внешних колец.
	var cells: int = 16 if lod <= 0 else 4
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
			var min_h: float = minf(minf(p00.y, p10.y), minf(p01.y, p11.y))
			var color: Color
			if h_mid < ForestField.WATER_LEVEL - 0.03:
				color = _ground_color(seed_value, version, int(x0 * 4.0) + ix, int(z0 * 4.0) + iz, min_h)
			elif min_h < ForestField.WATER_LEVEL + 0.02:
				color = SAND.lerp(SAND_DARK, 0.35 + float(ForestHash.hash_ints([seed_value, version, int(x0 * 2.0) + ix, int(z0 * 2.0) + iz, 43]) % 30) / 100.0)
			else:
				color = _ground_color(seed_value, version, int(x0 * 2.0) + ix, int(z0 * 2.0) + iz, h_mid)
			builder.add_tri(p00, p10, p11, color, Vector3.UP)
			builder.add_tri(p00, p11, p01, color.lightened(0.018), Vector3.UP)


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
			if maxf(absf(x), absf(z)) <= ForestField.WATER_FREE_R - 1e-4:
				continue
			var h00: float = float(heights[iz][ix])
			var h10: float = float(heights[iz][ix + 1])
			var h01: float = float(heights[iz + 1][ix])
			var h11: float = float(heights[iz + 1][ix + 1])
			var min_corner: float = minf(minf(h00, h10), minf(h01, h11))
			# Вода рисуется, если хотя бы один угол ячейки ниже уровня: небольшой пруд ring1 читается.
			if min_corner >= ForestField.WATER_LEVEL:
				continue
			var h_mid: float = (h00 + h10 + h01 + h11) * 0.25
			var depth: float = clampf((ForestField.WATER_LEVEL - minf(h_mid, min_corner)) / 0.18, 0.0, 1.0)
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
## Гранёная плита-срез почвы под раскрытой территорией: turf/soil/deep слои по периметру bounds
## плюс детерминированные скальные выступы на боковых гранях (декор, не мешает деревьям).
static func build_plinth_mesh(seed_value: int, version: int, bounds: Dictionary) -> ArrayMesh:
	if typeof(bounds) != TYPE_DICTIONARY or not bounds.has("min_x"):
		return null
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if not bounds.has(key):
			return null
	var min_x: float = float(bounds.min_x)
	var max_x: float = float(bounds.max_x)
	var min_z: float = float(bounds.min_z)
	var max_z: float = float(bounds.max_z)
	var builder = LFLowPolyScript.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(ForestHash.hash_ints([seed_value, version, 811])) + 1
	var side: float = maxf(max_x - min_x, max_z - min_z)
	# ring1 (8 м): 5 сегментов на сторону = 120 tris + 4 скальных выступа = 200 tris.
	var segs: int = clampi(int(round(side / 1.6)), 5, 24)
	var edges: Array = [
		{"a": Vector2(min_x, max_z), "b": Vector2(max_x, max_z), "out": Vector3(0.0, 0.0, 1.0)},
		{"a": Vector2(max_x, max_z), "b": Vector2(max_x, min_z), "out": Vector3(1.0, 0.0, 0.0)},
		{"a": Vector2(max_x, min_z), "b": Vector2(min_x, min_z), "out": Vector3(0.0, 0.0, -1.0)},
		{"a": Vector2(min_x, min_z), "b": Vector2(min_x, max_z), "out": Vector3(-1.0, 0.0, 0.0)},
	]
	for edge in edges:
		var a2: Vector2 = edge["a"]
		var b2: Vector2 = edge["b"]
		var out: Vector3 = edge["out"]
		for i in segs:
			var t0: float = float(i) / float(segs)
			var t1: float = float(i + 1) / float(segs)
			var x0: float = lerpf(a2.x, b2.x, t0)
			var z0: float = lerpf(a2.y, b2.y, t0)
			var x1: float = lerpf(a2.x, b2.x, t1)
			var z1: float = lerpf(a2.y, b2.y, t1)
			var h0: float = ForestField.height_at(x0, z0, seed_value, version)
			var h1: float = ForestField.height_at(x1, z1, seed_value, version)
			var p0 := Vector3(x0, h0, z0)
			var p1 := Vector3(x1, h1, z1)
			var shade: float = rng.randf_range(-0.035, 0.035)
			var turf_color: Color = _shade(LFPaletteScript.TURF_SIDE, shade)
			var soil_color: Color = _shade(LFPaletteScript.SOIL_UPPER if rng.randf() > 0.5 else LFPaletteScript.SOIL_MID, shade * 0.7)
			var deep_color: Color = _shade(LFPaletteScript.SOIL_DEEP if rng.randf() > 0.5 else LFPaletteScript.SOIL_BOTTOM, shade * 0.5)
			var p0_turf := Vector3(x0, PLINTH_TURF_Y, z0)
			var p1_turf := Vector3(x1, PLINTH_TURF_Y, z1)
			var p0_mid := Vector3(x0, PLINTH_MID_Y, z0)
			var p1_mid := Vector3(x1, PLINTH_MID_Y, z1)
			var p0_bot := Vector3(x0, PLINTH_BOTTOM_Y, z0)
			var p1_bot := Vector3(x1, PLINTH_BOTTOM_Y, z1)
			builder.add_quad(p0, p1, p1_turf, p0_turf, turf_color, out)
			builder.add_quad(p0_turf, p1_turf, p1_mid, p0_mid, soil_color, out)
			builder.add_quad(p0_mid, p1_mid, p1_bot, p0_bot, deep_color, out)
	# Скальные выступы на боковых гранях (как гранёные утёсы у края диорамы).
	var rock_mesh: ArrayMesh = build_rock_mesh()
	var rock_arrays: Array = rock_mesh.surface_get_arrays(0)
	var rock_verts: PackedVector3Array = rock_arrays[Mesh.ARRAY_VERTEX]
	var rock_tris: int = rock_verts.size() / 3
	var rock_scale_ref: float = 0.5
	for edge in edges:
		var out_e: Vector3 = edge["out"]
		var side_len: float = (Vector2(edge["b"].x, edge["b"].y) - Vector2(edge["a"].x, edge["a"].y)).length()
		var count: int = 1 if side_len <= 10.0 else 2
		for k in count:
			var along: float = (float(k) + rng.randf_range(0.25, 0.75)) / float(count) * side_len
			var dir2: Vector2 = (Vector2(edge["b"].x, edge["b"].y) - Vector2(edge["a"].x, edge["a"].y)).normalized()
			var pos2: Vector2 = Vector2(edge["a"].x, edge["a"].y) + dir2 * along
			var rad: float = rng.randf_range(0.36, 0.62)
			var center := Vector3(pos2.x, rng.randf_range(-1.0, -0.35), pos2.y) + out_e * (rad * 0.16)
			var yaw: float = rng.randf() * TAU
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(rad / rock_scale_ref, rad * 0.62 / 0.30, rad / rock_scale_ref * 0.85))
			for i in range(0, rock_tris * 3, 3):
				var v0: Vector3 = center + basis * (rock_verts[i] - Vector3(0.0, 0.26, 0.0))
				var v1: Vector3 = center + basis * (rock_verts[i + 1] - Vector3(0.0, 0.26, 0.0))
				var v2: Vector3 = center + basis * (rock_verts[i + 2] - Vector3(0.0, 0.26, 0.0))
				var fc: Vector3 = (v0 + v1 + v2) / 3.0
				var outward: Vector3 = (fc - center) + out_e * 0.6
				var idx: int = i + (k * 7)
				var rock_color: Color = LFPaletteScript.ROCK_LIGHT if (idx % 3) == 0 else LFPaletteScript.ROCK_DARK
				rock_color = rock_color.darkened(0.08)
				if (idx % 5) == 0:
					rock_color = rock_color.lerp(LFPaletteScript.ROCK_MOSS, 0.4)
				builder.add_tri(v0, v1, v2, rock_color, outward)
	return builder.commit()


static func _shade(color: Color, amount: float) -> Color:
	if amount >= 0.0:
		return color.lightened(amount)
	return color.darkened(-amount)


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
