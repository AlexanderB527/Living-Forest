extends RefCounted
## Этап 007: BackupCodec/BackupController/SaveStore snapshots/PerformanceProfile, D02-D04.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const BASE_UTC := 1_700_000_000_000
const NOW := 1_700_001_000_000
const MIN := 60_000
const DAY := 86_400_000


class FailingStore extends SaveStore:
	var fail: bool = false

	func _init(path: String) -> void:
		super(path)

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


class FakeBackupBridge extends RefCounted:
	var export_result: Dictionary = {"ok": true}
	var import_result: Dictionary = {"ok": false, "error": "cancelled"}
	var export_calls: Array = []
	var import_calls: Array = []

	func pick_export_file(suggested_name: String, mime: String, content: String) -> Dictionary:
		export_calls.append({"name": suggested_name, "mime": mime, "content": content})
		return export_result

	func pick_import_file(mime: String) -> Dictionary:
		import_calls.append(mime)
		return import_result


static func _dir(t, name: String) -> String:
	var dir: String = t.unique_dir(name)
	t.remove_dir_recursive(dir)
	return dir


static func _state_file(t, name: String) -> String:
	return _dir(t, name) + "/state.json"


static func _new_repo(path: String, store = null) -> ForestRepository:
	var s = store if store != null else SaveStore.new(path)
	var r := ForestRepository.new(s)
	r.load()
	return r


static func _seed_repo(repo: ForestRepository) -> void:
	# Категория, 25м pine (cat:1), 50м oak (без категории), отмена 17м birch, настройки, wildlife.
	var cat: Dictionary = repo.create_category("Учёба", "#4FA85A")
	var s1 := {
		"id": "s1", "planned_ms": 25 * MIN, "start_utc_ms": BASE_UTC,
		"deadline_utc_ms": BASE_UTC + 25 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "pine", "category_id": str(cat.category.id), "status": "focusing",
		"monotonic_anchor_ms": 1000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	}
	repo.begin_session(s1)
	repo.commit_completed("s1", BASE_UTC + 25 * MIN)
	var s2 := {
		"id": "s2", "planned_ms": 50 * MIN, "start_utc_ms": BASE_UTC + 30 * MIN,
		"deadline_utc_ms": BASE_UTC + 80 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "oak", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 2000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	}
	repo.begin_session(s2)
	repo.commit_completed("s2", BASE_UTC + 80 * MIN)
	var s3 := {
		"id": "s3", "planned_ms": 17 * MIN, "start_utc_ms": BASE_UTC + 90 * MIN,
		"deadline_utc_ms": BASE_UTC + 107 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "birch", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 3000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	}
	repo.begin_session(s3)
	repo.commit_cancelled("s3", "user", BASE_UTC + 95 * MIN, "user")
	repo.update_settings({"daily_goal_minutes": 30, "notifications_enabled": false, "rest_duration_ms": 600_000, "last_preset_id": "25_5"})
	# Валидный wildlife с одним агентом (структурно валиден; порог не проверяется backup-валидацией).
	var forest: Dictionary = repo.get_forest()
	var rp: Vector2 = WildlifePathfinder.nearest_passable("rabbit", 0.0, 0.0, forest, 8)
	var wseed: int = WildlifeState.initial_seed(forest)
	var ra: Dictionary = WildlifeState.make_agent(1, "rabbit", wseed, rp.x, rp.y, 0, ForestHash.rng_for([7]))
	var w: Dictionary = WildlifeState.empty(wseed)
	w["last_sim_utc_ms"] = NOW - 10_000
	w["next_agent_id"] = 2
	w["species"] = {"rabbit": {"population": 1, "agents": [ra]}}
	repo.set_wildlife(w, NOW - 10_000)


static func _parse_ok(text: String, now: int = NOW) -> Dictionary:
	return BackupCodec.parse_and_validate(text, now, BackupCodec.LIMITS)


static func _envelope_from_state(state: Dictionary, now: int = NOW) -> String:
	return BackupCodec.serialize(BackupCodec.build_envelope(state, now, "0.1.0"))


static func _expect_state_error(t, base_state: Dictionary, mutator: Callable, expected: String, label: String) -> void:
	var st: Dictionary = base_state.duplicate(true)
	mutator.call(st)
	# Сырой конверт: сохраняем мутированное state (включая active_*) и пересчитываем checksum/metadata.
	var env: Dictionary = BackupCodec.build_envelope(st, NOW, "0.1.0")
	env["payload"]["state"] = st.duplicate(true)
	env["checksum"]["value"] = BackupCodec.payload_checksum(env.payload)
	env["metadata"] = BackupCodec.metadata_for_state(st)
	var text: String = BackupCodec.serialize(env)
	var res: Dictionary = _parse_ok(text)
	t.check(not bool(res.ok), "%s rejected (expected %s)" % [label, expected])
	t.eq(str(res.get("error", "")), expected, "%s error code" % label)


static func run(t) -> void:
	run_codec_and_d02(t)
	run_d03_codec(t)
	run_d03_controller(t)
	run_bridge_and_profile(t)
	run_d04(t)


static func run_codec_and_d02(t) -> void:
	t.begin("backup/D02 codec envelope, checksum, metadata")
	var path: String = _state_file(t, "d02_src")
	var repo: ForestRepository = _new_repo(path)
	_seed_repo(repo)
	var bc := BackupController.new(repo, null, func(): return NOW)
	var exp: Dictionary = bc.build_export_text("0.1.0")
	t.check(exp.ok, "D02 export ok (%s)" % str(exp.get("error", "")))
	var text: String = exp.text
	t.check(text.begins_with("{"), "export is JSON object")
	t.check(not text.begins_with("\ufeff"), "export has no BOM")
	var env_check := JSON.new()
	t.eq(env_check.parse(text), OK, "export is valid JSON")
	var env: Dictionary = env_check.data
	t.eq(env.format, "living-forest-backup", "format constant")
	t.eq(int(env.schemaVersion), 1, "schemaVersion 1")
	t.eq(env.appVersion, "0.1.0", "appVersion exported")
	t.eq(int(env.exportedAtUtcMs), NOW, "exportedAtUtcMs set")
	t.eq(env.checksum.algorithm, "sha256", "checksum algorithm sha256")
	t.eq(str(env.checksum.value).length(), 64, "checksum 64 hex")
	t.eq(env.checksum.value, BackupCodec.payload_checksum(env.payload), "checksum matches payload sha256")
	t.eq(BackupCodec.payload_checksum(env.payload), BackupCodec.canonical_json(env.payload).sha256_text(), "checksum = sha256 canonical json")
	t.eq(BackupCodec.canonical_json({"b": 1, "a": [2, {"d": 3, "c": 4}]}), "{\"a\":[2,{\"c\":4,\"d\":3}],\"b\":1}", "canonical json sorts keys recursively, keeps arrays")
	t.eq(BackupCodec.canonical_json({"x": 2.0, "y": 1.5}), "{\"x\":2,\"y\":1.5}", "canonical json normalizes whole numbers")
	t.eq(env.payload.state.active_session, null, "payload active_session null")
	t.eq(env.payload.state.active_rest, null, "payload active_rest null")
	t.eq(int(env.metadata.sessionsCount), 3, "metadata sessionsCount 3")
	t.eq(int(env.metadata.completedSessions), 2, "metadata completedSessions 2")
	t.eq(int(env.metadata.cancelledSessions), 1, "metadata cancelledSessions 1")
	t.eq(int(env.metadata.treesCount), 3, "metadata treesCount 3")
	t.eq(int(env.metadata.categoriesCount), 1, "metadata categoriesCount 1")
	t.eq(int(env.metadata.rewardRemainderMs), 0, "metadata remainder 0")
	t.eq(env.metadata.rewardPolicyVersion, "R01@1", "metadata rewardPolicyVersion")
	t.eq(int(env.metadata.generatorVersion), 2, "metadata generatorVersion 2")
	t.eq(env.metadata.wildlifeVersion, "W01@1", "metadata wildlifeVersion")
	t.eq(env.metadata.hasWildlife, true, "metadata hasWildlife true")
	t.eq(exp.summary.sessionsCount, 3, "export summary sessionsCount")
	t.eq(BackupCodec.suggested_filename(NOW), "living-forest-backup-20231114-223000.json", "suggested filename format")

	var parsed: Dictionary = _parse_ok(text)
	t.check(parsed.ok, "parse_and_validate accepts export (%s)" % str(parsed.get("error", "")))
	t.eq(parsed.summary.sessionsCount, 3, "parse summary")
	t.eq(parsed.summary.appVersion, "0.1.0", "parse summary appVersion")
	t.eq(parsed.state.active_session, null, "parsed state active_session null")
	t.eq(parsed.state.active_rest, null, "parsed state active_rest null")
	t.eq(parsed.warnings, [], "no warnings")

	t.begin("backup/D02 import into clean repo, equality, repeat idempotency")
	var src_state: Dictionary = repo.get_state()
	var path2: String = _state_file(t, "d02_dst")
	var repo2: ForestRepository = _new_repo(path2)
	var bc2 := BackupController.new(repo2, null, func(): return NOW)
	var prep: Dictionary = bc2.prepare_import(text)
	t.check(prep.ok, "prepare_import ok (%s)" % str(prep.get("error", "")))
	t.eq(prep.summary.treesCount, 3, "preview summary trees 3")
	t.eq(FileAccess.file_exists(path2), false, "prepare_import does not write state.json")
	t.eq(repo2.get_state().sessions.size(), 0, "prepare_import does not change repo")
	var token: String = str(prep.token)
	var conf: Dictionary = bc2.confirm_import(token)
	t.check(conf.ok, "confirm_import ok (%s)" % str(conf.get("error", "")))
	var dst_state: Dictionary = repo2.get_state()
	t.eq(dst_state.sessions, src_state.sessions, "D02 sessions equal")
	t.eq(dst_state.forest, src_state.forest, "D02 forest/trees/remainder equal")
	t.eq(dst_state.categories, src_state.categories, "D02 categories equal")
	t.eq(dst_state.settings, src_state.settings, "D02 settings equal")
	t.eq(dst_state.wildlife, src_state.wildlife, "D02 wildlife equal")
	t.eq(dst_state.active_session, null, "imported active_session null")
	t.eq(dst_state.active_rest, null, "imported active_rest null")
	t.eq(BackupCodec.metadata_for_state(dst_state), BackupCodec.metadata_for_state(src_state), "D02 metadata equal")
	t.check(SaveState.validate(dst_state).ok, "imported state valid for SaveState")
	# Экспорт после импорта даёт тот же payload/checksum.
	var basis := BackupController.new(repo2, null, func(): return NOW)
	var exp2: Dictionary = basis.build_export_text("0.1.0")
	t.check(exp2.ok, "re-export ok")
	var parsed2: Dictionary = _parse_ok(exp2.text)
	t.eq(parsed2.envelope.payload, env.payload, "D02 round-trip payload byte-equal")
	t.eq(parsed2.envelope.checksum.value, env.checksum.value, "D02 checksum equal after round-trip")
	# Повторный импорт того же файла: состояние не меняется, дублей нет.
	var prep_again: Dictionary = basis.prepare_import(text)
	t.check(prep_again.ok, "repeat prepare ok")
	var conf_again: Dictionary = basis.confirm_import(str(prep_again.token))
	t.check(conf_again.ok, "repeat confirm ok")
	t.eq(repo2.get_state(), dst_state, "D02 repeat import idempotent (same state, no duplicates)")
	t.eq(repo2.get_sessions().size(), 3, "D02 still 3 sessions after repeat")
	t.eq(repo2.get_tree_count(), 3, "D02 still 3 trees after repeat")

	t.begin("backup/D02 snapshot pre_import, rotation <=3, active stripped")
	var dir2: String = path2.get_base_dir()
	var snaps := _snapshots(dir2)
	t.eq(snaps.size(), 1, "one pre_import snapshot after first import")
	var snap_store := SaveStore.new(dir2 + "/" + str(snaps[0]))
	var snap_loaded: Dictionary = snap_store.load_state()
	t.check(snap_loaded.ok, "snapshot is valid SaveStore file")
	t.eq(snap_loaded.state.sessions.size(), 3, "snapshot holds previous state before repeat import")
	t.eq(snap_loaded.state.sessions, dst_state.sessions, "snapshot state equals previous current state")
	# Ещё 3 импорта с разными метками времени → ротация до 3.
	var now_ref := [NOW + 1000]
	var bc3 := BackupController.new(repo2, null, func(): return int(now_ref[0]))
	for i in range(3):
		now_ref[0] = int(now_ref[0]) + 1000
		var p3: Dictionary = bc3.prepare_import(text)
		t.check(p3.ok, "snapshot cycle prepare %d ok" % i)
		var c3: Dictionary = bc3.confirm_import(str(p3.token))
		t.check(c3.ok, "snapshot cycle confirm %d ok" % i)
		snaps = _snapshots(dir2)
		t.check(snaps.size() <= 3, "snapshots rotated <=3 after %d imports" % (i + 2))
	t.eq(snaps.size(), 3, "exactly 3 snapshots kept")
	t.check(FileAccess.file_exists(path2), "working state.json intact")

	# Экспорт во время отдыха: отдых не блокирует и не попадает в копию.
	var clock := FakeClock.new()
	clock.wall_ms = NOW
	var repo_src2: ForestRepository = _new_repo(_state_file(t, "d02_rest_src"))
	var fc_src := FocusController.new(clock, repo_src2, null)
	fc_src.start_focus("pine", 25 * MIN)
	clock.advance(25 * MIN)
	fc_src.reconcile()
	var rest_res: Dictionary = fc_src.start_rest(5 * MIN)
	t.check(rest_res.ok, "rest started for export test")
	var bc_rest := BackupController.new(repo_src2, fc_src, func(): return clock.wall_ms)
	t.check(bc_rest.can_export().ok, "export allowed during rest")
	var exp_rest: Dictionary = bc_rest.build_export_text("0.1.0")
	t.check(exp_rest.ok, "export during rest ok")
	var parsed_rest: Dictionary = _parse_ok(exp_rest.text)
	t.check(parsed_rest.ok, "rest export parses")
	t.eq(parsed_rest.state.active_rest, null, "rest excluded from payload")
	t.eq(parsed_rest.state.active_session, null, "active session null in payload")
	# Импорт во время отдыха допустим и сбрасывает отдых.
	var repo_rest_dst: ForestRepository = _new_repo(_state_file(t, "d02_rest_dst"))
	var clock_dst := FakeClock.new()
	clock_dst.wall_ms = NOW
	var fc_dst := FocusController.new(clock_dst, repo_rest_dst, null)
	fc_dst.start_focus("pine", 25 * MIN)
	clock_dst.advance(25 * MIN)
	fc_dst.reconcile()
	t.check(fc_dst.start_rest(5 * MIN).ok, "dst rest started")
	var bc_rd := BackupController.new(repo_rest_dst, fc_dst, func(): return clock_dst.wall_ms)
	var p_rd: Dictionary = bc_rd.prepare_import(exp_rest.text)
	t.check(p_rd.ok, "import prepared during rest")
	var c_rd: Dictionary = bc_rd.confirm_import(str(p_rd.token))
	t.check(c_rd.ok, "import during rest ok")
	t.eq(fc_dst.get_state_name(), "idle", "focus controller reset to idle after import")
	t.eq(fc_dst.get_snapshot().active_rest, null, "rest reset after import")
	t.eq(repo_rest_dst.get_sessions().size(), 1, "imported session present")
	t.eq(repo_rest_dst.get_tree_count(), 1, "imported tree present")
	fc_src.free()
	fc_dst.free()
	t.remove_dir_recursive(_dir(t, "d02_src"))
	t.remove_dir_recursive(_dir(t, "d02_dst"))
	t.remove_dir_recursive(_dir(t, "d02_rest_src"))
	t.remove_dir_recursive(_dir(t, "d02_rest_dst"))


static func _snapshots(dir: String) -> Array:
	var result: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return result
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not d.current_is_dir() and entry.begins_with("pre_import_") and entry.ends_with(".json"):
			result.append(entry)
		entry = d.get_next()
	d.list_dir_end()
	result.sort()
	return result


static func run_d03_codec(t) -> void:
	t.begin("D03 bad files: JSON, format, versions, checksum, metadata, fields, limits")
	var path: String = _state_file(t, "d03_base")
	var repo: ForestRepository = _new_repo(path)
	_seed_repo(repo)
	var base_text: String = BackupController.new(repo, null, func(): return NOW).build_export_text("0.1.0").text
	var base_parsed: Dictionary = _parse_ok(base_text)
	t.check(base_parsed.ok, "base backup valid")
	var base_env: Dictionary = base_parsed.envelope
	var base_state: Dictionary = base_parsed.state.duplicate(true)

	# JSON/size.
	_expect_text_error(t, "", "invalid_json", "empty file")
	_expect_text_error(t, "   ", "invalid_json", "whitespace file")
	_expect_text_error(t, base_text.substr(0, base_text.length() / 2), "invalid_json", "truncated JSON")
	_expect_text_error(t, "not json at all", "invalid_json", "non-JSON")
	_expect_text_error(t, base_text + " trailing", "invalid_json", "trailing garbage")
	_expect_text_error(t, "{\"a\":1,\"a\":2}", "invalid_json", "duplicate top-level key")
	_expect_text_error(t, "{\"a\":NaN}", "invalid_json", "NaN literal")
	_expect_text_error(t, "{\"a\":Infinity}", "invalid_json", "Infinity literal")
	_expect_text_error(t, "{} {}" , "invalid_json", "two JSON objects")
	var deep_text: String = "{\"a\":" + "[".repeat(17) + "]".repeat(17) + "}"
	_expect_text_error(t, deep_text, "limit_exceeded", "JSON depth > 16")
	t.eq(BackupCodec.MAX_BACKUP_BYTES, 33_554_432, "MAX_BACKUP_BYTES 32 MiB")
	var too_big: Dictionary = BackupCodec.parse_and_validate(base_text, NOW, {"max_backup_bytes": 100})
	t.eq(too_big.error, "file_too_large", "file_too_large by limit")
	# format/schemaVersion.
	var env_bad: Dictionary = base_env.duplicate(true)
	env_bad.format = "other-backup"
	_expect_text_error(t, BackupCodec.serialize(env_bad), "unsupported_format", "wrong format")
	env_bad = base_env.duplicate(true)
	env_bad.schemaVersion = 2
	_expect_text_error(t, BackupCodec.serialize(env_bad), "unsupported_format", "schemaVersion 2")
	env_bad = base_env.duplicate(true)
	env_bad.schemaVersion = 0
	_expect_text_error(t, BackupCodec.serialize(env_bad), "unsupported_version", "schemaVersion 0")
	env_bad = base_env.duplicate(true)
	env_bad.schemaVersion = "1"
	_expect_text_error(t, BackupCodec.serialize(env_bad), "invalid_schema", "schemaVersion string")
	env_bad = base_env.duplicate(true)
	env_bad.payload.schema_version = 2
	_expect_text_error(t, BackupCodec.serialize(env_bad), "unsupported_version", "payload schema_version 2")
	env_bad = base_env.duplicate(true)
	env_bad.extra_top = 1
	_expect_text_error(t, BackupCodec.serialize(env_bad), "unknown_field", "unknown envelope field")
	env_bad = base_env.duplicate(true)
	env_bad.erase("payload")
	_expect_text_error(t, BackupCodec.serialize(env_bad), "invalid_schema", "missing payload")
	env_bad = base_env.duplicate(true)
	env_bad.checksum.algorithm = "md5"
	_expect_text_error(t, BackupCodec.serialize(env_bad), "invalid_schema", "unsupported checksum algorithm")
	env_bad = base_env.duplicate(true)
	env_bad.checksum.extra = 1
	_expect_text_error(t, BackupCodec.serialize(env_bad), "unknown_field", "unknown checksum field")
	env_bad = base_env.duplicate(true)
	env_bad.metadata.sessionsCount = 999
	_expect_text_error(t, BackupCodec.serialize(env_bad), "metadata_mismatch", "metadata tampered")
	env_bad = base_env.duplicate(true)
	env_bad.metadata.extra = 1
	_expect_text_error(t, BackupCodec.serialize(env_bad), "unknown_field", "unknown metadata field")
	env_bad = base_env.duplicate(true)
	env_bad.metadata.sessionsCount = 999
	env_bad.checksum.value = "0".repeat(64)
	_expect_text_error(t, BackupCodec.serialize(env_bad), "checksum_mismatch", "checksum tampered")
	env_bad = base_env.duplicate(true)
	# Подмена payload без обновления checksum → checksum_mismatch (состояние остаётся валидным).
	env_bad.payload.state.settings.notifications_enabled = true
	_expect_text_error(t, BackupCodec.serialize(env_bad), "checksum_mismatch", "payload tampered without checksum")

	# Metadata mismatch когда payload/checksum консистентны, но metadata старая.
	env_bad = base_env.duplicate(true)
	var st_tmp: Dictionary = base_state.duplicate(true)
	st_tmp.forest.reward_remainder_ms = 300_000
	var env_tmp: Dictionary = BackupCodec.build_envelope(st_tmp, NOW, "0.1.0")
	env_tmp.metadata = base_env.metadata.duplicate(true)
	_expect_text_error(t, BackupCodec.serialize(env_tmp), "metadata_mismatch", "stale metadata with valid payload/checksum")

	# Лимиты структуры.
	var limit_cases := [
		[{"max_sessions": 1}, "limit_exceeded", "max_sessions"],
		[{"max_trees": 2}, "limit_exceeded", "max_trees"],
		[{"max_categories": 1}, "limit_exceeded", "max_categories"],
		[{"max_agents_total": 1}, "limit_exceeded", "max_agents_total"],
	]
	# Категорий в базе 1: добавим вторую для проверки лимита категорий.
	var st_more_cats: Dictionary = base_state.duplicate(true)
	st_more_cats.categories.append({"id": "cat:2", "name": "Вторая", "color": "#112233", "archived": false})
	var text_more_cats: String = _envelope_from_state(st_more_cats)
	_expect_limits_error(t, text_more_cats, {"max_categories": 1}, "limit_exceeded", "max_categories")
	var st_more_agents: Dictionary = base_state.duplicate(true)
	var a2: Dictionary = st_more_agents.wildlife.species.rabbit.agents[0].duplicate(true)
	a2.id = 2
	st_more_agents.wildlife.species.rabbit.agents.append(a2)
	st_more_agents.wildlife.species.rabbit.population = 2
	st_more_agents.wildlife.next_agent_id = 3
	var text_more_agents: String = _envelope_from_state(st_more_agents)
	_expect_limits_error(t, text_more_agents, {"max_agents_total": 1}, "limit_exceeded", "max_agents_total")
	_expect_limits_error(t, base_text, {"max_sessions": 1}, "limit_exceeded", "max_sessions")
	_expect_limits_error(t, base_text, {"max_trees": 1}, "limit_exceeded", "max_trees")
	# Лимит длины строки через appVersion > max_string_length.
	env_bad = base_env.duplicate(true)
	env_bad.appVersion = "v".repeat(80)
	var limits_short: Dictionary = BackupCodec.LIMITS.duplicate(true)
	limits_short["max_string_length"] = 2
	var res_short: Dictionary = BackupCodec.parse_and_validate(BackupCodec.serialize(env_bad), NOW, limits_short)
	t.eq(res_short.error, "limit_exceeded", "max_string_length limit")

	# unknown_field в state и вложенных объектах.
	_expect_state_error(t, base_state, func(st): st["extra_state"] = 1, "unknown_field", "unknown state field")
	_expect_state_error(t, base_state, func(st): st.extra_forest = 1, "unknown_field", "unknown forest field")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["extra"] = 1, "unknown_field", "unknown session field")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["extra"] = 1, "unknown_field", "unknown tree field")
	_expect_state_error(t, base_state, func(st): st.categories[0]["extra"] = 1, "unknown_field", "unknown category field")
	_expect_state_error(t, base_state, func(st): st.settings["extra"] = 1, "unknown_field", "unknown settings field")
	_expect_state_error(t, base_state, func(st): st.wildlife.species.rabbit.agents[0]["extra"] = 1, "unknown_field", "unknown agent field")
	_expect_state_error(t, base_state, func(st): st.wildlife.extra = 1, "unknown_field", "unknown wildlife field")

	# invalid_schema: отсутствующие поля/типы/bounds/remainder/active.
	_expect_state_error(t, base_state, func(st): st.erase("forest"), "invalid_schema", "missing forest")
	_expect_state_error(t, base_state, func(st): st["active_session"] = {"id": "x"}, "active_session", "payload active_session non-null")
	_expect_state_error(t, base_state, func(st): st["active_rest"] = {"planned_ms": 1}, "invalid_schema", "payload active_rest non-null")
	_expect_state_error(t, base_state, func(st): st.forest["reward_remainder_ms"] = -1, "invalid_schema", "negative remainder")
	_expect_state_error(t, base_state, func(st): st.forest["reward_remainder_ms"] = RewardPolicy.UNIT_MS, "invalid_schema", "remainder >= unit")
	_expect_state_error(t, base_state, func(st): st.forest["bounds"] = ForestConfig.bounds_for_ring(2), "invalid_schema", "bounds not matching ring rule")
	_expect_state_error(t, base_state, func(st): st.forest["generator_version"] = 1, "unsupported_version", "generator_version 1")
	_expect_state_error(t, base_state, func(st): st.forest["generator_version"] = 3, "unsupported_version", "generator_version 3")
	_expect_state_error(t, base_state, func(st): st["reward_policy_version"] = "R99@9", "unsupported_version", "reward policy version")

	# invalid_session.
	_expect_state_error(t, base_state, func(st): st.sessions[1]["id"] = st.sessions[0]["id"], "invalid_session", "duplicate session id")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["planned_ms"] = 0, "invalid_session", "session planned 0")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["planned_ms"] = LFValidation.MAX_DURATION_MS + 1, "invalid_session", "session planned too large")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["deadline_utc_ms"] = int(st.sessions[0]["start_utc_ms"]) + 1, "invalid_session", "session deadline mismatch")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["end_utc_ms"] = int(st.sessions[0]["end_utc_ms"]) + 1, "invalid_session", "completed end != deadline")
	_expect_state_error(t, base_state, func(st): st.sessions[1]["status"] = "focusing", "invalid_session", "non-terminal session")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["species"] = "cactus", "invalid_session", "invalid session species")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["start_utc_ms"] = 915_148_800_000, "invalid_session", "session time before 2000")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["end_utc_ms"] = 4_102_444_800_001, "invalid_session", "session time after 2100")
	_expect_state_error(t, base_state, func(st): st.sessions[2]["reward_count"] = 1, "invalid_session", "cancelled reward_count > 0")
	_expect_state_error(t, base_state, func(st): st.sessions[2]["cancel_reason"] = "boom", "invalid_session", "invalid cancel_reason")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["successful_ms"] = 1, "invalid_session", "wrong derived successful_ms")
	_expect_state_error(t, base_state, func(st): st.sessions[0]["reward_count"] = 99, "invalid_session", "reward_count != reward_ids size")
	_expect_state_error(t, base_state, func(st): st.sessions[0].erase("category_id"), "invalid_session", "missing session field")

	# invalid_tree.
	_expect_state_error(t, base_state, func(st): st.forest.trees[1]["id"] = st.forest.trees[0]["id"], "invalid_tree", "duplicate tree id")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["reward_session_id"] = "ghost", "invalid_tree", "orphan tree")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["reward_session_id"] = "s3", "invalid_tree", "tree references cancelled session")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["ordinal"] = 99, "invalid_tree", "tree ordinal out of range")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["id"] = "bad-id", "invalid_tree", "tree id format")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["x"] = 99.0, "invalid_tree", "tree outside bounds")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["species"] = "cactus", "invalid_tree", "invalid tree species")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["planted_utc_ms"] = 915_148_800_000, "invalid_tree", "tree planted before 2000")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["growth_floor"] = -1, "invalid_tree", "negative growth_floor")
	_expect_state_error(t, base_state, func(st): st.forest.trees[0]["growth_floor"] = 999_999_999_999, "invalid_tree", "growth_floor too large")
	_expect_state_error(t, base_state, func(st): st.forest.trees.erase(st.forest.trees[0]), "invalid_tree", "missing tree for reward")
	_expect_state_error(t, base_state, func(st): st.sessions[0].reward_ids[0] = "tree:s1:9", "invalid_tree", "reward id mismatch")

	# invalid_category.
	_expect_state_error(t, base_state, func(st): st.categories[0]["id"] = "bad id!", "invalid_category", "bad category id")
	_expect_state_error(t, base_state, func(st): st.categories[0]["name"] = "", "invalid_category", "empty category name")
	_expect_state_error(t, base_state, func(st): st.categories[0]["name"] = "x".repeat(41), "invalid_category", "long category name")
	_expect_state_error(t, base_state, func(st): st.categories[0]["color"] = "red", "invalid_category", "bad category color")
	_expect_state_error(t, base_state, func(st): st.categories[0]["archived"] = "yes", "invalid_category", "non-bool archived")
	_expect_state_error(t, base_state, func(st): st.categories.append(st.categories[0].duplicate(true)), "invalid_category", "duplicate category id")

	# invalid_settings.
	_expect_state_error(t, base_state, func(st): st.settings["focus_duration_ms"] = 0, "invalid_settings", "settings duration 0")
	_expect_state_error(t, base_state, func(st): st.settings["rest_duration_ms"] = 86_400_001, "invalid_settings", "settings rest too big")
	_expect_state_error(t, base_state, func(st): st.settings["selected_species"] = "cactus", "invalid_settings", "settings species invalid")
	_expect_state_error(t, base_state, func(st): st.settings["notifications_enabled"] = 1, "invalid_settings", "settings notifications non-bool")
	_expect_state_error(t, base_state, func(st): st.settings["daily_goal_minutes"] = 1441, "invalid_settings", "settings goal > 1440")
	_expect_state_error(t, base_state, func(st): st.settings["performance_profile"] = "battery", "invalid_settings", "settings profile invalid")
	_expect_state_error(t, base_state, func(st): st.settings["selected_category_id"] = "ghost", "invalid_settings", "settings unknown category")
	_expect_state_error(t, base_state, func(st): st.settings.erase("selected_species"), "invalid_settings", "settings missing field")

	# invalid_wildlife.
	_expect_state_error(t, base_state, func(st): st.wildlife.species.rabbit.agents[0]["state"] = "dead", "invalid_wildlife", "wildlife dead state")
	_expect_state_error(t, base_state, func(st): st.wildlife.species.rabbit.agents[0]["state"] = "chase", "invalid_wildlife", "wildlife disallowed state for rabbit")
	_expect_state_error(t, base_state, func(st): st.wildlife.species.rabbit.agents[0]["x"] = 999.0, "invalid_wildlife", "wildlife agent outside bounds")
	_expect_state_error(t, base_state, func(st): st.wildlife.species.rabbit.population = 5, "invalid_wildlife", "wildlife population mismatch")
	_expect_state_error(t, base_state, func(st): st.wildlife.species.rabbit.agents[0]["cooldown_until_ms"] = -5, "invalid_wildlife", "wildlife negative timer")
	_expect_state_error(t, base_state, func(st): st.wildlife.species.rabbit.agents[0]["id"] = 9, "invalid_wildlife", "wildlife next_agent_id too small")
	_expect_state_error(t, base_state, func(st): st.wildlife["version"] = "W99@9", "unsupported_version", "wildlife unsupported version")
	_expect_state_error(t, base_state, func(st): st.wildlife.species["dragon"] = {"population": 0, "agents": []}, "invalid_wildlife", "wildlife unknown species")
	_expect_state_error(t, base_state, _mutate_over_profile, "invalid_wildlife", "wildlife over profile limit")

	# Проверка, что базовое состояние не мутировалось тестами.
	var check_base: Dictionary = _parse_ok(base_text)
	t.check(check_base.ok, "base backup still valid after negative tests")
	t.remove_dir_recursive(_dir(t, "d03_base"))


static func _mutate_over_profile(st: Dictionary) -> void:
	st.settings["performance_profile"] = "saver"
	var ag: Dictionary = st.wildlife.species.rabbit.agents[0]
	for i in range(1, 11):
		var c: Dictionary = ag.duplicate(true)
		c["id"] = i + 1
		st.wildlife.species.rabbit.agents.append(c)
	st.wildlife.species.rabbit.population = 11
	st.wildlife.next_agent_id = 20


static func _expect_text_error(t, text: String, expected: String, label: String) -> void:
	var res: Dictionary = _parse_ok(text)
	t.check(not bool(res.ok), "%s rejected (expected %s)" % [label, expected])
	t.eq(str(res.get("error", "")), expected, "%s error code" % label)


static func _expect_limits_error(t, text: String, limits: Dictionary, expected: String, label: String) -> void:
	var res: Dictionary = BackupCodec.parse_and_validate(text, NOW, limits)
	t.check(not bool(res.ok), "%s rejected (expected %s)" % [label, expected])
	t.eq(str(res.get("error", "")), expected, "%s error code" % label)


static func run_d03_controller(t) -> void:
	t.begin("D03 active session refusal, prepare/cancel, persist failure, snapshot")
	var src_path: String = _state_file(t, "d03_src")
	var repo_src: ForestRepository = _new_repo(src_path)
	_seed_repo(repo_src)
	var src_text: String = BackupController.new(repo_src, null, func(): return NOW).build_export_text("0.1.0").text
	var path: String = _state_file(t, "d03_dst")
	var store := FailingStore.new(path)
	var repo: ForestRepository = _new_repo(path, store)
	var clock := FakeClock.new()
	clock.wall_ms = NOW
	var fc := FocusController.new(clock, repo, null)
	var bc := BackupController.new(repo, fc, func(): return clock.wall_ms)

	# active exporting/importing refused before/after file selection.
	t.check(fc.start_focus("pine", 25 * MIN).ok, "start focus for active refusal")
	var active_bytes: String = FileAccess.get_file_as_string(path)
	var active_state: Dictionary = repo.get_state()
	t.eq(bc.can_export().error, "active_session", "can_export false while focusing")
	t.eq(bc.can_import().error, "active_session", "can_import false while focusing")
	t.eq(bc.build_export_text("0.1.0").error, "active_session", "build_export_text refused while focusing")
	t.eq(bc.prepare_import(src_text).error, "active_session", "prepare_import refused while focusing")
	t.eq(bc.get_last_import_error(), "active_session", "last_import_error active_session")
	t.eq(FileAccess.get_file_as_string(path), active_bytes, "refused operations do not change state.json")
	t.eq(repo.get_state(), active_state, "refused operations do not change repo state")
	# cancel focus -> allowed; prepare -> confirm refused if focusing started after prepare.
	fc.cancel_focus()
	t.check(bc.can_import().ok, "can_import after cancel")
	var bytes_before_prepare: String = FileAccess.get_file_as_string(path)
	var sessions_before_import: int = repo.get_sessions().size()
	var prep: Dictionary = bc.prepare_import(src_text)
	t.check(prep.ok, "prepare import ok after cancel")
	var token: String = str(prep.token)
	t.eq(FileAccess.get_file_as_string(path), bytes_before_prepare, "prepare does not modify state.json")
	# cancel pending
	bc.cancel_import(token)
	t.check(not bc.confirm_import(token).ok, "confirm after cancel_import fails")
	t.eq(bc.get_last_import_error(), "invalid_token", "unknown token error")
	t.eq(FileAccess.get_file_as_string(path), bytes_before_prepare, "cancel import leaves state.json unchanged")
	# start focusing after prepare -> confirm refused active_session and token consumed.
	var prep2: Dictionary = bc.prepare_import(src_text)
	t.check(prep2.ok, "prepare 2 ok")
	t.check(fc.start_focus("oak", 25 * MIN).ok, "start focus between prepare and confirm")
	var focus_bytes: String = FileAccess.get_file_as_string(path)
	var conf_active: Dictionary = bc.confirm_import(str(prep2.token))
	t.check(not conf_active.ok, "confirm refused while focusing")
	t.eq(conf_active.error, "active_session", "active_session code on confirm")
	t.eq(repo.get_sessions().size(), sessions_before_import, "history unchanged after refused confirm")
	t.eq(FileAccess.get_file_as_string(path), focus_bytes, "state.json unchanged after refused confirm")
	fc.cancel_focus()
	t.eq(bc.confirm_import(str(prep2.token)).error, "invalid_token", "token consumed after confirm attempt")

	# write failure injection: final save fails -> persist_failed, old state intact, token consumed.
	# First import a valid base state to have something to protect.
	var prep0: Dictionary = bc.prepare_import(src_text)
	t.check(bc.confirm_import(str(prep0.token)).ok, "initial import ok")
	var before_state: Dictionary = repo.get_state()
	var before_text: String = FileAccess.get_file_as_string(path)
	var prep3: Dictionary = bc.prepare_import(src_text)
	t.check(prep3.ok, "prepare for failure test")
	# Модифицируем файл источника? Импортируем тот же файл, но с инъекцией сбоя записи.
	var other_text: String = _make_other_backup(repo_src)
	t.eq(bc.prepare_import(other_text).ok, true, "prepare other backup evicts previous pending")
	# Предыдущий токен вытеснен новым prepare.
	t.check(not bc.confirm_import(str(prep3.token)).ok, "old token evicted by new prepare")
	var prep4: Dictionary = bc.prepare_import(other_text)
	t.check(prep4.ok, "prepare other backup ok")
	store.fail = true
	var conf_fail: Dictionary = bc.confirm_import(str(prep4.token))
	t.check(not conf_fail.ok, "confirm fails when save_state fails")
	t.eq(conf_fail.error, "persist_failed", "persist_failed code")
	store.fail = false
	t.eq(FileAccess.get_file_as_string(path), before_text, "state.json bytes unchanged after failed import")
	t.eq(repo.get_state(), before_state, "repository memory unchanged after failed import")
	var disk_after_fail: ForestRepository = _new_repo(path)
	t.eq(disk_after_fail.get_state(), before_state, "disk still loads previous valid state")
	t.check(SaveState.validate(disk_after_fail.get_state()).ok, "disk state valid after failure")
	# Повторная попытка после устранения причины проходит.
	var prep5: Dictionary = bc.prepare_import(other_text)
	t.check(prep5.ok, "prepare after failure ok")
	var conf_ok: Dictionary = bc.confirm_import(str(prep5.token))
	t.check(conf_ok.ok, "confirm after failure ok")
	t.check(repo.get_state() != before_state, "state replaced by imported backup")
	t.check(SaveState.validate(repo.get_state()).ok, "imported state valid")
	# snapshot pre_import сохранён и содержит прежнее состояние.
	var snaps: Array = _snapshots(path.get_base_dir())
	t.check(snaps.size() >= 1, "pre_import snapshot exists")
	var snap_state: Dictionary = SaveStore.new(path.get_base_dir() + "/" + str(snaps[snaps.size() - 1])).load_state().state
	t.eq(SaveState.validate(snap_state).ok, true, "snapshot valid")
	t.eq(snap_state.sessions, before_state.sessions, "latest snapshot equals previous current state")
	fc.free()
	t.remove_dir_recursive(_dir(t, "d03_src"))
	t.remove_dir_recursive(_dir(t, "d03_dst"))


static func _make_other_backup(repo_src: ForestRepository) -> String:
	# Копия base backup с изменённым goal (payload/checksum/metadata консистентны).
	var state: Dictionary = repo_src.get_state().duplicate(true)
	state.settings.daily_goal_minutes = 45
	return BackupCodec.serialize(BackupCodec.build_envelope(state, NOW, "0.1.0"))


static func run_bridge_and_profile(t) -> void:
	t.begin("SAF bridge fallback and export/import via bridge")
	var path: String = _state_file(t, "bridge_dst")
	var repo: ForestRepository = _new_repo(path)
	var clock := FakeClock.new()
	clock.wall_ms = NOW
	var fc := FocusController.new(clock, repo, null)
	var bc := BackupController.new(repo, fc, func(): return NOW)
	# no bridge -> unavailable
	t.eq(bc.export_via_bridge().error, "unavailable", "export without bridge unavailable")
	t.eq(bc.import_via_bridge().error, "unavailable", "import without bridge unavailable")
	var fake := FakeBackupBridge.new()
	# export via bridge ok
	var exp_res: Dictionary = bc.export_via_bridge(fake, "0.1.0")
	t.check(exp_res.ok, "export via bridge ok")
	t.eq(fake.export_calls.size(), 1, "bridge export called once")
	t.check(str(fake.export_calls[0].name).begins_with("living-forest-backup-"), "suggested export name")
	t.eq(fake.export_calls[0].mime, "application/json", "export MIME json")
	var exported_content: String = str(fake.export_calls[0].content)
	t.check(exported_content.begins_with("{"), "bridge receives backup content")
	# import cancelled -> no changes
	fake.import_result = {"ok": false, "error": "cancelled"}
	var imp_cancel: Dictionary = bc.import_via_bridge(fake)
	t.eq(imp_cancel.ok, false, "bridge import cancelled")
	t.eq(imp_cancel.error, "cancelled", "cancelled error code")
	t.eq(FileAccess.file_exists(path), false, "cancelled import writes nothing")
	# import invalid content via bridge -> parse error propagated
	fake.import_result = {"ok": true, "content": "not json"}
	var imp_bad: Dictionary = bc.import_via_bridge(fake)
	t.eq(imp_bad.error, "invalid_json", "bridge import invalid json propagated")
	# import valid content via bridge -> token + confirm
	fake.import_result = {"ok": true, "content": exported_content}
	var imp_ok: Dictionary = bc.import_via_bridge(fake)
	t.check(imp_ok.ok, "bridge import prepared ok (%s)" % str(imp_ok.get("error", "")))
	t.check(str(imp_ok.token) != "", "bridge import returns token")
	t.check(bc.confirm_import(str(imp_ok.token)).ok, "bridge import confirm ok")
	t.check(SaveState.validate(repo.get_state()).ok, "state valid after bridge import")
	# bridge missing SAF methods -> unavailable
	var dummy := RefCounted.new()
	t.eq(bc.export_via_bridge(dummy).error, "unavailable", "bridge without methods unavailable")
	t.eq(bc.import_via_bridge(dummy).error, "unavailable", "import bridge without methods unavailable")
	# oversized bridge content
	fake.import_result = {"ok": true, "content": "x".repeat(BackupCodec.MAX_BACKUP_BYTES + 1)}
	var imp_big: Dictionary = bc.import_via_bridge(fake)
	t.eq(imp_big.error, "file_too_large", "bridge import file_too_large")
	fc.free()
	t.remove_dir_recursive(_dir(t, "bridge_dst"))

	t.begin("PerformanceProfile budgets and profiles")
	var names: Array = PerformanceProfile.profile_names()
	t.eq(names, ["saver", "balanced", "high"], "profile order")
	t.eq(PerformanceProfile.is_valid("saver"), true, "saver valid")
	t.eq(PerformanceProfile.is_valid("turbo"), false, "turbo invalid")
	t.eq(PerformanceProfile.get_profile("balanced").id, "balanced", "profile id")
	t.eq(PerformanceProfile.get_profile("unknown").id, "balanced", "unknown profile falls back balanced")
	for id in names:
		var p: Dictionary = PerformanceProfile.get_profile(id)
		t.check(p.has("label") and p.has("description") and p.has("max_active_agents"), "profile %s has UI fields" % id)
		t.eq(int(p.max_active_agents), int(WildlifeConfig.get_profile(id).max_active_agents), "profile %s matches wildlife cap" % id)
		t.eq(int(p.sim_tick_ms), int(WildlifeConfig.get_profile(id).sim_tick_ms), "profile %s tick matches" % id)
		t.eq(int(p.max_offline_steps), int(WildlifeConfig.get_profile(id).max_offline_steps), "profile %s offline steps matches" % id)
	t.eq(PerformanceProfile.all_profiles().size(), 3, "all_profiles 3")
	var budgets: Dictionary = PerformanceProfile.budgets()
	t.eq(budgets.target_fps, 30.0, "budget target fps 30")
	t.eq(budgets.p95_frame_ms, 33.0, "budget p95 frame 33ms")
	t.eq(budgets.forest_draw_calls_max, 35, "forest draw calls budget")
	t.eq(budgets.wildlife_draw_calls_max, 160, "wildlife draw calls budget")
	t.eq(budgets.offline_reconcile_ms_max, 500, "offline reconcile budget")
	# PerformanceProfile не мутирует источник.
	var p_copy: Dictionary = PerformanceProfile.get_profile("saver")
	p_copy.max_active_agents = 999
	t.eq(int(PerformanceProfile.get_profile("saver").max_active_agents), 10, "profile copy isolated")


static func run_d04(t) -> void:
	t.begin("D04 failure between completion and trees: no partial commit, idempotent retry")
	var path: String = _state_file(t, "d04_commit")
	var store := FailingStore.new(path)
	var repo: ForestRepository = _new_repo(path, store)
	var before_forest: Dictionary = repo.get_forest().duplicate(true)
	repo.begin_session({
		"id": "s_d04", "planned_ms": 25 * MIN, "start_utc_ms": BASE_UTC,
		"deadline_utc_ms": BASE_UTC + 25 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "pine", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 1000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	})
	store.fail = true
	var failed: Dictionary = repo.commit_completed("s_d04", BASE_UTC + 25 * MIN)
	t.check(not failed.ok, "D04 commit fails on write error")
	t.eq(failed.error, "persist_failed", "D04 persist_failed")
	t.eq(repo.get_tree_count(), 0, "D04 no tree in memory")
	t.eq(repo.get_forest().bounds, before_forest.bounds, "D04 bounds unchanged")
	t.eq(repo.get_active_session().id, "s_d04", "D04 session still focusing")
	t.eq(repo.get_session("s_d04").status, "focusing", "D04 session not in terminal history")
	var disk_mid: Dictionary = SaveStore.new(path).load_state()
	t.eq(int(disk_mid.state.forest.trees.size()), 0, "D04 disk has no partial tree")
	t.eq(disk_mid.state.sessions.size(), 0, "D04 disk has no partial terminal session")
	store.fail = false
	var retry: Dictionary = repo.commit_completed("s_d04", BASE_UTC + 25 * MIN)
	t.check(retry.ok, "D04 retry succeeds")
	t.eq(retry.reward_count, 1, "D04 exactly one reward")
	t.eq(repo.get_tree_count(), 1, "D04 exactly one tree")
	t.eq(repo.get_sessions().size(), 1, "D04 one history entry")
	var dup: Dictionary = repo.commit_completed("s_d04", BASE_UTC + 26 * MIN)
	t.check(dup.ok and dup.idempotent, "D04 repeated commit idempotent")
	t.eq(repo.get_tree_count(), 1, "D04 no double tree")
	t.eq(repo.get_remainder_ms(), 0, "D04 remainder unchanged")
	# Повреждение main после коммита → backup восстановление целого коммита.
	var bad := FileAccess.open(path, FileAccess.WRITE)
	bad.store_string("{broken")
	bad.close()
	var recovered: ForestRepository = _new_repo(path)
	t.eq(recovered.load_info.source, "backup", "D04 corrupt main recovered from backup")
	# .bak — предыдущая валидная версия (старт сессии): активная сессия focusing, без частичных деревьев.
	t.eq(recovered.get_tree_count(), 0, "D04 backup has no partial tree")
	t.eq(recovered.get_active_session().id, "s_d04", "D04 backup keeps focusing session")
	t.eq(recovered.get_active_session().status, "focusing", "D04 no partial terminal status")
	var recovered_commit: Dictionary = recovered.commit_completed("s_d04", BASE_UTC + 25 * MIN)
	t.check(recovered_commit.ok, "D04 commit after recovery succeeds")
	t.eq(recovered.get_tree_count(), 1, "D04 exactly one tree after recovery commit")
	t.eq(recovered.commit_completed("s_d04", BASE_UTC + 25 * MIN).idempotent, true, "D04 recovery commit idempotent")
	t.eq(recovered.get_tree_count(), 1, "D04 still one tree")
	t.remove_dir_recursive(_dir(t, "d04_commit"))
