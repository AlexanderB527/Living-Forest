extends Node
class_name WildlifeController
## Оркестрация wildlife: reconcile (заселение + офлайн-догон), фиксированный шаг advance (не чаще 2 тиков/кадр),
## периодическое сохранение save_if_due, снапшот для визуализации. Не зависит от UI/рендера.

signal wildlife_changed(snapshot: Dictionary)

const SAVE_INTERVAL_MS := 15000
const EMIT_INTERVAL_MS := 250

var repository: ForestRepository
var clock
var profile_provider: Callable
var _wildlife: Dictionary = {}
var _acc_ms: int = 0
var _emit_acc_ms: int = 0
var _last_save_utc_ms: int = 0
var _dirty: bool = false


func _init(repository_ref = null, clock_ref = null, provider: Callable = Callable()) -> void:
	repository = repository_ref if repository_ref != null else ForestRepository.new(SaveStore.new())
	clock = clock_ref if clock_ref != null else SystemClock.new()
	profile_provider = provider
	_wildlife = repository.get_wildlife()


func _profile_name() -> String:
	var raw := ""
	if profile_provider.is_valid():
		raw = str(profile_provider.call())
	else:
		raw = str(repository.get_settings().get("performance_profile", "balanced"))
	return WildlifeConfig.profile_name(raw)


func _now(now_utc_ms = -1) -> int:
	if (typeof(now_utc_ms) == TYPE_INT or typeof(now_utc_ms) == TYPE_FLOAT) and int(now_utc_ms) >= 0:
		return int(now_utc_ms)
	return int(clock.wall_utc_ms())


func reconcile(now_utc_ms = -1) -> Dictionary:
	var now: int = _now(now_utc_ms)
	var forest: Dictionary = repository.get_forest()
	var profile: String = _profile_name()
	_wildlife = WildlifeSimulator.reconcile(_wildlife, forest, profile, now)
	var save_result: Dictionary = repository.set_wildlife(WildlifeState.strip_paths(_wildlife), now)
	if bool(save_result.get("ok", false)):
		_last_save_utc_ms = now
		_dirty = false
	_acc_ms = 0
	var snapshot: Dictionary = get_snapshot()
	wildlife_changed.emit(snapshot)
	return {
		"ok": bool(save_result.get("ok", false)),
		"error": str(save_result.get("error", "")),
		"wildlife": _wildlife.duplicate(true),
		"snapshot": snapshot,
	}


func advance(dt_ms: int) -> void:
	if dt_ms <= 0:
		return
	if _wildlife.is_empty():
		reconcile()
		if _wildlife.is_empty():
			return
	var profile: String = _profile_name()
	var tick_ms: int = max(1, int(WildlifeConfig.get_profile(profile).sim_tick_ms))
	var forest: Dictionary = repository.get_forest()
	_acc_ms += int(dt_ms)
	var ticks := 0
	while _acc_ms >= tick_ms and ticks < 2:
		_wildlife = WildlifeSimulator.step(_wildlife, forest, profile, tick_ms)
		_acc_ms -= tick_ms
		ticks += 1
	if _acc_ms >= tick_ms:
		# Защита от спирали смерти: не более 2 тиков за кадр.
		_acc_ms = tick_ms - 1
	if ticks > 0:
		_wildlife["last_sim_utc_ms"] = int(clock.wall_utc_ms())
		_dirty = true
		_emit_acc_ms += int(dt_ms)
		if _emit_acc_ms >= EMIT_INTERVAL_MS:
			_emit_acc_ms = 0
			wildlife_changed.emit(get_snapshot())


func save_if_due(now_utc_ms: int = -1) -> void:
	if _wildlife.is_empty():
		return
	var now: int = _now(now_utc_ms)
	if _last_save_utc_ms > 0 and now - _last_save_utc_ms < SAVE_INTERVAL_MS:
		return
	if not _dirty and _last_save_utc_ms > 0:
		return
	var save_result: Dictionary = repository.set_wildlife(WildlifeState.strip_paths(_wildlife), now)
	if bool(save_result.get("ok", false)):
		_last_save_utc_ms = now
		_dirty = false


func get_active_agents() -> Array:
	var agents: Array = WildlifeState.all_agents(_wildlife)
	var result: Array = []
	for agent in agents:
		var copy: Dictionary = agent.duplicate(true)
		var state_name: String = str(agent.get("state", "idle"))
		copy["heading_x"] = float(agent.get("direction_x", 1.0))
		copy["heading_z"] = float(agent.get("direction_z", 0.0))
		copy["animation"] = WildlifeFsm.state_animation_hint(state_name)
		copy["moving"] = WildlifeSimulator.MOVE_STATES.has(state_name)
		result.append(copy)
	return result


func get_snapshot() -> Dictionary:
	var species_snapshot := {}
	var total := 0
	if not _wildlife.is_empty():
		var species_map = _wildlife.get("species", {})
		if typeof(species_map) == TYPE_DICTIONARY:
			for species_id in species_map:
				var entry = species_map[species_id]
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var agents = entry.get("agents", [])
				var count: int = agents.size() if typeof(agents) == TYPE_ARRAY else 0
				if count <= 0:
					continue
				species_snapshot[species_id] = {"population": count, "active": count}
				total += count
	return {
		"species": species_snapshot,
		"active_agents": total,
		"profile": _profile_name(),
		"last_sim_utc_ms": int(_wildlife.get("last_sim_utc_ms", 0)),
		"sim_ms": int(_wildlife.get("sim_ms", 0)),
		"version": WildlifeConfig.VERSION,
		"agents": get_active_agents(),
	}
