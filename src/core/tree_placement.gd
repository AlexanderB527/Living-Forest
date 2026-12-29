extends RefCounted
class_name TreePlacement
## Детерминированное размещение деревьев (этап 004): кольца чанков 4×4, сетка 0.5 м,
## min distance 1.1 м, только land (не вода/скала/берег), уклон <= 0.45, отступы от воды/скал.
## place_rewards/place_trees мутируют forest только при успехе (работа над копией).

const ATTEMPTS_PER_RING := 400
const MAX_RING_EXPANSIONS := 2


static func place_rewards(forest: Dictionary, session_id: String, species: String, count: int, planted_utc_ms: int, growth_floor_ms: int = 0) -> Array:
	if typeof(forest) != TYPE_DICTIONARY:
		return []
	if not FocusSession.SPECIES.has(species) or count < 0 or planted_utc_ms < 0 or growth_floor_ms < 0:
		return []
	if count == 0:
		return []
	if not _valid_session_id(session_id):
		return []
	var working: Dictionary = forest.duplicate(true)
	var added = _place_into(working, count, species, planted_utc_ms, session_id, false, "", growth_floor_ms)
	if added == null:
		return []
	forest["bounds"] = working["bounds"]
	forest["trees"] = working["trees"]
	forest["generator_version"] = working["generator_version"]
	return added


static func place_trees(forest: Dictionary, count: int, species: String = "pine", planted_utc_ms: int = 0, id_prefix: String = "bulk") -> Array:
	if typeof(forest) != TYPE_DICTIONARY:
		return []
	if not FocusSession.SPECIES.has(species) or count < 0 or planted_utc_ms < 0:
		return []
	if count == 0:
		return []
	if typeof(id_prefix) != TYPE_STRING:
		id_prefix = "bulk"
	var working: Dictionary = forest.duplicate(true)
	var added = _place_into(working, count, species, planted_utc_ms, "", true, id_prefix)
	if added == null:
		return []
	forest["bounds"] = working["bounds"]
	forest["trees"] = working["trees"]
	forest["generator_version"] = working["generator_version"]
	return added


static func is_valid_position(forest: Dictionary, x: float, z: float, species: String) -> bool:
	if typeof(forest) != TYPE_DICTIONARY:
		return false
	if not FocusSession.SPECIES.has(species):
		return false
	var bounds = forest.get("bounds", null)
	if typeof(bounds) != TYPE_DICTIONARY:
		return false
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if not bounds.has(key):
			return false
	var margin: float = ForestConfig.BOUNDS_MARGIN_M
	if x < float(bounds.min_x) + margin or x > float(bounds.max_x) - margin:
		return false
	if z < float(bounds.min_z) + margin or z > float(bounds.max_z) - margin:
		return false
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = max(ForestConfig.GENERATOR_VERSION, int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION)))
	var trees = forest.get("trees", [])
	if typeof(trees) == TYPE_ARRAY:
		if not _far_from_trees(trees, x, z):
			return false
	return _valid_surface(seed_value, version, x, z)


static func _valid_session_id(session_id: String) -> bool:
	return typeof(session_id) == TYPE_STRING and session_id != ""


static func _place_into(working: Dictionary, count: int, species: String, planted_utc_ms: int, session_id: String, is_bulk: bool, id_prefix: String, growth_floor_ms: int = 0):
	if typeof(working.get("seed")) != TYPE_INT and typeof(working.get("seed")) != TYPE_FLOAT:
		working["seed"] = 0
	var seed_value: int = int(working.get("seed", 0))
	var version: int = int(working.get("generator_version", ForestConfig.GENERATOR_VERSION))
	if version < ForestConfig.GENERATOR_VERSION:
		version = ForestConfig.GENERATOR_VERSION
	working["generator_version"] = version
	if typeof(working.get("trees")) != TYPE_ARRAY:
		working["trees"] = []
	var trees: Array = working["trees"]
	var used_ids := {}
	for tree in trees:
		if typeof(tree) == TYPE_DICTIONARY:
			used_ids[str(tree.get("id", ""))] = true
	var ring: int = _forest_ring(working)
	working["bounds"] = ForestConfig.bounds_for_ring(ring)
	var grid: Dictionary = _build_grid(trees)

	var added: Array = []
	var bulk_base: int = trees.size()
	for i in range(count):
		var current_session: String
		var ordinal: int
		var tree_id: String
		if is_bulk:
			# Глобальный индекс дерева в лесу: инкрементальные place_trees с тем же prefix не дублируют id.
			current_session = "bulk:%s:%d" % [id_prefix, bulk_base + i]
			ordinal = 0
			tree_id = current_session
		else:
			current_session = session_id
			ordinal = i
			tree_id = ForestTree.make_id(current_session, ordinal)
		if used_ids.has(tree_id):
			return null
		var session_hash: int = ForestHash.hash_string(current_session)
		var rng: RandomNumberGenerator = ForestHash.rng_for([seed_value, version, session_hash, ordinal])

		var target_ring: int = max(ring, ForestConfig.required_ring(trees.size() + 1))
		if target_ring > ring:
			ring = target_ring
			working["bounds"] = ForestConfig.bounds_for_ring(ring)

		var placed_x: float = 0.0
		var placed_z: float = 0.0
		var placed: bool = false
		var expansions: int = 0
		while not placed and expansions <= MAX_RING_EXPANSIONS:
			var bounds: Dictionary = working["bounds"]
			var min_x: float = float(bounds.min_x) + ForestConfig.BOUNDS_MARGIN_M
			var max_x: float = float(bounds.max_x) - ForestConfig.BOUNDS_MARGIN_M
			var min_z: float = float(bounds.min_z) + ForestConfig.BOUNDS_MARGIN_M
			var max_z: float = float(bounds.max_z) - ForestConfig.BOUNDS_MARGIN_M
			if max_x > min_x and max_z > min_z:
				for _attempt in range(ATTEMPTS_PER_RING):
					var cx: float = snappedf(rng.randf_range(min_x, max_x), 0.001)
					var cz: float = snappedf(rng.randf_range(min_z, max_z), 0.001)
					if _far_from_grid(grid, cx, cz) and _valid_surface(seed_value, version, cx, cz):
						placed_x = cx
						placed_z = cz
						placed = true
						break
			if not placed:
				expansions += 1
				if expansions > MAX_RING_EXPANSIONS:
					break
				ring += 1
				working["bounds"] = ForestConfig.bounds_for_ring(ring)
		if not placed:
			return null

		var variation_seed: int = ForestHash.hash_ints([seed_value, session_hash, ordinal, 77]) & 0x7FFFFFFF
		var tree := ForestTree.new()
		tree.id = tree_id
		tree.reward_session_id = current_session
		tree.ordinal = ordinal
		tree.species = species
		tree.x = placed_x
		tree.z = placed_z
		tree.variation_seed = variation_seed
		tree.planted_utc_ms = planted_utc_ms
		tree.growth_floor = growth_floor_ms
		var tree_dict := tree.to_dict()
		trees.append(tree_dict)
		_grid_add(grid, placed_x, placed_z)
		used_ids[tree_id] = true
		added.append(tree_dict.duplicate(true))
	return added


static func _forest_ring(working: Dictionary) -> int:
	var raw_bounds = working.get("bounds", null)
	var ring: int = ForestConfig.ring_for_bounds(raw_bounds) if typeof(raw_bounds) == TYPE_DICTIONARY else 0
	var trees: Array = working.get("trees", [])
	var required: int = ForestConfig.required_ring(trees.size())
	var cover: int = ForestState.cover_ring(trees)
	return max(max(max(ring, required), cover), 1)


static func _grid_key(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / ForestConfig.MIN_TREE_DISTANCE_M)), int(floor(z / ForestConfig.MIN_TREE_DISTANCE_M)))


static func _build_grid(trees: Array) -> Dictionary:
	var grid := {}
	for tree in trees:
		if typeof(tree) == TYPE_DICTIONARY:
			_grid_add(grid, float(tree.get("x", 0.0)), float(tree.get("z", 0.0)))
	return grid


static func _grid_add(grid: Dictionary, x: float, z: float) -> void:
	var key: Vector2i = _grid_key(x, z)
	if not grid.has(key):
		grid[key] = []
	grid[key].append(Vector2(x, z))


static func _far_from_grid(grid: Dictionary, x: float, z: float) -> bool:
	var cell: Vector2i = _grid_key(x, z)
	var min_sq: float = ForestConfig.MIN_TREE_DISTANCE_M * ForestConfig.MIN_TREE_DISTANCE_M
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var bucket = grid.get(Vector2i(cell.x + dx, cell.y + dz))
			if typeof(bucket) != TYPE_ARRAY:
				continue
			for point in bucket:
				var ddx: float = x - float(point.x)
				var ddz: float = z - float(point.y)
				if ddx * ddx + ddz * ddz < min_sq - 0.0000001:
					return false
	return true


static func _far_from_trees(trees: Array, x: float, z: float) -> bool:
	var min_sq: float = ForestConfig.MIN_TREE_DISTANCE_M * ForestConfig.MIN_TREE_DISTANCE_M
	for tree in trees:
		if typeof(tree) != TYPE_DICTIONARY:
			continue
		var dx: float = x - float(tree.get("x", 0.0))
		var dz: float = z - float(tree.get("z", 0.0))
		if dx * dx + dz * dz < min_sq - 0.0000001:
			return false
	return true


static func _valid_surface(seed_value: int, version: int, x: float, z: float) -> bool:
	var surface: Dictionary = ForestField.surface_at(x, z, seed_value, version)
	if str(surface.kind) != "land":
		return false
	if float(surface.slope) > ForestConfig.MAX_SLOPE:
		return false
	# Отступ от воды и скал (4 стороны на радиусе отступа).
	for i in range(4):
		var angle: float = TAU * float(i) / 4.0
		var wx: float = x + cos(angle) * ForestConfig.WATER_MARGIN_M
		var wz: float = z + sin(angle) * ForestConfig.WATER_MARGIN_M
		if ForestField.is_water(wx, wz, seed_value, version):
			return false
		var rx: float = x + cos(angle) * ForestConfig.ROCK_MARGIN_M
		var rz: float = z + sin(angle) * ForestConfig.ROCK_MARGIN_M
		if ForestField.is_rock(rx, rz, seed_value, version):
			return false
	return true
