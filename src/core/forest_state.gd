extends RefCounted
class_name ForestState
## Модель леса. earned_count — производное trees.size(), не хранится.
## bounds — производное от кольца территории (ForestConfig); generator_version мигрирует 1→2
## без перегенерации/перемещения существующих деревьев.

var seed: int = 0
var generator_version: int = ForestConfig.GENERATOR_VERSION
var bounds: Dictionary = {}
var trees: Array = []
var reward_remainder_ms: int = 0


static func default_bounds() -> Dictionary:
	return ForestConfig.bounds_for_ring(1)


static func defaults(seed_value: int = 0) -> Dictionary:
	return {
		"seed": seed_value,
		"generator_version": ForestConfig.GENERATOR_VERSION,
		"bounds": default_bounds(),
		"reward_remainder_ms": 0,
		"trees": [],
	}


static func cover_ring(trees_list: Array) -> int:
	var max_coord: float = 0.0
	for tree in trees_list:
		var tx: float
		var tz: float
		if tree is ForestTree:
			tx = tree.x
			tz = tree.z
		elif typeof(tree) == TYPE_DICTIONARY:
			tx = float(tree.get("x", 0.0))
			tz = float(tree.get("z", 0.0))
		else:
			continue
		max_coord = max(max_coord, max(absf(tx), absf(tz)))
	if max_coord <= 0.000001:
		return 1
	return max(1, int(ceil((max_coord - 0.000001) / ForestConfig.CHUNK_SIZE_M)))


static func _valid_bounds_dict(raw) -> bool:
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if not raw.has(key):
			return false
		if typeof(raw[key]) != TYPE_INT and typeof(raw[key]) != TYPE_FLOAT:
			return false
	return float(raw.min_x) < float(raw.max_x) and float(raw.min_z) < float(raw.max_z)


func to_dict() -> Dictionary:
	var tree_dicts: Array = []
	for tree in trees:
		if tree is ForestTree:
			tree_dicts.append(tree.to_dict())
		elif typeof(tree) == TYPE_DICTIONARY:
			tree_dicts.append(ForestTree.from_dict(tree).to_dict())
	return {
		"seed": seed,
		"generator_version": generator_version,
		"bounds": bounds.duplicate(true),
		"reward_remainder_ms": reward_remainder_ms,
		"trees": tree_dicts,
	}


static func from_dict(data: Dictionary) -> ForestState:
	var f := ForestState.new()
	f.bounds = default_bounds()
	if typeof(data) != TYPE_DICTIONARY:
		return f
	f.seed = int(data.get("seed", 0))
	var raw_version: int = max(1, int(data.get("generator_version", ForestConfig.GENERATOR_VERSION)))
	f.reward_remainder_ms = int(data.get("reward_remainder_ms", 0))
	var raw_trees = data.get("trees", [])
	if typeof(raw_trees) == TYPE_ARRAY:
		for raw_tree in raw_trees:
			if typeof(raw_tree) == TYPE_DICTIONARY:
				f.trees.append(ForestTree.from_dict(raw_tree))

	var raw_bounds = data.get("bounds", null)
	var has_bounds: bool = _valid_bounds_dict(raw_bounds)
	if has_bounds:
		f.bounds = {
			"min_x": float(raw_bounds.min_x), "max_x": float(raw_bounds.max_x),
			"min_z": float(raw_bounds.min_z), "max_z": float(raw_bounds.max_z),
		}
	var required: int = ForestConfig.required_ring(f.trees.size())
	var cover: int = cover_ring(f.trees)

	if raw_version < ForestConfig.GENERATOR_VERSION:
		# Миграция v1→v2: старые деревья/координаты сохраняются, bounds расширяется до покрытия.
		f.generator_version = ForestConfig.GENERATOR_VERSION
		f.bounds = ForestConfig.bounds_for_ring(max(max(required, cover), 1))
	else:
		f.generator_version = raw_version
		var current_ring: int = ForestConfig.ring_for_bounds(f.bounds) if has_bounds else 0
		if not has_bounds or current_ring <= 0:
			current_ring = max(max(required, cover), 1)
		else:
			current_ring = max(max(current_ring, required), cover)
		f.bounds = ForestConfig.bounds_for_ring(current_ring)
	return f


static func earned_count(forest) -> int:
	if forest is ForestState:
		return forest.trees.size()
	if typeof(forest) == TYPE_DICTIONARY:
		var raw_trees = forest.get("trees", [])
		return raw_trees.size() if typeof(raw_trees) == TYPE_ARRAY else 0
	return 0
