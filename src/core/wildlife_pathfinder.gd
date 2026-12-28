extends RefCounted
class_name WildlifePathfinder
## Проходимая сетка 0.5 м (ForestConfig.CELL_SIZE_M) и A* с лимитом узлов.
## Пути возвращаются как массив мировых центров клеток [{"x":float,"z":float}].

const SQRT2 := 1.4142135623730951
const MAX_ASTAR_NODES := 512
const NEIGHBORS := [
	[1, 0, 1.0], [-1, 0, 1.0], [0, 1, 1.0], [0, -1, 1.0],
	[1, 1, SQRT2], [1, -1, SQRT2], [-1, 1, SQRT2], [-1, -1, SQRT2],
]

static var _cache_key: String = ""
static var _pass_cache: Dictionary = {}


static func clear_cache() -> void:
	_cache_key = ""
	_pass_cache.clear()


static func _forest_ring_key(forest: Dictionary) -> String:
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var ring: int = 0
	var bounds = forest.get("bounds", null)
	if typeof(bounds) == TYPE_DICTIONARY:
		ring = ForestConfig.ring_for_bounds(bounds)
	if ring < 1:
		ring = ForestConfig.required_ring(ForestState.earned_count(forest))
	return "%d:%d:%d" % [seed_value, version, ring]


static func _ensure_cache(forest: Dictionary) -> void:
	var key: String = _forest_ring_key(forest)
	if key != _cache_key:
		_cache_key = key
		_pass_cache.clear()


static func cell_center(gx: int, gz: int) -> Vector2:
	return _center_of_cell(gx, gz)


static func _center_of_cell(gx: int, gz: int) -> Vector2:
	var cs: float = ForestConfig.CELL_SIZE_M
	return Vector2((float(gx) + 0.5) * cs, (float(gz) + 0.5) * cs)


static func _cell_of(x: float, z: float) -> Vector2i:
	var cs: float = ForestConfig.CELL_SIZE_M
	return Vector2i(int(floor(x / cs)), int(floor(z / cs)))


static func _inside_bounds(cx: float, cz: float, bounds: Dictionary) -> bool:
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if not bounds.has(key):
			return false
	return cx >= float(bounds.min_x) - 0.000001 and cx <= float(bounds.max_x) + 0.000001 \
		and cz >= float(bounds.min_z) - 0.000001 and cz <= float(bounds.max_z) + 0.000001


static func _cell_passable(species: String, gx: int, gz: int, forest: Dictionary, seed_value: int, version: int) -> bool:
	var bounds = forest.get("bounds", null)
	if typeof(bounds) != TYPE_DICTIONARY:
		return false
	var center: Vector2 = _center_of_cell(gx, gz)
	if not _inside_bounds(center.x, center.y, bounds):
		return false
	var species_cache = _pass_cache.get(species)
	if species_cache == null:
		species_cache = {}
		_pass_cache[species] = species_cache
	var key := Vector2i(gx, gz)
	if species_cache.has(key):
		return bool(species_cache[key])
	var cfg: Dictionary = WildlifeConfig.get_species(species)
	var movement: String = str(cfg.get("movement", "land"))
	var surface: Dictionary = ForestField.surface_at(center.x, center.y, seed_value, version)
	var ok := false
	match movement:
		"land":
			ok = (str(surface.kind) == "land" or str(surface.kind) == "shore") and float(surface.slope) <= ForestConfig.MAX_SLOPE + 0.000001
		"water":
			ok = str(surface.kind) == "water" or str(surface.kind) == "shore"
		"air":
			ok = str(surface.kind) != "rock"
		_:
			ok = false
	species_cache[key] = ok
	return ok


static func is_passable(species: String, x: float, z: float, forest: Dictionary) -> bool:
	if not WildlifeConfig.is_species(species):
		return false
	if not is_finite(x) or not is_finite(z):
		return false
	_ensure_cache(forest)
	var cell: Vector2i = _cell_of(x, z)
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	return _cell_passable(species, cell.x, cell.y, forest, seed_value, version)


static func nearest_passable(species: String, x: float, z: float, forest: Dictionary, max_radius_cells: int = 8) -> Vector2:
	if not WildlifeConfig.is_species(species) or not is_finite(x) or not is_finite(z):
		return Vector2(-INF, -INF)
	_ensure_cache(forest)
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var start: Vector2i = _cell_of(x, z)
	var limit: int = max(0, max_radius_cells)
	for radius in range(0, limit + 1):
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if max(abs(dx), abs(dz)) != radius:
					continue
				var gx: int = start.x + dx
				var gz: int = start.y + dz
				if _cell_passable(species, gx, gz, forest, seed_value, version):
					return _center_of_cell(gx, gz)
	return Vector2(-INF, -INF)


static func _octile(ax: int, az: int, bx: int, bz: int) -> float:
	var dx: int = abs(ax - bx)
	var dz: int = abs(az - bz)
	return float(max(dx, dz)) + (SQRT2 - 1.0) * float(min(dx, dz))


static func _heap_push(heap: Array, node: Dictionary) -> void:
	heap.append(node)
	var i: int = heap.size() - 1
	while i > 0:
		var parent: int = (i - 1) / 2
		if float(heap[parent].f) <= float(heap[i].f):
			break
		var tmp = heap[parent]
		heap[parent] = heap[i]
		heap[i] = tmp
		i = parent


static func _heap_pop(heap: Array) -> Dictionary:
	var top: Dictionary = heap[0]
	var last = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i: int = 0
	var n: int = heap.size()
	while true:
		var left: int = 2 * i + 1
		var right: int = left + 1
		var smallest: int = i
		if left < n and float(heap[left].f) < float(heap[smallest].f):
			smallest = left
		if right < n and float(heap[right].f) < float(heap[smallest].f):
			smallest = right
		if smallest == i:
			break
		var tmp = heap[smallest]
		heap[smallest] = heap[i]
		heap[i] = tmp
		i = smallest
	return top


static func find_path(species: String, start: Vector2, goal: Vector2, forest: Dictionary, max_nodes: int = MAX_ASTAR_NODES) -> Array:
	var result: Array = []
	if not WildlifeConfig.is_species(species):
		return result
	if not is_finite(start.x) or not is_finite(start.y) or not is_finite(goal.x) or not is_finite(goal.y):
		return result
	_ensure_cache(forest)
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var start_cell: Vector2i = _cell_of(start.x, start.y)
	var goal_cell: Vector2i = _cell_of(goal.x, goal.y)
	if not _cell_passable(species, start_cell.x, start_cell.y, forest, seed_value, version):
		return result
	if not _cell_passable(species, goal_cell.x, goal_cell.y, forest, seed_value, version):
		return result
	if start_cell == goal_cell:
		var c: Vector2 = _center_of_cell(start_cell.x, start_cell.y)
		result.append({"x": c.x, "z": c.y})
		return result
	var node_limit: int = max(1, max_nodes)
	var open_heap: Array = []
	var g_score := {}
	var came_from := {}
	var closed := {}
	var start_key := Vector2i(start_cell.x, start_cell.y)
	var goal_key := Vector2i(goal_cell.x, goal_cell.y)
	g_score[start_key] = 0.0
	_heap_push(open_heap, {"x": start_cell.x, "z": start_cell.y, "f": _octile(start_cell.x, start_cell.y, goal_cell.x, goal_cell.y), "g": 0.0})
	var expanded := 0
	var found := false
	while not open_heap.is_empty():
		var current: Dictionary = _heap_pop(open_heap)
		var cur_key := Vector2i(int(current.x), int(current.z))
		if closed.has(cur_key):
			continue
		closed[cur_key] = true
		expanded += 1
		if expanded > node_limit:
			return result
		if cur_key == goal_key:
			found = true
			break
		for dir in NEIGHBORS:
			var dx: int = int(dir[0])
			var dz: int = int(dir[1])
			var nx: int = cur_key.x + dx
			var nz: int = cur_key.y + dz
			var nkey := Vector2i(nx, nz)
			if closed.has(nkey):
				continue
			if not _cell_passable(species, nx, nz, forest, seed_value, version):
				continue
			if dx != 0 and dz != 0:
				# Запрет срезания углов: обе ортогональные клетки проходимы.
				if not _cell_passable(species, cur_key.x + dx, cur_key.y, forest, seed_value, version):
					continue
				if not _cell_passable(species, cur_key.x, cur_key.y + dz, forest, seed_value, version):
					continue
			var tentative: float = float(g_score.get(cur_key, INF)) + float(dir[2])
			if tentative < float(g_score.get(nkey, INF)):
				g_score[nkey] = tentative
				came_from[nkey] = cur_key
				var f: float = tentative + _octile(nx, nz, goal_cell.x, goal_cell.y)
				_heap_push(open_heap, {"x": nx, "z": nz, "f": f, "g": tentative})
	if not found:
		return result
	var cells: Array = []
	var walk: Vector2i = goal_key
	while true:
		cells.append(walk)
		if walk == start_key:
			break
		if not came_from.has(walk):
			return []
		walk = came_from[walk]
	cells.reverse()
	for cell in cells:
		var center: Vector2 = _center_of_cell(cell.x, cell.y)
		result.append({"x": center.x, "z": center.y})
	return result
