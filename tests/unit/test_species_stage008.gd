extends RefCounted
## Stage 008: all 9 species in core/data, legacy 3-species save/backup compatibility, 60s test duration.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const MIN := 60_000
const DAY := 86_400_000
const BASE_UTC := 1_700_000_000_000
const NOW := BASE_UTC + 2 * DAY
const ALL_SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const LEGACY_SPECIES := ["pine", "oak", "birch"]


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


static func _session(id: String, species: String, start: int = BASE_UTC, planned_ms: int = 25 * MIN) -> Dictionary:
	return {
		"id": id,
		"planned_ms": planned_ms,
		"start_utc_ms": start,
		"deadline_utc_ms": start + planned_ms,
		"end_utc_ms": -1,
		"zone_id": "UTC",
		"species": species,
		"category_id": "",
		"status": "focusing",
		"monotonic_anchor_ms": 1000,
		"boot_id": "boot-a",
		"reward_policy_version": "R01@1",
	}


static func _build_species_repo(path: String, species_list: Array) -> ForestRepository:
	var repo := _new_repo(path)
	for i in range(species_list.size()):
		var sp: String = str(species_list[i])
		var start: int = BASE_UTC + i * 3_600_000
		var sid := "s_%s" % sp
		var begin := repo.begin_session(_session(sid, sp, start))
		if not bool(begin.get("ok", false)):
			continue
		repo.commit_completed(sid, start + 25 * MIN)
	repo.update_settings({"selected_species": str(species_list[species_list.size() - 1])})
	return repo


static func run(t) -> void:
	run_registry_and_validation(t)
	run_placement_and_growth(t)
	run_repository(t)
	run_backup(t)
	run_test_duration(t)


static func run_registry_and_validation(t) -> void:
	t.begin("species/registry, labels, validation for all 9")
	t.eq(FocusSession.SPECIES, ALL_SPECIES, "9 species in canonical order")
	t.eq(FocusSession.SPECIES.size(), 9, "species count 9")
	var expected_labels := {
		"pine": "Сосна", "spruce": "Ель", "oak": "Дуб", "birch": "Берёза",
		"maple": "Клён", "willow": "Ива", "larch": "Лиственница",
		"rowan": "Рябина", "cherry": "Вишня",
	}
	t.eq(FocusSession.SPECIES_LABELS.size(), 9, "9 labels")
	for sp in ALL_SPECIES:
		t.eq(FocusSession.SPECIES_LABELS.get(sp, ""), expected_labels[sp], "label %s" % sp)
		var v: Dictionary = LFValidation.validate_species(sp)
		t.check(v.ok and v.value == sp, "validate_species %s accepted" % sp)
		var sess := FocusSession.create({
			"id": "id_" + sp, "species": sp, "planned_ms": MIN,
			"start_utc_ms": BASE_UTC, "zone_id": "UTC", "boot_id": "boot-a",
		})
		var restored := FocusSession.from_dict(JSON.parse_string(JSON.stringify(sess.to_dict())))
		t.eq(restored.species, sp, "session species roundtrip %s" % sp)
		var patch: Dictionary = AppSettings.apply_patch(AppSettings.defaults(), {"selected_species": sp})
		t.check(patch.ok and patch.settings.selected_species == sp, "settings selected_species %s" % sp)
		t.eq(AppSettings.from_dict({"selected_species": sp}).selected_species, sp, "settings from_dict %s" % sp)
		t.check(LFValidation.validate_settings_patch({"selected_species": sp}).ok, "settings patch validation %s" % sp)
	for bad in ["cactus", "", "Pine", "sakura", null, 42]:
		var res: Dictionary = LFValidation.validate_species(bad)
		t.check(not res.ok, "validate_species rejects %s" % str(bad))
		t.eq(res.error, "invalid_species", "error code for %s" % str(bad))
	t.eq(AppSettings.from_dict({"selected_species": "cactus"}).selected_species, "pine", "invalid species falls back to pine")
	t.check(not LFValidation.validate_settings_patch({"selected_species": "cactus"}).ok, "invalid species settings patch rejected")


static func run_placement_and_growth(t) -> void:
	t.begin("species/placement deterministic, non-overlapping, land/water rules for all 9")
	for sp in ALL_SPECIES:
		var forest_a: Dictionary = ForestState.defaults(4242)
		var forest_b: Dictionary = ForestState.defaults(4242)
		var placed_a: Array = TreePlacement.place_rewards(forest_a, "s_" + sp, sp, 2, BASE_UTC)
		var placed_b: Array = TreePlacement.place_rewards(forest_b, "s_" + sp, sp, 2, BASE_UTC)
		t.eq(placed_a.size(), 2, "%s placed 2 rewards" % sp)
		t.eq(placed_a, placed_b, "%s deterministic placement" % sp)
		t.eq(forest_a.bounds, forest_b.bounds, "%s deterministic bounds" % sp)
		for i in range(placed_a.size()):
			var tr: Dictionary = placed_a[i]
			t.eq(tr.species, sp, "%s tree species %d" % [sp, i])
			t.eq(tr.id, "tree:s_%s:%d" % [sp, i], "%s tree id %d" % [sp, i])
			var tx: float = float(tr.x)
			var tz: float = float(tr.z)
			var surf: Dictionary = ForestField.surface_at(tx, tz, 4242, 2)
			t.eq(surf.kind, "land", "%s tree on land %d" % [sp, i])
			t.check(float(surf.slope) <= ForestConfig.MAX_SLOPE, "%s slope ok %d" % [sp, i])
			t.check(not ForestField.is_water(tx, tz, 4242, 2), "%s not in water %d" % [sp, i])
			t.check(not ForestField.is_rock(tx, tz, 4242, 2), "%s not on rock %d" % [sp, i])
			t.check(tx >= float(forest_a.bounds.min_x) + ForestConfig.BOUNDS_MARGIN_M - 0.0001, "%s x margin %d" % [sp, i])
			t.check(tx <= float(forest_a.bounds.max_x) - ForestConfig.BOUNDS_MARGIN_M + 0.0001, "%s x max margin %d" % [sp, i])
			t.check(tz >= float(forest_a.bounds.min_z) + ForestConfig.BOUNDS_MARGIN_M - 0.0001, "%s z margin %d" % [sp, i])
			t.check(tz <= float(forest_a.bounds.max_z) - ForestConfig.BOUNDS_MARGIN_M + 0.0001, "%s z max margin %d" % [sp, i])
			for prev in range(i):
				var other: Dictionary = placed_a[prev]
				var dist: float = sqrt(pow(float(other.x) - tx, 2) + pow(float(other.z) - tz, 2))
				t.check(dist >= ForestConfig.MIN_TREE_DISTANCE_M - 0.0001, "%s min distance %d/%d" % [sp, prev, i])
		var first: Dictionary = placed_a[0]
		t.check(not TreePlacement.is_valid_position(forest_a, float(first.x), float(first.z), sp), "%s occupied pos rejected" % sp)
		var bulk_forest: Dictionary = ForestState.defaults(77)
		var bulk: Array = TreePlacement.place_trees(bulk_forest, 1, sp, BASE_UTC, "bulk_" + sp)
		t.eq(bulk.size(), 1, "%s place_trees ok" % sp)
		t.eq(bulk[0].species, sp, "%s bulk species" % sp)
		t.check(not TreePlacement.is_valid_position(forest_a, 999.0, 0.0, sp), "%s out of bounds rejected" % sp)
	# Invalid species rejected without mutation.
	var untouched: Dictionary = ForestState.defaults(5)
	var bounds_before: Dictionary = untouched.bounds.duplicate(true)
	t.eq(TreePlacement.place_rewards(untouched, "x", "cactus", 1, BASE_UTC).size(), 0, "invalid reward species rejected")
	t.eq(TreePlacement.place_trees(untouched, 1, "cactus", BASE_UTC, "x").size(), 0, "invalid bulk species rejected")
	t.eq(untouched.trees.size(), 0, "invalid species leaves trees untouched")
	t.eq(untouched.bounds, bounds_before, "invalid species leaves bounds untouched")

	t.begin("species/growth and forest state for all 9")
	t.eq(ForestGrowth.BASE_SCALES.size(), 9, "BASE_SCALES has 9 species")
	for sp in ALL_SPECIES:
		t.check(ForestGrowth.BASE_SCALES.has(sp), "BASE_SCALES has %s" % sp)
		var s0: float = ForestGrowth.visual_scale(0, sp)
		var s1: float = ForestGrowth.visual_scale(DAY, sp)
		var s7: float = ForestGrowth.visual_scale(7 * DAY, sp)
		var s30: float = ForestGrowth.visual_scale(30 * DAY, sp)
		t.check(s0 > 0.0, "%s scale at 0 > 0" % sp)
		t.check(s0 < s1 and s1 < s7, "%s visual scale monotonic" % sp)
		t.eq(s7, s30, "%s visual scale clamps at 7d" % sp)
		t.check(absf(s7 - float(ForestGrowth.BASE_SCALES[sp])) < 0.0001, "%s full scale = base" % sp)
	var state: Dictionary = SaveState.empty(123)
	var trees: Array = []
	var index := 0
	for sp in ALL_SPECIES:
		var tr := ForestTree.new()
		tr.id = "tree:bulk:%d" % index
		tr.reward_session_id = "bulk:%d" % index
		tr.ordinal = 0
		tr.species = sp
		tr.x = -2.0 + float(index) * 0.5
		tr.z = -2.0
		tr.variation_seed = 100 + index
		tr.planted_utc_ms = BASE_UTC
		tr.growth_floor = 0
		trees.append(tr.to_dict())
		index += 1
	state["forest"]["trees"] = trees
	t.check(SaveState.validate(state).ok, "SaveState accepts trees of all 9 species")
	var restored_forest := ForestState.from_dict(state["forest"])
	t.eq(restored_forest.trees.size(), 9, "ForestState loads 9 species trees")
	for i in range(ALL_SPECIES.size()):
		t.eq(restored_forest.trees[i].species, ALL_SPECIES[i], "ForestState species preserved %s" % ALL_SPECIES[i])
	var bad_tree_state: Dictionary = state.duplicate(true)
	bad_tree_state["forest"]["trees"][0]["species"] = "cactus"
	t.check(not SaveState.validate(bad_tree_state).ok, "SaveState rejects invalid tree species")
	bad_tree_state = state.duplicate(true)
	bad_tree_state["settings"]["selected_species"] = "cactus"
	t.check(not SaveState.validate(bad_tree_state).ok, "SaveState rejects invalid settings species")


static func run_repository(t) -> void:
	t.begin("species/repository sessions, rewards, persistence for all 9")
	for sp in ALL_SPECIES:
		var path: String = _state_file(t, "repo_" + sp)
		var repo := _new_repo(path)
		var begin := repo.begin_session(_session("s_" + sp, sp), {"selected_species": sp})
		t.check(begin.ok, "%s begin_session ok" % sp)
		var done: Dictionary = repo.commit_completed("s_" + sp, BASE_UTC + 25 * MIN)
		t.check(done.ok, "%s commit_completed ok" % sp)
		t.eq(done.reward_count, 1, "%s reward_count 1" % sp)
		t.eq(done.reward_ids, ["tree:s_%s:0" % sp], "%s reward id" % sp)
		var forest: Dictionary = repo.get_forest()
		t.eq(forest.trees[0].species, sp, "%s tree species in forest" % sp)
		t.eq(repo.get_settings().selected_species, sp, "%s settings selected species" % sp)
		var reloaded := _new_repo(path)
		t.eq(reloaded.get_forest().trees[0].species, sp, "%s tree species persisted" % sp)
		t.eq(reloaded.get_history()[0].species, sp, "%s session species persisted" % sp)
		t.eq(reloaded.get_settings().selected_species, sp, "%s settings species persisted" % sp)
		t.check(SaveState.validate(reloaded.get_state()).ok, "%s reloaded state valid" % sp)
		t.remove_dir_recursive(_dir(t, "repo_" + sp))
	# Invalid species session rejected without writing state.
	var path_bad: String = _state_file(t, "repo_bad_species")
	var repo_bad := _new_repo(path_bad)
	var bad_begin := repo_bad.begin_session(_session("bad", "cactus"))
	t.check(not bad_begin.ok, "invalid species session rejected")
	t.eq(bad_begin.error, "invalid_species", "invalid species error code")
	t.eq(repo_bad.get_active_session(), null, "no active session after invalid species")
	t.remove_dir_recursive(_dir(t, "repo_bad_species"))


static func run_backup(t) -> void:
	t.begin("species/backup export+import roundtrip for all 9")
	var src_path: String = _state_file(t, "all9_src")
	var src := _build_species_repo(src_path, ALL_SPECIES)
	var src_state: Dictionary = src.get_state()
	t.eq(src_state.sessions.size(), 9, "all 9 sessions present")
	t.eq(src_state.forest.trees.size(), 9, "all 9 trees present")
	for i in range(ALL_SPECIES.size()):
		t.eq(src_state.forest.trees[i].species, ALL_SPECIES[i], "source tree species %s" % ALL_SPECIES[i])
	var bc := BackupController.new(src, null, func(): return NOW)
	var exp: Dictionary = bc.build_export_text("0.3.0")
	t.check(exp.ok, "all-9 export ok (%s)" % str(exp.get("error", "")))
	var parsed: Dictionary = BackupCodec.parse_and_validate(exp.text, NOW, BackupCodec.LIMITS)
	t.check(parsed.ok, "all-9 backup parses (%s)" % str(parsed.get("error", "")))
	var dst_path: String = _state_file(t, "all9_dst")
	var dst := _new_repo(dst_path)
	var bc_dst := BackupController.new(dst, null, func(): return NOW)
	var prep: Dictionary = bc_dst.prepare_import(exp.text)
	t.check(prep.ok, "all-9 prepare_import ok")
	var conf: Dictionary = bc_dst.confirm_import(str(prep.token))
	t.check(conf.ok, "all-9 confirm_import ok")
	var dst_state: Dictionary = dst.get_state()
	t.eq(dst_state.forest, src_state.forest, "all-9 imported forest equal")
	t.eq(dst_state.sessions, src_state.sessions, "all-9 imported sessions equal")
	t.eq(dst_state.settings, src_state.settings, "all-9 imported settings equal")
	for i in range(ALL_SPECIES.size()):
		t.eq(dst_state.forest.trees[i].species, ALL_SPECIES[i], "imported tree species %s" % ALL_SPECIES[i])
		t.eq(dst_state.sessions[i].species, ALL_SPECIES[i], "imported session species %s" % ALL_SPECIES[i])
	# Re-export after import yields the same payload/checksum.
	var exp2: Dictionary = bc_dst.build_export_text("0.3.0")
	var parsed2: Dictionary = BackupCodec.parse_and_validate(exp2.text, NOW, BackupCodec.LIMITS)
	t.eq(parsed2.envelope.payload, parsed.envelope.payload, "all-9 roundtrip payload equal")
	t.eq(parsed2.envelope.checksum.value, parsed.envelope.checksum.value, "all-9 roundtrip checksum equal")
	t.remove_dir_recursive(_dir(t, "all9_src"))
	t.remove_dir_recursive(_dir(t, "all9_dst"))

	t.begin("species/legacy 3-species save and backup compatibility")
	var legacy_path: String = _state_file(t, "legacy3_src")
	var legacy := _build_species_repo(legacy_path, LEGACY_SPECIES)
	var legacy_state: Dictionary = legacy.get_state()
	t.eq(legacy_state.forest.trees.size(), 3, "legacy 3 trees")
	for i in range(LEGACY_SPECIES.size()):
		t.eq(legacy_state.forest.trees[i].species, LEGACY_SPECIES[i], "legacy tree species %s" % LEGACY_SPECIES[i])
		t.eq(legacy_state.sessions[i].species, LEGACY_SPECIES[i], "legacy session species %s" % LEGACY_SPECIES[i])
	t.check(SaveState.validate(legacy_state).ok, "legacy 3-species state valid")
	var legacy_reloaded := _new_repo(legacy_path)
	t.eq(legacy_reloaded.get_forest().trees.size(), 3, "legacy save reload keeps trees")
	t.eq(legacy_reloaded.get_forest().trees[0].species, "pine", "legacy pine preserved")
	t.eq(legacy_reloaded.get_forest().trees[1].species, "oak", "legacy oak preserved")
	t.eq(legacy_reloaded.get_forest().trees[2].species, "birch", "legacy birch preserved")
	var l_bc := BackupController.new(legacy_reloaded, null, func(): return NOW)
	var l_exp: Dictionary = l_bc.build_export_text("0.3.0")
	t.check(l_exp.ok, "legacy export ok")
	var l_parsed: Dictionary = BackupCodec.parse_and_validate(l_exp.text, NOW, BackupCodec.LIMITS)
	t.check(l_parsed.ok, "legacy 3-species backup parses (%s)" % str(l_parsed.get("error", "")))
	var l_dst_path: String = _state_file(t, "legacy3_dst")
	var l_dst := _new_repo(l_dst_path)
	var l_bc_dst := BackupController.new(l_dst, null, func(): return NOW)
	var l_prep: Dictionary = l_bc_dst.prepare_import(l_exp.text)
	t.check(l_prep.ok, "legacy prepare_import ok")
	var l_conf: Dictionary = l_bc_dst.confirm_import(str(l_prep.token))
	t.check(l_conf.ok, "legacy confirm_import ok")
	t.eq(l_dst.get_state().forest, legacy_state.forest, "legacy imported forest equal")
	t.eq(l_dst.get_state().sessions, legacy_state.sessions, "legacy imported sessions equal")
	t.eq(l_dst.get_state().settings, legacy_state.settings, "legacy imported settings equal")

	# New species in legacy-shaped state are accepted; invalid rejected per section.
	var all9_path: String = _state_file(t, "backup_invalid_src")
	var all9 := _build_species_repo(all9_path, ALL_SPECIES)
	var base_state: Dictionary = all9.get_state()
	var bad_session: Dictionary = base_state.duplicate(true)
	bad_session.sessions[0]["species"] = "cactus"
	var r_session: Dictionary = BackupCodec.parse_and_validate(BackupCodec.serialize(BackupCodec.build_envelope(bad_session, NOW, "0.3.0")), NOW, BackupCodec.LIMITS)
	t.eq(r_session.error, "invalid_session", "backup rejects invalid session species")
	var bad_tree: Dictionary = base_state.duplicate(true)
	bad_tree.forest.trees[0]["species"] = "cactus"
	var r_tree: Dictionary = BackupCodec.parse_and_validate(BackupCodec.serialize(BackupCodec.build_envelope(bad_tree, NOW, "0.3.0")), NOW, BackupCodec.LIMITS)
	t.eq(r_tree.error, "invalid_tree", "backup rejects invalid tree species")
	var bad_settings: Dictionary = base_state.duplicate(true)
	bad_settings.settings["selected_species"] = "cactus"
	var r_settings: Dictionary = BackupCodec.parse_and_validate(BackupCodec.serialize(BackupCodec.build_envelope(bad_settings, NOW, "0.3.0")), NOW, BackupCodec.LIMITS)
	t.eq(r_settings.error, "invalid_settings", "backup rejects invalid settings species")
	for d in ["legacy3_src", "legacy3_dst", "backup_invalid_src"]:
		t.remove_dir_recursive(_dir(t, d))


static func run_test_duration(t) -> void:
	t.begin("test-duration/60000 ms test session plants adult tree, progress 0->100%, R01 unchanged")
	t.eq(FocusController.TEST_DURATION_MS, 60_000, "TEST_DURATION_MS constant 60000")
	t.check(LFValidation.validate_duration_ms(60_000).ok, "60000 ms valid duration")
	t.check(LFValidation.validate_settings_patch({"focus_duration_ms": 60_000}).ok, "60000 ms valid in settings patch")
	var r01: Dictionary = RewardPolicy.apply(0, 60_000)
	t.check(r01.ok, "ordinary R01 accepts 60s")
	t.eq(r01.reward_count, 0, "ordinary R01 1 min -> 0 trees")
	t.eq(r01.new_remainder_ms, 60_000, "ordinary R01 1 min -> remainder 60000")

	var path: String = _state_file(t, "test_60s")
	var clock := FakeClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	var start: Dictionary = c.start_focus("cherry", FocusController.TEST_DURATION_MS)
	t.check(start.ok, "60s start ok")
	t.eq(bool(start.session.is_test), true, "60s session marked is_test")
	t.eq(bool(c.get_snapshot().active_session.is_test), true, "snapshot active_session is_test")
	t.eq(int(start.session.planned_ms), 60_000, "planned_ms saved 60000")
	t.eq(int(start.session.deadline_utc_ms), BASE_UTC + 60_000, "deadline = start + 60000")
	t.eq(c.get_settings().focus_duration_ms, 1_500_000, "60s session keeps saved focus preset 1500000")
	t.eq(c.get_settings().rest_duration_ms, 300_000, "60s session keeps saved rest preset 300000")
	var snap0: Dictionary = c.get_snapshot()
	t.eq(snap0.planned_ms, 60_000, "snapshot planned 60000")
	t.eq(snap0.remaining_ms, 60_000, "snapshot remaining 60000")
	t.eq(snap0.progress, 0.0, "progress 0 at start")
	clock.advance(15_000)
	t.check(abs(float(c.get_snapshot().progress) - 0.25) < 0.0001, "progress 0.25 at 15s")
	clock.advance(15_000)
	var rec_mid: Dictionary = c.reconcile()
	t.eq(rec_mid.state, "focusing", "focusing at 30s")
	t.eq(rec_mid.remaining_ms, 30_000, "remaining 30000 at 30s")
	t.check(abs(float(c.get_snapshot().progress) - 0.5) < 0.0001, "progress 0.5 at 30s")
	clock.advance(29_999)
	t.eq(c.reconcile().remaining_ms, 1, "remaining 1ms before deadline")
	t.check(float(c.get_snapshot().progress) > 0.9999 and float(c.get_snapshot().progress) < 1.0, "progress approaches 1 at 59.999s")
	clock.advance(1)
	var done: Dictionary = c.reconcile()
	t.check(bool(done.get("changed", false)), "completes at 60s")
	t.eq(done.state, "completed", "state completed at 60s")
	t.eq(done.outcome, "completed", "outcome completed")
	t.eq(done.result.reward_count, 1, "60s test completed -> 1 tree")
	t.eq(done.result.reward_ids, ["tree:%s:0" % str(start.session.id)], "adult tree reward id")
	t.eq(done.result.reward_remainder_ms, 0, "test session does not change remainder")
	t.eq(int(done.result.session.planned_ms), 60_000, "history planned_ms 60000")
	t.eq(int(done.result.session.successful_ms), 60_000, "successful_ms 60000")
	t.eq(int(done.result.session.end_utc_ms), BASE_UTC + 60_000, "end = deadline")
	t.eq(bool(done.result.session.is_test), true, "history session marked is_test")
	var snap_done: Dictionary = c.get_snapshot()
	t.eq(snap_done.tree_count, 1, "1 adult tree planted for test session")
	t.eq(snap_done.forest.trees.size(), 1, "snapshot forest contains planted tree")
	var planted: Dictionary = snap_done.forest.trees[0]
	t.eq(str(planted.species), "cherry", "planted tree species cherry")
	t.eq(int(planted.growth_floor), ForestGrowth.FULL_AGE_MS, "test tree growth_floor = 7 days")
	t.eq(int(planted.growth_floor), int(ForestGrowth.GROWTH_DAYS * ForestGrowth.DAY_MS), "growth_floor = GROWTH_DAYS*DAY_MS")
	t.eq(int(planted.planted_utc_ms), BASE_UTC + 60_000, "test tree planted at deadline")
	t.eq(ForestGrowth.stage(int(planted.growth_floor)), 3, "test tree stage adult")
	var grown_scale: float = ForestGrowth.visual_scale(ForestGrowth.age_ms(int(planted.planted_utc_ms), BASE_UTC + 60_000, int(planted.growth_floor)), "cherry")
	t.check(absf(grown_scale - float(ForestGrowth.BASE_SCALES["cherry"])) < 0.0001, "test tree full visual scale")
	t.eq(snap_done.reward_remainder_ms, 0, "snapshot remainder unchanged 0")
	t.eq(snap_done.progress, 1.0, "progress 1.0 after completion")
	t.eq(c.get_history()[0].successful_ms, 60_000, "history successful_ms 60000")
	t.eq(bool(c.get_history()[0].is_test), true, "history recorded is_test")
	c.free()

	var reloaded := FocusController.new(FakeClock.new(), ForestRepository.new(SaveStore.new(path)), null)
	t.eq(reloaded.get_settings().focus_duration_ms, 1_500_000, "saved focus preset 1500000 persisted")
	t.eq(reloaded.get_settings().rest_duration_ms, 300_000, "saved rest preset 300000 persisted")
	t.eq(reloaded.get_history()[0].planned_ms, 60_000, "60000 planned_ms persisted")
	t.eq(bool(reloaded.get_history()[0].is_test), true, "is_test persisted")
	t.eq(reloaded.get_snapshot().tree_count, 1, "adult tree persisted")
	t.eq(reloaded.get_snapshot().forest.trees[0].growth_floor, ForestGrowth.FULL_AGE_MS, "adult growth_floor persisted")
	t.eq(reloaded.get_snapshot().reward_remainder_ms, 0, "remainder unchanged persisted")
	t.check(SaveState.validate(reloaded.repository.get_state()).ok, "state after 60s session valid")
	reloaded.free()
	t.remove_dir_recursive(_dir(t, "test_60s"))

	t.begin("test-duration/60000 ms preserves saved preset across starts and reload")
	var path_p: String = _state_file(t, "test_60s_preset")
	var clock_p := FakeClock.new()
	clock_p.wall_ms = BASE_UTC
	clock_p.mono_value = 0
	var cp := FocusController.new(clock_p, ForestRepository.new(SaveStore.new(path_p)), null)
	t.check(cp.update_settings({"focus_duration_ms": 900_000, "rest_duration_ms": 600_000}).ok, "custom preset set 15/10")
	t.check(cp.start_focus("larch", FocusController.TEST_DURATION_MS).ok, "60s start with custom preset")
	t.eq(cp.get_settings().focus_duration_ms, 900_000, "60s start keeps focus preset 900000")
	t.eq(cp.get_settings().rest_duration_ms, 600_000, "60s start keeps rest preset 600000")
	clock_p.advance(FocusController.TEST_DURATION_MS)
	t.eq(cp.reconcile().outcome, "completed", "custom preset 60s completed")
	t.eq(cp.get_settings().focus_duration_ms, 900_000, "after 60s completion focus preset still 900000")
	t.eq(cp.get_settings().rest_duration_ms, 600_000, "after 60s completion rest preset still 600000")
	t.check(cp.start_focus("larch", FocusController.TEST_DURATION_MS).ok, "repeat 60s start ok")
	t.eq(cp.get_settings().focus_duration_ms, 900_000, "repeat 60s start keeps focus preset")
	t.eq(cp.get_settings().rest_duration_ms, 600_000, "repeat 60s start keeps rest preset")
	clock_p.advance(FocusController.TEST_DURATION_MS)
	cp.reconcile()
	t.eq(cp.get_snapshot().tree_count, 2, "two 60s test sessions -> 2 adult trees")
	t.eq(cp.get_snapshot().reward_remainder_ms, 0, "test sessions do not accumulate remainder")
	t.eq(cp.get_settings().focus_duration_ms, 900_000, "repeat 60s completion keeps focus preset")
	cp.free()
	var cp_reload := FocusController.new(FakeClock.new(), ForestRepository.new(SaveStore.new(path_p)), null)
	t.eq(cp_reload.get_settings().focus_duration_ms, 900_000, "reload keeps saved focus preset 900000")
	t.eq(cp_reload.get_settings().rest_duration_ms, 600_000, "reload keeps saved rest preset 600000")
	t.eq(cp_reload.get_history().size(), 2, "reload keeps both 60s sessions")
	t.eq(cp_reload.get_snapshot().tree_count, 2, "reload keeps both adult trees")
	cp_reload.free()
	# Обычная длительность по-прежнему обновляет focus_duration_ms.
	var path_n: String = _state_file(t, "test_normal_preset")
	var cn := FocusController.new(FakeClock.new(), ForestRepository.new(SaveStore.new(path_n)), null)
	cn.update_settings({"focus_duration_ms": 900_000, "rest_duration_ms": 600_000})
	t.check(cn.start_focus("pine", 25 * MIN).ok, "normal 25m start ok")
	t.eq(cn.get_settings().focus_duration_ms, 1_500_000, "normal 25m start saves focus_duration_ms 1500000 as before")
	t.eq(cn.get_settings().rest_duration_ms, 600_000, "normal 25m start keeps rest_duration_ms")
	cn.free()
	# Repository-level guard: begin_session for 60s ignores duration keys in settings_patch.
	var path_r: String = _state_file(t, "test_60s_repo_guard")
	var repor := _new_repo(path_r)
	repor.update_settings({"focus_duration_ms": 900_000, "rest_duration_ms": 600_000})
	var rb := repor.begin_session(_session("s60", "willow", BASE_UTC, 60_000), {
		"selected_species": "willow", "selected_category_id": "",
		"focus_duration_ms": 60_000, "rest_duration_ms": 300_000,
	})
	t.check(rb.ok, "begin_session 60s ok")
	t.eq(repor.get_settings().focus_duration_ms, 900_000, "begin_session 60s does not overwrite focus_duration_ms")
	t.eq(repor.get_settings().rest_duration_ms, 600_000, "begin_session 60s does not overwrite rest_duration_ms")
	t.eq(repor.get_settings().selected_species, "willow", "begin_session 60s still saves selected_species")
	for d in ["test_60s_preset", "test_normal_preset", "test_60s_repo_guard"]:
		t.remove_dir_recursive(_dir(t, d))

	t.begin("test-duration/60000 ms cancel keeps remainder unchanged")
	var path_c: String = _state_file(t, "test_60s_cancel")
	var clock_c := FakeClock.new()
	clock_c.wall_ms = BASE_UTC
	clock_c.mono_value = 0
	var cc := FocusController.new(clock_c, ForestRepository.new(SaveStore.new(path_c)), null)
	var start_cancel: Dictionary = cc.start_focus("spruce", FocusController.TEST_DURATION_MS)
	t.check(start_cancel.ok, "60s start for cancel")
	t.eq(bool(start_cancel.session.is_test), true, "cancelled test session marked is_test")
	clock_c.advance(20_000)
	t.check(abs(float(cc.get_snapshot().progress) - 1.0 / 3.0) < 0.0001, "progress 1/3 at 20s")
	var cancel: Dictionary = cc.cancel_focus()
	t.check(cancel.ok, "60s cancel ok")
	t.eq(cancel.outcome, "cancelled", "60s cancel outcome")
	t.eq(cc.get_snapshot().tree_count, 0, "60s cancel no trees")
	t.eq(cc.get_snapshot().reward_remainder_ms, 0, "60s cancel remainder unchanged")
	t.eq(bool(cc.get_history()[0].is_test), true, "cancelled history keeps is_test")
	t.eq(cc.get_snapshot().forest.trees.size(), 0, "cancel leaves forest empty")
	cc.free()
	t.remove_dir_recursive(_dir(t, "test_60s_cancel"))
