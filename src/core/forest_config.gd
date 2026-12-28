extends RefCounted
class_name ForestConfig
## Константы и геометрия территории леса (этап 004). Чистые функции без состояния.

const CHUNK_SIZE_M := 4.0
const CELL_SIZE_M := 0.5
const TREES_PER_CHUNK := 3
const MIN_TREE_DISTANCE_M := 1.1
const WATER_MARGIN_M := 0.35
const ROCK_MARGIN_M := 0.45
const BOUNDS_MARGIN_M := 0.35
const MAX_SLOPE := 0.45
const WATER_LEVEL := -0.12
const GROWTH_DAYS := 7.0
const DAY_MS := 86_400_000
const GENERATOR_VERSION := 2
const LEGACY_GENERATOR_VERSION := 1


static func capacity(ring: int) -> int:
	if ring <= 0:
		return 0
	return TREES_PER_CHUNK * 4 * ring * ring


static func required_ring(tree_count: int) -> int:
	var count: int = max(0, tree_count)
	if count == 0:
		return 1
	var k: int = int(ceil(sqrt(float(count) / float(TREES_PER_CHUNK * 4)) - 1e-9))
	return max(1, k)


static func ring_for_bounds(bounds: Dictionary) -> int:
	# Возвращает k, если bounds == bounds_for_ring(k), иначе 0.
	if typeof(bounds) != TYPE_DICTIONARY:
		return 0
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if not bounds.has(key):
			return 0
	var half_x: float = (float(bounds.max_x) - float(bounds.min_x)) * 0.5
	var half_z: float = (float(bounds.max_z) - float(bounds.min_z)) * 0.5
	var cx: float = (float(bounds.max_x) + float(bounds.min_x)) * 0.5
	var cz: float = (float(bounds.max_z) + float(bounds.min_z)) * 0.5
	if abs(cx) > 0.000001 or abs(cz) > 0.000001:
		return 0
	if abs(half_x - half_z) > 0.000001:
		return 0
	var ring_f: float = half_x / CHUNK_SIZE_M # H(k) = 4k = CHUNK_SIZE_M * k
	if ring_f < 1.0 - 0.000001:
		return 0
	var ring: int = int(round(ring_f))
	if abs(ring_f - float(ring)) > 0.000001:
		return 0
	return ring


static func bounds_for_ring(ring: int) -> Dictionary:
	var k: int = max(1, ring)
	var h: float = CHUNK_SIZE_M * float(k)
	return {"min_x": -h, "max_x": h, "min_z": -h, "max_z": h}


static func ring_of_chunk(cx: int, cz: int) -> int:
	return max(max(abs(cx), abs(cz)), max(abs(cx + 1), abs(cz + 1)))


static func chunks_in_ring(ring: int) -> Array:
	# Чанки, впервые появляющиеся в кольце ring (для ring=1: 4 чанка, ring=2: 12 и т.д.).
	var result: Array = []
	if ring <= 0:
		return result
	for cz in range(-ring, ring):
		for cx in range(-ring, ring):
			if ring_of_chunk(cx, cz) == ring:
				result.append(Vector2i(cx, cz))
	return result


static func chunks_up_to_ring(ring: int) -> Array:
	var result: Array = []
	if ring <= 0:
		return result
	for cz in range(-ring, ring):
		for cx in range(-ring, ring):
			result.append(Vector2i(cx, cz))
	return result
