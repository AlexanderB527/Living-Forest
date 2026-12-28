extends RefCounted
## StateCodec, SaveStore, SaveState и ForestRepository: контракт этапа 002.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const MIN := 60_000
const BASE := 1_700_000_000_000


class FailingStore extends SaveStore:
	var fail: bool = true

	func _init(path: String) -> void:
		super(path)

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


static func _dir(t, name: String) -> String:
	var path: String = t.unique_dir(name)
	t.remove_dir_recursive(path)
	return path


static func _path(t, name: String) -> String:
	return _dir(t, name) + "/state.json"


static func _new_repo(state_path: String, store = null) -> ForestRepository:
	var s = store if store != null else SaveStore.new(state_path)
	var repo := ForestRepository.new(s)
	repo.load()
	return repo


static func _session(id: String, planned_ms: int, start: int, boot: String = "boot-a", mono: int = 1000, species: String = "pine", category: String = "") -> Dictionary:
	var s := {
		"id": id,
		"planned_ms": planned_ms,
		"start_utc_ms": start,
		"deadline_utc_ms": start + planned_ms,
		"end_utc_ms": -1,
		"zone_id": "Europe/Moscow",
		"species": species,
		"category_id": category,
		"status": "focusing",
		"monotonic_anchor_ms": mono,
		"boot_id": boot,
		"reward_policy_version": "R01@1",
	}
	return s


static func run(t) -> void:
	run_codec_and_store(t)
	run_repository(t)


static func run_codec_and_store(t) -> void:
	t.begin("codec/roundtrip and checksum")
	var state := SaveState.empty(42)
	var text := StateCodec.encode(state)
	var decoded := StateCodec.decode(text)
	t.check(decoded.ok, "decode ok: %s" % str(decoded.error))
	t.eq(decoded.state.forest.seed, 42, "seed roundtrip")
	t.eq(decoded.state.settings.focus_duration_ms, 1_500_000, "settings roundtrip")
	t.eq(StateCodec.checksum(state), StateCodec.checksum(decoded.state), "checksum stable after roundtrip")
	var reordered := {"b": 2, "a": {"y": 1.0, "x": 2}}
	var reordered2 := {"a": {"x": 2.0, "y": 1}, "b": 2.0}
	t.eq(StateCodec.checksum(reordered), StateCodec.checksum(reordered2), "canonical key order and int normalization")
	t.check(not StateCodec.decode("not json").ok, "garbage rejected")
	t.eq(StateCodec.decode("not json").error, "invalid_json", "garbage error code")
	t.check(not StateCodec.decode("{}").ok, "empty envelope rejected")
	var tampered_text := text.replace("42", "43")
	var tampered := StateCodec.decode(tampered_text)
	t.check(not tampered.ok, "tampered rejected")
	t.eq(tampered.error, "checksum_mismatch", "tamper error code")
	var bad_schema = JSON.parse_string(text)
	bad_schema.schema_version = 99
	var bad_schema_res := StateCodec.decode(JSON.stringify(bad_schema))
	t.eq(bad_schema_res.error, "unsupported_schema", "schema 99 rejected")
	var bad_state = JSON.parse_string(text)
	bad_state.state.active_session = {"id": "x", "status": "completed"}
	bad_state.checksum = StateCodec.checksum(bad_state.state)
	var bad_state_res := StateCodec.decode(JSON.stringify(bad_state))
	t.check(not bad_state_res.ok, "invalid state rejected by codec")
	t.eq(bad_state_res.error, "invalid_state", "invalid_state error code")

	t.begin("store/fresh and save main")
	var path := _path(t, "store_basic")
	var store := SaveStore.new(path)
	var fresh := store.load_state()
	t.eq(fresh.ok, false, "fresh ok false")
	t.eq(fresh.source, "fresh", "fresh source")
	t.eq(fresh.recovered_corrupt, false, "no corrupt on fresh")
	t.eq(fresh.state, {}, "fresh state empty dict")
	t.check(not FileAccess.file_exists(path), "fresh load does not create file")
	var seed_state := SaveState.empty(42)
	t.check(store.save_state(seed_state), "first save ok")
	t.check(FileAccess.file_exists(path), "main exists")
	t.check(not FileAccess.file_exists(path + ".tmp"), "tmp cleaned")
	t.check(FileAccess.file_exists(path + ".bak"), "bak created after first successful write")
	var first_bak := StateCodec.decode(FileAccess.get_file_as_string(path + ".bak"))
	t.check(first_bak.ok, "first bak is valid envelope")
	t.eq(first_bak.state.forest.seed, 42, "first bak holds first state")
	var loaded := store.load_state()
	t.check(loaded.ok, "load ok")
	t.eq(loaded.source, "main", "source main")
	t.eq(loaded.state.forest.seed, 42, "seed persisted")

	t.begin("store/corrupt main after first write -> backup keeps data")
	var path_first := _path(t, "store_first_backup")
	var store_first := SaveStore.new(path_first)
	t.check(store_first.save_state(SaveState.empty(77)), "first write ok")
	t.check(FileAccess.file_exists(path_first + ".bak"), "bak exists after very first write")
	var first_corrupt := FileAccess.open(path_first, FileAccess.WRITE)
	first_corrupt.store_string("broken first main")
	first_corrupt.close()
	var first_recovered := store_first.load_state()
	t.check(first_recovered.ok, "recovered from first-write backup")
	t.eq(first_recovered.source, "backup", "source backup")
	t.eq(first_recovered.recovered_corrupt, true, "corrupt flagged")
	t.eq(first_recovered.state.forest.seed, 77, "no data loss after first write corruption")
	t.check(FileAccess.file_exists(path_first), "main restored from backup after first commit corruption")
	var main_restored := store_first.load_state()
	t.eq(main_restored.source, "main", "restored main is valid and loaded as main")
	t.eq(main_restored.state.forest.seed, 77, "restored main keeps same state")
	# Повторная запись сохраняет ротацию: новый main=78, .bak=предыдущий 77.
	t.check(store_first.save_state(SaveState.empty(78)), "second save ok")
	var main_after_second := StateCodec.decode(FileAccess.get_file_as_string(path_first))
	var bak_after_second := StateCodec.decode(FileAccess.get_file_as_string(path_first + ".bak"))
	t.eq(main_after_second.state.forest.seed, 78, "second save updates main")
	t.eq(bak_after_second.state.forest.seed, 77, "second save rotates previous main into bak")
	t.remove_dir_recursive("user://_lf_unit_tests/store_first_backup")

	t.begin("store/invalid state rejected without touching disk")
	var before_text := FileAccess.get_file_as_string(path)
	var bad_save := SaveState.empty(1)
	bad_save.reward_policy_version = "R01@9"
	t.check(not store.save_state(bad_save), "invalid state save rejected")
	t.eq(FileAccess.get_file_as_string(path), before_text, "disk untouched")
	t.eq(store.last_error, "unknown_policy_version", "validation error exposed")

	t.begin("store/rotation main -> bak")
	var state2 := SaveState.empty(2)
	t.check(store.save_state(state2), "second save ok")
	t.check(FileAccess.file_exists(path + ".bak"), "bak exists after second save")
	t.eq(store.load_state().source, "main", "loads main")
	t.eq(store.load_state().state.forest.seed, 2, "main is newest")
	var bak_decoded := StateCodec.decode(FileAccess.get_file_as_string(path + ".bak"))
	t.eq(bak_decoded.state.forest.seed, 42, "bak is previous")

	t.begin("store/corrupt main -> backup + quarantine")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{\"schema_version\":1,\"checksum\":\"x\"")
	f.close()
	var rec := store.load_state()
	t.check(rec.ok, "recovered ok")
	t.eq(rec.source, "backup", "source backup")
	t.eq(rec.recovered_corrupt, true, "recovered_corrupt true")
	t.eq(rec.state.forest.seed, 42, "backup state returned")
	var corrupt_files := _corrupt_files(path)
	t.check(corrupt_files.size() >= 1, "corrupt copy preserved")
	t.eq(store.load_state().source, "main", "main restored from backup")
	t.eq(store.load_state().state.forest.seed, 42, "restored main content")

	t.begin("store/corrupt checksum main -> backup")
	var good_main := FileAccess.get_file_as_string(path)
	var tamper_envelope = JSON.parse_string(good_main)
	tamper_envelope.state.forest.seed = 777
	var tf := FileAccess.open(path, FileAccess.WRITE)
	tf.store_string(JSON.stringify(tamper_envelope))
	tf.close()
	var rec_cs := store.load_state()
	t.eq(rec_cs.source, "backup", "checksum mismatch falls back to backup")
	t.eq(rec_cs.recovered_corrupt, true, "checksum mismatch flagged corrupt")
	t.check(corrupt_files.size() >= 1, "corrupt preserved")

	t.begin("store/all corrupt -> fresh and quarantined")
	var path_bad := _path(t, "store_bad")
	var store_bad := SaveStore.new(path_bad)
	var s_bad := SaveState.empty(9)
	store_bad.save_state(s_bad)
	var g := FileAccess.open(path_bad, FileAccess.WRITE)
	g.store_string("broken")
	g.close()
	var g2 := FileAccess.open(path_bad + ".bak", FileAccess.WRITE)
	g2.store_string("broken backup")
	g2.close()
	var fresh_bad := store_bad.load_state()
	t.eq(fresh_bad.ok, false, "no valid state")
	t.eq(fresh_bad.source, "fresh", "source fresh")
	t.eq(fresh_bad.recovered_corrupt, true, "corrupt flagged")
	t.eq(fresh_bad.state, {}, "fresh state empty dict")
	t.check(_corrupt_files(path_bad).size() >= 2, "both corrupt files preserved")
	t.check(not FileAccess.file_exists(path_bad), "no main written before save")
	t.check(not FileAccess.file_exists(path_bad + ".tmp"), "invalid tmp ignored/not present")

	t.begin("store/tmp not used when main valid")
	var path_tmp := _path(t, "store_tmp")
	var store_tmp := SaveStore.new(path_tmp)
	var s_tmp := SaveState.empty(5)
	store_tmp.save_state(s_tmp)
	var tmp_f := FileAccess.open(path_tmp + ".tmp", FileAccess.WRITE)
	tmp_f.store_string("garbage tmp")
	tmp_f.close()
	var tmp_load := store_tmp.load_state()
	t.eq(tmp_load.source, "main", "valid main wins")
	t.eq(tmp_load.state.forest.seed, 5, "main state returned")

	for d in ["store_basic", "store_bad", "store_tmp"]:
		t.remove_dir_recursive("user://_lf_unit_tests/" + d)


static func _corrupt_files(path: String) -> Array:
	var found: Array = []
	var base := path.get_base_dir()
	var prefix := path.get_file() + ".corrupt-"
	var dir := DirAccess.open(base)
	if dir == null:
		return found
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.begins_with(prefix):
			found.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	return found


static func run_repository(t) -> void:
	t.begin("repo/begin session")
	var path := _path(t, "repo_basic")
	var repo := _new_repo(path)
	t.eq(repo.get_active_session(), null, "no active session initially")
	t.eq(repo.get_tree_count(), 0, "no trees")
	t.eq(repo.get_remainder_ms(), 0, "no remainder")
	var begin_res := repo.begin_session(_session("s1", 25 * MIN, BASE, "boot-a", 1000, "oak", "study"), {"selected_species": "oak", "selected_category_id": "study", "focus_duration_ms": 25 * MIN})
	t.check(begin_res.ok, "begin ok")
	t.eq(repo.get_active_session().id, "s1", "active session stored")
	t.eq(repo.get_active_session().status, "focusing", "active focusing")
	t.eq(repo.get_active_session().deadline_utc_ms, BASE + 25 * MIN, "deadline")
	t.eq(repo.get_active_session().boot_id, "boot-a", "boot stored")
	t.eq(repo.get_settings().selected_species, "oak", "selected species saved")
	t.eq(repo.get_settings().selected_category_id, "study", "selected category saved")
	t.eq(repo.get_settings().focus_duration_ms, 25 * MIN, "duration saved")
	t.eq(repo.get_sessions().size(), 0, "active not in history")
	var second_begin := repo.begin_session(_session("s2", 25 * MIN, BASE + 1000))
	t.check(not second_begin.ok, "second active rejected")
	t.eq(second_begin.error, "already_focusing", "already_focusing error")
	var dup_begin := _new_repo(_path(t, "repo_dup"))
	dup_begin.begin_session(_session("dup", 25 * MIN, BASE))
	dup_begin.commit_completed("dup", BASE + 25 * MIN)
	var dup2 := dup_begin.begin_session(_session("dup", 25 * MIN, BASE + 30 * MIN))
	t.check(not dup2.ok, "duplicate session id rejected")
	dup2 = dup_begin.begin_session(_session("", 25 * MIN, BASE + 30 * MIN))
	t.check(dup2.ok and dup2.session.id != "", "empty id auto-generated")
	dup_begin.commit_cancelled(dup2.session.id, "user", BASE + 31 * MIN, "user")

	t.begin("repo/reload keeps active session")
	var repo_reload := _new_repo(path)
	t.eq(repo_reload.get_active_session().id, "s1", "active persisted")
	t.eq(repo_reload.get_active_session().planned_ms, 25 * MIN, "planned int after JSON")
	t.eq(repo_reload.get_active_session().start_utc_ms, BASE, "start int after JSON")

	t.begin("repo/complete 25m awards one tree atomically")
	var done := repo_reload.commit_completed("s1", BASE + 25 * MIN)
	t.check(done.ok, "complete ok")
	t.eq(done.idempotent, false, "not idempotent first time")
	t.eq(done.outcome, "completed", "outcome completed")
	t.eq(done.reward_count, 1, "reward_count 1")
	t.eq(done.reward_ids, ["tree:s1:0"], "reward_ids are tree ids")
	t.eq(done.reward_remainder_ms, 0, "remainder 0")
	t.eq(done.end_utc_ms, BASE + 25 * MIN, "end = deadline")
	t.eq(done.session.status, "completed", "session completed")
	t.eq(done.session.successful_ms, 25 * MIN, "derived successful_ms = planned")
	t.eq(repo_reload.get_active_session(), null, "active cleared")
	t.eq(repo_reload.get_sessions().size(), 1, "history has one record")
	t.eq(repo_reload.get_tree_count(), 1, "one tree in forest")
	var tree: Dictionary = repo_reload.get_forest().trees[0]
	t.eq(tree.id, "tree:s1:0", "tree id format")
	t.eq(tree.reward_session_id, "s1", "tree session link")
	t.eq(tree.ordinal, 0, "tree ordinal")
	t.eq(tree.species, "oak", "tree species")
	t.eq(tree.planted_utc_ms, BASE + 25 * MIN, "tree planted at deadline")
	t.check(tree.x >= -12.0 and tree.x <= 12.0 and tree.z >= -12.0 and tree.z <= 12.0, "tree within bounds")
	var repo_after := _new_repo(path)
	t.eq(repo_after.get_tree_count(), 1, "tree persisted")
	t.eq(repo_after.get_session("s1").status, "completed", "completed persisted")
	t.eq(repo_after.get_session("s1").reward_ids, ["tree:s1:0"], "reward ids persisted")
	t.eq(repo_after.get_settings().selected_species, "oak", "settings preserved through commit_completed")

	t.begin("repo/idempotent complete and unknown ids")
	var repeat := repo_after.commit_completed("s1", BASE + 25 * MIN)
	t.check(repeat.ok, "repeat ok")
	t.eq(repeat.idempotent, true, "idempotent flag")
	t.eq(repeat.reward_count, 1, "same reward count returned")
	t.eq(repeat.reward_ids, ["tree:s1:0"], "same reward ids returned")
	t.eq(repo_after.get_tree_count(), 1, "no extra tree")
	t.eq(repo_after.get_remainder_ms(), 0, "remainder unchanged")
	var unknown := repo_after.commit_completed("missing", BASE)
	t.check(not unknown.ok, "unknown session rejected")
	t.eq(unknown.error, "unknown_session", "unknown_session code")
	var unknown_cancel := repo_after.commit_cancelled("missing", "user", BASE, "user")
	t.eq(unknown_cancel.error, "unknown_session", "unknown cancel rejected")

	t.begin("repo/cancel keeps forest and remainder")
	var dir_cancel := _path(t, "repo_cancel")
	var rc := _new_repo(dir_cancel)
	rc.begin_session(_session("p1", 15 * MIN, BASE))
	rc.commit_completed("p1", BASE + 15 * MIN)
	var forest_before := rc.get_forest()
	rc.begin_session(_session("c1", 25 * MIN, BASE + 20 * MIN, "boot-a", 1000, "birch"))
	var cancelled := rc.commit_cancelled("c1", "user", BASE + 30 * MIN, "user")
	t.check(cancelled.ok, "cancel ok")
	t.eq(cancelled.outcome, "cancelled", "outcome cancelled")
	t.eq(cancelled.session.status, "cancelled", "status cancelled")
	t.eq(cancelled.session.cancel_reason, "user", "cancel_reason user")
	t.eq(cancelled.session.end_utc_ms, BASE + 30 * MIN, "cancel end now")
	t.eq(cancelled.session.successful_ms, 0, "cancelled successful_ms 0")
	t.eq(cancelled.session.reward_count, 0, "cancelled reward_count 0")
	t.eq(cancelled.session.reward_ids, [], "cancelled reward_ids empty")
	t.eq(cancelled.reward_remainder_ms, 15 * MIN, "remainder returned")
	t.eq(rc.get_forest(), forest_before, "forest and remainder byte-equal after cancel")
	t.eq(rc.get_active_session(), null, "active cleared")
	t.eq(rc.get_sessions().size(), 2, "cancelled fact in history")
	var cancel_again := rc.commit_cancelled("c1", "user", BASE + 31 * MIN, "user")
	t.check(cancel_again.ok and cancel_again.idempotent, "repeat cancel idempotent")
	t.eq(cancel_again.outcome, "cancelled", "repeat outcome cancelled")
	t.eq(rc.get_forest(), forest_before, "repeat cancel no changes")
	var complete_cancelled := rc.commit_completed("c1", BASE + 60 * MIN)
	t.check(not complete_cancelled.ok, "cannot complete cancelled")
	t.eq(complete_cancelled.error, "already_cancelled", "already_cancelled code")

	t.begin("repo/cancel after completed returns saved success")
	rc.begin_session(_session("d1", 25 * MIN, BASE + 40 * MIN))
	rc.commit_completed("d1", BASE + 65 * MIN)
	var trees_after_d1 := rc.get_forest()
	var cancel_completed := rc.commit_cancelled("d1", "user", BASE + 66 * MIN, "user")
	t.check(cancel_completed.ok, "cancel on completed returns ok")
	t.eq(cancel_completed.idempotent, true, "idempotent true")
	t.eq(cancel_completed.outcome, "completed", "outcome completed (deadline priority)")
	t.eq(rc.get_forest(), trees_after_d1, "forest untouched")
	t.eq(rc.get_session("d1").status, "completed", "session stays completed")

	t.begin("repo/clock anomaly cancel end = start")
	rc.begin_session(_session("a1", 25 * MIN, BASE + 100 * MIN))
	var anomaly := rc.commit_cancelled("a1", "clock_anomaly", BASE - 5000, "clock_anomaly")
	t.check(anomaly.ok, "anomaly cancel ok")
	t.eq(anomaly.session.cancel_reason, "clock_anomaly", "reason clock_anomaly")
	t.eq(anomaly.session.end_utc_ms, BASE + 100 * MIN, "end = start_utc_ms for anomaly")
	t.eq(anomaly.session.successful_ms, 0, "anomaly no minutes")

	t.begin("repo/remainder sequences 15+10, 40+10, 50")
	var dir_seq := _path(t, "repo_seq")
	var rs := _new_repo(dir_seq)
	var a1: String = rs.begin_session(_session("q15", 15 * MIN, BASE)).session.id
	var r15 := rs.commit_completed(a1, BASE + 15 * MIN)
	t.eq(r15.reward_count, 0, "15 -> 0")
	t.eq(rs.get_remainder_ms(), 15 * MIN, "15 remainder")
	var a2: String = rs.begin_session(_session("q10", 10 * MIN, BASE + 20 * MIN)).session.id
	var r10 := rs.commit_completed(a2, BASE + 30 * MIN)
	t.eq(r10.reward_count, 1, "15+10 -> 1")
	t.eq(r10.reward_ids, ["tree:q10:0"], "tree id q10 ordinal 0")
	t.eq(rs.get_remainder_ms(), 0, "remainder 0")
	var b1: String = rs.begin_session(_session("q40", 40 * MIN, BASE + 40 * MIN, "boot-a", 1000, "oak")).session.id
	var r40 := rs.commit_completed(b1, BASE + 80 * MIN)
	t.eq(r40.reward_count, 1, "40 -> 1")
	t.eq(rs.get_remainder_ms(), 15 * MIN, "40 remainder 15")
	var old_trees: Array = rs.get_forest().trees.duplicate(true)
	var b2: String = rs.begin_session(_session("q40b", 10 * MIN, BASE + 90 * MIN)).session.id
	var r40b := rs.commit_completed(b2, BASE + 100 * MIN)
	t.eq(r40b.reward_count, 1, "40+10 -> 2nd")
	t.eq(r40b.reward_ids, ["tree:q40b:0"], "second tree id")
	t.eq(rs.get_remainder_ms(), 0, "remainder spent")
	t.eq(rs.get_tree_count(), 3, "three trees total")
	var c1: String = rs.begin_session(_session("q50", 50 * MIN, BASE + 110 * MIN, "boot-a", 1000, "birch")).session.id
	var r50 := rs.commit_completed(c1, BASE + 160 * MIN)
	t.eq(r50.reward_count, 2, "50 -> 2")
	t.eq(r50.reward_ids, ["tree:q50:0", "tree:q50:1"], "ordinals 0,1")
	t.eq(rs.get_tree_count(), 5, "five trees total")
	var new_trees: Array = rs.get_forest().trees.slice(3)
	t.eq(new_trees[0].species, "birch", "species birch")
	t.check(new_trees[0].x != new_trees[1].x or new_trees[0].z != new_trees[1].z, "distinct coordinates")
	t.eq(rs.get_forest().trees.slice(0, old_trees.size()), old_trees, "old trees unchanged")
	var ids := {}
	for tr in rs.get_forest().trees:
		ids[tr.id] = true
	t.eq(ids.size(), 5, "all tree ids unique")

	t.begin("repo/policy version enforcement")
	var dir_ver := _path(t, "repo_ver")
	var rv := _new_repo(dir_ver)
	rv.begin_session(_session("v1", 25 * MIN, BASE))
	var bad_ver := rv.commit_completed("v1", BASE + 25 * MIN, {"version": "R01@9"})
	t.check(not bad_ver.ok, "unknown policy version rejected")
	t.eq(bad_ver.error, "unknown_policy_version", "error code")
	t.eq(rv.get_active_session().id, "v1", "still focusing after rejected version")
	t.eq(rv.get_tree_count(), 0, "no award on rejected version")
	# begin_session нормализует версию к поддерживаемой R01@1 (на отдельном репозитории).
	var rv2 := _new_repo(_path(t, "repo_ver2"))
	var active_bad_version := _session("v2", 25 * MIN, BASE)
	active_bad_version["reward_policy_version"] = "R01@9"
	var begin_bad := rv2.begin_session(active_bad_version)
	t.check(begin_bad.ok, "begin normalizes version")
	t.eq(rv2.get_active_session().reward_policy_version, "R01@1", "stored version is current")

	t.begin("repo/anchor reanchor resumes by mono")
	var dir_anchor := _path(t, "repo_anchor")
	var ra := _new_repo(dir_anchor)
	ra.begin_session(_session("an1", 25 * MIN, BASE, "boot-a", 5000))
	var anchor_res := ra.update_session_anchor("an1", 0, "boot-b", 15 * MIN)
	t.check(anchor_res.ok, "anchor updated")
	t.eq(ra.get_active_session().boot_id, "boot-b", "new boot stored")
	var stored_anchor := int(ra.get_active_session().monotonic_anchor_ms)
	# elapsed = planned - remaining = 10m; anchor = 0 - 10m
	t.eq(stored_anchor, -10 * MIN, "anchor encodes already elapsed part")
	var still := TimePolicy.evaluate(25 * MIN, BASE, BASE + 25 * MIN, stored_anchor, "boot-b", BASE + 10 * MIN, 0, "boot-b")
	t.eq(still.decision, TimePolicy.Decision.CONTINUE, "continue right after reanchor")
	t.eq(still.remaining_ms, 15 * MIN, "remaining stays 15m at reanchor")
	var halfway := TimePolicy.evaluate(25 * MIN, BASE, BASE + 25 * MIN, stored_anchor, "boot-b", BASE + 10 * MIN, 5 * MIN, "boot-b")
	t.eq(halfway.remaining_ms, 10 * MIN, "remaining follows mono")
	var finished := TimePolicy.evaluate(25 * MIN, BASE, BASE + 25 * MIN, stored_anchor, "boot-b", BASE + 10 * MIN, 15 * MIN, "boot-b")
	t.eq(finished.decision, TimePolicy.Decision.COMPLETE, "completes after remaining mono time")
	t.eq(finished.end_utc_ms, BASE + 25 * MIN, "end deadline")

	t.begin("repo/rest persistence has no reward effects")
	var dir_rest := _path(t, "repo_rest")
	var rr := _new_repo(dir_rest)
	rr.begin_session(_session("f1", 25 * MIN, BASE))
	rr.commit_completed("f1", BASE + 25 * MIN)
	var forest_before_rest := rr.get_forest()
	var history_before_rest := rr.get_sessions()
	var rest := RestTimer.from_dict({"planned_ms": 5 * MIN, "start_utc_ms": BASE + 30 * MIN, "monotonic_anchor_ms": 10, "boot_id": "boot-a"})
	t.check(rr.set_rest(rest.to_dict()).ok, "set rest ok")
	t.eq(rr.get_active_rest().status, "resting", "rest persisted")
	t.eq(rr.get_active_rest().deadline_utc_ms, BASE + 35 * MIN, "rest deadline")
	var cleared := rr.clear_rest(BASE + 35 * MIN)
	t.check(cleared.ok, "clear rest ok")
	t.eq(cleared.rest.status, "rest_finished", "rest finished")
	t.eq(cleared.rest.end_utc_ms, BASE + 35 * MIN, "rest end stored")
	var cleared_again := rr.clear_rest(BASE + 36 * MIN)
	t.check(cleared_again.idempotent, "clear rest idempotent")
	t.eq(cleared_again.rest.end_utc_ms, BASE + 35 * MIN, "end unchanged by repeat")
	t.check(rr.clear_active_rest().ok, "clear active rest ok")
	t.eq(rr.get_active_rest(), null, "active rest removed")
	t.eq(rr.get_forest(), forest_before_rest, "rest does not change forest")
	t.eq(rr.get_sessions(), history_before_rest, "rest not in history")

	t.begin("repo/settings validation and persistence")
	var dir_set := _path(t, "repo_settings")
	var rset := _new_repo(dir_set)
	var upd := rset.update_settings({"rest_duration_ms": 600_000, "daily_goal_minutes": 120, "notifications_enabled": false, "selected_species": "birch"})
	t.check(upd.ok, "settings update ok")
	t.eq(upd.settings.rest_duration_ms, 600_000, "rest updated")
	var bad_unknown := rset.update_settings({"bogus": 1})
	t.check(not bad_unknown.ok, "unknown setting rejected")
	t.eq(bad_unknown.error, "unknown_setting", "unknown_setting code")
	var bad_dur := rset.update_settings({"focus_duration_ms": 0})
	t.eq(bad_dur.error, "invalid_duration", "invalid duration code")
	var bad_sp := rset.update_settings({"selected_species": "cactus"})
	t.eq(bad_sp.error, "invalid_species", "invalid species code")
	t.eq(rset.get_settings().rest_duration_ms, 600_000, "rejected patches do not change state")
	var rset2 := _new_repo(dir_set)
	t.eq(rset2.get_settings().daily_goal_minutes, 120, "settings persisted")
	t.eq(rset2.get_settings().selected_species, "birch", "species persisted")

	t.begin("repo/persist failure keeps memory unchanged")
	var dir_fail := _path(t, "repo_fail")
	var fail_store := FailingStore.new(dir_fail)
	var rf := _new_repo(dir_fail, fail_store)
	var fail_begin := rf.begin_session(_session("x1", 25 * MIN, BASE))
	t.check(not fail_begin.ok, "begin fails on write error")
	t.eq(fail_begin.error, "persist_failed", "persist_failed code")
	t.eq(rf.get_active_session(), null, "no active in memory")
	t.eq(rf.get_state().sessions.size(), 0, "no session in memory")
	fail_store.fail = false
	var ok_begin := rf.begin_session(_session("x1", 25 * MIN, BASE))
	t.check(ok_begin.ok, "begin succeeds when storage recovers")
	fail_store.fail = true
	var fail_done := rf.commit_completed("x1", BASE + 25 * MIN)
	t.check(not fail_done.ok, "complete fails on write error")
	t.eq(fail_done.error, "persist_failed", "persist_failed code")
	t.eq(rf.get_active_session().id, "x1", "still focusing in memory")
	t.eq(rf.get_tree_count(), 0, "no tree on failed commit")
	t.eq(rf.get_remainder_ms(), 0, "remainder unchanged on failed commit")
	var fail_cancel := rf.commit_cancelled("x1", "user", BASE + 10 * MIN, "user")
	t.check(not fail_cancel.ok, "cancel fails on write error")
	t.eq(rf.get_active_session().id, "x1", "still focusing after failed cancel")
	fail_store.fail = false
	var retry := rf.commit_completed("x1", BASE + 25 * MIN)
	t.check(retry.ok, "retry complete succeeds")
	t.eq(rf.get_tree_count(), 1, "exactly one tree after retry")
	t.eq(rf.commit_completed("x1", BASE + 25 * MIN).idempotent, true, "repeat after retry idempotent")
	t.eq(rf.get_tree_count(), 1, "still one tree")

	t.begin("repo/corrupt main recovery via repository")
	var dir_corrupt := _path(t, "repo_corrupt")
	var rx := _new_repo(dir_corrupt)
	rx.begin_session(_session("k1", 25 * MIN, BASE))
	rx.commit_completed("k1", BASE + 25 * MIN)
	rx.begin_session(_session("k2", 25 * MIN, BASE + 30 * MIN))
	rx.commit_completed("k2", BASE + 55 * MIN)
	var bad_f := FileAccess.open(dir_corrupt, FileAccess.WRITE)
	bad_f.store_string("{\"broken\":")
	bad_f.close()
	var rrec := ForestRepository.new(SaveStore.new(dir_corrupt))
	var load_info := rrec.load()
	t.eq(load_info.source, "backup", "source backup")
	t.eq(load_info.recovered_corrupt, true, "corrupt flagged")
	t.eq(rrec.get_tree_count(), 1, "backup keeps first earned tree")
	t.eq(rrec.get_session("k1").status, "completed", "first session intact in backup")
	t.eq(rrec.get_active_session().id, "k2", "backup snapshot has k2 focusing")
	# Восстановленный main валиден на следующем запуске.
	var rrec2 := ForestRepository.new(SaveStore.new(dir_corrupt))
	t.eq(rrec2.load().source, "main", "main restored after recovery")

	t.begin("repo/history order")
	var dir_hist := _path(t, "repo_hist")
	var rh := _new_repo(dir_hist)
	rh.begin_session(_session("h1", 25 * MIN, BASE))
	rh.commit_completed("h1", BASE + 25 * MIN)
	rh.begin_session(_session("h2", 25 * MIN, BASE + 100 * MIN))
	rh.commit_cancelled("h2", "user", BASE + 110 * MIN, "user")
	rh.begin_session(_session("h3", 25 * MIN, BASE + 200 * MIN))
	rh.commit_completed("h3", BASE + 225 * MIN)
	var history := rh.get_history()
	t.eq(history.size(), 3, "three terminal sessions")
	t.eq(history[0].id, "h3", "newest first")
	t.eq(history[1].id, "h2", "then h2")
	t.eq(history[2].id, "h1", "oldest last")
	var history_snapshot := rh.get_history()
	history_snapshot[0].status = "tampered"
	t.eq(rh.get_session("h3").status, "completed", "returned history is a copy")

	for d in ["repo_basic", "repo_dup", "repo_cancel", "repo_seq", "repo_ver", "repo_ver2", "repo_anchor", "repo_rest", "repo_settings", "repo_fail", "repo_corrupt", "repo_hist"]:
		t.remove_dir_recursive("user://_lf_unit_tests/" + d)
