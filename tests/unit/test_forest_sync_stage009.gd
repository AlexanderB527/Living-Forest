extends RefCounted
## Stage 009 ForestSync: marked test session plants 1 adult tree atomically/idempotently;
## ordinary R01/R02 sessions remain unchanged; SaveState/BackupCodec/legacy compatible.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const MIN := 60_000
const DAY := 86_400_000
const BASE_UTC := 1_700_000_000_000
const NOW := BASE_UTC + 2 * DAY
const ALL_SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]


class FailingStore extends SaveStore:
	var fail: bool = false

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


static func _state_file(t, name: String) -> String:
	return _dir(t, name) + "/state.json"


static func _new_repo(path: String) -> ForestRepository:
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	return repo


static func _session(id: String, species: String, start: int, planned_ms: int = 25 * MIN, is_test = null) -> Dictionary:
	var s := {
		"id": id, "planned_ms": planned_ms, "start_utc_ms": start,
		"deadline_utc_ms": start + planned_ms, "end_utc_ms": -1, "zone_id": "UTC",
		"species": species, "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 1000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	}
	if is_test != null:
		s["is_test"] = is_test
	return s


static func run(t) -> void:
	run_all_species_test_sessions(t)
	run_idempotency_atomicity_recovery(t)
	run_ordinary_unchanged(t)
	run_repository_explicit_marker(t)
	run_state_backup_compat(t)
	run_placement_adult_param(t)


static func run_all_species_test_sessions(t) -> void:
	t.begin("forestsync/test session plants 1 adult tree for all 9 species and persists")
	var path: String = _state_file(t, "fs_all9")
	var clock := FakeClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	var expected_species_order: Array = []
	for i in range(ALL_SPECIES.size()):
		var sp: String = ALL_SPECIES[i]
		var res: Dictionary = c.start_focus(sp, FocusController.TEST_DURATION_MS, "")
		t.check(res.ok, "%s 60s start ok" % sp)
		t.eq(bool(res.session.is_test), true, "%s session is_test true" % sp)
		var sid: String = str(res.session.id)
		var start_wall: int = clock.wall_ms
		clock.advance(FocusController.TEST_DURATION_MS)
		var rec: Dictionary = c.reconcile()
		t.eq(str(rec.get("outcome", "")), "completed", "%s 60s completed" % sp)
		var result: Dictionary = rec.result
		t.eq(int(result.reward_count), 1, "%s -> 1 tree" % sp)
		t.eq(result.reward_ids, ["tree:%s:0" % sid], "%s reward id" % sp)
		t.eq(int(result.reward_remainder_ms), 0, "%s test session leaves remainder unchanged" % sp)
		t.eq(bool(result.session.is_test), true, "%s result session is_test true" % sp)
		var snap: Dictionary = c.get_snapshot()
		t.eq(int(snap.tree_count), i + 1, "%s snapshot tree_count %d" % [sp, i + 1])
		t.eq(snap.forest.trees.size(), i + 1, "%s snapshot forest size %d" % [sp, i + 1])
		var tree: Dictionary = snap.forest.trees[i]
		expected_species_order.append(sp)
		t.eq(str(tree.species), sp, "%s planted tree species" % sp)
		t.eq(str(tree.id), "tree:%s:0" % sid, "%s planted tree id" % sp)
		t.eq(int(tree.growth_floor), ForestGrowth.FULL_AGE_MS, "%s growth_floor = 7 days" % sp)
		t.eq(int(tree.growth_floor), int(ForestGrowth.GROWTH_DAYS * ForestGrowth.DAY_MS), "%s growth_floor = GROWTH_DAYS*DAY_MS" % sp)
		t.eq(int(tree.planted_utc_ms), start_wall + FocusController.TEST_DURATION_MS, "%s planted at deadline" % sp)
		t.eq(int(tree.planted_utc_ms), int(result.session.end_utc_ms), "%s planted_utc_ms == end/deadline" % sp)
		t.eq(ForestGrowth.stage(int(tree.growth_floor)), 3, "%s tree is adult stage" % sp)
		var now_age: int = ForestGrowth.age_ms(int(tree.planted_utc_ms), clock.wall_ms, int(tree.growth_floor))
		t.eq(now_age, ForestGrowth.FULL_AGE_MS, "%s age floor holds full age at completion" % sp)
		t.eq(ForestGrowth.visual_scale(now_age, sp), float(ForestGrowth.BASE_SCALES[sp]), "%s visual scale is full adult" % sp)
		var tx: float = float(tree.x)
		var tz: float = float(tree.z)
		t.eq(str(ForestField.surface_at(tx, tz, int(snap.forest.seed), int(snap.forest.generator_version)).kind), "land", "%s tree on land" % sp)
		t.check(not ForestField.is_water(tx, tz, int(snap.forest.seed), int(snap.forest.generator_version)), "%s tree not in water" % sp)
		t.check(not ForestField.is_rock(tx, tz, int(snap.forest.seed), int(snap.forest.generator_version)), "%s tree not on rock" % sp)
		t.check(not TreePlacement.is_valid_position(snap.forest, tx, tz, sp), "%s occupied spot blocked" % sp)
		for j in range(i):
			var prev: Dictionary = snap.forest.trees[j]
			var dist: float = sqrt(pow(float(prev.x) - tx, 2) + pow(float(prev.z) - tz, 2))
			t.check(dist >= ForestConfig.MIN_TREE_DISTANCE_M - 0.0001, "%s no overlap with tree %d" % [sp, j])
	t.eq(c.get_history().size(), 9, "9 completed sessions in history")
	var hist_species: Array = []
	for h in c.get_history():
		hist_species.append(str(h.species))
		t.eq(bool(h.is_test), true, "history %s is_test" % str(h.species))
		t.eq(int(h.reward_count), 1, "history %s reward_count 1" % str(h.species))
	for sp in ALL_SPECIES:
		t.check(hist_species.has(sp), "history has species %s" % sp)
	var state: Dictionary = c.repository.get_state()
	t.check(SaveState.validate(state).ok, "state with 9 adult test trees valid")
	c.free()

	var reloaded := FocusController.new(FakeClock.new(), ForestRepository.new(SaveStore.new(path)), null)
	var rsnap: Dictionary = reloaded.get_snapshot()
	t.eq(int(rsnap.tree_count), 9, "reload keeps 9 trees")
	t.eq(rsnap.forest.trees.size(), 9, "reload forest size 9")
	for i in range(ALL_SPECIES.size()):
		var sp2: String = ALL_SPECIES[i]
		var tr: Dictionary = rsnap.forest.trees[i]
		t.eq(str(tr.species), sp2, "reload tree %d species %s" % [i, sp2])
		t.eq(int(tr.growth_floor), ForestGrowth.FULL_AGE_MS, "reload tree %d adult floor" % i)
		t.eq(int(tr.planted_utc_ms), BASE_UTC + (i + 1) * FocusController.TEST_DURATION_MS, "reload tree %d planted_utc" % i)
	t.eq(reloaded.get_history().size(), 9, "reload keeps 9 history sessions")
	t.eq(bool(reloaded.get_history()[0].is_test), true, "reload history is_test")
	t.eq(reloaded.get_snapshot().reward_remainder_ms, 0, "reload remainder unchanged")
	reloaded.free()
	t.remove_dir_recursive(_dir(t, "fs_all9"))


static func run_idempotency_atomicity_recovery(t) -> void:
	t.begin("forestsync/test session atomic write, idempotent repeat, kill recovery, cancel")
	# Write failure: no partial tree, still focusing, retry succeeds once.
	var path_f: String = _state_file(t, "fs_fail")
	var store := FailingStore.new(path_f)
	var repo := ForestRepository.new(store)
	repo.load()
	var clock := FakeClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var fc := FocusController.new(clock, repo, null)
	var start: Dictionary = fc.start_focus("maple", FocusController.TEST_DURATION_MS, "")
	t.check(start.ok, "fail-case test start ok")
	var sid: String = str(start.session.id)
	var forest_before: Dictionary = fc.get_snapshot().forest.duplicate(true)
	clock.advance(FocusController.TEST_DURATION_MS)
	store.fail = true
	var failed: Dictionary = fc.reconcile()
	t.check(not bool(failed.get("changed", true)), "write failure does not complete")
	t.eq(str(failed.get("error", "")), "persist_failed", "persist_failed surfaced")
	t.eq(fc.get_state_name(), "focusing", "still focusing after failed persist")
	t.eq(fc.get_snapshot().tree_count, 0, "no partial tree in memory")
	t.eq(fc.get_snapshot().forest, forest_before, "forest unchanged after failed persist")
	t.eq(fc.repository.get_active_session().id, sid, "active test session kept")
	var fail_reload := ForestRepository.new(SaveStore.new(path_f))
	fail_reload.load()
	t.eq(fail_reload.get_tree_count(), 0, "disk has no partial tree")
	t.eq(fail_reload.get_active_session().is_test, true, "disk active session keeps is_test")
	t.eq(fail_reload.get_active_session().status, "focusing", "disk active still focusing")
	store.fail = false
	var retry: Dictionary = fc.reconcile()
	t.check(bool(retry.get("changed", false)), "retry completes test session")
	t.eq(fc.get_state_name(), "completed", "completed after retry")
	t.eq(fc.get_snapshot().tree_count, 1, "exactly one adult tree after retry")
	t.eq(fc.get_snapshot().forest.trees[0].growth_floor, ForestGrowth.FULL_AGE_MS, "retry tree adult")
	t.eq(fc.get_snapshot().forest.trees[0].species, "maple", "retry tree species maple")
	# Repeated commit/reconcile idempotent: no second tree/remainder/session.
	var repeat_reconcile: Dictionary = fc.reconcile()
	t.eq(bool(repeat_reconcile.get("changed", true)), false, "repeat reconcile no change")
	var repeat_commit: Dictionary = fc.repository.commit_completed(sid, BASE_UTC + MIN)
	t.check(repeat_commit.ok and bool(repeat_commit.get("idempotent", false)), "repeat commit idempotent")
	t.eq(int(repeat_commit.reward_count), 1, "repeat commit same reward_count")
	t.eq(fc.get_snapshot().tree_count, 1, "repeat commit no extra tree")
	t.eq(fc.get_history().size(), 1, "repeat commit no extra history")
	fc.free()
	t.remove_dir_recursive(_dir(t, "fs_fail"))

	# Kill before deadline, restart preserves is_test, reconcile after deadline plants adult once.
	var path_k: String = _state_file(t, "fs_kill")
	var clock_k := FakeClock.new()
	clock_k.wall_ms = BASE_UTC
	clock_k.mono_value = 0
	var k1 := FocusController.new(clock_k, ForestRepository.new(SaveStore.new(path_k)), null)
	var ks: Dictionary = k1.start_focus("willow", FocusController.TEST_DURATION_MS, "")
	var ksid: String = str(ks.session.id)
	k1.free()
	var clock_k2 := FakeClock.new()
	clock_k2.wall_ms = BASE_UTC + FocusController.TEST_DURATION_MS + 5_000
	clock_k2.mono_value = 0
	clock_k2.boot = "boot-b"
	var k2 := FocusController.new(clock_k2, ForestRepository.new(SaveStore.new(path_k)), null)
	t.eq(k2.get_state_name(), "focusing", "killed test session restored focusing")
	t.eq(bool(k2.get_snapshot().active_session.is_test), true, "restored active test session keeps is_test")
	var krec: Dictionary = k2.reconcile()
	t.eq(str(krec.get("outcome", "")), "completed", "restored test session completes after deadline")
	t.eq(k2.get_snapshot().tree_count, 1, "restored test session plants 1 tree")
	t.eq(str(k2.get_snapshot().forest.trees[0].id), "tree:%s:0" % ksid, "restored tree id")
	t.eq(int(k2.get_snapshot().forest.trees[0].growth_floor), ForestGrowth.FULL_AGE_MS, "restored tree adult")
	t.eq(int(k2.get_snapshot().forest.trees[0].planted_utc_ms), BASE_UTC + FocusController.TEST_DURATION_MS, "restored tree planted at deadline")
	t.eq(k2.get_snapshot().reward_remainder_ms, 0, "restored test session remainder unchanged")
	k2.free()
	t.remove_dir_recursive(_dir(t, "fs_kill"))

	# Cancel marked test session: no tree, no remainder change, history keeps is_test.
	var path_c: String = _state_file(t, "fs_cancel")
	var clock_c := FakeClock.new()
	clock_c.wall_ms = BASE_UTC
	clock_c.mono_value = 0
	var cc := FocusController.new(clock_c, ForestRepository.new(SaveStore.new(path_c)), null)
	cc.start_focus("pine", 10 * MIN, "")
	clock_c.advance(10 * MIN)
	cc.reconcile()
	t.eq(cc.get_snapshot().reward_remainder_ms, 10 * MIN, "ordinary 10m creates remainder 600000")
	cc.start_focus("spruce", FocusController.TEST_DURATION_MS, "")
	clock_c.advance(30_000)
	var cancel_res: Dictionary = cc.cancel_focus()
	t.eq(str(cancel_res.get("outcome", "")), "cancelled", "test session cancelled")
	t.eq(cc.get_snapshot().tree_count, 0, "cancelled test session plants no tree")
	t.eq(cc.get_snapshot().reward_remainder_ms, 10 * MIN, "cancelled test session leaves remainder 600000")
	t.eq(bool(cc.get_history()[0].is_test), true, "cancelled history is_test true")
	t.eq(int(cc.get_history()[0].reward_count), 0, "cancelled test reward_count 0")
	cc.free()
	t.remove_dir_recursive(_dir(t, "fs_cancel"))


static func run_ordinary_unchanged(t) -> void:
	t.begin("forestsync/ordinary R01/R02 sessions unchanged; test session does not add remainder")
	var path: String = _state_file(t, "fs_ordinary")
	var clock := FakeClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	# 25 min ordinary -> 1 sapling (growth_floor 0), is_test false.
	var s25: Dictionary = c.start_focus("oak", 25 * MIN, "")
	t.check(s25.ok, "25m ordinary start ok")
	t.eq(bool(s25.session.is_test), false, "25m session is_test false")
	clock.advance(25 * MIN)
	var r25: Dictionary = c.reconcile()
	t.eq(str(r25.get("outcome", "")), "completed", "25m completed")
	t.eq(int(r25.result.reward_count), 1, "25m -> 1 tree")
	t.eq(int(r25.result.reward_remainder_ms), 0, "25m remainder 0")
	var tree: Dictionary = c.get_snapshot().forest.trees[0]
	t.eq(str(tree.species), "oak", "25m tree species oak")
	t.eq(int(tree.growth_floor), 0, "ordinary tree growth_floor 0")
	t.eq(int(tree.planted_utc_ms), BASE_UTC + 25 * MIN, "ordinary tree planted at deadline")
	t.eq(ForestGrowth.stage(int(tree.growth_floor)), 0, "ordinary tree starts as sprout")
	t.eq(bool(r25.result.session.is_test), false, "25m result is_test false")
	c.free()
	# 10m ordinary (rem 10m) + test 1m (adult tree, rem unchanged) + 15m ordinary (rem spent -> 1 tree).
	var c2 := FocusController.new(FakeClock.new(), ForestRepository.new(SaveStore.new(_state_file(t, "fs_remix"))), null)
	var c2_clock: FakeClock = c2.clock
	c2_clock.wall_ms = BASE_UTC
	c2_clock.mono_value = 0
	c2.start_focus("pine", 10 * MIN, "")
	c2_clock.advance(10 * MIN)
	c2.reconcile()
	t.eq(c2.get_snapshot().tree_count, 0, "10m ordinary -> 0 trees")
	t.eq(c2.get_snapshot().reward_remainder_ms, 10 * MIN, "10m -> remainder 600000")
	c2.start_focus("willow", FocusController.TEST_DURATION_MS, "")
	c2_clock.advance(FocusController.TEST_DURATION_MS)
	var rtest: Dictionary = c2.reconcile()
	t.eq(str(rtest.get("outcome", "")), "completed", "test after 10m completed")
	t.eq(c2.get_snapshot().tree_count, 1, "test adds 1 adult tree")
	t.eq(str(c2.get_snapshot().forest.trees[0].species), "willow", "test tree willow")
	t.eq(int(c2.get_snapshot().forest.trees[0].growth_floor), ForestGrowth.FULL_AGE_MS, "test tree adult")
	t.eq(c2.get_snapshot().reward_remainder_ms, 10 * MIN, "test session does not change remainder 600000")
	c2.start_focus("birch", 15 * MIN, "")
	c2_clock.advance(15 * MIN)
	var r15: Dictionary = c2.reconcile()
	t.eq(str(r15.get("outcome", "")), "completed", "15m after test completed")
	t.eq(c2.get_snapshot().tree_count, 2, "10m+15m -> ordinary second tree")
	t.eq(c2.get_snapshot().reward_remainder_ms, 0, "remainder spent 600000+900000 -> 0")
	t.eq(bool(r15.result.session.is_test), false, "ordinary 15m is_test false")
	var added_tree: Dictionary = c2.get_snapshot().forest.trees[1]
	t.eq(str(added_tree.species), "birch", "ordinary second tree birch")
	t.eq(int(added_tree.growth_floor), 0, "ordinary second tree growth_floor 0")
	c2.free()
	for d in ["fs_ordinary", "fs_remix"]:
		t.remove_dir_recursive(_dir(t, d))


static func run_repository_explicit_marker(t) -> void:
	t.begin("forestsync/repository direct 60s without marker stays ordinary R01; with marker plants adult")
	var path: String = _state_file(t, "fs_repo_marker")
	var repo := _new_repo(path)
	repo.begin_session(_session("plain60", "pine", BASE_UTC, MIN))
	var plain: Dictionary = repo.commit_completed("plain60", BASE_UTC + MIN)
	t.check(plain.ok, "unmarked 60s commit ok")
	t.eq(int(plain.reward_count), 0, "unmarked 60s uses R01 -> 0 trees")
	t.eq(repo.get_remainder_ms(), MIN, "unmarked 60s adds remainder 60000")
	t.eq(bool(plain.session.is_test), false, "unmarked session is_test false")
	t.eq(repo.get_tree_count(), 0, "unmarked 60s plants no tree")
	repo.begin_session(_session("marked60", "rowan", BASE_UTC + MIN, MIN, true))
	var marked: Dictionary = repo.commit_completed("marked60", BASE_UTC + 2 * MIN)
	t.check(marked.ok, "marked 60s commit ok")
	t.eq(int(marked.reward_count), 1, "marked 60s plants 1 tree")
	t.eq(repo.get_remainder_ms(), MIN, "marked 60s keeps existing remainder 60000")
	t.eq(repo.get_tree_count(), 1, "marked 60s adds exactly one tree")
	var tree: Dictionary = repo.get_forest().trees[0]
	t.eq(str(tree.species), "rowan", "marked tree species rowan")
	t.eq(int(tree.growth_floor), ForestGrowth.FULL_AGE_MS, "marked tree growth_floor full")
	t.eq(int(tree.planted_utc_ms), BASE_UTC + 2 * MIN, "marked tree planted at deadline")
	t.eq(int(marked.session.reward_count), 1, "marked session reward_count 1")
	t.eq(marked.reward_ids, ["tree:marked60:0"], "marked reward ids")
	t.eq(bool(marked.session.is_test), true, "marked session is_test true")
	t.check(SaveState.validate(repo.get_state()).ok, "state after mixed sessions valid")
	repo = null
	t.remove_dir_recursive(_dir(t, "fs_repo_marker"))


static func run_state_backup_compat(t) -> void:
	t.begin("forestsync/SaveState validation and backup roundtrip with is_test/adult tree")
	var path: String = _state_file(t, "fs_backup_src")
	var clock := FakeClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	c.start_focus("cherry", FocusController.TEST_DURATION_MS, "")
	clock.advance(FocusController.TEST_DURATION_MS)
	c.reconcile()
	var src_state: Dictionary = c.repository.get_state()
	t.check(SaveState.validate(src_state).ok, "source test state valid")
	# invalid is_test types rejected by SaveState.
	var bad_session: Dictionary = src_state.duplicate(true)
	bad_session.sessions[0]["is_test"] = "yes"
	var v_sess: Dictionary = SaveState.validate(bad_session)
	t.check(not v_sess.ok, "SaveState rejects non-bool history is_test")
	t.eq(str(v_sess.error), "invalid_session_test_flag", "SaveState history is_test error")
	var bad_active: Dictionary = src_state.duplicate(true)
	bad_active["active_session"] = _session("a_test", "pine", BASE_UTC, MIN, "yes")
	bad_active["active_session"]["status"] = "focusing"
	bad_active["active_session"]["end_utc_ms"] = -1
	var v_active: Dictionary = SaveState.validate(bad_active)
	t.check(not v_active.ok, "SaveState rejects non-bool active is_test")
	t.eq(str(v_active.error), "invalid_session_test_flag", "SaveState active is_test error")
	# Backup export/parse/import roundtrip.
	var bc := BackupController.new(c.repository, c, func(): return NOW)
	var exp: Dictionary = bc.build_export_text("0.4.0")
	t.check(exp.ok, "test session export ok (%s)" % str(exp.get("error", "")))
	var parsed: Dictionary = BackupCodec.parse_and_validate(exp.text, NOW, BackupCodec.LIMITS)
	t.check(parsed.ok, "test session backup parses (%s)" % str(parsed.get("error", "")))
	t.eq(bool(parsed.state.sessions[0].is_test), true, "backup preserves is_test true")
	t.eq(int(parsed.state.forest.trees[0].growth_floor), ForestGrowth.FULL_AGE_MS, "backup preserves adult growth_floor")
	var dst_path: String = _state_file(t, "fs_backup_dst")
	var dst := _new_repo(dst_path)
	var bc_dst := BackupController.new(dst, null, func(): return NOW)
	var prep: Dictionary = bc_dst.prepare_import(exp.text)
	t.check(prep.ok, "test session prepare_import ok")
	var conf: Dictionary = bc_dst.confirm_import(str(prep.token))
	t.check(conf.ok, "test session confirm_import ok")
	var dst_state: Dictionary = dst.get_state()
	t.eq(dst_state.sessions, src_state.sessions, "imported test sessions equal")
	t.eq(dst_state.forest, src_state.forest, "imported forest with adult tree equal")
	t.eq(dst_state.settings, src_state.settings, "imported settings equal")
	var dst_tree: Dictionary = dst_state.forest.trees[0]
	t.eq(str(dst_tree.species), "cherry", "imported adult tree species cherry")
	t.eq(int(dst_tree.growth_floor), ForestGrowth.FULL_AGE_MS, "imported adult tree growth_floor")
	t.eq(int(dst_tree.planted_utc_ms), BASE_UTC + FocusController.TEST_DURATION_MS, "imported adult tree planted_utc")
	var reexp: Dictionary = bc_dst.build_export_text("0.4.0")
	t.eq(reexp.text, exp.text, "re-export text identical after import")
	# Backup rejects non-bool is_test.
	var bad_env_state: Dictionary = src_state.duplicate(true)
	bad_env_state.sessions[0]["is_test"] = "yes"
	var bad_parse: Dictionary = BackupCodec.parse_and_validate(
		BackupCodec.serialize(BackupCodec.build_envelope(bad_env_state, NOW, "0.4.0")), NOW, BackupCodec.LIMITS)
	t.eq(str(bad_parse.error), "invalid_session", "backup rejects non-bool is_test")
	c.free()
	for d in ["fs_backup_src", "fs_backup_dst"]:
		t.remove_dir_recursive(_dir(t, d))

	t.begin("forestsync/legacy state without is_test and old 1-min backup remain valid")
	# Legacy state built without is_test fields (as saved by v0.2.x/v0.3.0).
	var legacy_state: Dictionary = SaveState.empty(321)
	var legacy_tree := {
		"id": "tree:legacy:0", "reward_session_id": "legacy", "ordinal": 0,
		"species": "oak", "x": 1.0, "z": -1.0, "variation_seed": 42,
		"planted_utc_ms": BASE_UTC + 25 * MIN, "growth_floor": 0,
	}
	var legacy_session := {
		"id": "legacy", "planned_ms": 25 * MIN, "start_utc_ms": BASE_UTC,
		"deadline_utc_ms": BASE_UTC + 25 * MIN, "end_utc_ms": BASE_UTC + 25 * MIN,
		"zone_id": "UTC", "species": "oak", "category_id": "", "status": "completed",
		"reward_ids": ["tree:legacy:0"], "reward_count": 1, "reward_policy_version": "R01@1",
		"monotonic_anchor_ms": 0, "boot_id": "boot-a", "cancel_reason": "", "successful_ms": 25 * MIN,
	}
	legacy_state["sessions"] = [legacy_session]
	legacy_state["forest"]["trees"] = [legacy_tree]
	t.check(SaveState.validate(legacy_state).ok, "legacy state without is_test valid")
	var norm: Dictionary = SaveState.normalize(legacy_state)
	t.eq(bool(norm.sessions[0].is_test), false, "normalize adds is_test false")
	t.eq(norm.forest.trees[0].species, "oak", "legacy tree species preserved")
	var legacy_text: String = BackupCodec.serialize(BackupCodec.build_envelope(legacy_state, NOW, "0.3.0"))
	var legacy_parsed: Dictionary = BackupCodec.parse_and_validate(legacy_text, NOW, BackupCodec.LIMITS)
	t.check(legacy_parsed.ok, "legacy backup without is_test parses (%s)" % str(legacy_parsed.get("error", "")))
	var l_path: String = _state_file(t, "fs_legacy_dst")
	var l_repo := _new_repo(l_path)
	var l_bc := BackupController.new(l_repo, null, func(): return NOW)
	var l_prep: Dictionary = l_bc.prepare_import(legacy_text)
	t.check(l_prep.ok, "legacy backup prepare ok")
	t.check(l_bc.confirm_import(str(l_prep.token)).ok, "legacy backup confirm ok")
	t.eq(l_repo.get_tree_count(), 1, "legacy backup tree imported")
	t.eq(str(l_repo.get_history()[0].id), "legacy", "legacy session imported")
	t.eq(bool(l_repo.get_history()[0].is_test), false, "legacy session defaults is_test false")
	# Legacy 1-min R01 session (0 trees, remainder 60000) without is_test remains valid.
	var old_1m: Dictionary = legacy_state.duplicate(true)
	old_1m.sessions[0]["id"] = "old60"
	old_1m.sessions[0]["planned_ms"] = MIN
	old_1m.sessions[0]["deadline_utc_ms"] = BASE_UTC + MIN
	old_1m.sessions[0]["end_utc_ms"] = BASE_UTC + MIN
	old_1m.sessions[0]["successful_ms"] = MIN
	old_1m.sessions[0]["reward_ids"] = []
	old_1m.sessions[0]["reward_count"] = 0
	old_1m.sessions[0]["species"] = "pine"
	old_1m.forest.trees = []
	old_1m.forest.reward_remainder_ms = MIN
	t.check(SaveState.validate(old_1m).ok, "old 1-min R01 state without is_test valid")
	var old_text: String = BackupCodec.serialize(BackupCodec.build_envelope(old_1m, NOW, "0.3.0"))
	var old_parsed: Dictionary = BackupCodec.parse_and_validate(old_text, NOW, BackupCodec.LIMITS)
	t.check(old_parsed.ok, "old 1-min backup without is_test valid (%s)" % str(old_parsed.get("error", "")))
	l_repo = null
	for d in ["fs_legacy_dst"]:
		t.remove_dir_recursive(_dir(t, d))


static func run_placement_adult_param(t) -> void:
	t.begin("forestsync/TreePlacement optional growth_floor parameter")
	var forest: Dictionary = ForestState.defaults(909)
	var placed: Array = TreePlacement.place_rewards(forest, "sess_adult", "cherry", 1, BASE_UTC, ForestGrowth.FULL_AGE_MS)
	t.eq(placed.size(), 1, "place_rewards adult ok")
	t.eq(int(placed[0].growth_floor), ForestGrowth.FULL_AGE_MS, "adult growth_floor set")
	t.eq(int(forest.trees[0].growth_floor), ForestGrowth.FULL_AGE_MS, "forest tree has adult growth_floor")
	var normal: Dictionary = ForestState.defaults(909)
	var placed_normal: Array = TreePlacement.place_rewards(normal, "sess_normal", "cherry", 1, BASE_UTC)
	t.eq(int(placed_normal[0].growth_floor), 0, "default growth_floor remains 0")
	var untouched: Dictionary = ForestState.defaults(909)
	t.eq(TreePlacement.place_rewards(untouched, "sess_bad", "cherry", 1, BASE_UTC, -1).size(), 0, "negative growth_floor rejected")
	t.eq(untouched.trees.size(), 0, "negative growth_floor leaves forest untouched")
