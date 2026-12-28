extends RefCounted
class_name WildlifeState
## Персистентная модель wildlife. path не сериализуется (пустой после load).


static func initial_seed(forest: Dictionary) -> int:
	return ForestHash.hash_ints([int(forest.get("seed", 0)), int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION)), 901])


static func empty(seed_value: int = 0) -> Dictionary:
	return {
		"seed": seed_value,
		"version": WildlifeConfig.VERSION,
		"last_sim_utc_ms": 0,
		"sim_ms": 0,
		"next_agent_id": 1,
		"species": {},
	}


static func make_agent(id: int, species: String, catalog_hash: int, x: float, z: float, sim_ms: int, rng: RandomNumberGenerator) -> Dictionary:
	var variation: int = ForestHash.hash_ints([catalog_hash, id, 77]) & 0x7FFFFFFF
	return {
		"id": id,
		"species": species,
		"seed": ForestHash.hash_ints([catalog_hash, id, 33]) & 0x7FFFFFFF,
		"x": snappedf(x, 0.001),
		"z": snappedf(z, 0.001),
		"prev_x": snappedf(x, 0.001),
		"prev_z": snappedf(z, 0.001),
		"state": "idle",
		"state_epoch": 0,
		"state_until_ms": sim_ms + rng.randi_range(1000, 4000),
		"direction_x": 1.0,
		"direction_z": 0.0,
		"cooldown_until_ms": 0,
		"flee_cooldown_until_ms": 0,
		"next_food_at_ms": sim_ms + rng.randi_range(20000, 60000),
		"next_water_at_ms": sim_ms + rng.randi_range(25000, 70000),
		"next_rest_at_ms": sim_ms + rng.randi_range(40000, 120000),
		"home_x": snappedf(x, 0.001),
		"home_z": snappedf(z, 0.001),
		"target_x": snappedf(x, 0.001),
		"target_z": snappedf(z, 0.001),
		"chase_target_id": 0,
		"shelter_kind": "",
		"variation_seed": variation,
		"path": [],
		"path_index": 0,
	}


static func normalize_raw_agent(raw: Dictionary, species_id: String) -> Dictionary:
	var x: float = float(raw.get("x", 0.0))
	var z: float = float(raw.get("z", 0.0))
	return {
		"id": int(raw.get("id", 0)),
		"species": species_id,
		"seed": int(raw.get("seed", 0)),
		"x": x,
		"z": z,
		"prev_x": float(raw.get("prev_x", x)),
		"prev_z": float(raw.get("prev_z", z)),
		"state": str(raw.get("state", "idle")),
		"state_epoch": int(raw.get("state_epoch", 0)),
		"state_until_ms": int(raw.get("state_until_ms", 0)),
		"direction_x": float(raw.get("direction_x", 1.0)),
		"direction_z": float(raw.get("direction_z", 0.0)),
		"cooldown_until_ms": int(raw.get("cooldown_until_ms", 0)),
		"flee_cooldown_until_ms": int(raw.get("flee_cooldown_until_ms", 0)),
		"next_food_at_ms": int(raw.get("next_food_at_ms", 0)),
		"next_water_at_ms": int(raw.get("next_water_at_ms", 0)),
		"next_rest_at_ms": int(raw.get("next_rest_at_ms", 0)),
		"home_x": float(raw.get("home_x", x)),
		"home_z": float(raw.get("home_z", z)),
		"target_x": float(raw.get("target_x", x)),
		"target_z": float(raw.get("target_z", z)),
		"chase_target_id": int(raw.get("chase_target_id", 0)),
		"shelter_kind": str(raw.get("shelter_kind", "")),
		"variation_seed": int(raw.get("variation_seed", 0)),
		"path": [],
		"path_index": 0,
	}


static func normalize(raw) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or raw.is_empty():
		return empty(0)
	var data: Dictionary = raw
	var result := empty(int(data.get("seed", 0)))
	result["version"] = WildlifeConfig.VERSION
	result["last_sim_utc_ms"] = int(data.get("last_sim_utc_ms", 0))
	result["sim_ms"] = max(0, int(data.get("sim_ms", 0)))
	result["next_agent_id"] = max(1, int(data.get("next_agent_id", 1)))
	var raw_species = data.get("species", {})
	if typeof(raw_species) == TYPE_DICTIONARY:
		for species_id in raw_species:
			if not WildlifeConfig.is_species(species_id):
				continue
			var entry = raw_species[species_id]
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var agents: Array = []
			var raw_agents = entry.get("agents", [])
			if typeof(raw_agents) == TYPE_ARRAY:
				for raw_agent in raw_agents:
					if typeof(raw_agent) == TYPE_DICTIONARY:
						agents.append(normalize_raw_agent(raw_agent, species_id))
			agents.sort_custom(func(a, b): return int(a.id) < int(b.id))
			result["species"][species_id] = {
				"population": int(entry.get("population", agents.size())),
				"agents": agents,
			}
	# next_agent_id всегда больше максимального id.
	for species_id in result.species:
		for agent in result.species[species_id].agents:
			if int(agent.id) >= int(result.next_agent_id):
				result.next_agent_id = int(agent.id) + 1
	return result


static func strip_paths(wildlife: Dictionary) -> Dictionary:
	# Копия для сохранения: пути и индексы путей не сериализуются.
	var copy: Dictionary = wildlife.duplicate(true)
	var species_map = copy.get("species", {})
	if typeof(species_map) == TYPE_DICTIONARY:
		for species_id in species_map:
			var entry = species_map[species_id]
			if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("agents")) == TYPE_ARRAY:
				for agent in entry.agents:
					if typeof(agent) == TYPE_DICTIONARY:
						agent["path"] = []
						agent["path_index"] = 0
	return copy


static func all_agents(wildlife: Dictionary) -> Array:
	var result: Array = []
	var species_map = wildlife.get("species", {})
	if typeof(species_map) == TYPE_DICTIONARY:
		for species_id in species_map:
			var entry = species_map[species_id]
			if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("agents")) == TYPE_ARRAY:
				for agent in entry.agents:
					if typeof(agent) == TYPE_DICTIONARY:
						result.append(agent)
	result.sort_custom(func(a, b): return int(a.id) < int(b.id))
	return result


static func is_valid_state_name(state_name) -> bool:
	return typeof(state_name) == TYPE_STRING and WildlifeConfig.VALID_STATES.has(state_name)
