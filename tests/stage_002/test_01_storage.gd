extends RefCounted
## Дополнительные проверки атомарности/восстановления хранилища (задел D04, F08/F09).

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")
const RewardPolicy = preload("res://src/core/reward_policy.gd")


class FailingStore extends SaveStore:
	var fail: bool = false

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


func run(t) -> void:
	_storage_recovery(t)
	_storage_rollback(t)
	_reward_policy_direct(t)


func _state_file(dir: String) -> String:
	return dir.path_join("state.json")


func _storage_recovery(t) -> void:
	t.begin("S-D04", "Хранилище: fresh, backup после повреждения/подмены, quarantine")
	var clock = TestClock.new()
	var dir: String = t.store_dir("storage_recovery")
	var state_file: String = _state_file(dir)
	# fresh
	var store = SaveStore.new(state_file)
	var fresh: Dictionary = store.load_state()
	t.eq(fresh.get("source", ""), "fresh", "fresh dir -> source fresh")
	t.eq(fresh.get("ok", true), false, "fresh dir -> ok false")
	t.eq(int(fresh.get("state", {}).size()), 0, "fresh state empty dict")
	t.ok(not FileAccess.file_exists(state_file), "fresh load does not write state file")

	var c = FocusController.new(clock, ForestRepository.new(SaveStore.new(state_file)))
	c.start_focus("pine", 1500000)
	clock.advance(1500000)
	c.reconcile()
	c.start_focus("oak", 1500000)
	clock.advance(1500000)
	c.reconcile()
	t.eq(c.get_snapshot().tree_count, 2, "two sessions completed -> 2 trees")
	c.free()
	t.ok(FileAccess.file_exists(state_file), "state.json exists")
	t.ok(FileAccess.file_exists(state_file + ".bak"), "state.json.bak exists")

	# Повреждённый primary -> восстановление из backup (состояние после 1-й сессии)
	var f := FileAccess.open(state_file, FileAccess.WRITE)
	f.store_string("{broken json")
	f.close()
	var store2 = SaveStore.new(state_file)
	var loaded: Dictionary = store2.load_state()
	t.eq(loaded.get("source", ""), "backup", "corrupt primary -> loaded from backup")
	t.eq(loaded.get("recovered_corrupt", false), true, "recovered_corrupt true")
	t.ok(loaded.get("ok", false), "backup load ok")
	var corrupt_found := false
	var d := DirAccess.open(dir)
	d.list_dir_begin()
	var fname := d.get_next()
	while fname != "":
		if fname.begins_with("state.json.corrupt-"):
			corrupt_found = true
		fname = d.get_next()
	d.list_dir_end()
	t.ok(corrupt_found, "corrupt primary quarantined as state.json.corrupt-*")
	t.eq(int(loaded.get("state", {}).get("forest", {}).get("trees", []).size()), 1, "backup state has 1 tree (previous commit)")
	t.ok(FileAccess.file_exists(state_file), "main restored from backup")

	# Подмена payload без обновления checksum -> primary отклонён, использован backup
	var c2 = FocusController.new(clock, ForestRepository.new(SaveStore.new(state_file)))
	c2.reconcile()
	c2.start_focus("birch", 1500000)
	clock.advance(1500000)
	c2.reconcile()
	c2.free()
	t.eq(_reload_tree_count(state_file), 3, "after third save main holds 3 trees")
	var primary_text := FileAccess.get_file_as_string(state_file)
	var env: Dictionary = JSON.parse_string(primary_text)
	env["state"]["settings"]["notifications_enabled"] = not bool(env["state"]["settings"]["notifications_enabled"])
	var f2 := FileAccess.open(state_file, FileAccess.WRITE)
	f2.store_string(JSON.stringify(env))
	f2.close()
	var store3 = SaveStore.new(state_file)
	var loaded3: Dictionary = store3.load_state()
	t.eq(loaded3.get("source", ""), "backup", "checksum mismatch -> backup used")
	t.eq(loaded3.get("recovered_corrupt", false), true, "checksum mismatch -> recovered_corrupt")
	t.eq(loaded3.get("state", {}).get("settings", {}).get("notifications_enabled", false), true, "backup settings restored (tamper ignored)")
	t.eq(int(loaded3.get("state", {}).get("forest", {}).get("trees", []).size()), 2, "backup holds previous commit with 2 trees")
	t.end()


func _reload_tree_count(state_file: String) -> int:
	var repo := ForestRepository.new(SaveStore.new(state_file))
	repo.load()
	return repo.get_tree_count()


func _storage_rollback(t) -> void:
	t.begin("S-D04-rollback", "Сбой записи не меняет память/диск; чужой session_id/версия политики отвергаются")
	var dir: String = t.store_dir("storage_rollback")
	var state_file: String = _state_file(dir)
	var clock = TestClock.new()
	var failing = FailingStore.new(state_file)
	var repo := ForestRepository.new(failing)
	var c = FocusController.new(clock, repo)

	# Сбой записи на старте: память и диск не меняются.
	failing.fail = true
	var failed_start: Dictionary = c.start_focus("pine", 1500000)
	t.eq(failed_start.get("ok", true), false, "start fails when save_state fails")
	t.eq(failed_start.get("error", ""), "persist_failed", "start error persist_failed")
	t.eq(c.get_state_name(), "idle", "rollback: fsm stays idle")
	t.ok(c.get_snapshot().active_session == null, "rollback: no active session in memory")
	t.ok(not FileAccess.file_exists(state_file), "rollback: no state file written")
	failing.fail = false

	var start: Dictionary = c.start_focus("pine", 1500000)
	t.ok(start.get("ok", false), "start committed after storage recovers", str(start.get("error", "")))
	var sid: String = str(start.session.id)

	# Неизвестный session_id и несовместимая версия политики отвергаются.
	t.eq(repo.commit_completed("unknown_session", 0).get("ok", true), false, "unknown session_id rejected")
	t.eq(repo.commit_completed("unknown_session", 0).get("error", ""), "unknown_session", "unknown session error")
	var bad_ver: Dictionary = repo.commit_completed(sid, clock.wall_ms, {"version": "R99@9"})
	t.eq(bad_ver.get("ok", true), false, "unknown reward policy version rejected")
	t.eq(bad_ver.get("error", ""), "unknown_policy_version", "error unknown_policy_version")
	t.eq(repo.get_tree_count(), 0, "rejected commit leaves forest untouched")
	t.ok(repo.get_active_session() != null, "rejected commit keeps active session")

	# Сбой записи на завершении: память и диск остаются focusing, без деревьев.
	clock.advance(1500000)
	failing.fail = true
	var failed_done: Dictionary = c.reconcile()
	t.eq(failed_done.get("changed", true), false, "completion fails when save_state fails")
	t.eq(failed_done.get("error", ""), "persist_failed", "completion error persist_failed")
	t.eq(c.get_state_name(), "focusing", "rollback: fsm remains focusing")
	t.eq(c.get_snapshot().tree_count, 0, "rollback: memory has no trees")
	t.ok(c.get_snapshot().active_session != null, "rollback: active session still in memory")
	failing.fail = false
	var on_disk: Dictionary = SaveStore.new(state_file).load_state()
	t.eq(str(on_disk.state.active_session.status), "focusing", "rollback: disk still has focusing active session")
	t.eq(int(on_disk.state.forest.trees.size()), 0, "rollback: disk has no trees")
	t.eq(on_disk.state.sessions.size(), 0, "rollback: disk has no terminal history")

	# Повтор после восстановления записи: ровно 1 дерево; дубль идемпотентен.
	var done: Dictionary = c.reconcile()
	t.eq(done.get("outcome", ""), "completed", "retry after storage recovers completes")
	t.eq(c.get_snapshot().tree_count, 1, "retry awards exactly 1 tree")
	t.eq(c.get_history().size(), 1, "history has 1 completed session")
	var dup: Dictionary = repo.commit_completed(sid, clock.wall_ms)
	t.eq(dup.get("idempotent", false), true, "duplicate completion idempotent")
	t.eq(int(dup.get("reward_count", -1)), 1, "duplicate completion keeps reward_count 1")
	t.eq(repo.get_tree_count(), 1, "duplicate completion no extra tree")
	t.eq(repo.commit_cancelled(sid, "user", clock.wall_ms).get("outcome", ""), "completed", "cancel after completion returns stored completed outcome")
	t.eq(repo.get_tree_count(), 1, "cancel after completion does not change forest")

	# Начало сессии с невалидными данными отвергается репозиторием.
	var bad_begin: Dictionary = repo.begin_session({"id": "bad", "planned_ms": 0, "start_utc_ms": 1, "species": "pine"})
	t.eq(bad_begin.get("ok", true), false, "invalid planned_ms rejected by begin_session")
	t.eq(bad_begin.get("error", ""), "invalid_duration", "begin_session invalid_duration")
	c.free()
	t.end()


func _reward_policy_direct(t) -> void:
	t.begin("S-R01", "RewardPolicy R01: граничные значения и ошибки")
	var r1: Dictionary = RewardPolicy.apply(0, 1_499_999)
	t.eq(r1.get("ok", false), true, "24:59 valid")
	t.eq(int(r1.get("reward_count", -1)), 0, "24:59 -> 0 rewards")
	t.eq(int(r1.get("new_remainder_ms", -1)), 1_499_999, "24:59 -> remainder 1_499_999")
	var r2: Dictionary = RewardPolicy.apply(900_000, 600_000)
	t.eq(int(r2.get("reward_count", -1)), 1, "15m remainder + 10m -> 1 reward")
	t.eq(int(r2.get("new_remainder_ms", -1)), 0, "15m remainder + 10m -> remainder 0")
	t.eq(r2.get("version", ""), "R01@1", "policy version R01@1")
	var r3: Dictionary = RewardPolicy.apply(-1, 1_500_000)
	t.eq(r3.get("error", ""), "invalid_remainder", "negative remainder rejected")
	var r4: Dictionary = RewardPolicy.apply(RewardPolicy.UNIT_MS, 1_500_000)
	t.eq(r4.get("error", ""), "invalid_remainder", "remainder >= unit rejected")
	var r5: Dictionary = RewardPolicy.apply(0, 0)
	t.eq(r5.get("error", ""), "invalid_duration", "zero duration rejected")
	var r6: Dictionary = RewardPolicy.apply(0, 1_500_000, "R99@9")
	t.eq(r6.get("error", ""), "unknown_policy_version", "unknown policy version rejected")
	t.end()
