extends RefCounted
class_name WildlifeSimulator
## Симуляция wildlife: заселение по порогам/среде, фиксированный шаг, ограниченный офлайн-догон.
## Без смерти/травм: chase/flee меняют только состояния/позиции/cooldown, не популяцию.

const MOVE_STATES := ["roam", "seek_food", "seek_water", "flee", "chase"]
const CATCH_RADIUS_M := 0.65
const STATE_PRIORITY := {"flee": 0, "chase": 0, "seek_water": 1, "seek_food": 1}

static var _water_cache_key: String = ""
static var _water_cache: Dictionary = {}
static var _offline_mode: bool = false


static func clear_cache() -> void:
	_water_cache_key = ""
	_water_cache.clear()


static func _profile(profile_name: String) -> Dictionary:
	return WildlifeConfig.get_profile(WildlifeConfig.profile_name(profile_name))


static func _forest_key(forest: Dictionary) -> String:
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var ring: int = ForestConfig.ring_for_bounds(forest.get("bounds", {}))
	if ring < 1:
		ring = ForestConfig.required_ring(ForestState.earned_count(forest))
	return "%d:%d:%d:%d" % [seed_value, version, ring, ForestHash.hash_string(JSON.stringify(forest.get("bounds", {})))]


static func _water_targets(forest: Dictionary) -> Dictionary:
	# Кэш центров клеток воды/берега (0.5 м) для поиска целей воды.
	var key: String = _forest_key(forest)
	if key == _water_cache_key and not _water_cache.is_empty():
		return _water_cache
	_water_cache_key = key
	_water_cache = {"water": [], "shore": []}
	var bounds: Dictionary = forest.get("bounds", ForestState.default_bounds())
	if typeof(bounds) != TYPE_DICTIONARY or not bounds.has("min_x"):
		return _water_cache
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var cs: float = ForestConfig.CELL_SIZE_M
	var min_x: float = float(bounds.min_x)
	var min_z: float = float(bounds.min_z)
	var side_x: int = int(round((float(bounds.max_x) - min_x) / cs))
	var side_z: int = int(round((float(bounds.max_z) - min_z) / cs))
	var water_cells := {}
	for ix in range(side_x):
		var x: float = min_x + (float(ix) + 0.5) * cs
		for iz in range(side_z):
			var z: float = min_z + (float(iz) + 0.5) * cs
			if max(absf(x), absf(z)) <= 3.0:
				continue
			if ForestField.height_at(x, z, seed_value, version) < ForestField.WATER_LEVEL:
				water_cells[Vector2i(ix, iz)] = true
	for wc in water_cells.keys():
		var wx: float = min_x + (float(wc.x) + 0.5) * cs
		var wz: float = min_z + (float(wc.y) + 0.5) * cs
		_water_cache["water"].append({"x": snappedf(wx, 0.001), "z": snappedf(wz, 0.001)})
	var shore_cells := {}
	for wc in water_cells.keys():
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				if dx == 0 and dz == 0:
					continue
				var nx: int = wc.x + dx
				var nz: int = wc.y + dz
				if nx < 0 or nz < 0 or nx >= side_x or nz >= side_z:
					continue
				var ck := Vector2i(nx, nz)
				if not water_cells.has(ck):
					shore_cells[ck] = true
	for sc in shore_cells.keys():
		var sx: float = min_x + (float(sc.x) + 0.5) * cs
		var sz: float = min_z + (float(sc.y) + 0.5) * cs
		_water_cache["shore"].append({"x": snappedf(sx, 0.001), "z": snappedf(sz, 0.001)})
	return _water_cache


static func _has_water(forest: Dictionary) -> bool:
	var wt: Dictionary = _water_targets(forest)
	return not wt.shore.is_empty() or not wt.water.is_empty()


static func _find_spawn_point(species: String, forest: Dictionary, rng: RandomNumberGenerator, bounds: Dictionary) -> Vector2:
	var cfg: Dictionary = WildlifeConfig.get_species(species)
	var movement: String = str(cfg.get("movement", "land"))
	if movement == "water":
		var wt: Dictionary = _water_targets(forest)
		var candidates: Array = []
		candidates.append_array(wt.water)
		candidates.append_array(wt.shore)
		for _attempt in range(80):
			if candidates.is_empty():
				break
			var pick: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
			if WildlifePathfinder.is_passable(species, float(pick.x), float(pick.z), forest):
				return Vector2(float(pick.x), float(pick.z))
		var fallback_water: Vector2 = WildlifePathfinder.nearest_passable(species, 0.0, 0.0, forest, 12)
		if is_finite(fallback_water.x) and fallback_water.x > -1.0e20:
			return fallback_water
		return Vector2.ZERO
	var min_x: float = float(bounds.get("min_x", -4.0)) + 0.5
	var max_x: float = float(bounds.get("max_x", 4.0)) - 0.5
	var min_z: float = float(bounds.get("min_z", -4.0)) + 0.5
	var max_z: float = float(bounds.get("max_z", 4.0)) - 0.5
	for _attempt in range(60):
		var x: float = snappedf(rng.randf_range(min_x, max_x), 0.001)
		var z: float = snappedf(rng.randf_range(min_z, max_z), 0.001)
		if WildlifePathfinder.is_passable(species, x, z, forest):
			return Vector2(x, z)
	var fallback: Vector2 = WildlifePathfinder.nearest_passable(species, 0.0, 0.0, forest, 16)
	if is_finite(fallback.x) and fallback.x > -1.0e20:
		return fallback
	return Vector2.ZERO


static func _spawn_agent(work: Dictionary, species: String, forest: Dictionary, sim_ms: int) -> Dictionary:
	var agent_id: int = int(work.next_agent_id)
	work.next_agent_id = agent_id + 1
	var bounds: Dictionary = forest.get("bounds", ForestState.default_bounds())
	var rng: RandomNumberGenerator = ForestHash.rng_for([int(work.seed), ForestHash.hash_string(species), agent_id, 5])
	var point: Vector2 = _find_spawn_point(species, forest, rng, bounds)
	var agent: Dictionary = WildlifeState.make_agent(agent_id, species, int(work.seed), point.x, point.y, sim_ms, rng)
	agent["path"] = []
	agent["path_index"] = 0
	return agent


static func _reconcile_population(work: Dictionary, forest: Dictionary, profile_name: String, sim_ms: int) -> void:
	var desired: Dictionary = WildlifeHabitat.desired_counts(forest, profile_name)
	# Убрать виды вне среды/бюджета и лишних агентов (без смерти/анимаций).
	for species_id in work.species.keys():
		if not WildlifeConfig.is_species(species_id):
			work.species.erase(species_id)
			continue
		var want: int = int(desired.get(species_id, 0))
		if want <= 0:
			work.species.erase(species_id)
			continue
		var entry: Dictionary = work.species[species_id]
		var agents: Array = entry.get("agents", [])
		agents.sort_custom(func(a, b): return int(a.id) < int(b.id))
		if agents.size() > want:
			agents = agents.slice(0, want)
		entry["agents"] = agents
		entry["population"] = agents.size()
	for species_id in WildlifeConfig.SPECIES_ORDER:
		var want2: int = int(desired.get(species_id, 0))
		if want2 <= 0:
			continue
		if not work.species.has(species_id):
			work.species[species_id] = {"population": 0, "agents": []}
		var entry2: Dictionary = work.species[species_id]
		if typeof(entry2.get("agents")) != TYPE_ARRAY:
			entry2["agents"] = []
		while entry2.agents.size() < want2:
			entry2.agents.append(_spawn_agent(work, species_id, forest, sim_ms))
		entry2.agents.sort_custom(func(a, b): return int(a.id) < int(b.id))
		entry2["population"] = entry2.agents.size()


static func create_initial(forest: Dictionary, profile_name: String, now_utc_ms: int) -> Dictionary:
	var work: Dictionary = WildlifeState.empty(WildlifeState.initial_seed(forest))
	work["last_sim_utc_ms"] = now_utc_ms
	work["sim_ms"] = 0
	_reconcile_population(work, forest, profile_name, 0)
	return work


static func _agent_map(work: Dictionary) -> Dictionary:
	var map := {}
	for species_id in work.species:
		var entry: Dictionary = work.species[species_id]
		for agent in entry.agents:
			map[int(agent.id)] = agent
	return map


static func _agent_list(work: Dictionary) -> Array:
	var result: Array = []
	for species_id in work.species:
		var entry: Dictionary = work.species[species_id]
		for agent in entry.agents:
			result.append(agent)
	result.sort_custom(func(a, b): return int(a.id) < int(b.id))
	return result


static func _nearest_predator(agent: Dictionary, cfg: Dictionary, work: Dictionary) -> Dictionary:
	var info := {"found": false, "dist": INF, "x": 0.0, "z": 0.0}
	var predators = cfg.get("predators", [])
	if typeof(predators) != TYPE_ARRAY or predators.is_empty():
		return info
	var ax: float = float(agent.x)
	var az: float = float(agent.z)
	for pred_species in predators:
		if not work.species.has(pred_species):
			continue
		for other in work.species[pred_species].agents:
			if int(other.id) == int(agent.id):
				continue
			if str(other.state) == "shelter":
				continue
			var d: float = Vector2(ax, az).distance_to(Vector2(float(other.x), float(other.z)))
			if d < float(info.dist):
				info.found = true
				info.dist = d
				info.x = float(other.x)
				info.z = float(other.z)
	return info


static func _nearest_prey(agent: Dictionary, cfg: Dictionary, work: Dictionary) -> Dictionary:
	var info := {"found": false, "dist": INF, "x": 0.0, "z": 0.0, "id": 0, "in_shelter": false}
	var prey_list = cfg.get("prey", [])
	if typeof(prey_list) != TYPE_ARRAY or prey_list.is_empty():
		return info
	var ax: float = float(agent.x)
	var az: float = float(agent.z)
	for prey_species in prey_list:
		if not work.species.has(prey_species):
			continue
		for other in work.species[prey_species].agents:
			if int(other.id) == int(agent.id):
				continue
			var d: float = Vector2(ax, az).distance_to(Vector2(float(other.x), float(other.z)))
			if d < float(info.dist):
				info.found = true
				info.dist = d
				info.x = float(other.x)
				info.z = float(other.z)
				info.id = int(other.id)
				info.in_shelter = str(other.state) == "shelter"
	return info


static func _random_target(species: String, agent: Dictionary, forest: Dictionary, rng: RandomNumberGenerator, min_radius: float, max_radius: float) -> Vector2:
	var bounds: Dictionary = forest.get("bounds", ForestState.default_bounds())
	var home := Vector2(float(agent.home_x), float(agent.home_z))
	for _attempt in range(40):
		var angle: float = rng.randf_range(0.0, TAU)
		var dist: float = rng.randf_range(min_radius, max_radius)
		var tx: float = snappedf(clampf(home.x + cos(angle) * dist, float(bounds.min_x) + 0.5, float(bounds.max_x) - 0.5), 0.001)
		var tz: float = snappedf(clampf(home.y + sin(angle) * dist, float(bounds.min_z) + 0.5, float(bounds.max_z) - 0.5), 0.001)
		if WildlifePathfinder.is_passable(species, tx, tz, forest):
			return Vector2(tx, tz)
	# Fallback: ближайшая проходимая клетка к дому/агенту.
	var near: Vector2 = WildlifePathfinder.nearest_passable(species, float(agent.x), float(agent.z), forest, 10)
	if is_finite(near.x) and near.x > -1.0e20:
		return near
	return Vector2(float(agent.x), float(agent.z))


static func _nearest_water_target(species: String, agent: Dictionary, forest: Dictionary) -> Vector2:
	var cfg: Dictionary = WildlifeConfig.get_species(species)
	var wt: Dictionary = _water_targets(forest)
	var candidates: Array = []
	if str(cfg.get("movement", "land")) == "water":
		candidates = wt.water + wt.shore
	else:
		candidates = wt.shore
	var best := Vector2(-INF, -INF)
	var best_d: float = INF
	var ax: float = float(agent.x)
	var az: float = float(agent.z)
	# Сначала ищем среди кандидатов, отсортированных по расстоянию (без полной сортировки: несколько проходов).
	var checked := 0
	for cand in candidates:
		var cx: float = float(cand.x)
		var cz: float = float(cand.z)
		var d: float = (ax - cx) * (ax - cx) + (az - cz) * (az - cz)
		if d >= best_d:
			continue
		checked += 1
		if checked > 400 and best.x > -1.0e20:
			break
		if WildlifePathfinder.is_passable(species, cx, cz, forest):
			best_d = d
			best = Vector2(cx, cz)
	return best


static func _flee_target(species: String, agent: Dictionary, predator_x: float, predator_z: float, forest: Dictionary, rng: RandomNumberGenerator) -> Vector2:
	var bounds: Dictionary = forest.get("bounds", ForestState.default_bounds())
	var ax: float = float(agent.x)
	var az: float = float(agent.z)
	var away := Vector2(ax - predator_x, az - predator_z)
	if away.length() < 0.001:
		away = Vector2(1.0, 0.0)
	away = away.normalized()
	for _attempt in range(30):
		var angle: float = rng.randf_range(-0.9, 0.9)
		var dir := Vector2(cos(angle) * away.x - sin(angle) * away.y, sin(angle) * away.x + cos(angle) * away.y)
		var dist: float = rng.randf_range(4.0, 7.5)
		var tx: float = snappedf(clampf(ax + dir.x * dist, float(bounds.min_x) + 0.5, float(bounds.max_x) - 0.5), 0.001)
		var tz: float = snappedf(clampf(az + dir.y * dist, float(bounds.min_z) + 0.5, float(bounds.max_z) - 0.5), 0.001)
		if WildlifePathfinder.is_passable(species, tx, tz, forest):
			return Vector2(tx, tz)
	var near: Vector2 = WildlifePathfinder.nearest_passable(species, ax + away.x * 3.0, az + away.y * 3.0, forest, 8)
	if is_finite(near.x) and near.x > -1.0e20:
		return near
	return Vector2(ax, az)


static func _shelter_kind(x: float, z: float, forest: Dictionary) -> String:
	var nature: Dictionary = ForestField.nature_at(x, z, int(forest.get("seed", 0)), int(forest.get("generator_version", 2)))
	if str(nature.kind) == "shore":
		return "reed"
	if str(nature.biome) == "forest":
		return "bush"
	if str(nature.biome) == "meadow":
		return "grass"
	if str(nature.biome) == "rocky":
		return "rock"
	return "burrow"


static func _enter_state(work: Dictionary, agent: Dictionary, species: String, new_state: String, cfg: Dictionary, forest: Dictionary, new_sim: int, ctx: Dictionary) -> void:
	var old_state: String = str(agent.get("state", "idle"))
	if old_state == "chase" and new_state != "chase":
		var chase_cd: int = int(cfg.get("chase_cooldown_ms", 0))
		if chase_cd > 0:
			agent["cooldown_until_ms"] = new_sim + chase_cd
	if old_state == "flee" and new_state != "flee":
		pass
	agent["state"] = new_state
	agent["state_epoch"] = int(agent.get("state_epoch", 0)) + 1
	var rng: RandomNumberGenerator = ForestHash.rng_for([int(work.seed), int(agent.id), int(agent.state_epoch), 91])
	var duration_range: Array = WildlifeConfig.state_duration_range(new_state)
	var lo: int = int(duration_range[0])
	var hi: int = int(duration_range[1])
	if new_state == "chase":
		var max_ms: int = int(cfg.get("chase_max_ms", 8000))
		if max_ms > 0:
			hi = max(lo, min(hi, max_ms))
	agent["state_until_ms"] = new_sim + rng.randi_range(lo, max(lo, hi))
	agent["path"] = []
	agent["path_index"] = 0
	agent["target_x"] = snappedf(float(agent.x), 0.001)
	agent["target_z"] = snappedf(float(agent.z), 0.001)
	if new_state == "flee":
		var flee_cd: int = int(cfg.get("flee_cooldown_ms", 0))
		if flee_cd > 0:
			agent["flee_cooldown_until_ms"] = new_sim + flee_cd
	if not _offline_mode:
		if new_state == "flee":
			var pred = ctx.get("predator", {})
			var target: Vector2 = _flee_target(species, agent, float(pred.get("x", agent.x)), float(pred.get("z", agent.z)), forest, rng)
			agent["target_x"] = target.x
			agent["target_z"] = target.y
		elif new_state == "chase":
			var prey = ctx.get("prey", {})
			agent["target_x"] = snappedf(float(prey.get("x", agent.x)), 0.001)
			agent["target_z"] = snappedf(float(prey.get("z", agent.z)), 0.001)
			agent["chase_target_id"] = int(prey.get("id", 0))
		elif new_state == "seek_water":
			var wt: Vector2 = _nearest_water_target(species, agent, forest)
			if is_finite(wt.x) and wt.x > -1.0e20:
				agent["target_x"] = wt.x
				agent["target_z"] = wt.y
		elif new_state == "roam":
			var t: Vector2 = _random_target(species, agent, forest, rng, 3.0, 8.0)
			agent["target_x"] = t.x
			agent["target_z"] = t.y
		elif new_state == "seek_food":
			var prey2 = ctx.get("prey", {})
			if bool(prey2.get("found", false)) and int(prey2.get("id", 0)) != 0:
				agent["target_x"] = snappedf(float(prey2.get("x", agent.x)), 0.001)
				agent["target_z"] = snappedf(float(prey2.get("z", agent.z)), 0.001)
			else:
				var t2: Vector2 = _random_target(species, agent, forest, rng, 3.0, 9.0)
				agent["target_x"] = t2.x
				agent["target_z"] = t2.y
	if new_state == "feed":
		agent["next_food_at_ms"] = new_sim + rng.randi_range(20000, 60000)
		agent["chase_target_id"] = 0
	elif new_state == "drink":
		agent["next_water_at_ms"] = new_sim + rng.randi_range(25000, 70000)
	elif new_state == "rest":
		agent["next_rest_at_ms"] = new_sim + rng.randi_range(40000, 120000)
	elif new_state == "shelter":
		agent["shelter_kind"] = _shelter_kind(float(agent.x), float(agent.z), forest)
		agent["chase_target_id"] = 0
	agent["prev_x"] = float(agent.x)
	agent["prev_z"] = float(agent.z)
	if new_state not in MOVE_STATES:
		agent["path"] = []


static func _path_goal_reached(agent: Dictionary) -> bool:
	return int(agent.get("path_index", 0)) >= (agent.path as Array).size()


static func _move_agent(agent: Dictionary, species: String, cfg: Dictionary, forest: Dictionary, dt_ms: int, budget_ref: Array) -> void:
	var state_name: String = str(agent.state)
	var movement: String = str(cfg.get("movement", "land"))
	var speed: float = float(cfg.get("walk_speed", 0.6))
	if state_name == "flee" or state_name == "chase":
		speed = float(cfg.get("run_speed", speed))
	var distance: float = speed * float(dt_ms) / 1000.0
	if distance <= 0.0:
		return
	var pos := Vector2(float(agent.x), float(agent.z))
	var target := Vector2(float(agent.target_x), float(agent.target_z))
	if movement == "air":
		# Полёт по прямой (только в пределах bounds и не в скалу).
		var to_t := target - pos
		var dist_t: float = to_t.length()
		if dist_t <= 0.0001:
			return
		var dir := to_t / dist_t
		var step: float = min(distance, dist_t)
		var new_pos: Vector2 = pos + dir * step
		new_pos.x = snappedf(new_pos.x, 0.001)
		new_pos.y = snappedf(new_pos.y, 0.001)
		if WildlifePathfinder.is_passable(species, new_pos.x, new_pos.y, forest):
			agent["x"] = new_pos.x
			agent["z"] = new_pos.y
			agent["direction_x"] = dir.x
			agent["direction_z"] = dir.y
		else:
			# Обойти препятствие: сбросить цель, FSM выберет новую.
			agent["target_x"] = float(agent.x)
			agent["target_z"] = float(agent.z)
		return

	var path: Array = agent.get("path", [])
	var idx: int = int(agent.get("path_index", 0))
	var needs_path: bool = path.is_empty() or idx >= path.size()
	if not needs_path and state_name == "chase":
		var last_point: Dictionary = path[path.size() - 1]
		var goal_dist: float = Vector2(float(last_point.x), float(last_point.z)).distance_to(target)
		if goal_dist > 0.8:
			needs_path = true
			path = []
			idx = 0
	if needs_path:
		if _offline_mode:
			# Офлайн-догон не строит пути (они всё равно сбрасываются нормализацией).
			return
		if int(budget_ref[0]) <= 0:
			return
		budget_ref[0] = int(budget_ref[0]) - 1
		var found_path: Array = WildlifePathfinder.find_path(species, pos, target, forest, WildlifePathfinder.MAX_ASTAR_NODES)
		path = found_path
		idx = 0
		if path.is_empty():
			agent["path"] = []
			agent["path_index"] = 0
			if state_name != "chase":
				# Цель недостижима: сбросить цель, FSM обработает таймаут/новую цель.
				agent["target_x"] = float(agent.x)
				agent["target_z"] = float(agent.z)
			return
		agent["path"] = path
		agent["path_index"] = 0
	var remaining: float = distance
	var guard := 0
	while remaining > 0.0001 and idx < path.size() and guard < 64:
		guard += 1
		var point: Dictionary = path[idx]
		var p := Vector2(float(point.x), float(point.z))
		var cur := Vector2(float(agent.x), float(agent.z))
		var d: float = cur.distance_to(p)
		if d <= remaining:
			if WildlifePathfinder.is_passable(species, p.x, p.y, forest):
				agent["x"] = p.x
				agent["z"] = p.y
				if d > 0.0001:
					agent["direction_x"] = (p.x - cur.x) / d
					agent["direction_z"] = (p.y - cur.y) / d
			remaining -= d
			idx += 1
		else:
			var dir2 := (p - cur) / d
			var nx: float = snappedf(cur.x + dir2.x * remaining, 0.001)
			var nz: float = snappedf(cur.y + dir2.y * remaining, 0.001)
			if WildlifePathfinder.is_passable(species, nx, nz, forest):
				agent["x"] = nx
				agent["z"] = nz
				agent["direction_x"] = dir2.x
				agent["direction_z"] = dir2.y
			remaining = 0.0
	agent["path_index"] = idx


static func _sanitize_positions(work: Dictionary, forest: Dictionary) -> void:
	for species_id in work.species:
		if not WildlifeConfig.is_species(species_id):
			continue
		for agent in work.species[species_id].agents:
			var x: float = float(agent.x)
			var z: float = float(agent.z)
			if is_finite(x) and is_finite(z) and WildlifePathfinder.is_passable(species_id, x, z, forest):
				continue
			var near: Vector2 = WildlifePathfinder.nearest_passable(species_id, x if is_finite(x) else 0.0, z if is_finite(z) else 0.0, forest, 8)
			if not (is_finite(near.x) and near.x > -1.0e20):
				near = _find_spawn_point(species_id, forest, ForestHash.rng_for([int(work.seed), int(agent.id), 17]), forest.get("bounds", ForestState.default_bounds()))
			agent["x"] = snappedf(near.x, 0.001)
			agent["z"] = snappedf(near.y, 0.001)
			agent["prev_x"] = agent.x
			agent["prev_z"] = agent.z
			agent["home_x"] = agent.x
			agent["home_z"] = agent.z
			agent["target_x"] = agent.x
			agent["target_z"] = agent.z
			agent["path"] = []
			agent["path_index"] = 0


static func step(wildlife: Dictionary, forest: Dictionary, profile_name: String, dt_ms: int) -> Dictionary:
	var work: Dictionary = wildlife.duplicate(true)
	if dt_ms <= 0:
		return work
	var profile: Dictionary = _profile(profile_name)
	var dt: int = int(dt_ms)
	var new_sim: int = int(work.get("sim_ms", 0)) + dt
	work["sim_ms"] = new_sim
	# Нормализуем структуру агентов (без сброса путей у рабочей копии).
	_sanitize_positions(work, forest)
	var has_water: bool = _has_water(forest)
	var ordered: Array = []
	for species_id in work.species:
		if not WildlifeConfig.is_species(species_id):
			continue
		for agent in work.species[species_id].agents:
			ordered.append({"species": species_id, "agent": agent})
	ordered.sort_custom(func(a, b):
		var pa: int = int(STATE_PRIORITY.get(str(a.agent.state), 2))
		var pb: int = int(STATE_PRIORITY.get(str(b.agent.state), 2))
		if pa != pb:
			return pa < pb
		return int(a.agent.id) < int(b.agent.id)
	)
	var budget_ref: Array = [max(1, int(ceil(float(profile.get("path_budget_per_sec", 4)) * float(dt) / 1000.0)))]
	var agents_by_id: Dictionary = _agent_map(work)
	for entry in ordered:
		var species: String = str(entry.species)
		var agent: Dictionary = entry.agent
		var cfg: Dictionary = WildlifeConfig.get_species(species)
		var old_x: float = float(agent.x)
		var old_z: float = float(agent.z)
		agent["prev_x"] = old_x
		agent["prev_z"] = old_z
		var pred_info: Dictionary = _nearest_predator(agent, cfg, work)
		var prey_info: Dictionary = _nearest_prey(agent, cfg, work)
		# Для chase держим цель-добычу по id.
		var current_state: String = str(agent.state)
		if current_state == "chase":
			var target_id: int = int(agent.get("chase_target_id", 0))
			if agents_by_id.has(target_id):
				var tgt: Dictionary = agents_by_id[target_id]
				prey_info = {"found": true, "dist": Vector2(float(agent.x), float(agent.z)).distance_to(Vector2(float(tgt.x), float(tgt.z))), "x": float(tgt.x), "z": float(tgt.z), "id": target_id, "in_shelter": str(tgt.state) == "shelter"}
				agent["target_x"] = float(tgt.x)
				agent["target_z"] = float(tgt.z)
			else:
				prey_info = {"found": false, "dist": INF, "x": float(agent.x), "z": float(agent.z), "id": 0, "in_shelter": true}
		var fear: float = float(cfg.get("fear_radius", 0.0))
		var predator_near: bool = fear > 0.0 and bool(pred_info.found) and float(pred_info.dist) <= fear and new_sim >= int(agent.flee_cooldown_until_ms)
		var predator_far: bool = (not bool(pred_info.found)) or float(pred_info.dist) > fear * 1.35
		var detect: float = float(cfg.get("detect_radius", 0.0))
		var prey_list = cfg.get("prey", [])
		var can_hunt: bool = typeof(prey_list) == TYPE_ARRAY and not prey_list.is_empty()
		var prey_available: bool = can_hunt and new_sim >= int(agent.cooldown_until_ms) and bool(prey_info.found) and float(prey_info.dist) <= detect and not bool(prey_info.in_shelter)
		var at_target: bool = Vector2(float(agent.x), float(agent.z)).distance_to(Vector2(float(agent.target_x), float(agent.target_z))) <= 0.35
		var ctx := {
			"sim_ms": new_sim,
			"at_target": at_target,
			"has_food": true,
			"has_water": has_water,
			"predator_near": predator_near,
			"predator_far": predator_far,
			"prey_available": prey_available,
			"prey_in_shelter": current_state == "chase" and bool(prey_info.in_shelter),
			"predator": pred_info,
			"prey": prey_info,
		}
		if current_state == "chase" and bool(prey_info.found) and float(prey_info.dist) > detect * 1.6:
			ctx["give_up"] = true
		var rng: RandomNumberGenerator = ForestHash.rng_for([int(work.seed), int(agent.id), int(agent.state_epoch), 13])
		var proposed: String = WildlifeFsm.next_state(agent, cfg, ctx, rng)
		if proposed != current_state:
			_enter_state(work, agent, species, proposed, cfg, forest, new_sim, ctx)
		if str(agent.state) in MOVE_STATES:
			_move_agent(agent, species, cfg, forest, dt, budget_ref)
		else:
			agent["path"] = []
			agent["path_index"] = 0
		# Догон/погоня: без гибели; при сближении добыча укрывается, хищник получает cooldown.
		if str(agent.state) == "chase":
			var prey_x: float = float(agent.target_x)
			var prey_z: float = float(agent.target_z)
			var chase_target_id: int = int(agent.get("chase_target_id", 0))
			if agents_by_id.has(chase_target_id):
				var prey_agent: Dictionary = agents_by_id[chase_target_id]
				prey_x = float(prey_agent.x)
				prey_z = float(prey_agent.z)
				var dist_now: float = Vector2(float(agent.x), float(agent.z)).distance_to(Vector2(prey_x, prey_z))
				if str(prey_agent.state) == "shelter":
					_enter_state(work, agent, species, "idle", cfg, forest, new_sim, ctx)
				elif dist_now <= CATCH_RADIUS_M:
					# Добыча укрывается (не погибает), хищник прекращает погоню и получает cooldown.
					if prey_agent.state != "shelter":
						_enter_state(work, prey_agent, str(prey_agent.species), "shelter", WildlifeConfig.get_species(str(prey_agent.species)), forest, new_sim, {})
					_enter_state(work, agent, species, "idle", cfg, forest, new_sim, ctx)
	# Финальная проверка проходимости (численные ошибки/внешние изменения).
	_sanitize_positions(work, forest)
	for species_id in work.species:
		var entry2: Dictionary = work.species[species_id]
		entry2["population"] = entry2.agents.size()
	return work


static func _normalize_offline(work: Dictionary, forest: Dictionary, profile_name: String, now_utc_ms: int) -> void:
	var sim_ms: int = int(work.get("sim_ms", 0))
	var max_chase_cd: int = 0
	for id in WildlifeConfig.SPECIES:
		max_chase_cd = max(max_chase_cd, int(WildlifeConfig.SPECIES[id].get("chase_cooldown_ms", 0)))
	for species_id in work.species:
		if not WildlifeConfig.is_species(species_id):
			continue
		var cfg: Dictionary = WildlifeConfig.get_species(species_id)
		for agent in work.species[species_id].agents:
			var state_name: String = str(agent.state)
			if int(agent.state_until_ms) <= sim_ms or state_name in ["flee", "chase"]:
				# После офлайн-паузы зависшие состояния сбрасываются в idle без смерти/наград.
				var rng: RandomNumberGenerator = ForestHash.rng_for([int(work.seed), int(agent.id), int(agent.state_epoch), 55])
				agent["state"] = "idle"
				agent["state_epoch"] = int(agent.get("state_epoch", 0)) + 1
				agent["state_until_ms"] = sim_ms + rng.randi_range(1000, 4000)
			# Таймеры/cooldown клампятся разумными границами и не висят в бесконечности.
			agent["state_until_ms"] = clamp(int(agent.state_until_ms), sim_ms - 1, sim_ms + 12000)
			agent["cooldown_until_ms"] = clamp(int(agent.get("cooldown_until_ms", 0)), 0, sim_ms + max_chase_cd + 1000)
			agent["flee_cooldown_until_ms"] = clamp(int(agent.get("flee_cooldown_until_ms", 0)), 0, sim_ms + int(cfg.get("flee_cooldown_ms", 30000)) + 1000)
			agent["next_food_at_ms"] = clamp(int(agent.get("next_food_at_ms", 0)), 0, sim_ms + 60000)
			agent["next_water_at_ms"] = clamp(int(agent.get("next_water_at_ms", 0)), 0, sim_ms + 70000)
			agent["next_rest_at_ms"] = clamp(int(agent.get("next_rest_at_ms", 0)), 0, sim_ms + 120000)
			agent["path"] = []
			agent["path_index"] = 0
			agent["target_x"] = snappedf(float(agent.x), 0.001)
			agent["target_z"] = snappedf(float(agent.z), 0.001)
			agent["chase_target_id"] = 0
			agent["prev_x"] = float(agent.x)
			agent["prev_z"] = float(agent.z)
	_sanitize_positions(work, forest)
	work["last_sim_utc_ms"] = now_utc_ms


static func reconcile(wildlife: Dictionary, forest: Dictionary, profile_name: String, now_utc_ms: int) -> Dictionary:
	var work: Dictionary
	if typeof(wildlife) != TYPE_DICTIONARY or wildlife.is_empty() or str(wildlife.get("version", "")) != WildlifeConfig.VERSION:
		var seed_value: int = WildlifeState.initial_seed(forest)
		if typeof(wildlife) == TYPE_DICTIONARY and wildlife.has("seed"):
			seed_value = int(wildlife.seed)
		work = WildlifeState.empty(seed_value)
		work["last_sim_utc_ms"] = now_utc_ms
	else:
		work = WildlifeState.normalize(wildlife)
	var profile: Dictionary = _profile(profile_name)
	var elapsed: int = now_utc_ms - int(work.get("last_sim_utc_ms", now_utc_ms))
	if elapsed < 0:
		elapsed = 0
	_reconcile_population(work, forest, profile_name, int(work.get("sim_ms", 0)))
	if elapsed > 0:
		var tick: int = max(1, int(profile.get("sim_tick_ms", 250)))
		var max_steps: int = max(1, int(profile.get("max_offline_steps", 60)))
		var steps: int = min(int(ceil(float(elapsed) / float(tick))), max_steps)
		if steps > 0:
			var dt: int = max(1, min(tick, int(elapsed / steps)))
			_offline_mode = true
			for _i in range(steps):
				work = step(work, forest, profile_name, dt)
			_offline_mode = false
			# steps*dt уже прибавлены в step к sim_ms.
		_normalize_offline(work, forest, profile_name, now_utc_ms)
	else:
		work["last_sim_utc_ms"] = now_utc_ms
		_sanitize_positions(work, forest)
	return work


static func validate(wildlife, forest: Dictionary, profile_name: String) -> Dictionary:
	var errors: Array = []
	if typeof(wildlife) != TYPE_DICTIONARY or wildlife.is_empty():
		return {"ok": false, "errors": ["wildlife_missing"]}
	var w: Dictionary = wildlife
	if str(w.get("version", "")) != WildlifeConfig.VERSION:
		errors.append("wrong_version")
	if typeof(w.get("species")) != TYPE_DICTIONARY:
		errors.append("species_not_dictionary")
		return {"ok": false, "errors": errors}
	var profile: Dictionary = _profile(profile_name)
	var total_agents := 0
	var ids := {}
	var max_id := 0
	for species_id in w.species:
		if not WildlifeConfig.is_species(species_id):
			errors.append("unknown_species:%s" % str(species_id))
			continue
		var entry = w.species[species_id]
		if typeof(entry) != TYPE_DICTIONARY or typeof(entry.get("agents")) != TYPE_ARRAY:
			errors.append("invalid_species_entry:%s" % str(species_id))
			continue
		var agents: Array = entry.agents
		if int(entry.get("population", -1)) != agents.size():
			errors.append("population_mismatch:%s" % str(species_id))
		var allowed: Array = WildlifeFsm.allowed_states(species_id)
		for agent in agents:
			if typeof(agent) != TYPE_DICTIONARY:
				errors.append("invalid_agent:%s" % str(species_id))
				continue
			total_agents += 1
			var aid: int = int(agent.get("id", 0))
			if aid <= 0 or ids.has(aid):
				errors.append("duplicate_or_invalid_agent_id:%d" % aid)
			ids[aid] = true
			max_id = max(max_id, aid)
			var state_name: String = str(agent.get("state", ""))
			if not allowed.has(state_name):
				errors.append("disallowed_state:%s:%s" % [species_id, state_name])
			if WildlifeConfig.FORBIDDEN_STATES.has(state_name) or state_name == "dead" or state_name == "hurt":
				errors.append("forbidden_state:%s" % state_name)
			for numeric_key in ["x", "z", "prev_x", "prev_z", "direction_x", "direction_z", "home_x", "home_z", "target_x", "target_z"]:
				var val = agent.get(numeric_key, null)
				if typeof(val) != TYPE_INT and typeof(val) != TYPE_FLOAT:
					errors.append("non_numeric:%s:%s" % [str(aid), numeric_key])
				elif not is_finite(float(val)):
					errors.append("non_finite:%s:%s" % [str(aid), numeric_key])
			if typeof(agent.get("x")) == TYPE_FLOAT or typeof(agent.get("x")) == TYPE_INT:
				if not WildlifePathfinder.is_passable(species_id, float(agent.x), float(agent.z), forest):
					errors.append("impassable_position:%s:%d" % [species_id, aid])
			for timer_key in ["state_until_ms", "cooldown_until_ms", "flee_cooldown_until_ms", "next_food_at_ms", "next_water_at_ms", "next_rest_at_ms"]:
				var tv = agent.get(timer_key, null)
				if typeof(tv) != TYPE_INT and typeof(tv) != TYPE_FLOAT:
					errors.append("non_numeric:%s:%s" % [str(aid), timer_key])
				elif not is_finite(float(tv)) or float(tv) < 0.0:
					errors.append("invalid_timer:%s:%s" % [str(aid), timer_key])
	if total_agents > int(profile.get("max_active_agents", 24)):
		errors.append("over_profile_limit:%d" % total_agents)
	if int(w.get("next_agent_id", 1)) <= max_id:
		errors.append("next_agent_id_too_small")
	if typeof(w.get("sim_ms", null)) != TYPE_INT and typeof(w.get("sim_ms", null)) != TYPE_FLOAT:
		errors.append("invalid_sim_ms")
	return {"ok": errors.is_empty(), "errors": errors}
