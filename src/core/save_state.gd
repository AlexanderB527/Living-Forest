extends RefCounted
class_name SaveState
## Корневой документ состояния (schema v1) + инварианты.
## Структура state: forest, sessions, categories, settings, active_session, active_rest, reward_policy_version.
## Обёртка {schema_version, checksum, state} строится в StateCodec.

const SCHEMA_VERSION := 1


static func empty(seed_value: int = -1) -> Dictionary:
	var chosen_seed := seed_value
	if chosen_seed < 0:
		chosen_seed = randi() & 0x7fffffff
	return {
		"forest": ForestState.defaults(chosen_seed),
		"sessions": [],
		"categories": [],
		"settings": AppSettings.defaults(),
		"active_session": null,
		"active_rest": null,
		"reward_policy_version": RewardPolicy.VERSION,
		"wildlife": null,
	}


static func normalize(raw) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or raw.is_empty():
		return empty()
	var data: Dictionary = raw
	var forest := ForestState.from_dict(data.get("forest", {})).to_dict()
	# seed=0 допустим, но fresh-состояние без forest получает новый seed.
	if not data.has("forest") or typeof(data.get("forest")) != TYPE_DICTIONARY:
		forest = ForestState.defaults(randi() & 0x7fffffff)

	var sessions: Array = []
	var raw_sessions = data.get("sessions", [])
	if typeof(raw_sessions) == TYPE_ARRAY:
		for raw_session in raw_sessions:
			if typeof(raw_session) == TYPE_DICTIONARY:
				sessions.append(FocusSession.from_dict(raw_session).to_dict())

	var categories: Array = []
	var raw_categories = data.get("categories", [])
	if typeof(raw_categories) == TYPE_ARRAY:
		for raw_category in raw_categories:
			if typeof(raw_category) == TYPE_DICTIONARY:
				categories.append(FocusCategory.from_dict(raw_category).to_dict())

	var settings := AppSettings.from_dict(data.get("settings", {})).to_dict()

	var active_session = null
	if typeof(data.get("active_session")) == TYPE_DICTIONARY:
		active_session = FocusSession.from_dict(data.active_session).to_dict()

	var active_rest = null
	if typeof(data.get("active_rest")) == TYPE_DICTIONARY:
		active_rest = RestTimer.from_dict(data.active_rest).to_dict()

	var wildlife = null
	if typeof(data.get("wildlife")) == TYPE_DICTIONARY:
		wildlife = WildlifeState.strip_paths(WildlifeState.normalize(data.wildlife))

	return {
		"forest": forest,
		"sessions": sessions,
		"categories": categories,
		"settings": settings,
		"active_session": active_session,
		"active_rest": active_rest,
		"reward_policy_version": RewardPolicy.VERSION,
		"wildlife": wildlife,
	}


static func validate(state) -> Dictionary:
	if typeof(state) != TYPE_DICTIONARY:
		return _fail("state_not_dictionary")
	var s: Dictionary = state
	for key in ["forest", "sessions", "categories", "settings", "active_session", "active_rest", "reward_policy_version"]:
		if not s.has(key):
			return _fail("missing_%s" % key)
	if str(s.get("reward_policy_version", "")) != RewardPolicy.VERSION:
		return _fail("unknown_policy_version")

	# forest
	if typeof(s.forest) != TYPE_DICTIONARY:
		return _fail("invalid_forest")
	var forest: Dictionary = s.forest
	if not _is_int_like(forest.get("seed")):
		return _fail("invalid_forest_seed")
	var gen_version = _int_of(forest.get("generator_version"))
	if gen_version == null or gen_version < 1 or gen_version > ForestConfig.GENERATOR_VERSION:
		return _fail("invalid_generator_version")
	var remainder = _int_of(forest.get("reward_remainder_ms"))
	if remainder == null or remainder < 0 or remainder >= RewardPolicy.UNIT_MS:
		return _fail("invalid_remainder")
	if not _valid_bounds(forest.get("bounds")):
		return _fail("invalid_bounds")
	if gen_version >= ForestConfig.GENERATOR_VERSION:
		var bounds_ring: int = ForestConfig.ring_for_bounds(forest.bounds)
		if bounds_ring < 1:
			return _fail("invalid_bounds")
		if typeof(forest.get("trees")) == TYPE_ARRAY and bounds_ring < ForestConfig.required_ring(forest.trees.size()):
			return _fail("bounds_ring_too_small")
	if typeof(forest.get("trees")) != TYPE_ARRAY:
		return _fail("invalid_trees")

	# sessions (история терминальных сессий)
	if typeof(s.sessions) != TYPE_ARRAY:
		return _fail("invalid_sessions")
	var session_ids := {}
	var completed_ids := {}
	for raw_session in s.sessions:
		if typeof(raw_session) != TYPE_DICTIONARY:
			return _fail("invalid_session_entry")
		var session: Dictionary = raw_session
		var sid := str(session.get("id", ""))
		if sid == "" or session_ids.has(sid):
			return _fail("duplicate_or_empty_session_id")
		session_ids[sid] = true
		var status := str(session.get("status", ""))
		if not FocusSession.TERMINAL_STATUSES.has(status):
			return _fail("non_terminal_session_in_history")
		var planned := LFValidation.validate_duration_ms(session.get("planned_ms"))
		if not planned.ok:
			return _fail("invalid_session_duration")
		var start_ms = _int_of(session.get("start_utc_ms"))
		var deadline_ms = _int_of(session.get("deadline_utc_ms"))
		var end_ms = _int_of(session.get("end_utc_ms"))
		if start_ms == null or start_ms <= 0:
			return _fail("invalid_session_start")
		if deadline_ms == null or deadline_ms != start_ms + int(planned.value):
			return _fail("invalid_session_deadline")
		if end_ms == null or end_ms < 0:
			return _fail("invalid_session_end")
		if status == FocusSession.STATUS_COMPLETED:
			if end_ms != deadline_ms:
				return _fail("completed_end_must_equal_deadline")
			completed_ids[sid] = true
		if not LFValidation.validate_species(session.get("species", "")).ok:
			return _fail("invalid_session_species")
		if session.has("is_test") and typeof(session.is_test) != TYPE_BOOL:
			return _fail("invalid_session_test_flag")
		if str(session.get("reward_policy_version", "")) != RewardPolicy.VERSION:
			return _fail("unknown_policy_version")
		var reward_ids = session.get("reward_ids", null)
		if typeof(reward_ids) != TYPE_ARRAY:
			return _fail("invalid_reward_ids")
		var reward_count = _int_of(session.get("reward_count"))
		if reward_count == null or reward_count < 0 or reward_count != reward_ids.size():
			return _fail("invalid_reward_count")
		if status == FocusSession.STATUS_CANCELLED:
			if reward_count != 0 or not reward_ids.is_empty():
				return _fail("cancelled_has_rewards")
			if not FocusSession.CANCEL_REASONS.has(str(session.get("cancel_reason", ""))):
				return _fail("invalid_cancel_reason")
		else:
			var cid = session.get("category_id", "")
			if typeof(cid) != TYPE_STRING:
				return _fail("invalid_category")

	# active_session
	var active = s.active_session
	if active != null:
		if typeof(active) != TYPE_DICTIONARY:
			return _fail("invalid_active_session")
		var a: Dictionary = active
		if str(a.get("status", "")) != FocusSession.STATUS_FOCUSING:
			return _fail("active_session_not_focusing")
		var aid := str(a.get("id", ""))
		if aid == "" or session_ids.has(aid):
			return _fail("duplicate_or_empty_active_session_id")
		if not LFValidation.validate_duration_ms(a.get("planned_ms")).ok:
			return _fail("invalid_session_duration")
		var a_start = _int_of(a.get("start_utc_ms"))
		var a_deadline = _int_of(a.get("deadline_utc_ms"))
		var a_end = _int_of(a.get("end_utc_ms"))
		if a_start == null or a_start <= 0:
			return _fail("invalid_session_start")
		if a_deadline == null or a_deadline != a_start + int(a.planned_ms):
			return _fail("invalid_session_deadline")
		if a_end == null or a_end != -1:
			return _fail("active_session_end_must_be_minus_one")
		if not LFValidation.validate_species(a.get("species", "")).ok:
			return _fail("invalid_session_species")
		if a.has("is_test") and typeof(a.is_test) != TYPE_BOOL:
			return _fail("invalid_session_test_flag")
		if str(a.get("reward_policy_version", "")) != RewardPolicy.VERSION:
			return _fail("unknown_policy_version")
		if typeof(a.get("reward_ids")) != TYPE_ARRAY or not a.reward_ids.is_empty():
			return _fail("active_session_has_rewards")
		if int(a.get("reward_count", -1)) != 0:
			return _fail("active_session_has_rewards")

	# active_rest
	var rest = s.active_rest
	if rest != null:
		if typeof(rest) != TYPE_DICTIONARY:
			return _fail("invalid_active_rest")
		var r: Dictionary = rest
		if not RestTimer.STATUSES.has(str(r.get("status", ""))):
			return _fail("invalid_rest_status")
		if not LFValidation.validate_duration_ms(r.get("planned_ms")).ok:
			return _fail("invalid_rest_duration")
		var r_start = _int_of(r.get("start_utc_ms"))
		var r_deadline = _int_of(r.get("deadline_utc_ms"))
		var r_end = _int_of(r.get("end_utc_ms"))
		if r_start == null or r_start <= 0 or r_deadline == null or r_deadline != r_start + int(r.planned_ms):
			return _fail("invalid_rest_timing")
		if str(r.status) == RestTimer.STATUS_RESTING and (r_end == null or r_end != -1):
			return _fail("resting_end_must_be_minus_one")
		if str(r.status) == RestTimer.STATUS_REST_FINISHED and (r_end == null or r_end < 0):
			return _fail("rest_finished_end_required")
		if active != null and str(r.status) == RestTimer.STATUS_RESTING:
			return _fail("active_timer_conflict")

	# trees
	if typeof(s.categories) != TYPE_ARRAY:
		return _fail("invalid_categories")
	for raw_category in s.categories:
		if typeof(raw_category) != TYPE_DICTIONARY or str(raw_category.get("id", "")) == "":
			return _fail("invalid_category_entry")

	var tree_ids := {}
	for raw_tree in forest.trees:
		if typeof(raw_tree) != TYPE_DICTIONARY:
			return _fail("invalid_tree_entry")
		var tree: Dictionary = raw_tree
		var tid := str(tree.get("id", ""))
		if tid == "" or tree_ids.has(tid):
			return _fail("duplicate_or_empty_tree_id")
		tree_ids[tid] = true
		var ref_session := str(tree.get("reward_session_id", ""))
		# bulk-деревья (place_trees для тестов/наполнения) не ссылаются на реальную сессию.
		if not completed_ids.has(ref_session) and not ref_session.begins_with("bulk:"):
			return _fail("tree_references_non_completed_session")
		if not LFValidation.validate_species(tree.get("species", "")).ok:
			return _fail("invalid_tree_species")
		var ordinal = _int_of(tree.get("ordinal"))
		if ordinal == null or ordinal < 0:
			return _fail("invalid_tree_ordinal")
		if not _is_number(tree.get("x")) or not _is_number(tree.get("z")):
			return _fail("invalid_tree_position")
		if float(tree.x) < float(forest.bounds.min_x) or float(tree.x) > float(forest.bounds.max_x) \
				or float(tree.z) < float(forest.bounds.min_z) or float(tree.z) > float(forest.bounds.max_z):
			return _fail("tree_out_of_bounds")
		if not _is_number(tree.get("variation_seed")) or not _is_int_like(tree.get("planted_utc_ms")):
			return _fail("invalid_tree_metadata")
		if not _is_int_like(tree.get("growth_floor")) or int(tree.growth_floor) < 0:
			return _fail("invalid_growth_floor")

	# settings
	if typeof(s.settings) != TYPE_DICTIONARY:
		return _fail("invalid_settings")
	var st: Dictionary = s.settings
	if not LFValidation.validate_duration_ms(st.get("focus_duration_ms", 0)).ok:
		return _fail("invalid_settings_duration")
	if not LFValidation.validate_duration_ms(st.get("rest_duration_ms", 0)).ok:
		return _fail("invalid_settings_duration")
	if not LFValidation.validate_species(st.get("selected_species", "")).ok:
		return _fail("invalid_settings_species")
	if typeof(st.get("selected_category_id")) != TYPE_STRING:
		return _fail("invalid_settings")
	if typeof(st.get("notifications_enabled")) != TYPE_BOOL:
		return _fail("invalid_settings")
	if not LFValidation.validate_daily_goal_minutes(st.get("daily_goal_minutes", -1)).ok:
		return _fail("invalid_settings")
	if typeof(st.get("performance_profile")) != TYPE_STRING or not LFValidation.PERFORMANCE_PROFILES.has(st.performance_profile):
		return _fail("invalid_settings")
	if st.has("last_preset_id") and typeof(st.last_preset_id) != TYPE_STRING:
		return _fail("invalid_settings")

	# wildlife опционален (старые сохранения без поля валидны: wildlife = null).
	if s.has("wildlife") and s.wildlife != null:
		var wildlife_check := _validate_wildlife(s.wildlife, forest)
		if not wildlife_check.ok:
			return wildlife_check

	return {"ok": true, "error": ""}


static func _validate_wildlife(wildlife, forest: Dictionary) -> Dictionary:
	if typeof(wildlife) != TYPE_DICTIONARY:
		return _fail("invalid_wildlife")
	var w: Dictionary = wildlife
	if str(w.get("version", "")) != WildlifeConfig.VERSION:
		return _fail("invalid_wildlife_version")
	for key in ["seed", "last_sim_utc_ms", "sim_ms", "next_agent_id"]:
		if not _is_int_like(w.get(key)):
			return _fail("invalid_wildlife_%s" % key)
	if int(w.next_agent_id) < 1 or int(w.sim_ms) < 0 or int(w.last_sim_utc_ms) < 0:
		return _fail("invalid_wildlife_values")
	if typeof(w.get("species")) != TYPE_DICTIONARY:
		return _fail("invalid_wildlife_species")
	var seen_ids := {}
	for species_id in w.species:
		if not WildlifeConfig.is_species(species_id):
			return _fail("invalid_wildlife_species_id")
		var entry = w.species[species_id]
		if typeof(entry) != TYPE_DICTIONARY or typeof(entry.get("agents")) != TYPE_ARRAY:
			return _fail("invalid_wildlife_entry")
		if not _is_int_like(entry.get("population")) or int(entry.population) != entry.agents.size():
			return _fail("invalid_wildlife_population")
		var allowed: Array = WildlifeFsm.allowed_states(species_id)
		for agent in entry.agents:
			if typeof(agent) != TYPE_DICTIONARY:
				return _fail("invalid_wildlife_agent")
			var aid = _int_of(agent.get("id"))
			if aid == null or aid <= 0 or seen_ids.has(aid):
				return _fail("invalid_wildlife_agent_id")
			seen_ids[aid] = true
			if str(agent.get("species", "")) != species_id:
				return _fail("invalid_wildlife_agent_species")
			if not allowed.has(str(agent.get("state", ""))) or WildlifeConfig.FORBIDDEN_STATES.has(str(agent.get("state", ""))):
				return _fail("invalid_wildlife_agent_state")
			for numeric_key in ["x", "z", "prev_x", "prev_z", "direction_x", "direction_z", "home_x", "home_z", "target_x", "target_z"]:
				if not _is_number(agent.get(numeric_key)):
					return _fail("invalid_wildlife_agent_field")
			if float(agent.x) < float(forest.bounds.min_x) - 0.001 or float(agent.x) > float(forest.bounds.max_x) + 0.001 \
					or float(agent.z) < float(forest.bounds.min_z) - 0.001 or float(agent.z) > float(forest.bounds.max_z) + 0.001:
				return _fail("wildlife_agent_out_of_bounds")
			for timer_key in ["state_until_ms", "cooldown_until_ms", "flee_cooldown_until_ms", "next_food_at_ms", "next_water_at_ms", "next_rest_at_ms"]:
				var tv = _int_of(agent.get(timer_key))
				if tv == null or tv < 0:
					return _fail("invalid_wildlife_agent_timer")
			if typeof(agent.get("path")) != TYPE_ARRAY:
				return _fail("invalid_wildlife_agent_path")
	return {"ok": true, "error": ""}


static func _fail(error: String) -> Dictionary:
	return {"ok": false, "error": error}


static func _is_int_like(value) -> bool:
	return LFValidation.as_whole_int(value) != LFValidation.INVALID_INT


static func _int_of(value):
	if not _is_int_like(value):
		return null
	return LFValidation.as_whole_int(value)


static func _is_number(value) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		return is_finite(value)
	return false


static func _valid_bounds(value) -> bool:
	if typeof(value) != TYPE_DICTIONARY:
		return false
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if not value.has(key) or not _is_number(value[key]):
			return false
	return float(value.min_x) < float(value.max_x) and float(value.min_z) < float(value.max_z)
