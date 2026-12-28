class_name WildlifeView
extends Node3D
## Stage 005: визуализация активных животных из WildlifeController-снимка / WildlifeState.
## Пул узлов по видам, лимит по активным агентам профиля, интерполяция prev->current, анимации по FSM.

const AnimalVisualScript = preload("res://src/forest/wildlife/animal_visual.gd")
const ChunkMesherScript = preload("res://src/forest/visual/chunk_mesher.gd")

var _material: Material
var _visuals: Dictionary = {}
var _pool: Array = []
var _last_agents: Dictionary = {}
var _forest_seed: int = 0
var _forest_version: int = 2
var _now_utc_ms: int = 0
var _alpha: float = 1.0
var _tick_ms: int = 250
var _max_visible_agents: int = 40
var _auto_interpolate: bool = false
var _stats: Dictionary = {}


func _init() -> void:
	name = "Wildlife"
	_material = ChunkMesherScript.make_material()


static func _extract_agents(source: Dictionary) -> Array:
	if typeof(source) != TYPE_DICTIONARY:
		return []
	var result: Array = []
	if typeof(source.get("agents")) == TYPE_ARRAY:
		for raw in source.agents:
			if typeof(raw) == TYPE_DICTIONARY and raw.has("species"):
				result.append(raw.duplicate(true))
	elif typeof(source.get("species")) == TYPE_DICTIONARY:
		for species_id in source.species:
			var entry = source.species[species_id]
			if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("agents")) == TYPE_ARRAY:
				for raw2 in entry.agents:
					if typeof(raw2) == TYPE_DICTIONARY:
						var copy: Dictionary = raw2.duplicate(true)
						if not copy.has("species"):
							copy["species"] = species_id
						result.append(copy)
	result.sort_custom(func(a, b): return int(a.get("id", 0)) < int(b.get("id", 0)))
	return result


func _acquire_visual(species: String, variation_seed: int) -> Node3D:
	for i in range(_pool.size()):
		var pooled: Node3D = _pool[i]
		if str(pooled.get("species")) == species:
			_pool.remove_at(i)
			pooled.visible = true
			# Пересоздаём меш только если вариант отличается.
			var current_variation: int = int(pooled.get("variation_seed"))
			if absi(current_variation) % 3 != absi(variation_seed) % 3:
				pooled.visible = false
				pooled.queue_free()
				continue
			return pooled
	var visual := AnimalVisualScript.new()
	add_child(visual)
	visual.setup(species, variation_seed, _material)
	return visual


func _release_visual(id: int) -> void:
	if not _visuals.has(id):
		return
	var visual: Node3D = _visuals[id]
	_visuals.erase(id)
	visual.visible = false
	visual.set("agent_id", -1)
	_pool.append(visual)
	# Ограничиваем пул, чтобы не копить скрытые узлы.
	while _pool.size() > 24:
		var extra: Node3D = _pool.pop_front()
		if is_instance_valid(extra):
			extra.queue_free()


func sync_agents(agents_input: Array, forest: Dictionary, forest_seed: int = 0, generator_version: int = 2, now_utc_ms: int = 0, alpha: float = 1.0, dt: float = 0.25, profile_name: String = "") -> void:
	if profile_name != "":
		_max_visible_agents = int(WildlifeConfig.get_profile(profile_name).max_active_agents)
		_tick_ms = int(WildlifeConfig.get_profile(profile_name).sim_tick_ms)
	_forest_seed = forest_seed
	_forest_version = generator_version
	_now_utc_ms = now_utc_ms
	_alpha = clampf(alpha, 0.0, 1.0)
	var agents: Array = agents_input.duplicate(true)
	if agents.is_empty() and typeof(forest.get("agents")) == TYPE_ARRAY:
		agents = _extract_agents(forest)
	agents.sort_custom(func(a, b): return int(a.get("id", 0)) < int(b.get("id", 0)))
	var limit: int = min(agents.size(), _max_visible_agents)
	var seen := {}
	var triangles := 0
	var instances := 0
	var by_species := {}
	for i in range(limit):
		var agent: Dictionary = agents[i]
		var id: int = int(agent.get("id", 0))
		var species: String = str(agent.get("species", "rabbit"))
		if not AnimalShapesSpeciesValid(species):
			species = "rabbit"
		var variation: int = int(agent.get("variation_seed", id))
		seen[id] = true
		_last_agents[id] = agent.duplicate(true)
		var visual: Node3D
		if _visuals.has(id) and _visuals[id].get("species") == species:
			visual = _visuals[id]
		else:
			if _visuals.has(id):
				_release_visual(id)
			visual = _acquire_visual(species, variation)
			_visuals[id] = visual
		visual.set("agent_id", id)
		visual.call("apply", agent, _alpha, dt, _forest_seed, _forest_version)
		triangles += int(visual.call("get_triangles"))
		instances += int(visual.call("get_mesh_instance_count"))
		by_species[species] = int(by_species.get(species, 0)) + 1
	# Убрать неактивных (release в пул).
	for existing_id in _visuals.keys():
		if not seen.has(existing_id):
			_release_visual(int(existing_id))
			_last_agents.erase(int(existing_id))
	_stats = {
		"active_agents": _visuals.size(),
		"mesh_instances": instances,
		"draw_calls_estimate": instances,
		"triangles": triangles,
		"triangles_per_species": by_species,
		"materials": 1,
		"textures": 0,
		"max_visible_agents": _max_visible_agents,
		"within_budget": instances <= 160 and triangles <= 20000,
	}


static func AnimalShapesSpeciesValid(species: String) -> bool:
	return WildlifeConfig.is_species(species)


func sync_from_snapshot(snapshot: Dictionary, forest: Dictionary, alpha: float = 1.0, dt: float = 0.25) -> void:
	var forest_seed: int = int(forest.get("seed", 0))
	var forest_version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	if typeof(snapshot) != TYPE_DICTIONARY or snapshot.is_empty():
		clear_wildlife()
		return
	var agents: Array = []
	if typeof(snapshot.get("agents")) == TYPE_ARRAY:
		for raw in snapshot.agents:
			if typeof(raw) == TYPE_DICTIONARY:
				agents.append(raw)
	else:
		agents = _extract_agents(snapshot)
	var profile: String = str(snapshot.get("profile", ""))
	var now_ms: int = int(snapshot.get("last_sim_utc_ms", 0))
	sync_agents(agents, forest, forest_seed, forest_version, now_ms, alpha, dt, profile)


func sync_from_state(wildlife_state: Dictionary, forest: Dictionary, forest_seed: int, generator_version: int, now_utc_ms: int, alpha: float = 1.0) -> void:
	var agents: Array = _extract_agents(wildlife_state)
	sync_agents(agents, forest, forest_seed, generator_version, now_utc_ms, alpha, 0.25, "")


func set_auto_interpolate(enabled: bool, tick_ms: int = 250) -> void:
	_auto_interpolate = enabled
	if tick_ms > 0:
		_tick_ms = tick_ms


## Вызывается из _process (только передний план) или Diorama.advance_wildlife(dt).
func advance(dt: float) -> void:
	if _visuals.is_empty() or dt <= 0.0:
		return
	if _auto_interpolate:
		_alpha = minf(1.0, _alpha + dt * 1000.0 / float(max(1, _tick_ms)))
	for id in _visuals:
		var visual: Node3D = _visuals[id]
		if _last_agents.has(id):
			visual.call("apply", _last_agents[id], _alpha, dt, _forest_seed, _forest_version)


func clear_wildlife() -> void:
	for id in _visuals.keys():
		_release_visual(int(id))
	_last_agents.clear()
	_stats = {"active_agents": 0, "mesh_instances": 0, "draw_calls_estimate": 0, "triangles": 0, "triangles_per_species": {}, "materials": 1, "textures": 0, "within_budget": true}


func get_active_count() -> int:
	return _visuals.size()


func get_visuals() -> Array:
	return _visuals.values()


func get_render_stats() -> Dictionary:
	return _stats.duplicate(true)
