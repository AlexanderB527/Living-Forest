extends RefCounted
class_name Undergrowth
## Детерминированный подлесок по чанкам (W04). Не хранится в сохранении, не награда.

const MAX_ITEMS_PER_CHUNK := 14
const MAX_ATTEMPTS := 80
const CAPS := {
	"grass": 6,
	"flower": 3,
	"fern": 2,
	"bush": 2,
	"mushroom": 2,
	"reed": 3,
	"pebble": 2,
}
const SCALE_RANGES := {
	"grass": [0.8, 1.2],
	"flower": [0.7, 1.0],
	"fern": [0.8, 1.1],
	"bush": [0.8, 1.2],
	"mushroom": [0.6, 1.0],
	"reed": [0.8, 1.2],
	"pebble": [0.7, 1.1],
}

static var _items_cache_seed: int = -2147483647
static var _items_cache_version: int = -1
static var _items_cache: Dictionary = {}


static func items_for_chunk(forest_seed: int, generator_version: int, cx: int, cz: int) -> Array:
	if forest_seed != _items_cache_seed or generator_version != _items_cache_version:
		_items_cache.clear()
		_items_cache_seed = forest_seed
		_items_cache_version = generator_version
	var key := Vector2i(cx, cz)
	if _items_cache.has(key):
		return _items_cache[key].duplicate(true)
	var computed: Array = _compute_items_for_chunk(forest_seed, generator_version, cx, cz)
	if _items_cache.size() > 4000:
		_items_cache.clear()
	_items_cache[key] = computed
	return computed.duplicate(true)


static func clear_cache() -> void:
	_items_cache.clear()
	_items_cache_seed = -2147483647
	_items_cache_version = -1


static func _compute_items_for_chunk(forest_seed: int, generator_version: int, cx: int, cz: int) -> Array:
	var rng: RandomNumberGenerator = ForestHash.rng_for([forest_seed, generator_version, cx, cz, 701])
	var chunk_min_x: float = float(cx) * ForestConfig.CHUNK_SIZE_M
	var chunk_min_z: float = float(cz) * ForestConfig.CHUNK_SIZE_M
	var padding: float = 0.12
	var target_count: int = rng.randi_range(8, MAX_ITEMS_PER_CHUNK)
	var items: Array = []
	var counts := {}
	var attempts: int = 0
	while items.size() < target_count and attempts < MAX_ATTEMPTS:
		attempts += 1
		var x: float = snappedf(rng.randf_range(chunk_min_x + padding, chunk_min_x + ForestConfig.CHUNK_SIZE_M - padding), 0.001)
		var z: float = snappedf(rng.randf_range(chunk_min_z + padding, chunk_min_z + ForestConfig.CHUNK_SIZE_M - padding), 0.001)
		var surface: Dictionary = ForestField.nature_at(x, z, forest_seed, generator_version)
		var allowed: Array = _allowed_kinds(surface)
		if allowed.is_empty():
			continue
		# Перемешиваем выбор детерминированно от rng; берём первый вид, не превысивший лимит.
		var start_index: int = rng.randi_range(0, allowed.size() - 1)
		var chosen := ""
		for offset in range(allowed.size()):
			var candidate: String = allowed[(start_index + offset) % allowed.size()]
			if int(counts.get(candidate, 0)) < int(CAPS.get(candidate, 0)):
				chosen = candidate
				break
		if chosen == "":
			continue
		items.append(_make_item(chosen, x, z, rng))
		counts[chosen] = int(counts.get(chosen, 0)) + 1

	if items.is_empty():
		# Гарантия непустого подлеска в каждом сушевом/береговом чанке: детерминированный обход сетки.
		var fallback = _fallback_item(forest_seed, generator_version, cx, cz, rng)
		if fallback != null:
			items.append(fallback)
	return items


static func _allowed_kinds(surface: Dictionary) -> Array:
	var kind: String = str(surface.get("kind", ""))
	if kind == "water" or kind == "rock":
		return []
	if kind == "shore":
		return ["reed", "grass", "pebble"]
	var biome: String = str(surface.get("biome", "forest"))
	match biome:
		"meadow":
			return ["grass", "flower", "pebble"]
		"forest":
			return ["grass", "fern", "mushroom", "bush"]
		"hill":
			return ["grass", "bush", "pebble"]
		"rocky":
			return ["grass", "pebble"]
		_:
			return ["grass"]


static func _make_item(kind: String, x: float, z: float, rng: RandomNumberGenerator) -> Dictionary:
	var scale_range: Array = SCALE_RANGES.get(kind, [0.8, 1.1])
	return {
		"kind": kind,
		"x": x,
		"z": z,
		"rotation": snappedf(rng.randf_range(0.0, TAU), 0.0001),
		"scale": snappedf(rng.randf_range(float(scale_range[0]), float(scale_range[1])), 0.001),
		"variation": rng.randi_range(0, 3),
	}


static func _fallback_item(forest_seed: int, generator_version: int, cx: int, cz: int, rng: RandomNumberGenerator):
	var base_x: float = float(cx) * ForestConfig.CHUNK_SIZE_M
	var base_z: float = float(cz) * ForestConfig.CHUNK_SIZE_M
	var steps: int = 8
	var step: float = ForestConfig.CHUNK_SIZE_M / float(steps)
	for iz in range(steps):
		for ix in range(steps):
			var x: float = snappedf(base_x + (float(ix) + 0.5) * step, 0.001)
			var z: float = snappedf(base_z + (float(iz) + 0.5) * step, 0.001)
			var surface: Dictionary = ForestField.nature_at(x, z, forest_seed, generator_version)
			var allowed: Array = _allowed_kinds(surface)
			if allowed.is_empty():
				continue
			var kind: String = "grass"
			if str(surface.get("kind", "")) == "shore":
				kind = "reed"
			return _make_item(kind, x, z, rng)
	return null
