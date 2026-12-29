extends RefCounted
class_name ForestRepository
## Транзакции доменного состояния. Один коммит = атомарная запись всего state.json.
## Идемпотентность по session_id: терминальная сессия в sessions — ledger; повторный вызов no-op.
## При ошибке записи память не меняется (rollback), возвращается {ok:false, error:"persist_failed"}.

var store: SaveStore
var state: Dictionary = {}
var load_info: Dictionary = {}


func _init(store_ref: SaveStore) -> void:
	store = store_ref if store_ref != null else SaveStore.new()
	state = SaveState.empty()


func load() -> Dictionary:
	var result: Dictionary = store.load_state()
	var raw = result.get("state", {})
	state = SaveState.normalize(raw) if typeof(raw) == TYPE_DICTIONARY and not raw.is_empty() else SaveState.empty()
	if bool(result.get("ok", false)) and _needs_migration(raw, state):
		# Персистим миграцию (generator_version 1→2/bounds) без перегенерации старых деревьев.
		store.save_state(state)
	load_info = {
		"ok": bool(result.get("ok", false)),
		"source": str(result.get("source", "fresh")),
		"recovered_corrupt": bool(result.get("recovered_corrupt", false)),
		"error": str(result.get("error", "")),
	}
	return load_info.duplicate(true)


static func _needs_migration(raw, normalized: Dictionary) -> bool:
	if typeof(raw) != TYPE_DICTIONARY or not raw.has("forest") or typeof(raw.forest) != TYPE_DICTIONARY:
		return false
	var raw_forest: Dictionary = raw.forest
	if int(raw_forest.get("generator_version", 1)) < ForestConfig.GENERATOR_VERSION:
		return true
	var raw_bounds = raw_forest.get("bounds", null)
	if typeof(raw_bounds) != TYPE_DICTIONARY:
		return true
	var norm_bounds: Dictionary = normalized.forest.bounds
	for key in ["min_x", "max_x", "min_z", "max_z"]:
		if not raw_bounds.has(key) or abs(float(raw_bounds[key]) - float(norm_bounds[key])) > 0.000001:
			return true
	return false


func reload_from_disk() -> Dictionary:
	# Перечитать state.json после импорта/внешнего восстановления и сбросить кэши мировых полей.
	ForestField.clear_cache()
	WildlifeHabitat.clear_cache()
	WildlifePathfinder.clear_cache()
	WildlifeSimulator.clear_cache()
	return self.load()


func get_state() -> Dictionary:
	return state.duplicate(true)


func get_forest() -> Dictionary:
	return state.get("forest", {}).duplicate(true)


func get_settings() -> Dictionary:
	return state.get("settings", {}).duplicate(true)


func get_categories() -> Array:
	return state.get("categories", []).duplicate(true)


func get_sessions() -> Array:
	return state.get("sessions", []).duplicate(true)


func get_active_session():
	var active = state.get("active_session", null)
	return active.duplicate(true) if typeof(active) == TYPE_DICTIONARY else null


func get_active_rest():
	var rest = state.get("active_rest", null)
	return rest.duplicate(true) if typeof(rest) == TYPE_DICTIONARY else null


func get_session(session_id: String) -> Dictionary:
	if session_id == "":
		return {}
	var active = state.get("active_session", null)
	if typeof(active) == TYPE_DICTIONARY and str(active.get("id", "")) == session_id:
		return active.duplicate(true)
	for session in state.get("sessions", []):
		if typeof(session) == TYPE_DICTIONARY and str(session.get("id", "")) == session_id:
			return session.duplicate(true)
	return {}


func get_remainder_ms() -> int:
	return int(state.get("forest", {}).get("reward_remainder_ms", 0))


func get_tree_count() -> int:
	return ForestState.earned_count(state.get("forest", {}))


func get_history() -> Array:
	var history: Array = state.get("sessions", []).duplicate(true)
	history.sort_custom(func(a, b):
		var sa := int(a.get("start_utc_ms", 0))
		var sb := int(b.get("start_utc_ms", 0))
		if sa != sb:
			return sa > sb
		return str(a.get("id", "")) > str(b.get("id", ""))
	)
	return history


func generate_session_id() -> String:
	var crypto := Crypto.new()
	for _attempt in range(8):
		var candidate := "s_" + crypto.generate_random_bytes(12).hex_encode()
		if get_session(candidate).is_empty():
			return candidate
	return "s_" + crypto.generate_random_bytes(16).hex_encode()


func _find_terminal(session_id: String) -> Dictionary:
	for session in state.get("sessions", []):
		if typeof(session) == TYPE_DICTIONARY and str(session.get("id", "")) == session_id:
			return session
	return {}


func _persist(working: Dictionary) -> bool:
	var validation := SaveState.validate(working)
	if not validation.ok:
		return false
	return store.save_state(working)


func begin_session(session: Dictionary, settings_patch: Dictionary = {}) -> Dictionary:
	if typeof(state.get("active_session")) == TYPE_DICTIONARY:
		return {"ok": false, "error": "already_focusing"}
	if not LFValidation.validate_duration_ms(session.get("planned_ms", 0)).ok:
		return {"ok": false, "error": "invalid_duration"}
	if not LFValidation.validate_species(session.get("species", "")).ok:
		return {"ok": false, "error": "invalid_species"}
	var sess := FocusSession.from_dict(session)
	if sess.start_utc_ms <= 0:
		return {"ok": false, "error": "invalid_session"}
	sess.deadline_utc_ms = sess.start_utc_ms + sess.planned_ms
	sess.end_utc_ms = -1
	sess.status = FocusSession.STATUS_FOCUSING
	sess.reward_ids = []
	sess.reward_count = 0
	sess.cancel_reason = ""
	sess.reward_policy_version = RewardPolicy.VERSION
	if sess.boot_id == "":
		sess.boot_id = "unknown"
	if sess.id == "":
		sess.id = generate_session_id()
	if not get_session(sess.id).is_empty():
		return {"ok": false, "error": "duplicate_session_id"}

	var working := state.duplicate(true)
	var settings = working.get("settings", AppSettings.defaults()).duplicate(true)
	if typeof(settings_patch) == TYPE_DICTIONARY and not settings_patch.is_empty():
		var effective_patch: Dictionary = settings_patch.duplicate()
		if sess.planned_ms == 60_000:
			# 60s test session never overwrites saved duration presets.
			effective_patch.erase("focus_duration_ms")
			effective_patch.erase("rest_duration_ms")
		var patched := AppSettings.apply_patch(settings, effective_patch)
		if not patched.ok:
			return {"ok": false, "error": patched.error}
		settings = patched.settings
	working["settings"] = settings
	working["active_session"] = sess.to_dict()
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "session": sess.to_dict()}


func update_session_anchor(session_id: String, mono_ms: int, boot_id: String, remaining_ms: int) -> Dictionary:
	# Новый якорь так, чтобы остаток шёл от монотонных часов: elapsed = planned - remaining.
	var active = state.get("active_session", null)
	if typeof(active) != TYPE_DICTIONARY or str(active.get("id", "")) != session_id:
		return {"ok": false, "error": "unknown_session"}
	var sess := FocusSession.from_dict(active)
	var planned := sess.planned_ms
	var clamped_remaining: int = clamp(remaining_ms, 0, planned)
	sess.monotonic_anchor_ms = mono_ms - (planned - clamped_remaining)
	sess.boot_id = boot_id if typeof(boot_id) == TYPE_STRING and boot_id != "" else "unknown"
	var working := state.duplicate(true)
	working["active_session"] = sess.to_dict()
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "session": sess.to_dict(), "remaining_ms": clamped_remaining}


func commit_completed(session_id: String, end_utc_ms: int = -1, reward_ctx: Dictionary = {}, trees: Array = []) -> Dictionary:
	var terminal := _find_terminal(session_id)
	if not terminal.is_empty():
		if str(terminal.get("status", "")) == FocusSession.STATUS_COMPLETED:
			return _completed_success_summary(terminal, true)
		return {"ok": false, "error": "already_cancelled", "outcome": "cancelled", "session": terminal.duplicate(true)}

	var active = state.get("active_session", null)
	if typeof(active) != TYPE_DICTIONARY or str(active.get("id", "")) != session_id:
		return {"ok": false, "error": "unknown_session"}

	# Версия политики: неизвестная/несовместимая версия — отказ, без тихого пересчёта.
	var version := RewardPolicy.VERSION
	if typeof(reward_ctx) == TYPE_DICTIONARY and reward_ctx.has("version"):
		version = str(reward_ctx.version)
	if version != RewardPolicy.VERSION or str(active.get("reward_policy_version", version)) != RewardPolicy.VERSION or str(state.get("reward_policy_version", version)) != RewardPolicy.VERSION:
		return {"ok": false, "error": "unknown_policy_version"}

	var sess := FocusSession.from_dict(active)
	var forest_raw: Dictionary = state.get("forest", {})
	var reward: Dictionary
	if sess.is_test:
		# Тестовая сессия: 1 взрослое дерево выбранного вида, остаток R01 не меняется.
		reward = {
			"ok": true, "error": "", "reward_count": 1,
			"new_remainder_ms": int(forest_raw.get("reward_remainder_ms", 0)),
			"version": RewardPolicy.VERSION,
		}
	else:
		reward = RewardPolicy.apply(int(forest_raw.get("reward_remainder_ms", 0)), sess.planned_ms, version)
		if not reward.ok:
			return {"ok": false, "error": str(reward.error)}

	var working := state.duplicate(true)
	var forest: Dictionary = working.get("forest", {})
	sess.status = FocusSession.STATUS_COMPLETED
	sess.end_utc_ms = sess.deadline_utc_ms # при успехе end = deadline (просрочка не добавляет минут)
	sess.cancel_reason = ""
	sess.reward_policy_version = str(reward.version)
	sess.reward_count = int(reward.reward_count)

	var existing_ids := {}
	for existing_tree in forest.get("trees", []):
		if typeof(existing_tree) == TYPE_DICTIONARY:
			existing_ids[str(existing_tree.get("id", ""))] = true
	var added_trees: Array = []
	var reward_ids: Array = []
	var provided_trees := not sess.is_test and typeof(trees) == TYPE_ARRAY and not trees.is_empty()
	if provided_trees:
		for raw_tree in trees:
			if typeof(raw_tree) != TYPE_DICTIONARY:
				continue
			var tree := ForestTree.from_dict(raw_tree)
			var tid := str(tree.id)
			if tid == "" or existing_ids.has(tid):
				continue
			existing_ids[tid] = true
			forest.trees.append(tree.to_dict())
			added_trees.append(tree.to_dict())
			reward_ids.append(tid)
		var fixed := ForestState.from_dict(forest)
		forest["bounds"] = fixed.bounds
		forest["generator_version"] = fixed.generator_version
	else:
		var want_count: int = int(reward.reward_count)
		if want_count > 0:
			var floor_ms: int = ForestGrowth.FULL_AGE_MS if sess.is_test else 0
			var placed: Array = TreePlacement.place_rewards(forest, sess.id, sess.species, want_count, sess.deadline_utc_ms, floor_ms)
			if placed.size() != want_count:
				return {"ok": false, "error": "placement_failed"}
			added_trees = placed.duplicate(true)
			for tree in placed:
				reward_ids.append(str(tree.get("id", "")))
	sess.reward_ids = reward_ids
	sess.reward_count = reward_ids.size()
	forest["reward_remainder_ms"] = int(reward.new_remainder_ms)
	working["forest"] = forest
	working["sessions"].append(sess.to_dict())
	working["active_session"] = null
	working["reward_policy_version"] = RewardPolicy.VERSION
	# Если wildlife уже инициализирован — переселяем популяцию под новый лес (награда не зависит от этого).
	if typeof(working.get("wildlife")) == TYPE_DICTIONARY and not working.wildlife.is_empty():
		var profile_name: String = WildlifeConfig.profile_name(str(working.get("settings", {}).get("performance_profile", "balanced")))
		var w_now: int = int(working.wildlife.get("last_sim_utc_ms", 0))
		var w_updated: Dictionary = WildlifeSimulator.reconcile(working.wildlife, forest, profile_name, w_now)
		working["wildlife"] = WildlifeState.strip_paths(w_updated)

	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {
		"ok": true,
		"idempotent": false,
		"outcome": "completed",
		"reward_count": sess.reward_count,
		"reward_ids": reward_ids.duplicate(),
		"reward_remainder_ms": int(reward.new_remainder_ms),
		"end_utc_ms": sess.end_utc_ms,
		"trees": added_trees.duplicate(true),
		"session": sess.to_dict(),
	}


func _completed_success_summary(session: Dictionary, idempotent: bool) -> Dictionary:
	return {
		"ok": true,
		"idempotent": idempotent,
		"outcome": "completed",
		"reward_count": int(session.get("reward_count", 0)),
		"reward_ids": session.get("reward_ids", []).duplicate(),
		"reward_remainder_ms": get_remainder_ms(),
		"end_utc_ms": int(session.get("end_utc_ms", 0)),
		"trees": [],
		"session": session.duplicate(true),
	}


func commit_cancelled(session_id: String, reason: String = "user", now_utc_ms: int = -1, cancel_kind: String = "") -> Dictionary:
	var terminal := _find_terminal(session_id)
	if not terminal.is_empty():
		if str(terminal.get("status", "")) == FocusSession.STATUS_COMPLETED:
			return _completed_success_summary(terminal, true)
		return {
			"ok": true,
			"idempotent": true,
			"outcome": "cancelled",
			"cancel_reason": str(terminal.get("cancel_reason", "")),
			"reward_count": 0,
			"reward_ids": [],
			"reward_remainder_ms": get_remainder_ms(),
			"end_utc_ms": int(terminal.get("end_utc_ms", 0)),
			"trees": [],
			"session": terminal.duplicate(true),
		}

	var active = state.get("active_session", null)
	if typeof(active) != TYPE_DICTIONARY or str(active.get("id", "")) != session_id:
		return {"ok": false, "error": "unknown_session"}

	var cancel_reason := "user"
	if FocusSession.CANCEL_REASONS.has(cancel_kind) and cancel_kind != "":
		cancel_reason = cancel_kind
	elif FocusSession.CANCEL_REASONS.has(reason) and reason != "":
		cancel_reason = reason

	var sess := FocusSession.from_dict(active)
	sess.status = FocusSession.STATUS_CANCELLED
	sess.cancel_reason = cancel_reason
	# Для clock_anomaly end = start_utc_ms, чтобы не приписывать минуты.
	if cancel_reason == "clock_anomaly":
		sess.end_utc_ms = sess.start_utc_ms
	else:
		var now_value := now_utc_ms if now_utc_ms >= 0 else sess.start_utc_ms
		sess.end_utc_ms = now_value
	sess.reward_ids = []
	sess.reward_count = 0

	var working := state.duplicate(true)
	working["sessions"].append(sess.to_dict())
	working["active_session"] = null
	# Остаток, деревья и прочие сессии не меняются.
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {
		"ok": true,
		"idempotent": false,
		"outcome": "cancelled",
		"cancel_reason": cancel_reason,
		"reward_count": 0,
		"reward_ids": [],
		"reward_remainder_ms": get_remainder_ms(),
		"end_utc_ms": sess.end_utc_ms,
		"trees": [],
		"session": sess.to_dict(),
	}


func set_rest(rest: Dictionary) -> Dictionary:
	var parsed := RestTimer.from_dict(rest)
	if not LFValidation.validate_duration_ms(parsed.planned_ms).ok:
		return {"ok": false, "error": "invalid_duration"}
	if parsed.start_utc_ms <= 0:
		return {"ok": false, "error": "invalid_rest"}
	parsed.deadline_utc_ms = parsed.start_utc_ms + parsed.planned_ms
	parsed.status = RestTimer.STATUS_RESTING
	parsed.end_utc_ms = -1
	if parsed.boot_id == "":
		parsed.boot_id = "unknown"
	var working := state.duplicate(true)
	working["active_rest"] = parsed.to_dict()
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "rest": parsed.to_dict()}


func clear_rest(rest_finished_ms: int) -> Dictionary:
	var active_rest = state.get("active_rest", null)
	if typeof(active_rest) != TYPE_DICTIONARY:
		return {"ok": true, "idempotent": true, "rest": null}
	var rest := RestTimer.from_dict(active_rest)
	if rest.status == RestTimer.STATUS_REST_FINISHED:
		return {"ok": true, "idempotent": true, "rest": rest.to_dict()}
	rest.status = RestTimer.STATUS_REST_FINISHED
	rest.end_utc_ms = rest_finished_ms if rest_finished_ms >= 0 else rest.start_utc_ms
	var working := state.duplicate(true)
	working["active_rest"] = rest.to_dict()
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "rest": rest.to_dict()}


func clear_active_rest() -> Dictionary:
	if typeof(state.get("active_rest")) != TYPE_DICTIONARY:
		return {"ok": true}
	var working := state.duplicate(true)
	working["active_rest"] = null
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true}


func get_wildlife() -> Dictionary:
	var w = state.get("wildlife", null)
	return w.duplicate(true) if typeof(w) == TYPE_DICTIONARY else {}


func set_wildlife(wildlife: Dictionary, now_utc_ms: int) -> Dictionary:
	# Атомарно сохраняет wildlife, не меняя сессии/награды/остаток/историю/деревья.
	if typeof(wildlife) != TYPE_DICTIONARY or wildlife.is_empty():
		return {"ok": false, "error": "invalid_wildlife"}
	var clean: Dictionary = WildlifeState.strip_paths(WildlifeState.normalize(wildlife))
	clean["version"] = WildlifeConfig.VERSION
	clean["last_sim_utc_ms"] = int(now_utc_ms)
	var working := state.duplicate(true)
	working["wildlife"] = clean
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "wildlife": clean.duplicate(true)}


func touch_growth(now_utc_ms: int) -> Dictionary:
	# Обновляет growth_floor (накопленный максимум возраста) без изменения наград/истории/остатка.
	var working := state.duplicate(true)
	var changed_count := 0
	var forest: Dictionary = working.get("forest", {})
	var trees = forest.get("trees", [])
	if typeof(trees) == TYPE_ARRAY:
		for tree in trees:
			if typeof(tree) != TYPE_DICTIONARY:
				continue
			var planted: int = int(tree.get("planted_utc_ms", 0))
			var old_floor: int = max(0, int(tree.get("growth_floor", 0)))
			var new_floor: int = ForestGrowth.updated_floor_ms(planted, now_utc_ms, old_floor)
			if new_floor > old_floor:
				tree["growth_floor"] = new_floor
				changed_count += 1
	if changed_count == 0:
		return {"ok": true, "changed": false, "updated": 0}
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "changed": true, "updated": changed_count}


func update_settings(patch: Dictionary) -> Dictionary:
	# selected_category_id: существующая неархивная категория или "".
	if typeof(patch) == TYPE_DICTIONARY and patch.has("selected_category_id"):
		var sel = patch["selected_category_id"]
		if typeof(sel) == TYPE_STRING and sel != "":
			var cat := _find_category(str(sel))
			if cat.is_empty() or bool(cat.get("archived", false)):
				return {"ok": false, "error": "invalid_category"}
	var applied := AppSettings.apply_patch(state.get("settings", AppSettings.defaults()), patch)
	if not applied.ok:
		return {"ok": false, "error": applied.error}
	var working := state.duplicate(true)
	working["settings"] = applied.settings
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "settings": working.settings.duplicate(true)}


func _find_category(category_id: String) -> Dictionary:
	var categories: Array = state.get("categories", [])
	for cat in categories:
		if typeof(cat) == TYPE_DICTIONARY and str(cat.get("id", "")) == category_id:
			return cat
	return {}


func _next_category_id() -> String:
	var used := {}
	var max_n := 0
	for cat in state.get("categories", []):
		if typeof(cat) != TYPE_DICTIONARY:
			continue
		var cid: String = str(cat.get("id", ""))
		used[cid] = true
		if cid.begins_with("cat:"):
			var suffix: String = cid.substr(4)
			if suffix.is_valid_int():
				max_n = max(max_n, int(suffix))
	var n: int = max_n + 1
	while used.has("cat:%d" % n):
		n += 1
	return "cat:%d" % n


func create_category(name, color) -> Dictionary:
	var name_check := LFValidation.validate_category_name(name)
	if not name_check.ok:
		return {"ok": false, "error": name_check.error}
	var color_check := LFValidation.validate_category_color(color)
	if not color_check.ok:
		return {"ok": false, "error": color_check.error}
	var clean_name: String = str(name_check.value)
	for cat in state.get("categories", []):
		if typeof(cat) == TYPE_DICTIONARY and str(cat.get("name", "")).strip_edges().to_lower() == clean_name.to_lower():
			return {"ok": false, "error": "category_exists"}
	var new_cat := FocusCategory.new()
	new_cat.id = _next_category_id()
	new_cat.name = clean_name
	new_cat.color = str(color_check.value)
	new_cat.archived = false
	var working := state.duplicate(true)
	working["categories"].append(new_cat.to_dict())
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "category": new_cat.to_dict()}


func update_category(category_id: String, patch: Dictionary) -> Dictionary:
	if typeof(patch) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid_category"}
	var index: int = -1
	for i in range(state.get("categories", []).size()):
		var cat = state.categories[i]
		if typeof(cat) == TYPE_DICTIONARY and str(cat.get("id", "")) == category_id:
			index = i
			break
	if index < 0:
		return {"ok": false, "error": "category_not_found"}
	for key in patch:
		if not ["name", "color", "archived"].has(str(key)):
			return {"ok": false, "error": "unknown_setting"}
	var current: Dictionary = state.categories[index].duplicate(true)
	if patch.has("name"):
		var name_check := LFValidation.validate_category_name(patch["name"])
		if not name_check.ok:
			return {"ok": false, "error": name_check.error}
		var clean_name: String = str(name_check.value)
		for i in range(state.categories.size()):
			if i == index:
				continue
			var other = state.categories[i]
			if typeof(other) == TYPE_DICTIONARY and str(other.get("name", "")).strip_edges().to_lower() == clean_name.to_lower():
				return {"ok": false, "error": "category_exists"}
		current["name"] = clean_name
	if patch.has("color"):
		var color_check := LFValidation.validate_category_color(patch["color"])
		if not color_check.ok:
			return {"ok": false, "error": color_check.error}
		current["color"] = str(color_check.value)
	if patch.has("archived"):
		if typeof(patch["archived"]) != TYPE_BOOL:
			return {"ok": false, "error": "invalid_category"}
		current["archived"] = bool(patch["archived"])
	var working := state.duplicate(true)
	working["categories"][index] = current
	if bool(current.get("archived", false)) and str(working.settings.get("selected_category_id", "")) == category_id:
		working["settings"]["selected_category_id"] = ""
	if not _persist(working):
		return {"ok": false, "error": "persist_failed"}
	state = working
	return {"ok": true, "category": current.duplicate(true)}


func archive_category(category_id: String) -> Dictionary:
	return update_category(category_id, {"archived": true})
