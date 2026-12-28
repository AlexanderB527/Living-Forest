extends RefCounted
## Приёмочные тесты этапа 007 (D01-D04, ошибки импорта, O01-манифест): backup/import, атомарность, персистентность.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const StatisticsController = preload("res://src/controllers/statistics_controller.gd")
const WildlifeController = preload("res://src/controllers/wildlife_controller.gd")
const BackupController = preload("res://src/controllers/backup_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")

const MIN := 60_000
const DAY := 86_400_000
const BASE_UTC := 1_800_000_000_000
const SEED := 10


class FailingStore extends SaveStore:
	var fail: bool = false
	var fail_snapshot: bool = false

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)

	func write_import_snapshot(state: Dictionary, tag: String) -> Dictionary:
		if fail_snapshot:
			return {"ok": false, "error": "persist_failed", "path": ""}
		return super.write_import_snapshot(state, tag)


class SpyBridge extends RefCounted:
	var export_calls: Array = []
	var import_calls: Array = []
	var export_result: Dictionary = {"ok": true}
	var import_result: Dictionary = {"ok": false, "error": "cancelled"}

	func pick_export_file(suggested_name: String, mime: String, content: String) -> Dictionary:
		export_calls.append({"name": suggested_name, "mime": mime, "size": content.length()})
		return export_result.duplicate(true)

	func pick_import_file(mime: String) -> Dictionary:
		import_calls.append(mime)
		return import_result.duplicate(true)


func run(t) -> void:
	_d01(t)
	_d02(t)
	_d03(t)
	_d04(t)
	_o01(t)


func _path(t, case_id: String) -> String:
	return t.store_dir(case_id).path_join("state.json")


func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)))


func _canonical(value: Variant) -> String:
	return JSON.stringify(_canon(value))


func _canon(value: Variant) -> Variant:
	match typeof(value):
		TYPE_DICTIONARY:
			var keys: Array = (value as Dictionary).keys()
			keys.sort_custom(func(a, b): return str(a) < str(b))
			var out := {}
			for k in keys:
				out[str(k)] = _canon((value as Dictionary)[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for item in value:
				arr.append(_canon(item))
			return arr
		TYPE_FLOAT:
			if is_finite(value) and value == floor(value) and abs(value) < 9.0e15:
				return int(value)
			return value
		_:
			return value


func _seed_state(path: String, seed_value: int) -> void:
	var st: Dictionary = SaveState.empty(seed_value)
	st["forest"] = ForestState.defaults(seed_value)
	var store := SaveStore.new(path)
	store.save_state(st)


func _build_source(t, case_id: String) -> Dictionary:
	var path: String = _path(t, case_id)
	_seed_state(path, SEED)
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	repo = fc.repository
	var stats := StatisticsController.new(repo, fc)
	var c1: Dictionary = stats.create_category("Учёба", "#4FA85A")
	var c2: Dictionary = stats.create_category("Спорт", "#8FD16B")
	t.ok(c1.get("ok", false) and c2.get("ok", false), "%s categories created" % case_id)
	var cat1: String = str(c1.category.id)
	stats.archive_category(str(c2.category.id))
	var species := ["oak", "pine", "birch", "oak", "pine"]
	var cats := [cat1, "", cat1, "", cat1]
	for i in range(5):
		var s: Dictionary = fc.start_focus(species[i], 50 * MIN, cats[i])
		if not s.get("ok", false):
			t.ok(false, "%s session %d start failed: %s" % [case_id, i, str(s.get("error", ""))])
		clock.advance(50 * MIN)
		var rec: Dictionary = fc.reconcile()
		if str(rec.get("outcome", "")) != "completed":
			t.ok(false, "%s session %d not completed: %s" % [case_id, i, str(rec.get("error", ""))])
	var s_cancel: Dictionary = fc.start_focus("pine", 25 * MIN, "")
	t.ok(s_cancel.get("ok", false), "%s cancelled session start" % case_id)
	clock.advance(17 * MIN)
	var cancel_res: Dictionary = fc.cancel_focus()
	t.eq(cancel_res.get("outcome", ""), "cancelled", "%s cancelled session outcome" % case_id)
	var upd: Dictionary = fc.update_settings({
		"selected_category_id": cat1, "selected_species": "birch", "daily_goal_minutes": 45,
		"notifications_enabled": false, "performance_profile": "saver",
		"focus_duration_ms": 1_800_000, "rest_duration_ms": 420_000, "last_preset_id": "25_5",
	})
	t.ok(upd.get("ok", false), "%s settings update ok" % case_id)
	var touch: Dictionary = repo.touch_growth(clock.wall_ms + 2 * DAY)
	t.ok(touch.get("ok", false) and bool(touch.get("changed", false)), "%s growth floor advanced" % case_id)
	var wc := WildlifeController.new(repo, clock)
	var wrec: Dictionary = wc.reconcile(clock.wall_ms)
	t.ok(wrec.get("ok", false), "%s wildlife reconcile ok" % case_id)
	wc.free()
	t.eq(repo.get_tree_count(), 10, "%s source has 10 trees" % case_id)
	t.ok(not repo.get_wildlife().is_empty(), "%s source has wildlife" % case_id)
	return {"path": path, "clock": clock, "repo": repo, "fc": fc, "stats": stats, "cat1": cat1}


func _d01(t) -> void:
	t.begin("D01", "Offline/перезапуск/совместимость: данные, категории, настройки, лес, wildlife, активная сессия")
	var src = _build_source(t, "D01")
	var clock = src.clock
	var repo: ForestRepository = src.repo
	var fc: FocusController = src.fc
	var state_before: String = _norm(repo.get_state())
	var stats_before: String = _norm(src.stats.get_statistics("month", clock.wall_ms, 0))
	var hist_before: String = _norm(repo.get_history())
	src.stats.free()
	fc.free()
	# "Убийство процесса"/перезапуск: новые объекты на том же state.json.
	var repo2 := ForestRepository.new(SaveStore.new(src.path))
	repo2.load()
	var fc2 := FocusController.new(TestClock.new(), repo2, null)
	var stats2 := StatisticsController.new(repo2, fc2)
	t.eq(_norm(repo2.get_state()), state_before, "D01 restart: full persisted state identical")
	t.eq(_norm(repo2.get_history()), hist_before, "D01 restart: history identical")
	t.eq(_norm(stats2.get_statistics("month", clock.wall_ms, 0)), stats_before, "D01 restart: statistics identical")
	t.eq(repo2.get_tree_count(), 10, "D01 restart: 10 trees")
	t.eq(repo2.get_categories().size(), 2, "D01 restart: categories preserved")
	t.eq(int(repo2.get_settings().get("daily_goal_minutes", 0)), 45, "D01 restart: settings preserved")
	t.eq(int(repo2.get_forest().trees[0].growth_floor) > 0, true, "D01 restart: growth_floor preserved")
	t.ok(not repo2.get_wildlife().is_empty(), "D01 restart: wildlife preserved")
	t.eq(fc2.get_state_name(), "idle", "D01 restart: no active session -> idle")
	# Перезагрузка/смена часов/таймзоны: данные не теряются, активной сессии нет.
	var clock_rb = TestClock.new()
	clock_rb.boot = "boot-after-reboot"
	clock_rb.mono_value = 12345
	clock_rb.wall_ms = clock.wall_ms + 3 * DAY
	clock_rb.zone = "Asia/Tokyo"
	var fc_rb := FocusController.new(clock_rb, repo2, null)
	fc_rb.reconcile()
	t.eq(fc_rb.get_state_name(), "idle", "D01 reboot/zone: still idle")
	t.eq(_norm(repo2.get_state()), state_before, "D01 reboot/zone: state unchanged")
	# Активная сессия переживает kill/reboot по контракту 002.
	var path_a: String = _path(t, "D01_active")
	_seed_state(path_a, 10)
	var clock_a = TestClock.new()
	clock_a.wall_ms = BASE_UTC
	clock_a.mono_value = 0
	var repo_a := ForestRepository.new(SaveStore.new(path_a))
	repo_a.load()
	var fc_a := FocusController.new(clock_a, repo_a, null)
	fc_a.start_focus("oak", 25 * MIN, "")
	clock_a.advance(10 * MIN)
	fc_a.free()
	var clock_a2 = TestClock.new()
	clock_a2.boot = "boot-2"
	clock_a2.mono_value = 0
	clock_a2.wall_ms = BASE_UTC + 10 * MIN
	var repo_a2 := ForestRepository.new(SaveStore.new(path_a))
	repo_a2.load()
	var fc_a2 := FocusController.new(clock_a2, repo_a2, null)
	t.eq(fc_a2.get_state_name(), "focusing", "D01 active session restored after kill")
	t.eq(int(fc_a2.get_snapshot().remaining_ms), 15 * MIN, "D01 active session remaining 15m after kill")
	fc_a2.reconcile()
	clock_a2.advance(15 * MIN)
	var rec_a: Dictionary = fc_a2.reconcile()
	t.eq(rec_a.get("outcome", ""), "completed", "D01 active session completes after restart")
	t.eq(fc_a2.get_snapshot().tree_count, 1, "D01 exactly 1 tree after restart completion")
	fc_a2.free()
	# Совместимость: старое сохранение без wildlife и с generator_version 1 грузится без потери данных.
	var legacy_state: Dictionary = SaveState.empty(5)
	legacy_state["forest"] = {"seed": 5, "generator_version": 1, "bounds": ForestConfig.bounds_for_ring(1), "reward_remainder_ms": 0, "trees": []}
	legacy_state.erase("wildlife")
	var legacy_path: String = _path(t, "D01_legacy")
	t.ok(SaveStore.new(legacy_path).save_state(legacy_state), "D01 legacy state saved")
	var repo_l := ForestRepository.new(SaveStore.new(legacy_path))
	var linfo: Dictionary = repo_l.load()
	t.ok(linfo.get("ok", false), "D01 legacy state loads")
	t.eq(int(repo_l.get_forest().generator_version), 2, "D01 legacy migrated to generator_version 2")
	t.eq(repo_l.get_wildlife(), {}, "D01 legacy wildlife empty")
	fc_rb.free()
	fc2.free()
	stats2.free()
	t.note("Обновление APK/reboot/авиарежим на устройстве — D01-device (BLOCKED, требуется эмулятор/устройство)")

	t.begin("D01-device", "Установка/обновление APK (тот же ключ, versionCode+1), reboot, авиарежим")
	t.blocked("Требует эмулятор/устройство и финальный APK (adb install -r, apksigner, reboot, airplane mode); headless-часть D01 проверена")
	t.end()


func _d02(t) -> void:
	t.begin("D02", "Export/import roundtrip: payload SHA-256, равенство состояния, статистика, повторный импорт")
	var src = _build_source(t, "D02_src")
	var clock = src.clock
	var src_repo: ForestRepository = src.repo
	var src_fc: FocusController = src.fc
	var src_stats: StatisticsController = src.stats
	var now: int = clock.wall_ms
	var src_backup := BackupController.new(src_repo, src_fc, func(): return now)
	var exp: Dictionary = src_backup.build_export_text("0.1.0")
	t.ok(exp.get("ok", false), "D02 export ok", str(exp.get("error", "")))
	var text: String = str(exp.get("text", ""))
	t.ok(text.length() > 0, "D02 export text non-empty")
	t.ok(text.unicode_at(0) != 0xFEFF, "D02 export has no UTF-8 BOM")
	t.ok(text.to_utf8_buffer().size() <= BackupCodec.MAX_BACKUP_BYTES, "D02 export within size limit")
	var env: Dictionary = JSON.parse_string(text)
	t.eq(str(env.format), "living-forest-backup", "D02 format")
	t.eq(int(env.schemaVersion), 1, "D02 schemaVersion 1")
	t.eq(str(env.appVersion), "0.1.0", "D02 appVersion recorded")
	t.eq(int(env.exportedAtUtcMs), now, "D02 exportedAtUtcMs = injected now")
	t.eq(str(env.checksum.algorithm), "sha256", "D02 checksum algorithm sha256")
	var hex_regex := RegEx.new()
	hex_regex.compile("^[0-9a-f]{64}$")
	t.ok(hex_regex.search(str(env.checksum.value)) != null, "D02 checksum is 64 lowercase hex")
	var indep_checksum: String = _canonical(env.payload).sha256_text()
	t.eq(str(env.checksum.value), indep_checksum, "D02 checksum equals independent SHA-256 of canonical payload")
	t.eq(BackupCodec.payload_checksum(env.payload), indep_checksum, "D02 BackupCodec.payload_checksum matches")
	var md: Dictionary = env.metadata
	t.eq(int(md.sessionsCount), 6, "D02 metadata sessionsCount=6")
	t.eq(int(md.completedSessions), 5, "D02 metadata completedSessions=5")
	t.eq(int(md.cancelledSessions), 1, "D02 metadata cancelledSessions=1")
	t.eq(int(md.treesCount), 10, "D02 metadata treesCount=10")
	t.eq(int(md.categoriesCount), 2, "D02 metadata categoriesCount=2")
	t.eq(int(md.rewardRemainderMs), 0, "D02 metadata rewardRemainderMs=0")
	t.eq(str(md.rewardPolicyVersion), "R01@1", "D02 metadata rewardPolicyVersion")
	t.eq(int(md.generatorVersion), 2, "D02 metadata generatorVersion=2")
	t.eq(str(md.wildlifeVersion), "W01@1", "D02 metadata wildlifeVersion")
	t.eq(md.hasWildlife, true, "D02 metadata hasWildlife=true")
	t.ok(env.payload.state.active_session == null, "D02 payload active_session null")
	t.ok(env.payload.state.active_rest == null, "D02 payload active_rest null")
	var src_state: Dictionary = src_repo.get_state()
	t.eq(_norm(env.payload.state.sessions), _norm(src_state.sessions), "D02 payload sessions equal source")
	t.eq(_norm(env.payload.state.forest.trees), _norm(src_state.forest.trees), "D02 payload trees equal source")
	t.eq(_norm(env.payload.state.categories), _norm(src_state.categories), "D02 payload categories equal source")
	t.eq(_norm(env.payload.state.settings), _norm(src_state.settings), "D02 payload settings equal source")
	t.eq(_norm(env.payload.state.forest.bounds), _norm(src_state.forest.bounds), "D02 payload bounds equal source")
	t.eq(int(env.payload.state.forest.reward_remainder_ms), int(src_state.forest.reward_remainder_ms), "D02 payload remainder equal source")
	t.eq(_norm(env.payload.state.wildlife), _norm(src_state.wildlife), "D02 payload wildlife equal source")
	# Целевое состояние с другими данными.
	var tpath: String = _path(t, "D02_target")
	_seed_state(tpath, 999)
	var tclock = TestClock.new()
	tclock.wall_ms = now
	tclock.mono_value = 0
	var trepo := ForestRepository.new(SaveStore.new(tpath))
	trepo.load()
	var tfc := FocusController.new(tclock, trepo, null)
	trepo = tfc.repository
	tfc.start_focus("birch", 25 * MIN, "")
	tclock.advance(25 * MIN)
	tfc.reconcile()
	var tstats := StatisticsController.new(trepo, tfc)
	var tbackup := BackupController.new(trepo, tfc, func(): return now)
	var target_state_before: String = FileAccess.get_file_as_string(tpath)
	var trepo_before: String = _norm(trepo.get_state())
	var prep: Dictionary = tbackup.prepare_import(text)
	t.ok(prep.get("ok", false), "D02 prepare_import ok", str(prep.get("error", "")))
	var token: String = str(prep.get("token", ""))
	t.ok(token != "", "D02 pending token issued")
	t.eq(int(prep.summary.sessionsCount), int(md.sessionsCount), "D02 preview summary sessionsCount")
	t.eq(int(prep.summary.treesCount), 10, "D02 preview summary treesCount")
	t.eq(int(prep.summary.cancelledSessions), 1, "D02 preview summary cancelledSessions")
	t.eq(FileAccess.get_file_as_string(tpath), target_state_before, "D02 prepare does not modify state.json")
	t.eq(_norm(trepo.get_state()), trepo_before, "D02 prepare does not modify memory state")
	var conf: Dictionary = tbackup.confirm_import(token)
	t.ok(conf.get("ok", false), "D02 confirm_import ok", str(conf.get("error", "")))
	var tstate: Dictionary = trepo.get_state()
	t.eq(_norm(tstate.sessions), _norm(src_state.sessions), "D02 imported sessions equal source")
	t.eq(_norm(tstate.forest.trees), _norm(src_state.forest.trees), "D02 imported trees equal source")
	t.eq(_norm(tstate.categories), _norm(src_state.categories), "D02 imported categories equal source")
	t.eq(_norm(tstate.settings), _norm(src_state.settings), "D02 imported settings equal source")
	t.eq(_norm(tstate.forest.bounds), _norm(src_state.forest.bounds), "D02 imported bounds equal source")
	t.eq(int(tstate.forest.reward_remainder_ms), int(src_state.forest.reward_remainder_ms), "D02 imported remainder equal source")
	t.eq(_norm(tstate.wildlife), _norm(src_state.wildlife), "D02 imported wildlife equal source")
	t.ok(tstate.active_session == null and tstate.active_rest == null, "D02 imported active session/rest null")
	t.eq(tstate.reward_policy_version, src_state.reward_policy_version, "D02 imported policy version equal")
	t.eq(_norm(trepo.get_history()), _norm(src_repo.get_history()), "D02 imported history equal source")
	t.eq(tfc.get_state_name(), "idle", "D02 focus controller reset to idle after import")
	var tstats_after: String = _norm(tstats.get_statistics("month", now, 0))
	var src_stats_after: String = _norm(src_stats.get_statistics("month", now, 0))
	t.eq(tstats_after, src_stats_after, "D02 statistics after import equal source")
	# Одноразовый токен.
	var conf2: Dictionary = tbackup.confirm_import(token)
	t.eq(conf2.get("ok", true), false, "D02 token single-use rejected on repeat")
	t.eq(conf2.get("error", ""), "invalid_token", "D02 repeat confirm error invalid_token")
	# Экспорт после импорта даёт тот же payload/checksum (и тот же текст при том же now/appVersion).
	var re: Dictionary = tbackup.build_export_text("0.1.0")
	t.ok(re.get("ok", false), "D02 re-export after import ok")
	var re_env: Dictionary = JSON.parse_string(str(re.text))
	t.eq(_canonical(re_env.payload), _canonical(env.payload), "D02 re-export payload identical")
	t.eq(str(re_env.checksum.value), str(env.checksum.value), "D02 re-export checksum identical")
	t.eq(_norm(re_env.metadata), _norm(env.metadata), "D02 re-export metadata identical")
	t.eq(str(re.text), text, "D02 re-export full text identical at same exportedAt/appVersion")
	# Повторный импорт того же файла идемпотентен (нет дублей).
	var prep_again: Dictionary = tbackup.prepare_import(text)
	t.ok(prep_again.get("ok", false), "D02 repeat prepare ok")
	var conf_again: Dictionary = tbackup.confirm_import(str(prep_again.get("token", "")))
	t.ok(conf_again.get("ok", false), "D02 repeat import ok")
	t.eq(_norm(trepo.get_state()), _norm(tstate), "D02 repeat import state identical, no duplicates")
	# Импорт при другой appVersion (обновление APK) не блокируется.
	var re_new: Dictionary = tbackup.build_export_text("0.2.0")
	t.ok(re_new.get("ok", false), "D02 export with appVersion 0.2.0 ok")
	var env_new: Dictionary = JSON.parse_string(str(re_new.text))
	t.eq(str(env_new.appVersion), "0.2.0", "D02 appVersion 0.2.0 in envelope")
	t.eq(_canonical(env_new.payload), _canonical(env.payload), "D02 payload unaffected by appVersion")
	t.eq(str(env_new.checksum.value), str(env.checksum.value), "D02 checksum unaffected by appVersion")
	var pnew: Dictionary = tbackup.prepare_import(str(re_new.text))
	t.ok(pnew.get("ok", false), "D02 import with different appVersion accepted")
	var cnew: Dictionary = tbackup.confirm_import(str(pnew.get("token", "")))
	t.ok(cnew.get("ok", false), "D02 confirm import with different appVersion ok")
	# Лимиты.
	t.eq(BackupCodec.MAX_BACKUP_BYTES, 33_554_432, "D02 MAX_BACKUP_BYTES = 32 MiB")
	t.eq(BackupCodec.LIMITS.max_sessions, 100_000, "D02 LIMITS max_sessions")
	t.eq(BackupCodec.LIMITS.max_trees, 50_000, "D02 LIMITS max_trees")
	t.eq(BackupCodec.LIMITS.max_categories, 500, "D02 LIMITS max_categories")
	t.eq(BackupCodec.LIMITS.max_agents_total, 2000, "D02 LIMITS max_agents_total")
	t.eq(BackupCodec.LIMITS.max_string_length, 4096, "D02 LIMITS max_string_length")
	t.eq(BackupCodec.LIMITS.max_depth, 16, "D02 LIMITS max_depth")
	for lim in [["max_sessions", 5], ["max_trees", 9], ["max_categories", 1], ["max_string_length", 8]]:
		var r: Dictionary = BackupCodec.parse_and_validate(text, now, {str(lim[0]): int(lim[1])})
		t.eq(r.get("ok", true), false, "D02 limit %s exceeded rejected" % str(lim[0]))
		t.eq(r.get("error", ""), "limit_exceeded", "D02 limit %s error limit_exceeded" % str(lim[0]))
	var r_depth: Dictionary = BackupCodec.parse_and_validate(text, now, {"max_depth": 3})
	t.eq(r_depth.get("error", ""), "limit_exceeded", "D02 max_depth exceeded -> limit_exceeded")
	var r_size: Dictionary = BackupCodec.parse_and_validate(text, now, {"max_backup_bytes": 100})
	t.eq(r_size.get("error", ""), "file_too_large", "D02 custom max_backup_bytes -> file_too_large")
	var huge_text: String = " ".repeat(BackupCodec.MAX_BACKUP_BYTES + 1)
	var r_huge: Dictionary = BackupCodec.parse_and_validate(huge_text, now)
	t.eq(r_huge.get("error", ""), "file_too_large", "D02 real >32MB text -> file_too_large before parsing")
	huge_text = ""
	# Отдых не блокирует экспорт и не попадает в копию; импорт при отдыхе сбрасывает отдых.
	var rpath: String = _path(t, "D02_rest")
	_seed_state(rpath, 5)
	var rclock = TestClock.new()
	rclock.wall_ms = BASE_UTC
	rclock.mono_value = 0
	var rrepo := ForestRepository.new(SaveStore.new(rpath))
	rrepo.load()
	var rfc := FocusController.new(rclock, rrepo, null)
	var rbackup := BackupController.new(rfc.repository, rfc, func(): return BASE_UTC + 4 * 3600 * 1000)
	rfc.start_focus("pine", 25 * MIN, "")
	rclock.advance(25 * MIN)
	rfc.reconcile()
	var rest_start: Dictionary = rfc.start_rest(5 * MIN)
	t.ok(rest_start.get("ok", false), "D02 rest started")
	t.eq(rfc.get_state_name(), "resting", "D02 state resting")
	t.ok(rbackup.can_export().get("ok", false), "D02 export allowed during resting")
	var rex: Dictionary = rbackup.build_export_text("0.1.0")
	t.ok(rex.get("ok", false), "D02 build export during rest ok")
	var renv: Dictionary = JSON.parse_string(str(rex.text))
	t.ok(renv.payload.state.active_rest == null, "D02 payload active_rest null during resting export")
	t.ok(renv.payload.state.active_session == null, "D02 payload active_session null during resting export")
	var rpath2: String = _path(t, "D02_rest_target")
	_seed_state(rpath2, 6)
	var rrepo2 := ForestRepository.new(SaveStore.new(rpath2))
	rrepo2.load()
	var rfc2 := FocusController.new(TestClock.new(), rrepo2, null)
	var rbackup2 := BackupController.new(rfc2.repository, rfc2, func(): return BASE_UTC + 5 * 3600 * 1000)
	t.ok(rbackup.can_import().get("ok", false), "D02 import allowed while resting")
	rfc2.start_rest(5 * MIN)
	var prep_r: Dictionary = rbackup2.prepare_import(str(rex.text))
	t.ok(prep_r.get("ok", false), "D02 prepare import while resting ok")
	var conf_r: Dictionary = rbackup2.confirm_import(str(prep_r.get("token", "")))
	t.ok(conf_r.get("ok", false), "D02 confirm import while resting ok")
	t.eq(rfc2.get_state_name(), "idle", "D02 rest reset after import")
	t.ok(rrepo2.get_state().active_rest == null, "D02 imported state active_rest null")
	# SAF-мост: успех/отмена/unavailable; активная сессия блокирует до вызова bridge.
	var spy := SpyBridge.new()
	spy.export_result = {"ok": true}
	var bexp: Dictionary = tbackup.export_via_bridge(spy, "0.1.0")
	t.ok(bexp.get("ok", false), "D02 bridge export ok")
	t.eq(spy.export_calls.size(), 1, "D02 bridge pick_export_file called once")
	t.eq(spy.export_calls[0].mime, "application/json", "D02 bridge export mime json")
	t.ok(str(spy.export_calls[0].name).begins_with("living-forest-backup-"), "D02 bridge export suggested filename")
	t.ok(int(spy.export_calls[0].size) > 0, "D02 bridge export passes content")
	spy.export_result = {"ok": false, "error": "cancelled"}
	var bexp_cancel: Dictionary = tbackup.export_via_bridge(spy, "0.1.0")
	t.eq(bexp_cancel.get("error", ""), "cancelled", "D02 bridge export cancelled")
	spy.import_result = {"ok": true, "content": text}
	var bimp: Dictionary = tbackup.import_via_bridge(spy)
	t.ok(bimp.get("ok", false), "D02 bridge import returns token/preview")
	t.ok(str(bimp.get("token", "")) != "", "D02 bridge import token issued")
	spy.import_result = {"ok": false, "error": "cancelled"}
	var bimp_cancel: Dictionary = tbackup.import_via_bridge(spy)
	t.eq(bimp_cancel.get("error", ""), "cancelled", "D02 bridge import cancelled")
	spy.import_calls.clear()
	# Активная сессия фокуса: экспорт/импорт запрещены до вызова bridge, состояние не меняется.
	rfc.start_focus("oak", 25 * MIN, "")
	t.eq(rfc.get_state_name(), "focusing", "D02 active focus started")
	t.eq(rbackup.can_export().get("error", ""), "active_session", "D02 can_export active_session")
	t.eq(rbackup.build_export_text("0.1.0").get("error", ""), "active_session", "D02 build_export_text active_session")
	t.eq(rbackup.can_import().get("error", ""), "active_session", "D02 can_import active_session")
	t.eq(rbackup.prepare_import(text).get("error", ""), "active_session", "D02 prepare_import active_session")
	t.eq(rbackup.import_via_bridge(spy).get("error", ""), "active_session", "D02 import_via_bridge active_session")
	t.eq(rbackup.export_via_bridge(spy, "0.1.0").get("error", ""), "active_session", "D02 export_via_bridge active_session")
	t.eq(spy.import_calls.size(), 0, "D02 bridge not called for import while focusing")
	# Отмена pending-токена не меняет состояние.
	rfc.cancel_focus()
	var prep_c: Dictionary = rbackup.prepare_import(text)
	t.ok(prep_c.get("ok", false), "D02 prepare for cancel ok")
	var before_cancel: String = _norm(rrepo.get_state())
	rbackup.cancel_import(str(prep_c.token))
	var conf_c: Dictionary = rbackup.confirm_import(str(prep_c.token))
	t.eq(conf_c.get("error", ""), "invalid_token", "D02 cancelled token rejected")
	t.eq(_norm(rrepo.get_state()), before_cancel, "D02 cancel leaves state unchanged")
	# Новый pending вытесняет старый.
	var prep_1: Dictionary = rbackup.prepare_import(str(rex.text))
	var prep_2: Dictionary = rbackup.prepare_import(text)
	t.eq(rbackup.confirm_import(str(prep_1.token)).get("error", ""), "invalid_token", "D02 superseded token invalid")
	t.ok(rbackup.confirm_import(str(prep_2.token)).get("ok", false), "D02 latest token accepted")
	src_stats.free()
	src_fc.free()
	src_backup.free()
	tstats.free()
	tfc.free()
	tbackup.free()
	rfc.free()
	rbackup.free()
	rfc2.free()
	rbackup2.free()
	t.end()


func _build_small(t, case_id: String) -> Dictionary:
	var path: String = _path(t, case_id)
	_seed_state(path, 77)
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	repo = fc.repository
	fc.start_focus("oak", 25 * MIN, "")
	clock.advance(25 * MIN)
	fc.reconcile()
	return {"path": path, "clock": clock, "repo": repo, "fc": fc}


func _d03(t) -> void:
	t.begin("D03", "Повреждённый/чужой формат, checksum/metadata, ссылки, диапазоны, дубли, лимиты -> отказ без потери данных")
	var small = _build_small(t, "D03_target")
	var repo: ForestRepository = small.repo
	var fc: FocusController = small.fc
	var clock = small.clock
	var now: int = clock.wall_ms
	var backup := BackupController.new(repo, fc, func(): return now)
	var good: Dictionary = backup.build_export_text("0.1.0")
	t.ok(good.get("ok", false), "D03 good export built")
	var base_env: Dictionary = JSON.parse_string(str(good.text))
	# Базовый валидный текст проходит.
	var ok_res: Dictionary = BackupCodec.parse_and_validate(str(good.text), now)
	t.ok(ok_res.get("ok", false), "D03 baseline export validates", str(ok_res.get("error", "")))
	# Собираем набор (mutator -> ожидаемый код).
	var cases: Array = []
	cases.append(["truncated json", func(e): return "{\"format\":", "invalid_json"])
	cases.append(["non-json", func(e): return "not json at all", "invalid_json"])
	cases.append(["empty", func(e): return "", "invalid_json"])
	cases.append(["whitespace", func(e): return "   \n\t ", "invalid_json"])
	cases.append(["top-level array", func(e): return "[1,2,3]", "invalid_json"])
	cases.append(["trailing garbage", func(e): return JSON.stringify(e) + "x", "invalid_json"])
	cases.append(["duplicate key", func(e):
		var s: String = JSON.stringify(e)
		return s.replace("\"format\":\"living-forest-backup\"", "\"format\":\"living-forest-backup\",\"format\":\"living-forest-backup\"")
	, "invalid_json"])
	var nan_text: String = str(good.text).replace("\"reward_remainder_ms\":0", "\"reward_remainder_ms\":NaN")
	var inf_text: String = str(good.text).replace("\"reward_remainder_ms\":0", "\"reward_remainder_ms\":Infinity")
	t.ok(nan_text != str(good.text), "D03 NaN mutation applied to raw export text")
	cases.append(["NaN literal", func(e): return nan_text, "invalid_json"])
	cases.append(["Infinity literal", func(e): return inf_text, "invalid_json"])
	cases.append(["deep nesting", func(e): return ("{\"a\":".repeat(20)) + "1" + ("}".repeat(20)), "limit_exceeded"])
	cases.append(["wrong format", func(e):
		e.format = "other-backup"
		return JSON.stringify(e)
	, "unsupported_format"])
	cases.append(["schemaVersion 2", func(e):
		e.schemaVersion = 2
		return JSON.stringify(e)
	, "unsupported_format"])
	cases.append(["schemaVersion 0", func(e):
		e.schemaVersion = 0
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["payload schema_version 2", func(e):
		e.payload.schema_version = 2
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["payload schema_version 0", func(e):
		e.payload.schema_version = 0
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["envelope missing metadata", func(e):
		e.erase("metadata")
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["envelope unknown field", func(e):
		e["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["payload unknown field", func(e):
		e.payload["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["payload missing state", func(e):
		e.payload.erase("state")
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["checksum algorithm wrong", func(e):
		e.checksum.algorithm = "md5"
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["checksum value wrong", func(e):
		e.checksum.value = "0".repeat(64)
		return JSON.stringify(e)
	, "checksum_mismatch"])
	cases.append(["checksum uppercase valid", func(e):
		e.checksum.value = str(e.checksum.value).to_upper()
		return JSON.stringify(e)
	, ""])
	cases.append(["metadata sessionsCount mismatch", func(e):
		e.metadata.sessionsCount = int(e.metadata.sessionsCount) + 1
		return JSON.stringify(e)
	, "metadata_mismatch"])
	cases.append(["metadata hasWildlife mismatch", func(e):
		e.metadata.hasWildlife = not bool(e.metadata.hasWildlife)
		return JSON.stringify(e)
	, "metadata_mismatch"])
	cases.append(["metadata unknown field", func(e):
		e.metadata["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["state unknown field", func(e):
		e.payload.state["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["state missing settings", func(e):
		e.payload.state.erase("settings")
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["state active_session non-null", func(e):
		e.payload.state.active_session = e.payload.state.sessions[0].duplicate(true)
		return JSON.stringify(e)
	, "active_session"])
	cases.append(["state active_rest non-null", func(e):
		e.payload.state.active_rest = {"planned_ms": 300000}
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["state reward_policy version", func(e):
		e.payload.state.reward_policy_version = "R99@9"
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["forest unknown field", func(e):
		e.payload.state.forest["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["forest missing seed", func(e):
		e.payload.state.forest.erase("seed")
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["forest generator_version 1", func(e):
		e.payload.state.forest.generator_version = 1
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["forest generator_version 3", func(e):
		e.payload.state.forest.generator_version = 3
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["forest remainder negative", func(e):
		e.payload.state.forest.reward_remainder_ms = -1
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["forest remainder >= UNIT_MS", func(e):
		e.payload.state.forest.reward_remainder_ms = 1_500_000
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["forest bounds not ring", func(e):
		e.payload.state.forest.bounds = {"min_x": -5.0, "max_x": 5.0, "min_z": -4.0, "max_z": 4.0}
		return JSON.stringify(e)
	, "invalid_schema"])
	cases.append(["session duplicate id", func(e):
		var dup = e.payload.state.sessions[0].duplicate(true)
		e.payload.state.sessions.append(dup)
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session unknown field", func(e):
		e.payload.state.sessions[0]["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["session missing id", func(e):
		e.payload.state.sessions[0].erase("id")
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session planned_ms 0", func(e):
		e.payload.state.sessions[0].planned_ms = 0
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session planned_ms too large", func(e):
		e.payload.state.sessions[0].planned_ms = 86_400_001
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session planned_ms fractional", func(e):
		e.payload.state.sessions[0].planned_ms = 1.5
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session species invalid", func(e):
		e.payload.state.sessions[0].species = "cactus"
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session status focusing", func(e):
		e.payload.state.sessions[0].status = "focusing"
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session start out of range", func(e):
		e.payload.state.sessions[0].start_utc_ms = 1000
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session end out of range", func(e):
		e.payload.state.sessions[0].end_utc_ms = 4_102_444_800_001
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session deadline mismatch", func(e):
		e.payload.state.sessions[0].deadline_utc_ms = int(e.payload.state.sessions[0].deadline_utc_ms) + 1
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session completed end != deadline", func(e):
		e.payload.state.sessions[0].end_utc_ms = int(e.payload.state.sessions[0].deadline_utc_ms) + 1000
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session successful_ms mismatch", func(e):
		e.payload.state.sessions[0].successful_ms = 1
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session reward_count mismatch", func(e):
		e.payload.state.sessions[0].reward_count = 5
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["session policy version bad", func(e):
		e.payload.state.sessions[0].reward_policy_version = "R00@0"
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["session completed cancel_reason non-empty", func(e):
		e.payload.state.sessions[0].cancel_reason = "user"
		return JSON.stringify(e)
	, "invalid_session"])
	# Найдём cancelled-сессию? В D03 small только completed; добавим проверку через мутацию completed->cancelled с наградой.
	cases.append(["cancelled with rewards", func(e):
		e.payload.state.sessions[0].status = "cancelled"
		e.payload.state.sessions[0].cancel_reason = "user"
		return JSON.stringify(e)
	, "invalid_session"])
	cases.append(["tree orphan session", func(e):
		e.payload.state.forest.trees[0].reward_session_id = "s_missing"
		e.payload.state.forest.trees[0].id = "tree:s_missing:0"
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree duplicate id", func(e):
		e.payload.state.forest.trees.append(e.payload.state.forest.trees[0].duplicate(true))
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree id format wrong", func(e):
		e.payload.state.forest.trees[0].id = "tree_bad_0"
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree ordinal out of range", func(e):
		e.payload.state.forest.trees[0].ordinal = 99
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree missing (reward mismatch)", func(e):
		e.payload.state.forest.trees.pop_back()
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree out of bounds", func(e):
		e.payload.state.forest.trees[0].x = 999.0
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree planted out of range", func(e):
		e.payload.state.forest.trees[0].planted_utc_ms = 1000
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree growth_floor negative", func(e):
		e.payload.state.forest.trees[0].growth_floor = -5
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree growth_floor too large", func(e):
		e.payload.state.forest.trees[0].growth_floor = 999_999_999_999
		return JSON.stringify(e)
	, "invalid_tree"])
	cases.append(["tree unknown field", func(e):
		e.payload.state.forest.trees[0]["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["tree missing field", func(e):
		e.payload.state.forest.trees[0].erase("variation_seed")
		return JSON.stringify(e)
	, "invalid_tree"])
	# Категории/настройки: у small-состояния категорий нет; добавим валидную и мутируем.
	cases.append(["category valid added then dup id", func(e):
		e.payload.state.categories = [
			{"id": "cat:1", "name": "A", "color": "#4FA85A", "archived": false},
			{"id": "cat:1", "name": "B", "color": "#8FD16B", "archived": false},
		]
		return JSON.stringify(e)
	, "invalid_category"])
	cases.append(["category bad id", func(e):
		e.payload.state.categories = [{"id": "bad-id", "name": "A", "color": "#4FA85A", "archived": false}]
		return JSON.stringify(e)
	, "invalid_category"])
	cases.append(["category empty name", func(e):
		e.payload.state.categories = [{"id": "cat:1", "name": " ", "color": "#4FA85A", "archived": false}]
		return JSON.stringify(e)
	, "invalid_category"])
	cases.append(["category bad color", func(e):
		e.payload.state.categories = [{"id": "cat:1", "name": "A", "color": "green", "archived": false}]
		return JSON.stringify(e)
	, "invalid_category"])
	cases.append(["category archived non-bool", func(e):
		e.payload.state.categories = [{"id": "cat:1", "name": "A", "color": "#4FA85A", "archived": "yes"}]
		return JSON.stringify(e)
	, "invalid_category"])
	cases.append(["category unknown field", func(e):
		e.payload.state.categories = [{"id": "cat:1", "name": "A", "color": "#4FA85A", "archived": false, "extra": 1}]
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["settings focus_duration 0", func(e):
		e.payload.state.settings.focus_duration_ms = 0
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings focus_duration huge", func(e):
		e.payload.state.settings.focus_duration_ms = 86_400_001
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings rest_duration 0", func(e):
		e.payload.state.settings.rest_duration_ms = 0
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings daily_goal -1", func(e):
		e.payload.state.settings.daily_goal_minutes = -1
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings daily_goal 1441", func(e):
		e.payload.state.settings.daily_goal_minutes = 1441
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings species invalid", func(e):
		e.payload.state.settings.selected_species = "cactus"
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings notifications non-bool", func(e):
		e.payload.state.settings.notifications_enabled = "yes"
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings profile invalid", func(e):
		e.payload.state.settings.performance_profile = "ultra"
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings selected_category missing", func(e):
		e.payload.state.settings.selected_category_id = "cat:404"
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings selected_category archived", func(e):
		e.payload.state.categories = [{"id": "cat:1", "name": "A", "color": "#4FA85A", "archived": true}]
		e.payload.state.settings.selected_category_id = "cat:1"
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings missing field", func(e):
		e.payload.state.settings.erase("performance_profile")
		return JSON.stringify(e)
	, "invalid_settings"])
	cases.append(["settings unknown field", func(e):
		e.payload.state.settings["extra"] = 1
		return JSON.stringify(e)
	, "unknown_field"])
	# Wildlife: у small-состояния wildlife null; создадим валидный и мутируем.
	var sample_agent := {
		"id": 1, "species": "rabbit", "seed": 1, "x": 0.0, "z": 0.0, "prev_x": 0.0, "prev_z": 0.0,
		"state": "idle", "state_until_ms": 2000, "direction_x": 1.0, "direction_z": 0.0,
		"cooldown_until_ms": 0, "flee_cooldown_until_ms": 0, "next_food_at_ms": 30000, "next_water_at_ms": 30000,
		"next_rest_at_ms": 30000, "home_x": 0.0, "home_z": 0.0, "target_x": 0.0, "target_z": 0.0,
		"shelter_kind": "", "variation_seed": 1, "path": [],
	}
	var base_w := {"seed": 1, "version": "W01@1", "last_sim_utc_ms": now, "sim_ms": 1000, "next_agent_id": 2, "species": {"rabbit": {"population": 1, "agents": [sample_agent.duplicate(true)]}}}
	cases.append(["wildlife valid attached", func(e):
		e.payload.state.wildlife = base_w.duplicate(true)
		e.metadata = BackupCodec.metadata_for_state(e.payload.state)
		e.checksum.value = BackupCodec.payload_checksum(e.payload)
		return JSON.stringify(e)
	, ""])
	cases.append(["wildlife version wrong", func(e):
		var w = base_w.duplicate(true)
		w.version = "W99@0"
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "unsupported_version"])
	cases.append(["wildlife unknown field", func(e):
		var w = base_w.duplicate(true)
		w["extra"] = 1
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["wildlife missing field", func(e):
		var w = base_w.duplicate(true)
		w.erase("sim_ms")
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife state dead", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents[0].state = "dead"
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife state disallowed", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents[0].state = "chase"
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife population mismatch", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.population = 99
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife agent out of bounds", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents[0].x = 999.0
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife agent timer negative", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents[0].state_until_ms = -1
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife agent duplicate id", func(e):
		var w = base_w.duplicate(true)
		var a2 = w.species.rabbit.agents[0].duplicate(true)
		w.species.rabbit.agents.append(a2)
		w.species.rabbit.population = 2
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife agent species mismatch", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents[0].species = "fox"
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife agent unknown field", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents[0]["extra"] = 1
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "unknown_field"])
	cases.append(["wildlife path not array", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents[0].path = "x"
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife next_agent_id too small", func(e):
		var w = base_w.duplicate(true)
		w.next_agent_id = 1
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	cases.append(["wildlife over profile cap", func(e):
		var w = base_w.duplicate(true)
		w.species.rabbit.agents = []
		for i in range(25):
			var ag = sample_agent.duplicate(true)
			ag.id = i + 1
			w.species.rabbit.agents.append(ag)
		w.species.rabbit.population = 25
		w.next_agent_id = 26
		e.payload.state.wildlife = w
		return JSON.stringify(e)
	, "invalid_wildlife"])
	# Прогоняем все кейсы: кодек + BackupController, состояние и state.json не меняются.
	var state_file_text: String = FileAccess.get_file_as_string(small.path)
	var mem_before: String = _norm(repo.get_state())
	var failures := 0
	for c in cases:
		var label: String = str(c[0])
		var text_val: String = str((c[1] as Callable).call(base_env.duplicate(true)))
		var expected: String = str(c[2])
		var res: Dictionary = BackupCodec.parse_and_validate(text_val, now)
		if expected == "":
			if not bool(res.get("ok", false)):
				t.ok(false, "D03 case '%s' expected OK, got %s" % [label, str(res.get("error", ""))])
				failures += 1
			continue
		if bool(res.get("ok", true)) or str(res.get("error", "")) != expected:
			t.ok(false, "D03 codec case '%s': expected %s, got ok=%s error=%s" % [label, expected, str(res.get("ok")), str(res.get("error", ""))])
			failures += 1
		var prep: Dictionary = backup.prepare_import(text_val)
		if bool(prep.get("ok", true)) or str(prep.get("error", "")) != expected:
			t.ok(false, "D03 controller case '%s': expected %s, got ok=%s error=%s" % [label, expected, str(prep.get("ok")), str(prep.get("error", ""))])
			failures += 1
		if backup.get_last_import_error() != expected:
			t.ok(false, "D03 last_import_error mismatch for '%s': %s" % [label, backup.get_last_import_error()])
			failures += 1
		if FileAccess.get_file_as_string(small.path) != state_file_text:
			t.ok(false, "D03 state.json changed after rejected '%s'" % label)
			failures += 1
		if _norm(repo.get_state()) != mem_before:
			t.ok(false, "D03 memory state changed after rejected '%s'" % label)
			failures += 1
	t.eq(failures, 0, "D03 all %d malformed/mutated cases rejected with expected codes and no data loss" % cases.size())
	# Активная сессия после prepare: confirm отклонён, состояние не заменено, токен одноразовый.
	var valid_text: String = str(backup.build_export_text("0.1.0").text)
	t.ok(backup.confirm_import("bogus_token").get("error", "") == "invalid_token", "D03 unknown token -> invalid_token")
	var prep_active: Dictionary = backup.prepare_import(valid_text)
	t.ok(prep_active.get("ok", false), "D03 prepare before active session ok")
	fc.start_focus("pine", 25 * MIN, "")
	var before_active_state: String = FileAccess.get_file_as_string(small.path)
	var confirm_active: Dictionary = backup.confirm_import(str(prep_active.get("token", "")))
	t.eq(confirm_active.get("ok", true), false, "D03 confirm while focusing rejected")
	t.eq(confirm_active.get("error", ""), "active_session", "D03 confirm while focusing error active_session")
	t.eq(FileAccess.get_file_as_string(small.path), before_active_state, "D03 state.json unchanged after active_session refusal")
	t.eq(fc.get_state_name(), "focusing", "D03 focus session still active and intact")
	t.eq(backup.confirm_import(str(prep_active.get("token", ""))).get("error", ""), "invalid_token", "D03 refused token consumed")
	fc.cancel_focus()
	fc.free()
	backup.free()
	t.end()


func _d04(t) -> void:
	t.begin("D04", "Сбой записи/атомарность/снимки pre_import/повреждение state.json/идемпотентность")
	# Источник валидной копии.
	var src = _build_small(t, "D04_src")
	var src_now: int = src.clock.wall_ms
	var src_backup := BackupController.new(src.repo, src.fc, func(): return src_now)
	var text: String = str(src_backup.build_export_text("0.1.0").text)
	var src_state: Dictionary = src.repo.get_state()
	src_backup.free()
	src.fc.free()
	# Целевой репозиторий с FailingStore для инъекции сбоев.
	var tdir: String = t.store_dir("D04_target")
	var tpath: String = tdir.path_join("state.json")
	_seed_state(tpath, 55)
	var store := FailingStore.new(tpath)
	var repo := ForestRepository.new(store)
	repo.load()
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var fc := FocusController.new(clock, repo, null)
	store = fc.repository.store
	var now_box = [BASE_UTC + 100_000]
	var backup := BackupController.new(fc.repository, fc, func(): return now_box[0])
	fc.start_focus("pine", 25 * MIN, "")
	clock.advance(25 * MIN)
	fc.reconcile()
	t.eq(fc.get_snapshot().tree_count, 1, "D04 target has 1 tree before imports")
	var pre_state: Dictionary = repo.get_state()
	var state_text_before: String = FileAccess.get_file_as_string(tpath)
	# 1) Сбой snapshot: импорт отклонён, state.json/память не меняются.
	var prep_snap: Dictionary = backup.prepare_import(text)
	t.ok(prep_snap.get("ok", false), "D04 prepare ok")
	store.fail_snapshot = true
	var conf_snap: Dictionary = backup.confirm_import(str(prep_snap.token))
	t.eq(conf_snap.get("ok", true), false, "D04 confirm fails when snapshot fails")
	t.eq(conf_snap.get("error", ""), "persist_failed", "D04 snapshot failure error persist_failed")
	t.eq(FileAccess.get_file_as_string(tpath), state_text_before, "D04 snapshot failure: state.json unchanged")
	t.eq(_norm(repo.get_state()), _norm(pre_state), "D04 snapshot failure: memory unchanged")
	store.fail_snapshot = false
	# 2) Сбой save_state при импорте: снапшот есть, state.json и память прежние.
	var prep_save: Dictionary = backup.prepare_import(text)
	store.fail = true
	var conf_save: Dictionary = backup.confirm_import(str(prep_save.token))
	t.eq(conf_save.get("ok", true), false, "D04 confirm fails when save_state fails")
	t.eq(conf_save.get("error", ""), "persist_failed", "D04 save failure error persist_failed")
	t.eq(FileAccess.get_file_as_string(tpath), state_text_before, "D04 save failure: state.json unchanged")
	t.eq(_norm(repo.get_state()), _norm(pre_state), "D04 save failure: memory unchanged")
	store.fail = false
	var snap_files := _list_snapshots(tdir)
	t.ok(snap_files.size() >= 1, "D04 snapshot created before failed save")
	if snap_files.size() >= 1:
		var snap_res: Dictionary = SaveStore.new(tdir.path_join(str(snap_files[snap_files.size() - 1]))).load_state()
		t.ok(snap_res.get("ok", false), "D04 snapshot is valid SaveState")
		t.eq(_norm(snap_res.state), _norm(pre_state), "D04 snapshot contains pre-import state")
	# 3) Успешный импорт + reload + сброс контроллера/статистики.
	now_box[0] += 1000
	var prep_ok: Dictionary = backup.prepare_import(text)
	var conf_ok: Dictionary = backup.confirm_import(str(prep_ok.token))
	t.ok(conf_ok.get("ok", false), "D04 import succeeds after recovery", str(conf_ok.get("error", "")))
	t.eq(_norm(repo.get_state()), _norm(src_state), "D04 imported state equals source after reload")
	t.eq(fc.get_state_name(), "idle", "D04 focus controller reset to idle after import")
	var stats := StatisticsController.new(repo, fc)
	t.eq(stats.get_statistics("month", src_now, 0).successful_sessions, 1, "D04 statistics reflect imported history")
	t.eq(repo.get_tree_count(), 1, "D04 imported tree count 1")
	# 4) Ротация снапшотов ≤ 3 и содержимое последнего = состояние до импорта.
	for i in range(4):
		now_box[0] += 1000
		var before_import_state: String = _norm(repo.get_state())
		var p: Dictionary = backup.prepare_import(text)
		if i == 2:
			# Перед четвёртым импортом состояние уже импортированное; проверим снапшот на 3-м.
			var snaps_before := _list_snapshots(tdir)
			t.ok(snaps_before.size() <= 3, "D04 snapshot rotation keeps <= 3 files", "count=%d files=%s" % [snaps_before.size(), str(snaps_before)])
		var c: Dictionary = backup.confirm_import(str(p.get("token", "")))
		t.ok(c.get("ok", false), "D04 repeated import %d ok" % i)
		t.eq(_norm(repo.get_state()), before_import_state, "D04 repeated import %d idempotent state" % i)
	var snaps := _list_snapshots(tdir)
	t.ok(snaps.size() <= 3 and snaps.size() >= 1, "D04 snapshots after 5 imports: <= 3 (actual %d)" % snaps.size())
	var latest_path: String = tdir.path_join(str(snaps[snaps.size() - 1]))
	var latest_snap: Dictionary = SaveStore.new(latest_path).load_state()
	t.ok(latest_snap.get("ok", false), "D04 latest snapshot valid")
	t.eq(_norm(latest_snap.state), _norm(repo.get_state()), "D04 latest snapshot equals state before last import")
	stats.free()
	fc.free()
	backup.free()
	# 5) Сбой записи между завершением сессии и деревьями: нет частичного коммита; retry идемпотентен.
	var path_c: String = _path(t, "D04_commit")
	_seed_state(path_c, 42)
	var cstore := FailingStore.new(path_c)
	var crepo := ForestRepository.new(cstore)
	crepo.load()
	var cclock = TestClock.new()
	cclock.wall_ms = BASE_UTC
	cclock.mono_value = 0
	var cfc := FocusController.new(cclock, crepo, null)
	cstore = cfc.repository.store
	cfc.start_focus("oak", 25 * MIN, "")
	cclock.advance(25 * MIN)
	var disk_before: String = FileAccess.get_file_as_string(path_c)
	var before_mem: String = _norm(crepo.get_state())
	cstore.fail = true
	var failed_rec: Dictionary = cfc.reconcile()
	t.eq(failed_rec.get("changed", true), false, "D04 completion failed on write error")
	t.eq(failed_rec.get("error", ""), "persist_failed", "D04 completion error persist_failed")
	t.eq(FileAccess.get_file_as_string(path_c), disk_before, "D04 no partial state.json on write failure")
	var mem_after_fail: Dictionary = crepo.get_state()
	t.eq(mem_after_fail.sessions.size(), 0, "D04 failed commit: no history entry in memory")
	t.eq(mem_after_fail.forest.trees.size(), 0, "D04 failed commit: no trees in memory")
	t.eq(mem_after_fail.forest.bounds, ForestConfig.bounds_for_ring(1), "D04 failed commit: bounds unchanged")
	t.eq(cfc.get_state_name(), "focusing", "D04 failed commit: session still focusing")
	t.ok(mem_after_fail.active_session != null, "D04 failed commit: active session preserved")
	t.eq(FileAccess.get_file_as_string(path_c).contains("completed"), false, "D04 disk has no partial completed session")
	cstore.fail = false
	var done: Dictionary = cfc.reconcile()
	t.eq(done.get("outcome", ""), "completed", "D04 retry after storage recovers completes")
	t.eq(crepo.get_tree_count(), 1, "D04 retry awards exactly 1 tree")
	t.eq(crepo.get_history().size(), 1, "D04 retry history has 1 session")
	var whole_state: String = _norm(crepo.get_state())
	cfc.reconcile()
	t.eq(_norm(crepo.get_state()), whole_state, "D04 repeated reconcile idempotent")
	# 6) Повреждение state.json: загрузка из .bak (целый предыдущий коммит), .corrupt-*, без частичной награды.
	cclock.advance(50 * MIN)
	my_start_and_complete(cfc, cclock, "pine", 50 * MIN)
	t.eq(crepo.get_tree_count(), 3, "D04 two commits -> 3 trees")
	var valid_state_before_corrupt: String = _norm(crepo.get_state())
	cfc.free()
	var f := FileAccess.open(path_c, FileAccess.WRITE)
	f.store_string("{broken partial json")
	f.close()
	var crepo2 := ForestRepository.new(SaveStore.new(path_c))
	var linfo: Dictionary = crepo2.load()
	t.eq(linfo.get("source", ""), "backup", "D04 corrupt primary -> loaded from backup")
	t.eq(linfo.get("recovered_corrupt", false), true, "D04 recovered_corrupt true")
	t.ok(_has_corrupt_file(crepo2.store.state_path.get_base_dir()), "D04 corrupt file preserved as .corrupt-*")
	t.eq(crepo2.get_tree_count(), 1, "D04 backup holds whole previous commit (1 tree, not partial)")
	t.eq(crepo2.get_history().size(), 1, "D04 backup holds previous history size 1")
	# В backup — целый предыдущий коммит: 1 завершённая сессия + активная session2 (focusing).
	t.ok(crepo2.get_active_session() != null, "D04 backup holds whole previous commit with focusing session2")
	# Перезапуск после дедлайна: сессия восстанавливается и завершается ровно один раз (награда не частичная/не двойная).
	var cclock2 = TestClock.new()
	cclock2.boot = "boot-2"
	cclock2.mono_value = 0
	cclock2.wall_ms = BASE_UTC + 200 * MIN
	var cfc2 := FocusController.new(cclock2, crepo2, null)
	t.eq(cfc2.get_state_name(), "focusing", "D04 restored focusing session from backup")
	var rec_rec: Dictionary = cfc2.reconcile()
	t.eq(rec_rec.get("outcome", ""), "completed", "D04 restored session completes on reconcile")
	t.eq(crepo2.get_tree_count(), 3, "D04 recovered whole commit: 3 trees total")
	t.eq(crepo2.get_history().size(), 2, "D04 recovered history: 2 completed sessions")
	var recovered_norm: String = _norm(crepo2.get_state())
	cfc2.reconcile()
	cfc2.reconcile()
	t.eq(_norm(crepo2.get_state()), recovered_norm, "D04 reconcile after recovery idempotent, no duplicate reward")
	t.eq(SaveState.validate(crepo2.get_state()).ok, true, "D04 recovered state valid")
	cfc2.free()
	# Повторный коммит после восстановления работает и валиден.
	var cclock3 = TestClock.new()
	cclock3.boot = "boot-3"
	cclock3.wall_ms = BASE_UTC + 300 * MIN
	cclock3.mono_value = 0
	var cfc3 := FocusController.new(cclock3, crepo2, null)
	var s3: Dictionary = cfc3.start_focus("birch", 25 * MIN, "")
	t.ok(s3.get("ok", false), "D04 new session after recovery starts")
	cclock3.advance(25 * MIN)
	var r3: Dictionary = cfc3.reconcile()
	t.eq(r3.get("outcome", ""), "completed", "D04 new session after recovery completes")
	t.eq(crepo2.get_tree_count(), 4, "D04 recovery + new commit = 4 trees whole")
	t.eq(crepo2.get_history().size(), 3, "D04 recovery + new commit history 3")
	t.eq(SaveState.validate(crepo2.get_state()).ok, true, "D04 recovered state valid after new commit")
	cfc3.free()
	t.end()


func my_start_and_complete(fc, clock, species: String, duration_ms: int) -> void:
	fc.start_focus(species, duration_ms, "")
	clock.advance(duration_ms)
	fc.reconcile()


func _list_snapshots(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not d.current_is_dir() and entry.begins_with("pre_import_") and entry.ends_with(".json"):
			out.append(entry)
		entry = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


func _has_corrupt_file(dir: String) -> bool:
	var d := DirAccess.open(dir)
	if d == null:
		return false
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not d.current_is_dir() and entry.begins_with("state.json.corrupt-"):
			d.list_dir_end()
			return true
		entry = d.get_next()
	d.list_dir_end()
	return false


func _o01(t) -> void:
	t.begin("O01-source", "Сеть только для автообновления: export_presets, манифест плагина, исходники")
	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	t.ok(presets.contains("permissions/internet=true"), "O01 export_presets: internet enabled for updates only")
	for perm_key in ["permissions/access_network_state", "permissions/read_external_storage", "permissions/write_external_storage", "permissions/manage_external_storage"]:
		t.ok(not presets.contains(perm_key + "=true"), "O01 export_presets: %s not enabled" % perm_key)
	t.ok(presets.contains("permissions/post_notifications=true"), "O01 export_presets: post_notifications enabled")
	var manifest_path := "res://src/android/plugin/src/main/AndroidManifest.xml"
	if FileAccess.file_exists(manifest_path):
		var manifest := FileAccess.get_file_as_string(manifest_path)
		var allowed := ["android.permission.POST_NOTIFICATIONS", "android.permission.SCHEDULE_EXACT_ALARM", "android.permission.INTERNET", "android.permission.REQUEST_INSTALL_PACKAGES"]
		var uses_re := RegEx.new()
		uses_re.compile("uses-permission[^>]*android:name=\"([^\"]+)\"")
		var bad_perms: Array = []
		for m in uses_re.search_all(manifest):
			var perm: String = m.get_string(1)
			if not allowed.has(perm):
				bad_perms.append(perm)
		t.eq(bad_perms, [], "O01 plugin manifest: only allowed permissions (network/install only for updater)")
		t.ok(manifest.contains("REQUEST_INSTALL_PACKAGES") and manifest.contains("INTERNET"), "O01 plugin manifest declares updater permissions only")
	else:
		t.ok(false, "O01 plugin manifest missing")
	var net_tokens := ["HTTPRequest", "HTTPClient", "WebSocketPeer", "StreamPeerTCP", "PacketPeerUDP", "WebSocketClient"]
	var net_hits: Array = []
	var gd_files := _list_files("res://src", ".gd")
	for f in gd_files:
		var txt := FileAccess.get_file_as_string(f)
		for token in net_tokens:
			if txt.contains(token) and not f.ends_with("src/controllers/update_controller.gd"):
				net_hits.append("%s:%s" % [f, token])
	t.eq(net_hits, [], "O01 src/**/*.gd: network client APIs only in update_controller")
	var update_txt := FileAccess.get_file_as_string("res://src/controllers/update_controller.gd")
	t.ok(update_txt.contains("api.github.com/repos/AlexanderB527/Living-Forest/releases/latest"), "O01 updater queries only the project's GitHub release")
	var kt_files := _list_plugin_sources()
	var url_hits: Array = []
	for f in kt_files:
		var txt2 := FileAccess.get_file_as_string(f)
		if txt2.contains("http://") or txt2.contains("https://") or txt2.contains("java.net.") or txt2.contains("okhttp"):
			url_hits.append(f)
	t.eq(url_hits, [], "O01 plugin sources: no network URLs/clients")
	t.end()

	t.begin("O01-apk", "Итоговый APK: сеть/установка только для автообновления, без storage-разрешений")
	var apk_path := ProjectSettings.globalize_path("res://build/living-forest-debug.apk")
	if not FileAccess.file_exists(apk_path):
		t.blocked("build/living-forest-debug.apk отсутствует (финальный APK ещё не собран); source-уровень O01 проверен")
		return
	var apk_size: int = FileAccess.open(apk_path, FileAccess.READ).get_length()
	t.ok(apk_size > 1_000_000, "O01 apk non-trivial size (%d bytes)" % apk_size)
	var zr := ZIPReader.new()
	var zerr: int = zr.open(apk_path)
	t.eq(zerr, OK, "O01 apk opens as ZIP (ZIPReader)")
	if zerr == OK:
		var manifest_bytes: PackedByteArray = zr.read_file("AndroidManifest.xml")
		zr.close()
		t.ok(manifest_bytes.size() > 100, "O01 apk contains AndroidManifest.xml (%d bytes)" % manifest_bytes.size())
		for forbidden in ["android.permission.ACCESS_NETWORK_STATE", "android.permission.READ_EXTERNAL_STORAGE", "android.permission.WRITE_EXTERNAL_STORAGE", "android.permission.MANAGE_EXTERNAL_STORAGE"]:
			var found: bool = _bytes_contain(manifest_bytes, forbidden.to_utf8_buffer()) or _bytes_contain(manifest_bytes, _utf16le(forbidden))
			t.ok(not found, "O01 apk manifest does not declare %s" % forbidden)
		t.ok(_bytes_contain(manifest_bytes, "com.livingforest.app".to_utf8_buffer()) or _bytes_contain(manifest_bytes, _utf16le("com.livingforest.app")), "O01 apk manifest contains package com.livingforest.app")
		for required_perm in ["POST_NOTIFICATIONS", "INTERNET", "REQUEST_INSTALL_PACKAGES"]:
			var perm_name: String = "android.permission." + str(required_perm)
			var token: PackedByteArray = perm_name.to_utf8_buffer()
			var token16: PackedByteArray = _utf16le(perm_name)
			t.ok(_bytes_contain(manifest_bytes, token) or _bytes_contain(manifest_bytes, token16), "O01 apk manifest declares %s" % perm_name)
		t.ok(_bytes_contain(manifest_bytes, "FocusAlarmReceiver".to_utf8_buffer()) or _bytes_contain(manifest_bytes, _utf16le("FocusAlarmReceiver")), "O01 apk manifest includes FocusAlarmReceiver (plugin merged)")
		t.ok(_bytes_contain(manifest_bytes, "fileprovider".to_utf8_buffer()) or _bytes_contain(manifest_bytes, _utf16le("fileprovider")), "O01 apk manifest includes Godot FileProvider for updater")
	t.end()


func _list_files(dir_path: String, suffix: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		var child: String = dir_path + "/" + entry
		if d.current_is_dir():
			if entry != "." and entry != "..":
				out.append_array(_list_files(child, suffix))
		elif entry.ends_with(suffix):
			out.append(child)
		entry = d.get_next()
	d.list_dir_end()
	return out


func _list_plugin_sources() -> Array:
	var out: Array = []
	var root := "res://src/android/plugin/src/main"
	if not DirAccess.dir_exists_absolute(root):
		return out
	for ext in [".kt", ".java"]:
		out.append_array(_list_files(root, ext))
	return out


func _utf16le(text: String) -> PackedByteArray:
	var out := PackedByteArray()
	for i in range(text.length()):
		var c: int = text.unicode_at(i)
		out.append(c & 0xFF)
		out.append((c >> 8) & 0xFF)
	return out


func _bytes_contain(haystack: PackedByteArray, needle: PackedByteArray) -> bool:
	if needle.size() == 0 or haystack.size() < needle.size():
		return false
	var first: int = needle[0]
	var limit: int = haystack.size() - needle.size()
	var i := 0
	while i <= limit:
		if haystack[i] == first:
			var ok := true
			for j in range(1, needle.size()):
				if haystack[i + j] != needle[j]:
					ok = false
					break
			if ok:
				return true
		i += 1
	return false
