class_name UndergrowthMesher
extends RefCounted
## Stage 004: меши подлеска (<= 12 tris на вид) и трансформы инстансов из Undergrowth.items_for_chunk.
## Внешние кольца (> 4) разрежены (до 3 предметов на чанк) для бюджета <= 25k tris.

const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")
const KINDS := ["grass", "flower", "fern", "bush", "mushroom", "reed", "pebble"]
const OUTER_RING_LIMIT := 3
const MAX_TRIS_PER_KIND := 12
const LUSH_MAX_RING := 2
const LUSH_COUNT := 14
const DISPLAY_SCALE := {
	"grass": 1.35, "flower": 1.3, "fern": 1.4, "bush": 1.3,
	"mushroom": 1.2, "reed": 1.2, "pebble": 1.0,
}
const LUSH_CAPS := {"grass": 6, "flower": 4, "fern": 3, "bush": 3, "mushroom": 2, "reed": 2, "pebble": 3}

static var _mesh_cache: Dictionary = {}


static func clear_cache() -> void:
	_mesh_cache.clear()


static func get_mesh(kind: String) -> ArrayMesh:
	if _mesh_cache.has(kind):
		return _mesh_cache[kind]
	var mesh := build_mesh(kind)
	_mesh_cache[kind] = mesh
	return mesh


static func mesh_triangles(kind: String) -> int:
	var mesh := get_mesh(kind)
	if mesh == null:
		return 0
	return mesh.get_faces().size() / 3


static func _add_octa(builder, center: Vector3, radii: Vector3, low: Color, high: Color, rng: RandomNumberGenerator) -> void:
	var top := center + Vector3(0, radii.y, 0)
	var bot := center - Vector3(0, radii.y, 0)
	var ring: Array[Vector3] = []
	for i in range(4):
		var a: float = float(i) * TAU / 4.0 + 0.4
		var jitter: float = rng.randf_range(0.85, 1.12)
		ring.append(center + Vector3(cos(a) * radii.x, 0.0, sin(a) * radii.z) * jitter)
	for i in range(4):
		var a2: Vector3 = ring[i]
		var b2: Vector3 = ring[(i + 1) % 4]
		var mid: Vector3 = (a2 + b2) * 0.5 - center
		builder.add_tri(a2, b2, top, high if i % 2 == 0 else low, Vector3(mid.x, maxf(mid.y, 0.05), mid.z) + Vector3(0, 0.3, 0))
		builder.add_tri(a2, bot, b2, low.darkened(0.08), Vector3(mid.x, -0.2, mid.z))


static func build_mesh(kind: String) -> ArrayMesh:
	var builder = LFLowPolyScript.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 300 + absi(ForestHash.hash_string(kind) % 1000)
	match kind:
		"grass":
			for i in range(2):
				var a: float = 0.5 + float(i) * 1.5
				var dir := Vector3(cos(a), 0.0, sin(a))
				var side := Vector3(-dir.z, 0.0, dir.x)
				var h: float = 0.24 + 0.05 * float(i)
				builder.add_tri(-side * 0.045, side * 0.045, dir * 0.07 + Vector3(0, h, 0), LFPaletteScript.TUFT_DARK if i == 0 else LFPaletteScript.TUFT_LIGHT, dir + Vector3(0, 0.5, 0))
				builder.add_tri(side * 0.045, -side * 0.045, dir * 0.07 + Vector3(0, h, 0), LFPaletteScript.TUFT_LIGHT.darkened(0.08), -dir + Vector3(0, 0.5, 0))
		"flower":
			for i in range(2):
				var a2: float = float(i) * 1.57 + 0.3
				var d := Vector3(cos(a2) * 0.018, 0.0, sin(a2) * 0.018)
				builder.add_tri(Vector3(-d.z, 0.0, d.x), Vector3(d.z, 0.0, -d.x), Vector3(0.01, 0.22, 0.0), LFPaletteScript.TUFT_DARK, Vector3(0, 0.3, 1))
			var center := Vector3(0.0, 0.25, 0.0)
			for i in range(4):
				var ang: float = float(i) * TAU / 4.0
				var p1 := center + Vector3(cos(ang) * 0.07, -0.02, sin(ang) * 0.07)
				var p2 := center + Vector3(cos(ang + 0.8) * 0.045, 0.015, sin(ang + 0.8) * 0.045)
				builder.add_tri(center, p1, p2, Color("F2D56B").lightened(0.03 * float(i)), Vector3(0, 1, 0))
		"fern":
			for i in range(3):
				var a3: float = float(i) * TAU / 3.0 + 0.2
				var dir3 := Vector3(cos(a3), 0.0, sin(a3))
				var side3 := Vector3(-dir3.z, 0.0, dir3.x)
				var mid := dir3 * 0.16 + Vector3(0, 0.15, 0)
				var tip := dir3 * 0.34 + Vector3(0, 0.20, 0)
				builder.add_tri(Vector3.ZERO, side3 * 0.055 + mid, tip, LFPaletteScript.GRASS_LIGHT.lerp(LFPaletteScript.TUFT_DARK, 0.25), dir3 + Vector3(0, 0.5, 0))
				builder.add_tri(Vector3.ZERO, tip, -side3 * 0.055 + mid, LFPaletteScript.GRASS_DARK.lerp(LFPaletteScript.TUFT_DARK, 0.3), Vector3(dir3.x, 0.6, dir3.z))
		"bush":
			_add_octa(builder, Vector3(0.0, 0.20, 0.0), Vector3(0.30, 0.20, 0.26), LFPaletteScript.OAK_DARK, LFPaletteScript.OAK_LIGHT, rng)
			builder.add_tri(Vector3(0.16, 0.16, 0.08), Vector3(0.20, 0.36, 0.14), Vector3(0.32, 0.14, 0.16), LFPaletteScript.GRASS_LIGHT, Vector3(0, 0.4, 0.8))
		"mushroom":
			for i in range(2):
				var sx: float = -0.022 + 0.044 * float(i)
				builder.add_tri(Vector3(sx - 0.018, 0.0, 0.018), Vector3(sx + 0.018, 0.0, -0.018), Vector3(sx, 0.11, 0.0), Color("E8DFC8"), Vector3(0, 0.2, 1))
			_add_octa(builder, Vector3(0.0, 0.135, 0.0), Vector3(0.095, 0.055, 0.095), Color("B95B45"), Color("D97A5B"), rng)
		"reed":
			for i in range(2):
				var ox: float = -0.035 + 0.07 * float(i)
				var h2: float = 0.5 + 0.09 * float(i)
				builder.add_tri(Vector3(ox - 0.014, 0.0, 0.014), Vector3(ox + 0.014, 0.0, -0.014), Vector3(ox * 1.4, h2, 0.01), Color("6E8F4A"), Vector3(0, 0.3, 1))
				builder.add_tri(Vector3(ox + 0.014, 0.0, 0.014), Vector3(ox - 0.014, 0.0, -0.014), Vector3(ox * 1.4, h2, 0.01), Color("5C7C3D"), Vector3(0, 0.3, -1))
		"pebble":
			_add_octa(builder, Vector3(0.0, 0.055, 0.0), Vector3(0.11, 0.06, 0.09), LFPaletteScript.ROCK_DARK, LFPaletteScript.ROCK_LIGHT, rng)
		_:
			builder.add_tri(Vector3(-0.04, 0.0, 0.0), Vector3(0.04, 0.0, 0.0), Vector3(0.0, 0.16, 0.02), LFPaletteScript.TUFT_DARK, Vector3(0, 0.4, 1))
	return builder.commit()


## Доп. декор ближних колец (вид «лесной поляны»): те же поля ForestField, не сохраняется.
static func _lush_items(forest_seed: int, version: int, chunk: Vector2i) -> Array:
	var rng: RandomNumberGenerator = ForestHash.rng_for([forest_seed, version, chunk.x, chunk.y, 977])
	var base_x: float = float(chunk.x) * ForestConfig.CHUNK_SIZE_M
	var base_z: float = float(chunk.y) * ForestConfig.CHUNK_SIZE_M
	var items: Array = []
	var counts := {}
	var attempts := 0
	while items.size() < LUSH_COUNT and attempts < 48:
		attempts += 1
		var x: float = snappedf(rng.randf_range(base_x + 0.18, base_x + ForestConfig.CHUNK_SIZE_M - 0.18), 0.001)
		var z: float = snappedf(rng.randf_range(base_z + 0.18, base_z + ForestConfig.CHUNK_SIZE_M - 0.18), 0.001)
		var surface: Dictionary = ForestField.nature_at(x, z, forest_seed, version)
		var kind: String = str(surface.get("kind", ""))
		if kind == "water" or kind == "rock":
			continue
		var allowed: Array
		if kind == "shore":
			allowed = ["reed", "grass", "pebble"]
		else:
			match str(surface.get("biome", "forest")):
				"meadow":
					allowed = ["grass", "flower", "bush", "pebble"]
				"forest":
					allowed = ["grass", "fern", "bush", "mushroom"]
				_:
					allowed = ["grass", "bush", "pebble", "fern"]
		var chosen := ""
		var start: int = rng.randi_range(0, allowed.size() - 1)
		for offset in range(allowed.size()):
			var candidate: String = str(allowed[(start + offset) % allowed.size()])
			if int(counts.get(candidate, 0)) < int(LUSH_CAPS.get(candidate, 2)):
				chosen = candidate
				break
		if chosen == "":
			continue
		counts[chosen] = int(counts.get(chosen, 0)) + 1
		items.append({
			"kind": chosen, "x": x, "z": z,
			"rotation": snappedf(rng.randf_range(0.0, TAU), 0.0001),
			"scale": snappedf(rng.randf_range(0.85, 1.15), 0.001),
		})
	return items


## Возвращает {kind: Array[Transform3D]} для раскрытых чанков; внешние кольца разрежены.
static func batch_transforms(forest_seed: int, version: int, chunks: Array) -> Dictionary:
	var by_kind := {}
	for kind in KINDS:
		by_kind[kind] = []
	for chunk in chunks:
		if not (chunk is Vector2i):
			continue
		var ring: int = ForestConfig.ring_of_chunk(chunk.x, chunk.y)
		var items: Array = Undergrowth.items_for_chunk(forest_seed, version, chunk.x, chunk.y)
		if ring <= LUSH_MAX_RING:
			items.append_array(_lush_items(forest_seed, version, chunk))
		var use_count: int = items.size()
		var scale_mul := 1.0
		if ring > 4:
			use_count = min(items.size(), OUTER_RING_LIMIT)
			scale_mul = 0.85
		for i in range(use_count):
			var item: Dictionary = items[i]
			var kind: String = str(item.get("kind", "grass"))
			if not by_kind.has(kind):
				continue
			var x: float = float(item.get("x", 0.0))
			var z: float = float(item.get("z", 0.0))
			var y: float = ForestField.height_at(x, z, forest_seed, version)
			if str(kind) == "reed":
				y = maxf(y, ForestField.WATER_LEVEL)
			var yaw: float = float(item.get("rotation", 0.0))
			var scale_v: float = float(item.get("scale", 1.0)) * scale_mul * float(DISPLAY_SCALE.get(kind, 1.0))
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_v, scale_v, scale_v))
			by_kind[kind].append(Transform3D(basis, Vector3(x, y, z)))
	return by_kind
