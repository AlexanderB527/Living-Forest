extends RefCounted
class_name WildlifeHabitat
## Детерминированная оценка среды обитания и расчёт желаемой популяции видов (R03 + среда).
## Метрики кэшируются по (seed, generator_version, ring).

static var _metrics_cache: Dictionary = {}


static func clear_cache() -> void:
	_metrics_cache.clear()


static func _forest_ring(forest: Dictionary) -> int:
	var bounds = forest.get("bounds", null)
	var ring: int = ForestConfig.ring_for_bounds(bounds) if typeof(bounds) == TYPE_DICTIONARY else 0
	if ring >= 1:
		return ring
	return ForestConfig.required_ring(ForestState.earned_count(forest))


static func metrics(forest: Dictionary) -> Dictionary:
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var ring: int = _forest_ring(forest)
	var key := "%d:%d:%d" % [seed_value, version, ring]
	var terrain: Dictionary
	if _metrics_cache.has(key):
		terrain = _metrics_cache[key]
	else:
		terrain = _compute_terrain_metrics(seed_value, version, ring)
		if _metrics_cache.size() > 1024:
			_metrics_cache.clear()
		_metrics_cache[key] = terrain
	var out: Dictionary = terrain.duplicate(true)
	out["trees_total"] = ForestState.earned_count(forest)
	return out


static func _compute_terrain_metrics(seed_value: int, version: int, ring: int) -> Dictionary:
	var bounds: Dictionary = ForestConfig.bounds_for_ring(ring)
	var cell: float = ForestConfig.CELL_SIZE_M
	var side: int = int(round((float(bounds.max_x) - float(bounds.min_x)) / cell))
	var min_x: float = float(bounds.min_x)
	var min_z: float = float(bounds.min_z)
	var water_cells := {}
	var total_cells: int = 0
	for ix in range(side):
		var x: float = min_x + (float(ix) + 0.5) * cell
		for iz in range(side):
			total_cells += 1
			var z: float = min_z + (float(iz) + 0.5) * cell
			if max(absf(x), absf(z)) <= 3.0:
				continue
			if ForestField.height_at(x, z, seed_value, version) < ForestField.WATER_LEVEL:
				water_cells[Vector2i(ix, iz)] = true
	# Берег: суша в пределах 1.0 м (2 клетки) от воды.
	var shore_cells := {}
	for wc in water_cells.keys():
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				if dx == 0 and dz == 0:
					continue
				var nx: int = wc.x + dx
				var nz: int = wc.y + dz
				if nx < 0 or nz < 0 or nx >= side or nz >= side:
					continue
				var cell_key := Vector2i(nx, nz)
				if not water_cells.has(cell_key):
					shore_cells[cell_key] = true
	var water_count: int = water_cells.size()
	var shore_count: int = shore_cells.size()
	var meadow_count := 0
	var forest_count := 0
	for ix in range(side):
		var x2: float = min_x + (float(ix) + 0.5) * cell
		for iz in range(side):
			var cell_key2 := Vector2i(ix, iz)
			if water_cells.has(cell_key2):
				continue
			var z2: float = min_z + (float(iz) + 0.5) * cell
			if max(absf(x2), absf(z2)) <= 2.5:
				meadow_count += 1
			elif shore_cells.has(cell_key2):
				continue
			else:
				forest_count += 1
	var land_count: int = total_cells - water_count

	# Подлесок и скалы по раскрытым чанкам.
	var bushes := 0
	var flowers := 0
	var rocks := 0
	for chunk in ForestConfig.chunks_up_to_ring(ring):
		var items: Array = Undergrowth.items_for_chunk(seed_value, version, chunk.x, chunk.y)
		for item in items:
			if str(item.kind) == "bush":
				bushes += 1
			elif str(item.kind) == "flower":
				flowers += 1
		rocks += ForestField.rock_clusters_for_chunk(seed_value, version, chunk.x, chunk.y).size()
	return {
		"ring": ring,
		"trees_total": 0,
		"water_cells": water_count,
		"shore_cells": shore_count,
		"land_cells": land_count,
		"meadow_cells": meadow_count,
		"forest_cells": forest_count,
		"bushes": bushes,
		"flowers": flowers,
		"rocks": rocks,
	}


static func _env_ok(id: String, m: Dictionary, present: Dictionary) -> bool:
	var trees: int = int(m.get("trees_total", 0))
	var land: int = int(m.get("land_cells", 0))
	var forest: int = int(m.get("forest_cells", 0))
	var meadow: int = int(m.get("meadow_cells", 0))
	var water: int = int(m.get("water_cells", 0))
	var shore: int = int(m.get("shore_cells", 0))
	var bushes: int = int(m.get("bushes", 0))
	var flowers: int = int(m.get("flowers", 0))
	var threshold: int = int(WildlifeConfig.get_species(id).get("threshold", 999999))
	if trees < threshold:
		return false
	match id:
		"rabbit":
			return land > 0 and (meadow + bushes) >= threshold
		"fox":
			return land > 0 and (forest + meadow) > 0 and int(present.get("rabbit", 0)) > 0
		"deer":
			return land > 0 and forest > 0
		"butterfly":
			return meadow > 0 and flowers >= 1
		"small_bird":
			return land > 0 and trees >= 3
		"squirrel":
			return land > 0 and trees >= 15
		"hedgehog":
			return land > 0 and (forest + meadow) > 0
		"owl":
			return trees >= 40 and forest > 0
		"duck":
			return water >= 4 and shore >= 2
		"boar":
			return land > 0 and forest > 0
		"elk":
			return land > 0 and forest > 0
		"wolf":
			return land > 0 and forest > 0 and (int(present.get("deer", 0)) > 0 or int(present.get("elk", 0)) > 0 or int(present.get("boar", 0)) > 0)
		"bear":
			return land > 0 and forest > 0
		_:
			return false


static func _population_candidate(id: String, m: Dictionary) -> int:
	var cfg: Dictionary = WildlifeConfig.get_species(id)
	var threshold: int = int(cfg.get("threshold", 1))
	var max_pop: int = int(cfg.get("max_pop", 1))
	var step: int = max(1, int(cfg.get("pop_step", 100)))
	var trees: int = int(m.get("trees_total", 0))
	if trees < threshold:
		return 0
	var count: int = 1 + int((trees - threshold) / step)
	return clamp(count, 1, max_pop)


static func suitable_ids(forest: Dictionary, _version = null) -> Array:
	var m: Dictionary = metrics(forest)
	var present := {}
	var result: Array = []
	for id in WildlifeConfig.SPECIES_ORDER:
		if _env_ok(id, m, present):
			present[id] = 1
			result.append(id)
	return result


static func desired_counts(forest: Dictionary, profile_name: String) -> Dictionary:
	var m: Dictionary = metrics(forest)
	var profile: Dictionary = WildlifeConfig.get_profile(profile_name)
	var budget: int = int(profile.get("max_active_agents", 24))
	var remaining: int = budget
	var result := {}
	for id in WildlifeConfig.SPECIES_ORDER:
		if remaining <= 0:
			break
		if not _env_ok(id, m, result):
			continue
		var candidate: int = _population_candidate(id, m)
		if candidate <= 0:
			continue
		var take: int = min(candidate, remaining)
		if take > 0:
			result[id] = take
			remaining -= take
	return result
