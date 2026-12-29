extends RefCounted
## Модели, валидация, настройки, SaveState, TreePlacement.

const MIN := 60_000


static func run(t) -> void:
	t.begin("models/session create and roundtrip")
	var sess := FocusSession.create({
		"id": "sid-1",
		"species": "oak",
		"category_id": "study",
		"planned_ms": 300_000,
		"start_utc_ms": 1_700_000_000_000,
		"zone_id": "Europe/Moscow",
		"monotonic_anchor_ms": 1234,
		"boot_id": "boot-a",
	})
	t.eq(sess.deadline_utc_ms, 1_700_000_300_000, "deadline computed")
	t.eq(sess.end_utc_ms, -1, "active end -1")
	t.eq(sess.status, "focusing", "focusing")
	t.eq(sess.reward_policy_version, "R01@1", "policy version")
	t.eq(sess.successful_ms(), 0, "focusing successful_ms 0")
	var d: Dictionary = sess.to_dict()
	t.eq(d.successful_ms, 0, "to_dict derived successful_ms")
	var restored := FocusSession.from_dict(JSON.parse_string(JSON.stringify(d)))
	t.eq(restored.id, "sid-1", "id after json")
	t.eq(restored.planned_ms, 300_000, "planned int after json")
	t.eq(restored.start_utc_ms, 1_700_000_000_000, "start int after json")
	t.eq(restored.deadline_utc_ms, 1_700_000_300_000, "deadline int after json")
	t.eq(restored.end_utc_ms, -1, "end int after json")
	t.eq(restored.species, "oak", "species")
	t.eq(restored.category_id, "study", "category")
	t.eq(restored.zone_id, "Europe/Moscow", "zone")
	t.eq(restored.boot_id, "boot-a", "boot")
	d.status = "completed"
	d.reward_ids = ["tree:sid-1:0"]
	d.reward_count = 1
	var completed := FocusSession.from_dict(d)
	t.eq(completed.successful_ms(), 300_000, "completed successful_ms = planned")
	t.eq(FocusSession.SPECIES, ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"], "species list")
	t.eq(FocusSession.SPECIES_LABELS.pine, "Сосна", "pine label")
	t.eq(FocusSession.SPECIES_LABELS.spruce, "Ель", "spruce label")
	t.eq(FocusSession.SPECIES_LABELS.oak, "Дуб", "oak label")
	t.eq(FocusSession.SPECIES_LABELS.birch, "Берёза", "birch label")
	t.eq(FocusSession.SPECIES_LABELS.maple, "Клён", "maple label")
	t.eq(FocusSession.SPECIES_LABELS.willow, "Ива", "willow label")
	t.eq(FocusSession.SPECIES_LABELS.larch, "Лиственница", "larch label")
	t.eq(FocusSession.SPECIES_LABELS.rowan, "Рябина", "rowan label")
	t.eq(FocusSession.SPECIES_LABELS.cherry, "Вишня", "cherry label")

	t.begin("models/tree")
	var tree := ForestTree.new()
	tree.id = ForestTree.make_id("sid-1", 0)
	t.eq(tree.id, "tree:sid-1:0", "tree id format")
	t.eq(ForestTree.make_id("sid-1", 2), "tree:sid-1:2", "tree id ordinal")
	tree.reward_session_id = "sid-1"
	tree.ordinal = 0
	tree.species = "pine"
	tree.x = 1.5
	tree.z = -2.25
	tree.variation_seed = ForestTree.variation_for(42, "sid-1", 0)
	tree.planted_utc_ms = 1_700_000_000_000
	tree.growth_floor = 0
	var tree_round := ForestTree.from_dict(JSON.parse_string(JSON.stringify(tree.to_dict())))
	t.eq(tree_round.id, tree.id, "tree id roundtrip")
	t.eq(tree_round.x, 1.5, "tree x roundtrip")
	t.eq(tree_round.growth_floor, 0, "growth floor")
	t.eq(ForestTree.variation_for(42, "sid-1", 0), ForestTree.variation_for(42, "sid-1", 0), "variation deterministic")
	t.check(ForestTree.variation_for(42, "sid-1", 0) != ForestTree.variation_for(42, "sid-1", 1), "variation differs by ordinal")

	t.begin("models/forest")
	var forest_default := ForestState.defaults(7)
	t.eq(forest_default.seed, 7, "seed")
	t.eq(forest_default.generator_version, 2, "generator version")
	t.eq(forest_default.bounds, ForestConfig.bounds_for_ring(1), "default bounds ring 1 (8x8)")
	t.eq(ForestState.earned_count(forest_default), 0, "empty count 0")
	var ring2_bounds := ForestConfig.bounds_for_ring(2)
	var forest_model := ForestState.from_dict({"seed": 5, "bounds": ring2_bounds, "trees": [tree.to_dict()], "reward_remainder_ms": 1234})
	t.eq(forest_model.trees.size(), 1, "tree loaded")
	t.eq(forest_model.bounds.max_x, 8.0, "bounds float ring 2 preserved")
	t.eq(ForestState.earned_count(forest_model), 1, "earned_count from model")
	var forest_dict := forest_model.to_dict()
	t.eq(forest_dict.reward_remainder_ms, 1234, "remainder int")
	t.check(not forest_dict.has("earned_count"), "earned_count not stored")
	var bad_forest := ForestState.from_dict({"bounds": "garbage", "trees": "nope", "generator_version": -3})
	t.eq(bad_forest.bounds, ForestState.default_bounds(), "invalid bounds fallback")
	t.eq(bad_forest.trees.size(), 0, "invalid trees ignored")
	t.eq(bad_forest.generator_version, 2, "legacy/invalid generator migrated to 2")

	t.begin("models/category")
	var cat := FocusCategory.from_dict({"id": "c1", "name": "Учёба", "color": "#112233", "archived": true})
	t.eq(cat.to_dict(), {"id": "c1", "name": "Учёба", "color": "#112233", "archived": true}, "category roundtrip")

	t.begin("models/rest timer")
	var rest := RestTimer.from_dict({"planned_ms": 300_000, "start_utc_ms": 1_700_000_000_000, "monotonic_anchor_ms": 5, "boot_id": "b"})
	t.eq(rest.deadline_utc_ms, 1_700_000_300_000, "rest deadline")
	t.eq(rest.end_utc_ms, -1, "rest end -1")
	t.eq(rest.status, "resting", "rest status")
	t.eq(RestTimer.from_dict(JSON.parse_string(JSON.stringify(rest.to_dict()))).planned_ms, 300_000, "rest roundtrip")

	t.begin("models/validation")
	t.check(LFValidation.validate_duration_ms(1).ok, "1 ms valid")
	t.check(LFValidation.validate_duration_ms(86_400_000).ok, "24h valid")
	t.check(LFValidation.validate_duration_ms(1_500_000.0).ok, "whole float valid")
	t.check(not LFValidation.validate_duration_ms(0).ok, "0 rejected")
	t.check(not LFValidation.validate_duration_ms(-1).ok, "-1 rejected")
	t.check(not LFValidation.validate_duration_ms(1.5).ok, "fraction rejected")
	t.check(not LFValidation.validate_duration_ms(NAN).ok, "NaN rejected")
	t.check(not LFValidation.validate_duration_ms(INF).ok, "INF rejected")
	t.check(not LFValidation.validate_duration_ms(86_400_001).ok, "over 24h rejected")
	t.check(not LFValidation.validate_duration_ms("abc").ok, "string rejected")
	t.check(not LFValidation.validate_duration_ms(null).ok, "null rejected")
	t.eq(LFValidation.validate_duration_ms(0).error, "invalid_duration", "duration error code")
	t.check(LFValidation.validate_species("pine").ok, "pine valid")
	t.check(LFValidation.validate_species("oak").ok, "oak valid")
	t.check(LFValidation.validate_species("birch").ok, "birch valid")
	t.check(not LFValidation.validate_species("cactus").ok, "cactus invalid")
	t.eq(LFValidation.validate_species("cactus").error, "invalid_species", "species error code")
	t.check(not LFValidation.validate_species(null).ok, "null species invalid")

	t.begin("models/settings")
	var defaults: Dictionary = AppSettings.defaults()
	t.eq(defaults.focus_duration_ms, 1_500_000, "default focus 25m")
	t.eq(defaults.rest_duration_ms, 300_000, "default rest 5m")
	t.eq(defaults.selected_species, "pine", "selected species")
	t.eq(defaults.selected_category_id, "", "selected category")
	t.eq(defaults.notifications_enabled, true, "notifications true")
	t.eq(defaults.daily_goal_minutes, 0, "goal off")
	t.eq(defaults.performance_profile, "balanced", "profile")
	t.eq(AppSettings.PRESETS.size(), 4, "four presets")
	t.eq(AppSettings.PRESETS[0].focus_ms, 900_000, "15 min preset")
	t.eq(AppSettings.PRESETS[1].focus_ms, 1_500_000, "25 min preset")
	t.eq(AppSettings.PRESETS[2].focus_ms, 3_000_000, "50 min preset")
	t.eq(AppSettings.PRESETS[3].focus_ms, 5_400_000, "90 min preset")
	var loaded := AppSettings.from_dict({"focus_duration_ms": -5, "rest_duration_ms": "x", "selected_species": "cactus", "selected_category_id": 5, "notifications_enabled": 1, "daily_goal_minutes": 9999, "performance_profile": "turbo"})
	t.eq(loaded.to_dict(), AppSettings.defaults(), "invalid fields fall back to defaults")
	var applied := AppSettings.apply_patch(AppSettings.defaults(), {"focus_duration_ms": 900_000, "selected_species": "oak"})
	t.check(applied.ok, "valid patch")
	t.eq(applied.settings.focus_duration_ms, 900_000, "focus patched")
	t.eq(applied.settings.selected_species, "oak", "species patched")
	t.eq(AppSettings.apply_patch(AppSettings.defaults(), {"focus_duration_ms": 0}).error, "invalid_duration", "zero duration patch")
	t.eq(AppSettings.apply_patch(AppSettings.defaults(), {"selected_species": "x"}).error, "invalid_species", "bad species patch")
	t.eq(AppSettings.apply_patch(AppSettings.defaults(), {"bogus": 1}).error, "unknown_setting", "unknown setting")
	t.check(not AppSettings.apply_patch(AppSettings.defaults(), {"daily_goal_minutes": -1}).ok, "negative goal rejected")
	t.check(not AppSettings.apply_patch(AppSettings.defaults(), {"notifications_enabled": 1}).ok, "non-bool notifications rejected")
	t.eq(AppSettings.apply_patch(AppSettings.defaults(), {"focus_duration_ms": 0}).settings, AppSettings.defaults(), "failed patch keeps settings")

	t.begin("save_state/empty and validate")
	var empty_state := SaveState.empty(123)
	t.eq(SaveState.validate(empty_state).ok, true, "empty state valid")
	t.eq(empty_state.forest.seed, 123, "empty seed passed")
	t.eq(empty_state.active_session, null, "no active session")
	t.eq(empty_state.active_rest, null, "no active rest")
	t.eq(empty_state.reward_policy_version, "R01@1", "root policy version")
	var normalized := SaveState.normalize({})
	t.check(SaveState.validate(normalized).ok, "normalized empty valid")
	t.eq(SaveState.validate(empty_state).error, "", "no error")

	t.begin("save_state/invariants")
	var bad_version := empty_state.duplicate(true)
	bad_version.reward_policy_version = "R01@0"
	t.check(not SaveState.validate(bad_version).ok, "unknown policy version rejected")
	var bad_remainder := empty_state.duplicate(true)
	bad_remainder.forest.reward_remainder_ms = RewardPolicy.UNIT_MS
	t.check(not SaveState.validate(bad_remainder).ok, "remainder out of range rejected")
	var bad_active := empty_state.duplicate(true)
	var focus_sess := FocusSession.create({"id": "a1", "species": "pine", "planned_ms": MIN, "start_utc_ms": 1000, "boot_id": "b"}).to_dict()
	focus_sess.status = "completed"
	bad_active.active_session = focus_sess
	t.check(not SaveState.validate(bad_active).ok, "non-focusing active_session rejected")
	var with_tree := empty_state.duplicate(true)
	var orphan_tree := tree.to_dict()
	with_tree.forest.trees.append(orphan_tree)
	t.check(not SaveState.validate(with_tree).ok, "tree referencing non-completed session rejected")

	t.begin("tree_placement/deterministic, valid surface, non-overlapping")
	var forest: Dictionary = ForestState.defaults(99)
	var forest_b: Dictionary = ForestState.defaults(99)
	var placed_a := TreePlacement.place_rewards(forest, "sess-A", "oak", 3, 1_700_000_000_000)
	var placed_b := TreePlacement.place_rewards(forest_b, "sess-A", "oak", 3, 1_700_000_000_000)
	t.eq(placed_a.size(), 3, "placed requested count")
	t.eq(placed_a, placed_b, "deterministic for same input")
	t.eq(forest.bounds, forest_b.bounds, "bounds deterministic")
	var ids := []
	for index in range(placed_a.size()):
		var tr: Dictionary = placed_a[index]
		t.eq(tr.id, "tree:sess-A:%d" % index, "id ordinal %d" % index)
		t.eq(tr.ordinal, index, "ordinal field")
		t.eq(tr.reward_session_id, "sess-A", "session link")
		t.eq(tr.species, "oak", "species")
		t.eq(tr.planted_utc_ms, 1_700_000_000_000, "planted time")
		t.eq(tr.growth_floor, 0, "growth floor 0")
		t.check(tr.x >= float(forest.bounds.min_x) and tr.x <= float(forest.bounds.max_x) and tr.z >= float(forest.bounds.min_z) and tr.z <= float(forest.bounds.max_z), "within bounds %d" % index)
		var surf: Dictionary = ForestField.surface_at(float(tr.x), float(tr.z), 99, 2)
		t.eq(surf.kind, "land", "tree on land %d" % index)
		t.check(float(surf.slope) <= ForestConfig.MAX_SLOPE, "slope ok %d" % index)
		ids.append(tr.id)
		for prev_index in range(index):
			var prev: Dictionary = placed_a[prev_index]
			var dist: float = sqrt(pow(float(prev.x) - float(tr.x), 2) + pow(float(prev.z) - float(tr.z), 2))
			t.check(dist >= ForestConfig.MIN_TREE_DISTANCE_M - 0.0001, "min distance %d/%d" % [prev_index, index])
	t.eq(ids.size(), 3, "unique ids")
	# Существующие деревья не сдвигаются, новые добавляются в конец.
	var snapshot_before: Array = forest.trees.duplicate(true)
	var bounds_before: Dictionary = forest.bounds.duplicate(true)
	var placed_c := TreePlacement.place_rewards(forest, "sess-B", "pine", 2, 1_700_000_100_000)
	t.eq(placed_c.size(), 2, "new batch placed")
	t.eq(forest.trees.slice(0, snapshot_before.size()), snapshot_before, "existing trees untouched and stay first")
	t.check(float(forest.bounds.max_x) >= float(bounds_before.max_x), "bounds only grow")
	for new_tree in placed_c:
		for old_tree in snapshot_before:
			var d2: float = sqrt(pow(float(old_tree.x) - float(new_tree.x), 2) + pow(float(old_tree.z) - float(new_tree.z), 2))
			t.check(d2 >= ForestConfig.MIN_TREE_DISTANCE_M - 0.0001, "new tree avoids old tree")
	var size_before_zero: int = forest.trees.size()
	var bounds_before_zero: Dictionary = forest.bounds.duplicate(true)
	t.eq(TreePlacement.place_rewards(forest, "sess-B", "pine", 0, 1).size(), 0, "zero count -> empty")
	t.eq(forest.trees.size(), size_before_zero, "zero count does not change trees")
	t.eq(forest.bounds, bounds_before_zero, "zero count does not change bounds")
