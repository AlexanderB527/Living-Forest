extends RefCounted
class_name BackupCodec
## Ручной экспорт/импорт резервной копии (этап 007): формат living-forest-backup schemaVersion 1.
## Строгая валидация: размер, глубина/дубли ключей JSON, неизвестные поля, лимиты, ссылки, checksum SHA-256, metadata.

const FORMAT := "living-forest-backup"
const SCHEMA_VERSION := 1
const MAX_BACKUP_BYTES := 33_554_432
const MIN_UTC_MS := 946_684_800_000 # 2000-01-01T00:00:00Z
const MAX_UTC_MS := 4_102_444_800_000 # 2100-01-01T00:00:00Z
const LIMITS := {
	"max_backup_bytes": MAX_BACKUP_BYTES,
	"max_sessions": 100000,
	"max_trees": 50000,
	"max_categories": 500,
	"max_agents_total": 2000,
	"max_string_length": 4096,
	"max_depth": 16,
}

const ENVELOPE_KEYS := ["format", "schemaVersion", "appVersion", "exportedAtUtcMs", "metadata", "checksum", "payload"]
const METADATA_KEYS := ["sessionsCount", "completedSessions", "cancelledSessions", "treesCount", "categoriesCount", "rewardRemainderMs", "rewardPolicyVersion", "generatorVersion", "wildlifeVersion", "hasWildlife"]
const CHECKSUM_KEYS := ["algorithm", "value"]
const PAYLOAD_KEYS := ["schema_version", "state"]
const STATE_KEYS := ["forest", "sessions", "categories", "settings", "active_session", "active_rest", "reward_policy_version", "wildlife"]
const FOREST_KEYS := ["seed", "generator_version", "bounds", "reward_remainder_ms", "trees"]
const TREE_KEYS := ["id", "reward_session_id", "ordinal", "species", "x", "z", "variation_seed", "planted_utc_ms", "growth_floor"]
const SESSION_KEYS := ["id", "planned_ms", "start_utc_ms", "deadline_utc_ms", "end_utc_ms", "zone_id", "species", "category_id", "status", "reward_ids", "reward_count", "reward_policy_version", "monotonic_anchor_ms", "boot_id", "cancel_reason", "successful_ms", "is_test"]
const SESSION_REQUIRED := ["id", "planned_ms", "start_utc_ms", "deadline_utc_ms", "end_utc_ms", "species", "category_id", "status", "reward_ids", "reward_count", "reward_policy_version", "cancel_reason"]
const CATEGORY_KEYS := ["id", "name", "color", "archived"]
const SETTINGS_KEYS := ["focus_duration_ms", "rest_duration_ms", "selected_species", "selected_category_id", "notifications_enabled", "daily_goal_minutes", "performance_profile", "last_preset_id"]
const WILDLIFE_KEYS := ["seed", "version", "last_sim_utc_ms", "sim_ms", "next_agent_id", "species"]
const WILDLIFE_SPECIES_KEYS := ["population", "agents"]
const AGENT_KEYS := ["id", "species", "seed", "x", "z", "prev_x", "prev_z", "state", "state_until_ms", "direction_x", "direction_z", "cooldown_until_ms", "flee_cooldown_until_ms", "next_food_at_ms", "next_water_at_ms", "next_rest_at_ms", "home_x", "home_z", "target_x", "target_z", "shelter_kind", "variation_seed", "path", "state_epoch", "chase_target_id", "path_index"]
const AGENT_REQUIRED := ["id", "species", "seed", "x", "z", "prev_x", "prev_z", "state", "state_until_ms", "direction_x", "direction_z", "cooldown_until_ms", "flee_cooldown_until_ms", "next_food_at_ms", "next_water_at_ms", "next_rest_at_ms", "home_x", "home_z", "target_x", "target_z", "shelter_kind", "variation_seed", "path"]


static func canonical_json(value) -> String:
	return StateCodec.canonical_json(value)


static func payload_checksum(payload: Dictionary) -> String:
	return canonical_json(payload).sha256_text()


static func suggested_filename(now_utc_ms: int) -> String:
	var ld: Dictionary = CalendarMath.local_date(now_utc_ms, 0)
	return "living-forest-backup-%04d%02d%02d-%02d%02d%02d.json" % [int(ld.year), int(ld.month), int(ld.day), int(ld.hour), int(ld.minute), int(ld.second)]


static func metadata_for_state(state: Dictionary) -> Dictionary:
	var sessions: Array = state.get("sessions", []) if typeof(state.get("sessions")) == TYPE_ARRAY else []
	var completed := 0
	var cancelled := 0
	for s in sessions:
		if typeof(s) == TYPE_DICTIONARY:
			if str(s.get("status", "")) == "completed":
				completed += 1
			elif str(s.get("status", "")) == "cancelled":
				cancelled += 1
	var forest: Dictionary = state.get("forest", {}) if typeof(state.get("forest")) == TYPE_DICTIONARY else {}
	var trees: Array = forest.get("trees", []) if typeof(forest.get("trees")) == TYPE_ARRAY else []
	var categories: Array = state.get("categories", []) if typeof(state.get("categories")) == TYPE_ARRAY else []
	var wildlife = state.get("wildlife", null)
	var wildlife_version := ""
	var has_wildlife := false
	if typeof(wildlife) == TYPE_DICTIONARY and not wildlife.is_empty():
		has_wildlife = true
		wildlife_version = str(wildlife.get("version", ""))
	return {
		"sessionsCount": sessions.size(),
		"completedSessions": completed,
		"cancelledSessions": cancelled,
		"treesCount": trees.size(),
		"categoriesCount": categories.size(),
		"rewardRemainderMs": int(forest.get("reward_remainder_ms", 0)),
		"rewardPolicyVersion": str(state.get("reward_policy_version", "")),
		"generatorVersion": int(forest.get("generator_version", 0)),
		"wildlifeVersion": wildlife_version,
		"hasWildlife": has_wildlife,
	}


static func build_envelope(state: Dictionary, exported_at_utc_ms: int, app_version: String) -> Dictionary:
	var payload_state: Dictionary = state.duplicate(true)
	payload_state["active_session"] = null
	payload_state["active_rest"] = null
	if not payload_state.has("wildlife"):
		payload_state["wildlife"] = null
	var payload := {"schema_version": SaveState.SCHEMA_VERSION, "state": payload_state}
	return {
		"format": FORMAT,
		"schemaVersion": SCHEMA_VERSION,
		"appVersion": str(app_version),
		"exportedAtUtcMs": int(exported_at_utc_ms),
		"metadata": metadata_for_state(payload_state),
		"checksum": {"algorithm": "sha256", "value": payload_checksum(payload)},
		"payload": payload,
	}


static func serialize(envelope: Dictionary) -> String:
	return JSON.stringify(envelope)


static func _eff_limits(limits: Dictionary) -> Dictionary:
	var eff := LIMITS.duplicate(true)
	if typeof(limits) == TYPE_DICTIONARY:
		for key in eff:
			if limits.has(key):
				var v = LFValidation.as_whole_int(limits[key])
				if v != LFValidation.INVALID_INT and v > 0:
					eff[key] = v
	return eff


static func _strict_scan(text: String, limits: Dictionary) -> Dictionary:
	var st := {"pos": 0}
	var res: Dictionary = _scan_value(text, st, 0, limits)
	if not bool(res.ok):
		return res
	var n: int = text.length()
	while st.pos < n and text[st.pos] in [" ", "\t", "\n", "\r"]:
		st.pos = int(st.pos) + 1
	if int(st.pos) != n:
		return {"ok": false, "error": "invalid_json"}
	return {"ok": true, "error": ""}


static func _skip_ws(text: String, st: Dictionary) -> void:
	var n: int = text.length()
	while int(st.pos) < n and text[st.pos] in [" ", "\t", "\n", "\r"]:
		st.pos = int(st.pos) + 1


static func _scan_string(text: String, st: Dictionary, limits: Dictionary) -> Dictionary:
	var n: int = text.length()
	if int(st.pos) >= n or text[st.pos] != "\"":
		return {"ok": false, "error": "invalid_json"}
	var pos: int = int(st.pos) + 1
	var start_content: int = pos
	while pos < n:
		var c: String = text[pos]
		var code: int = text.unicode_at(pos)
		if c == "\"":
			var raw_len: int = pos - start_content
			if raw_len > int(limits.max_string_length) * 6 + 16:
				return {"ok": false, "error": "limit_exceeded"}
			st["pos"] = pos + 1
			return {"ok": true, "error": ""}
		if code < 0x20:
			return {"ok": false, "error": "invalid_json"}
		if c == "\\":
			pos += 1
			if pos >= n:
				return {"ok": false, "error": "invalid_json"}
			var esc: String = text[pos]
			if esc in ["\"", "\\", "/", "b", "f", "n", "r", "t"]:
				pos += 1
			elif esc == "u":
				if pos + 4 >= n:
					return {"ok": false, "error": "invalid_json"}
				for k in range(1, 5):
					var hc: int = text.unicode_at(pos + k)
					var hex_ok: bool = (hc >= 48 and hc <= 57) or (hc >= 65 and hc <= 70) or (hc >= 97 and hc <= 102)
					if not hex_ok:
						return {"ok": false, "error": "invalid_json"}
				pos += 5
			else:
				return {"ok": false, "error": "invalid_json"}
			continue
		pos += 1
	return {"ok": false, "error": "invalid_json"}


static func _scan_number(text: String, st: Dictionary) -> Dictionary:
	var n: int = text.length()
	var pos: int = int(st.pos)
	if pos < n and text[pos] == "-":
		pos += 1
	if pos >= n:
		return {"ok": false, "error": "invalid_json"}
	if text[pos] == "0":
		pos += 1
	elif text[pos] >= "1" and text[pos] <= "9":
		while pos < n and text[pos] >= "0" and text[pos] <= "9":
			pos += 1
	else:
		return {"ok": false, "error": "invalid_json"}
	if pos < n and text[pos] == ".":
		pos += 1
		if pos >= n or text[pos] < "0" or text[pos] > "9":
			return {"ok": false, "error": "invalid_json"}
		while pos < n and text[pos] >= "0" and text[pos] <= "9":
			pos += 1
	if pos < n and (text[pos] == "e" or text[pos] == "E"):
		pos += 1
		if pos < n and (text[pos] == "+" or text[pos] == "-"):
			pos += 1
		if pos >= n or text[pos] < "0" or text[pos] > "9":
			return {"ok": false, "error": "invalid_json"}
		while pos < n and text[pos] >= "0" and text[pos] <= "9":
			pos += 1
	st["pos"] = pos
	return {"ok": true, "error": ""}


static func _scan_value(text: String, st: Dictionary, depth: int, limits: Dictionary) -> Dictionary:
	_skip_ws(text, st)
	var n: int = text.length()
	if int(st.pos) >= n:
		return {"ok": false, "error": "invalid_json"}
	var c: String = text[st.pos]
	if c == "{":
		if depth + 1 > int(limits.max_depth):
			return {"ok": false, "error": "limit_exceeded"}
		st.pos = int(st.pos) + 1
		_skip_ws(text, st)
		if int(st.pos) < n and text[st.pos] == "}":
			st.pos = int(st.pos) + 1
			return {"ok": true, "error": ""}
		var keys := {}
		while true:
			_skip_ws(text, st)
			if int(st.pos) >= n or text[st.pos] != "\"":
				return {"ok": false, "error": "invalid_json"}
			var key_start: int = int(st.pos) + 1
			var sres: Dictionary = _scan_string(text, st, limits)
			if not bool(sres.ok):
				return sres
			var key: String = text.substr(key_start, int(st.pos) - key_start - 1)
			if keys.has(key):
				return {"ok": false, "error": "invalid_json"}
			keys[key] = true
			_skip_ws(text, st)
			if int(st.pos) >= n or text[st.pos] != ":":
				return {"ok": false, "error": "invalid_json"}
			st.pos = int(st.pos) + 1
			var vres: Dictionary = _scan_value(text, st, depth + 1, limits)
			if not bool(vres.ok):
				return vres
			_skip_ws(text, st)
			if int(st.pos) >= n:
				return {"ok": false, "error": "invalid_json"}
			if text[st.pos] == ",":
				st.pos = int(st.pos) + 1
				continue
			if text[st.pos] == "}":
				st.pos = int(st.pos) + 1
				return {"ok": true, "error": ""}
			return {"ok": false, "error": "invalid_json"}
	elif c == "[":
		if depth + 1 > int(limits.max_depth):
			return {"ok": false, "error": "limit_exceeded"}
		st.pos = int(st.pos) + 1
		_skip_ws(text, st)
		if int(st.pos) < n and text[st.pos] == "]":
			st.pos = int(st.pos) + 1
			return {"ok": true, "error": ""}
		while true:
			var vres2: Dictionary = _scan_value(text, st, depth + 1, limits)
			if not bool(vres2.ok):
				return vres2
			_skip_ws(text, st)
			if int(st.pos) >= n:
				return {"ok": false, "error": "invalid_json"}
			if text[st.pos] == ",":
				st.pos = int(st.pos) + 1
				continue
			if text[st.pos] == "]":
				st.pos = int(st.pos) + 1
				return {"ok": true, "error": ""}
			return {"ok": false, "error": "invalid_json"}
	elif c == "\"":
		return _scan_string(text, st, limits)
	elif c == "-" or (c >= "0" and c <= "9"):
		return _scan_number(text, st)
	elif text.substr(int(st.pos), 4) == "true":
		st.pos = int(st.pos) + 4
		return {"ok": true, "error": ""}
	elif text.substr(int(st.pos), 5) == "false":
		st.pos = int(st.pos) + 5
		return {"ok": true, "error": ""}
	elif text.substr(int(st.pos), 4) == "null":
		st.pos = int(st.pos) + 4
		return {"ok": true, "error": ""}
	return {"ok": false, "error": "invalid_json"}


static func parse_and_validate(text: String, now_utc_ms: int, limits: Dictionary = LIMITS) -> Dictionary:
	var eff: Dictionary = _eff_limits(limits)
	if typeof(text) != TYPE_STRING:
		return {"ok": false, "error": "invalid_json", "envelope": {}, "state": {}, "summary": {}, "warnings": []}
	if text.length() > int(eff.max_backup_bytes) or text.to_utf8_buffer().size() > int(eff.max_backup_bytes):
		return {"ok": false, "error": "file_too_large", "envelope": {}, "state": {}, "summary": {}, "warnings": []}
	if text.strip_edges().is_empty():
		return {"ok": false, "error": "invalid_json", "envelope": {}, "state": {}, "summary": {}, "warnings": []}
	var scan: Dictionary = _strict_scan(text, eff)
	if not bool(scan.ok):
		return {"ok": false, "error": scan.error, "envelope": {}, "state": {}, "summary": {}, "warnings": []}
	var parser := JSON.new()
	if parser.parse(text) != OK or typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid_json", "envelope": {}, "state": {}, "summary": {}, "warnings": []}
	var env: Dictionary = parser.data
	var env_check: Dictionary = _validate_envelope(env, now_utc_ms, eff)
	if not bool(env_check.ok):
		return {"ok": false, "error": env_check.error, "envelope": {}, "state": {}, "summary": {}, "warnings": []}
	return {
		"ok": true,
		"error": "",
		"envelope": env,
		"state": env_check.state,
		"summary": env_check.summary,
		"warnings": [],
	}


static func _fail(code: String) -> Dictionary:
	return {"ok": false, "error": code}


static func _unknown_fields(data: Dictionary, allowed: Array) -> bool:
	for key in data:
		if not allowed.has(str(key)):
			return true
	return false


static func _missing_fields(data: Dictionary, required: Array) -> bool:
	for key in required:
		if not data.has(key):
			return true
	return false


static func _whole(value) -> int:
	return LFValidation.as_whole_int(value)


static func _is_number(value) -> bool:
	return typeof(value) == TYPE_INT or (typeof(value) == TYPE_FLOAT and is_finite(value))


static func _validate_envelope(env: Dictionary, now_utc_ms: int, limits: Dictionary) -> Dictionary:
	if _missing_fields(env, ENVELOPE_KEYS):
		return _fail("invalid_schema")
	if _unknown_fields(env, ENVELOPE_KEYS):
		return _fail("unknown_field")
	if typeof(env.format) != TYPE_STRING:
		return _fail("invalid_schema")
	if env.format != FORMAT:
		return _fail("unsupported_format")
	var sv: int = _whole(env.schemaVersion)
	if sv == LFValidation.INVALID_INT:
		return _fail("invalid_schema")
	if sv > SCHEMA_VERSION:
		return _fail("unsupported_format")
	if sv < SCHEMA_VERSION:
		return _fail("unsupported_version")
	if typeof(env.appVersion) != TYPE_STRING:
		return _fail("invalid_schema")
	var exported: int = _whole(env.exportedAtUtcMs)
	if exported == LFValidation.INVALID_INT or exported <= 0:
		return _fail("invalid_schema")
	if typeof(env.metadata) != TYPE_DICTIONARY or typeof(env.checksum) != TYPE_DICTIONARY or typeof(env.payload) != TYPE_DICTIONARY:
		return _fail("invalid_schema")
	var metadata: Dictionary = env.metadata
	if _unknown_fields(metadata, METADATA_KEYS):
		return _fail("unknown_field")
	if _missing_fields(metadata, METADATA_KEYS):
		return _fail("invalid_schema")
	var checksum: Dictionary = env.checksum
	if _unknown_fields(checksum, CHECKSUM_KEYS):
		return _fail("unknown_field")
	if _missing_fields(checksum, CHECKSUM_KEYS):
		return _fail("invalid_schema")
	if typeof(checksum.algorithm) != TYPE_STRING or typeof(checksum.value) != TYPE_STRING:
		return _fail("invalid_schema")
	if checksum.algorithm != "sha256":
		return _fail("invalid_schema")
	var payload: Dictionary = env.payload
	if _unknown_fields(payload, PAYLOAD_KEYS):
		return _fail("unknown_field")
	if _missing_fields(payload, PAYLOAD_KEYS):
		return _fail("invalid_schema")
	var psv: int = _whole(payload.schema_version)
	if psv == LFValidation.INVALID_INT:
		return _fail("invalid_schema")
	if psv != SCHEMA_VERSION:
		return _fail("unsupported_version")
	if typeof(payload.state) != TYPE_DICTIONARY:
		return _fail("invalid_schema")
	# Валидация состояния/payload до checksum (доменные ошибки приоритетнее).
	var state_check: Dictionary = validate_payload_state(payload.state, now_utc_ms, limits)
	if not bool(state_check.ok):
		return _fail(str(state_check.error))
	var recomputed_checksum: String = payload_checksum(payload)
	if str(checksum.value).to_lower() != recomputed_checksum:
		return _fail("checksum_mismatch")
	var state: Dictionary = payload.state.duplicate(true)
	if not state.has("wildlife"):
		state["wildlife"] = null
	var recomputed_meta: Dictionary = metadata_for_state(state)
	for key in recomputed_meta:
		if not metadata.has(key):
			return _fail("metadata_mismatch")
		var a = metadata[key]
		var b = recomputed_meta[key]
		if typeof(b) == TYPE_INT:
			if _whole(a) != b:
				return _fail("metadata_mismatch")
		elif typeof(b) == TYPE_BOOL:
			if typeof(a) != TYPE_BOOL or a != b:
				return _fail("metadata_mismatch")
		elif str(a) != str(b):
			return _fail("metadata_mismatch")
	var summary: Dictionary = recomputed_meta.duplicate(true)
	summary["exportedAtUtcMs"] = exported
	summary["appVersion"] = str(env.appVersion)
	summary["format"] = FORMAT
	summary["schemaVersion"] = SCHEMA_VERSION
	return {"ok": true, "error": "", "state": state, "summary": summary}


static func _strings_ok(value, max_len: int) -> bool:
	match typeof(value):
		TYPE_STRING:
			return (value as String).length() <= max_len
		TYPE_DICTIONARY:
			for k in value:
				if str(k).length() > max_len:
					return false
				if not _strings_ok(value[k], max_len):
					return false
			return true
		TYPE_ARRAY:
			for item in value:
				if not _strings_ok(item, max_len):
					return false
			return true
		_:
			return true


static func validate_payload_state(state: Dictionary, now_utc_ms: int = 0, limits: Dictionary = LIMITS) -> Dictionary:
	var eff: Dictionary = _eff_limits(limits)
	var errors: Array = []
	var fail := func(code: String) -> Dictionary:
		errors.append(code)
		return {"ok": false, "errors": errors, "error": code}
	if typeof(state) != TYPE_DICTIONARY:
		return fail.call("invalid_schema")
	if _unknown_fields(state, STATE_KEYS):
		return fail.call("unknown_field")
	for key in ["forest", "sessions", "categories", "settings", "active_session", "active_rest", "reward_policy_version"]:
		if not state.has(key):
			return fail.call("invalid_schema")
	if typeof(state.forest) != TYPE_DICTIONARY or typeof(state.sessions) != TYPE_ARRAY or typeof(state.categories) != TYPE_ARRAY or typeof(state.settings) != TYPE_DICTIONARY:
		return fail.call("invalid_schema")
	if state.active_session != null:
		return fail.call("active_session")
	if state.active_rest != null:
		return fail.call("invalid_schema")
	if typeof(state.reward_policy_version) != TYPE_STRING:
		return fail.call("invalid_schema")
	if state.reward_policy_version != RewardPolicy.VERSION:
		return fail.call("unsupported_version")

	# Лимиты структуры/строк.
	if state.sessions.size() > int(eff.max_sessions) or state.categories.size() > int(eff.max_categories):
		return fail.call("limit_exceeded")
	if typeof(state.forest.get("trees")) != TYPE_ARRAY:
		return fail.call("invalid_schema")
	if state.forest.trees.size() > int(eff.max_trees):
		return fail.call("limit_exceeded")
	if not _strings_ok(state, int(eff.max_string_length)):
		return fail.call("limit_exceeded")

	# forest.
	var forest: Dictionary = state.forest
	if _unknown_fields(forest, FOREST_KEYS):
		return fail.call("unknown_field")
	for key in FOREST_KEYS:
		if not forest.has(key):
			return fail.call("invalid_schema")
	var seed_i: int = _whole(forest.seed)
	if seed_i == LFValidation.INVALID_INT:
		return fail.call("invalid_schema")
	var gen_v: int = _whole(forest.generator_version)
	if gen_v == LFValidation.INVALID_INT:
		return fail.call("invalid_schema")
	if gen_v != ForestConfig.GENERATOR_VERSION:
		return fail.call("unsupported_version")
	var remainder: int = _whole(forest.reward_remainder_ms)
	if remainder == LFValidation.INVALID_INT or remainder < 0 or remainder >= RewardPolicy.UNIT_MS:
		return fail.call("invalid_schema")
	var bounds = forest.bounds
	if typeof(bounds) != TYPE_DICTIONARY or _unknown_fields(bounds, ["min_x", "max_x", "min_z", "max_z"]):
		return fail.call("invalid_schema")
	for bk in ["min_x", "max_x", "min_z", "max_z"]:
		if not bounds.has(bk) or not _is_number(bounds[bk]):
			return fail.call("invalid_schema")
	# Проверка bounds == bounds_for_ring(required_ring(trees.size())).
	var expected_bounds: Dictionary = ForestConfig.bounds_for_ring(ForestConfig.required_ring(forest.trees.size()))
	for bk2 in ["min_x", "max_x", "min_z", "max_z"]:
		if absf(float(bounds[bk2]) - float(expected_bounds[bk2])) > 0.000001:
			return fail.call("invalid_schema")

	# sessions.
	var sessions_by_id := {}
	var completed_ids := {}
	for raw_s in state.sessions:
		if typeof(raw_s) != TYPE_DICTIONARY:
			return fail.call("invalid_session")
		var s: Dictionary = raw_s
		if _unknown_fields(s, SESSION_KEYS):
			return fail.call("unknown_field")
		if _missing_fields(s, SESSION_REQUIRED):
			return fail.call("invalid_session")
		var sid: String = str(s.get("id", ""))
		if sid == "" or sessions_by_id.has(sid):
			return fail.call("invalid_session")
		var status: String = str(s.get("status", ""))
		if status != FocusSession.STATUS_COMPLETED and status != FocusSession.STATUS_CANCELLED:
			return fail.call("invalid_session")
		if not LFValidation.validate_species(s.get("species", "")).ok:
			return fail.call("invalid_session")
		if s.has("is_test") and typeof(s.is_test) != TYPE_BOOL:
			return fail.call("invalid_session")
		if typeof(s.get("category_id")) != TYPE_STRING or typeof(s.get("reward_ids")) != TYPE_ARRAY:
			return fail.call("invalid_session")
		var planned: int = _whole(s.get("planned_ms"))
		if planned == LFValidation.INVALID_INT or planned < 1 or planned > LFValidation.MAX_DURATION_MS:
			return fail.call("invalid_session")
		var start_ms: int = _whole(s.get("start_utc_ms"))
		var deadline_ms: int = _whole(s.get("deadline_utc_ms"))
		var end_ms: int = _whole(s.get("end_utc_ms"))
		if start_ms == LFValidation.INVALID_INT or deadline_ms == LFValidation.INVALID_INT or end_ms == LFValidation.INVALID_INT:
			return fail.call("invalid_session")
		if start_ms < MIN_UTC_MS or start_ms > MAX_UTC_MS or end_ms < MIN_UTC_MS or end_ms > MAX_UTC_MS:
			return fail.call("invalid_session")
		if deadline_ms != start_ms + planned:
			return fail.call("invalid_session")
		if end_ms < start_ms:
			return fail.call("invalid_session")
		if status == FocusSession.STATUS_COMPLETED:
			if end_ms != deadline_ms:
				return fail.call("invalid_session")
			if str(s.get("cancel_reason", "")) != "":
				return fail.call("invalid_session")
			completed_ids[sid] = true
		else:
			var reason: String = str(s.get("cancel_reason", ""))
			if not FocusSession.CANCEL_REASONS.has(reason):
				return fail.call("invalid_session")
		var rc: int = _whole(s.get("reward_count"))
		if rc == LFValidation.INVALID_INT or rc < 0 or rc != s.reward_ids.size():
			return fail.call("invalid_session")
		for rid in s.reward_ids:
			if typeof(rid) != TYPE_STRING:
				return fail.call("invalid_session")
		if status == FocusSession.STATUS_CANCELLED and (rc != 0 or not s.reward_ids.is_empty()):
			return fail.call("invalid_session")
		if str(s.get("reward_policy_version", "")) != RewardPolicy.VERSION:
			return fail.call("unsupported_version")
		if s.has("successful_ms"):
			var sm: int = _whole(s.successful_ms)
			var expected_sm: int = planned if status == FocusSession.STATUS_COMPLETED else 0
			if sm == LFValidation.INVALID_INT or sm != expected_sm:
				return fail.call("invalid_session")
		sessions_by_id[sid] = s

	# trees + cross references.
	var tree_map := {}
	var trees_by_session := {}
	for raw_t in forest.trees:
		if typeof(raw_t) != TYPE_DICTIONARY:
			return fail.call("invalid_tree")
		var tr: Dictionary = raw_t
		if _unknown_fields(tr, TREE_KEYS):
			return fail.call("unknown_field")
		if _missing_fields(tr, TREE_KEYS):
			return fail.call("invalid_tree")
		var tid: String = str(tr.get("id", ""))
		if tid == "" or tree_map.has(tid):
			return fail.call("invalid_tree")
		var rsid: String = str(tr.get("reward_session_id", ""))
		if not completed_ids.has(rsid):
			return fail.call("invalid_tree")
		var ordinal: int = _whole(tr.get("ordinal"))
		var sess: Dictionary = sessions_by_id[rsid]
		if ordinal == LFValidation.INVALID_INT or ordinal < 0 or ordinal >= int(_whole(sess.reward_count)):
			return fail.call("invalid_tree")
		if tid != "tree:%s:%d" % [rsid, ordinal]:
			return fail.call("invalid_tree")
		if not LFValidation.validate_species(tr.get("species", "")).ok:
			return fail.call("invalid_tree")
		if not _is_number(tr.get("x")) or not _is_number(tr.get("z")):
			return fail.call("invalid_tree")
		var tx: float = float(tr.x)
		var tz: float = float(tr.z)
		if tx < float(bounds.min_x) or tx > float(bounds.max_x) or tz < float(bounds.min_z) or tz > float(bounds.max_z):
			return fail.call("invalid_tree")
		var planted: int = _whole(tr.get("planted_utc_ms"))
		if planted == LFValidation.INVALID_INT or planted < MIN_UTC_MS or planted > MAX_UTC_MS:
			return fail.call("invalid_tree")
		if _whole(tr.get("variation_seed")) == LFValidation.INVALID_INT:
			return fail.call("invalid_tree")
		var gf: int = _whole(tr.get("growth_floor"))
		if gf == LFValidation.INVALID_INT or gf < 0:
			return fail.call("invalid_tree")
		if now_utc_ms > 0:
			var upper: int = max(0, now_utc_ms - planted) + 60 * CalendarMath.DAY_MS
			if gf > upper:
				return fail.call("invalid_tree")
		tree_map[tid] = tr
		if not trees_by_session.has(rsid):
			trees_by_session[rsid] = {}
		trees_by_session[rsid][tid] = true
	for sid2 in completed_ids:
		var sess2: Dictionary = sessions_by_id[sid2]
		var expected_ids := {}
		for rid2 in sess2.reward_ids:
			if expected_ids.has(str(rid2)):
				return fail.call("invalid_tree")
			expected_ids[str(rid2)] = true
		var actual_ids: Dictionary = trees_by_session.get(sid2, {})
		if expected_ids.size() != actual_ids.size():
			return fail.call("invalid_tree")
		for k in expected_ids:
			if not actual_ids.has(k):
				return fail.call("invalid_tree")

	# categories.
	var category_ids := {}
	for raw_c in state.categories:
		if typeof(raw_c) != TYPE_DICTIONARY:
			return fail.call("invalid_category")
		var cat: Dictionary = raw_c
		if _unknown_fields(cat, CATEGORY_KEYS):
			return fail.call("unknown_field")
		if _missing_fields(cat, CATEGORY_KEYS):
			return fail.call("invalid_category")
		var cid: String = str(cat.get("id", ""))
		if cid == "" or category_ids.has(cid) or cid.length() > 64 or not cid.begins_with("cat:"):
			return fail.call("invalid_category")
		var nm_check: Dictionary = LFValidation.validate_category_name(cat.get("name"))
		if not nm_check.ok:
			return fail.call("invalid_category")
		if not LFValidation.validate_category_color(cat.get("color")).ok:
			return fail.call("invalid_category")
		if typeof(cat.get("archived")) != TYPE_BOOL:
			return fail.call("invalid_category")
		category_ids[cid] = cat

	# settings.
	var st: Dictionary = state.settings
	if _unknown_fields(st, SETTINGS_KEYS):
		return fail.call("unknown_field")
	if _missing_fields(st, SETTINGS_KEYS):
		return fail.call("invalid_settings")
	var fd: int = _whole(st.get("focus_duration_ms"))
	var rd: int = _whole(st.get("rest_duration_ms"))
	if fd == LFValidation.INVALID_INT or fd < 1 or fd > LFValidation.MAX_DURATION_MS:
		return fail.call("invalid_settings")
	if rd == LFValidation.INVALID_INT or rd < 1 or rd > LFValidation.MAX_DURATION_MS:
		return fail.call("invalid_settings")
	if not LFValidation.validate_species(st.get("selected_species", "")).ok:
		return fail.call("invalid_settings")
	if typeof(st.get("selected_category_id")) != TYPE_STRING:
		return fail.call("invalid_settings")
	var sel_cat: String = str(st.selected_category_id)
	if sel_cat != "":
		if not category_ids.has(sel_cat) or bool(category_ids[sel_cat].archived):
			return fail.call("invalid_settings")
	if typeof(st.get("notifications_enabled")) != TYPE_BOOL:
		return fail.call("invalid_settings")
	var goal: int = _whole(st.get("daily_goal_minutes"))
	if goal == LFValidation.INVALID_INT or goal < 0 or goal > LFValidation.MAX_DAILY_GOAL_MINUTES:
		return fail.call("invalid_settings")
	if typeof(st.get("performance_profile")) != TYPE_STRING or not LFValidation.PERFORMANCE_PROFILES.has(st.performance_profile):
		return fail.call("invalid_settings")
	if typeof(st.get("last_preset_id")) != TYPE_STRING:
		return fail.call("invalid_settings")

	# wildlife (опционально).
	var wildlife = state.get("wildlife", null)
	if wildlife != null:
		var wres: Dictionary = _validate_wildlife_payload(wildlife, bounds, str(st.performance_profile), now_utc_ms, eff)
		if not bool(wres.ok):
			return fail.call(str(wres.error))
	return {"ok": true, "errors": [], "error": ""}


static func _validate_wildlife_payload(wildlife, bounds: Dictionary, profile_name: String, now_utc_ms: int, limits: Dictionary) -> Dictionary:
	if typeof(wildlife) != TYPE_DICTIONARY:
		return _fail("invalid_wildlife")
	var w: Dictionary = wildlife
	if _unknown_fields(w, WILDLIFE_KEYS):
		return _fail("unknown_field")
	if _missing_fields(w, WILDLIFE_KEYS):
		return _fail("invalid_wildlife")
	if typeof(w.version) != TYPE_STRING:
		return _fail("invalid_wildlife")
	if w.version != WildlifeConfig.VERSION:
		return _fail("unsupported_version")
	for k in ["seed", "last_sim_utc_ms", "sim_ms", "next_agent_id"]:
		if _whole(w.get(k)) == LFValidation.INVALID_INT:
			return _fail("invalid_wildlife")
	if int(_whole(w.sim_ms)) < 0 or int(_whole(w.next_agent_id)) < 1 or int(_whole(w.last_sim_utc_ms)) < 0:
		return _fail("invalid_wildlife")
	if typeof(w.species) != TYPE_DICTIONARY:
		return _fail("invalid_wildlife")
	var profile: Dictionary = WildlifeConfig.get_profile(profile_name)
	var total_agents := 0
	var seen_ids := {}
	var max_id := 0
	var max_timer: int = 4_000_000_000_000
	if now_utc_ms > 0:
		max_timer = int(now_utc_ms) + 10 * 365 * CalendarMath.DAY_MS
	for sp in w.species:
		if not WildlifeConfig.is_species(sp):
			return _fail("invalid_wildlife")
		var entry = w.species[sp]
		if typeof(entry) != TYPE_DICTIONARY:
			return _fail("invalid_wildlife")
		if _unknown_fields(entry, WILDLIFE_SPECIES_KEYS):
			return _fail("unknown_field")
		if _missing_fields(entry, WILDLIFE_SPECIES_KEYS):
			return _fail("invalid_wildlife")
		if typeof(entry.agents) != TYPE_ARRAY or _whole(entry.get("population")) == LFValidation.INVALID_INT:
			return _fail("invalid_wildlife")
		if int(_whole(entry.population)) != entry.agents.size():
			return _fail("invalid_wildlife")
		var allowed_states: Array = WildlifeFsm.allowed_states(sp)
		for raw_a in entry.agents:
			if typeof(raw_a) != TYPE_DICTIONARY:
				return _fail("invalid_wildlife")
			var a: Dictionary = raw_a
			if _unknown_fields(a, AGENT_KEYS):
				return _fail("unknown_field")
			if _missing_fields(a, AGENT_REQUIRED):
				return _fail("invalid_wildlife")
			total_agents += 1
			if total_agents > int(limits.max_agents_total):
				return _fail("limit_exceeded")
			var aid: int = _whole(a.id)
			if aid == LFValidation.INVALID_INT or aid <= 0 or seen_ids.has(aid):
				return _fail("invalid_wildlife")
			seen_ids[aid] = true
			max_id = max(max_id, aid)
			if str(a.species) != str(sp):
				return _fail("invalid_wildlife")
			var st_name: String = str(a.state)
			if not allowed_states.has(st_name) or WildlifeConfig.FORBIDDEN_STATES.has(st_name):
				return _fail("invalid_wildlife")
			for nk in ["x", "z", "prev_x", "prev_z", "direction_x", "direction_z", "home_x", "home_z", "target_x", "target_z"]:
				if not _is_number(a.get(nk)):
					return _fail("invalid_wildlife")
			if float(a.x) < float(bounds.min_x) - 0.001 or float(a.x) > float(bounds.max_x) + 0.001 or float(a.z) < float(bounds.min_z) - 0.001 or float(a.z) > float(bounds.max_z) + 0.001:
				return _fail("invalid_wildlife")
			for tk in ["state_until_ms", "cooldown_until_ms", "flee_cooldown_until_ms", "next_food_at_ms", "next_water_at_ms", "next_rest_at_ms"]:
				var tv: int = _whole(a.get(tk))
				if tv == LFValidation.INVALID_INT or tv < 0 or tv > max_timer:
					return _fail("invalid_wildlife")
			if typeof(a.get("path")) != TYPE_ARRAY:
				return _fail("invalid_wildlife")
			if not _strings_ok(a, int(limits.max_string_length)):
				return _fail("limit_exceeded")
	if total_agents > int(profile.get("max_active_agents", 24)):
		return _fail("invalid_wildlife")
	if int(_whole(w.next_agent_id)) <= max_id:
		return _fail("invalid_wildlife")
	return {"ok": true, "error": ""}
