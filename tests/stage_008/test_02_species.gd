extends RefCounted
## Stage 008: all 9 tree species acceptance on the real API.
## Covers SP01-core, SP02-settings, SP05-plant/growth, SaveState/session persistence,
## SP08-backup roundtrip with 9 species + 1-minute test session, legacy 3-species import,
## invalid species rejection in backups/state.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const StatisticsController = preload("res://src/controllers/statistics_controller.gd")
const BackupController = preload("res://src/controllers/backup_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")
const UIFmtScript = preload("res://src/presentation/ui_format.gd")

const MIN := 60_000
const DAY := 86_400_000
const BASE_UTC := 1_800_000_000_000
const SEED := 909
const ALL_SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const LEGACY_SPECIES := ["pine", "oak", "birch"]
const EXPECTED_LABELS := {
	"pine": "Сосна", "spruce": "Ель", "oak": "Дуб", "birch": "Берёза",
	"maple": "Клён", "willow": "Ива", "larch": "Лиственница",
	"rowan": "Рябина", "cherry": "Вишня",
}
const EXPECTED_SCALES := {
	"pine": 1.0, "spruce": 1.05, "oak": 1.1, "birch": 0.95,
	"maple": 1.05, "willow": 0.92, "larch": 1.02, "rowan": 0.82, "cherry": 0.90,
}


func run(t) -> void:
	ForestField.clear_cache()
	_core_and_settings(t)
	_placement_and_growth(t)
	_sessions_and_state(t)
	_backup_roundtrip(t)
	_legacy_import(t)
	_invalid_species(t)


func _new_ctx(t, case_id: String, seed_value: int = SEED) -> Dictionary:
	var path: String = t.store_dir(case_id).path_join("state.json")
	var st: Dictionary = SaveState.empty(seed_value)
	st["forest"] = ForestState.defaults(seed_value)
	SaveStore.new(path).save_state(st)
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	repo = fc.repository
	var stats := StatisticsController.new(repo, fc)
	return {"path": path, "clock": clock, "repo": repo, "fc": fc, "stats": stats}


func _free(ctx: Dictionary) -> void:
	ctx.stats.free()
	ctx.fc.free()


func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)))


func _validate_placement(t, forest: Dictionary, seed_value: int, label: String) -> void:
	var bounds: Dictionary = forest.bounds
	var margin: float = ForestConfig.BOUNDS_MARGIN_M
	var trees: Array = forest.trees
	var ids := {}
	var xs: Array = []
	var zs: Array = []
	var violations := 0
	for i in range(trees.size()):
		var tr: Dictionary = trees[i]
		if ids.has(str(tr.id)):
			violations += 1
		ids[str(tr.id)] = true
		var tx: float = float(tr.x)
		var tz: float = float(tr.z)
		if tx < float(bounds.min_x) + margin - 0.0001 or tx > float(bounds.max_x) - margin + 0.0001:
			violations += 1
		if tz < float(bounds.min_z) + margin - 0.0001 or tz > float(bounds.max_z) - margin + 0.0001:
			violations += 1
		if str(ForestField.surface_at(tx, tz, seed_value, 2).kind) != "land":
			violations += 1
		if ForestField.is_water(tx, tz, seed_value, 2) or ForestField.is_rock(tx, tz, seed_value, 2):
			violations += 1
		if float(ForestField.surface_at(tx, tz, seed_value, 2).slope) > ForestConfig.MAX_SLOPE + 0.000001:
			violations += 1
		if not ALL_SPECIES.has(str(tr.species)):
			violations += 1
		if int(tr.growth_floor) != 0 or int(tr.planted_utc_ms) < 0:
			violations += 1
		for j in range(xs.size()):
			var dx: float = tx - float(xs[j])
			var dz: float = tz - float(zs[j])
			if dx * dx + dz * dz < ForestConfig.MIN_TREE_DISTANCE_M * ForestConfig.MIN_TREE_DISTANCE_M - 0.0001:
				violations += 1
		xs.append(tx)
		zs.append(tz)
	t.eq(violations, 0, "%s: no placement violations" % label)


func _core_and_settings(t) -> void:
	t.begin("SP01-core", "9 видов: FocusSession.SPECIES/SPECIES_LABELS/UIFmt.species_name/validate_species")
	t.eq(FocusSession.SPECIES, ALL_SPECIES, "SPECIES = canonical 9 ids")
	t.eq(FocusSession.SPECIES.size(), 9, "9 species")
	t.eq(FocusSession.SPECIES_LABELS.size(), 9, "9 species labels")
	for sp in ALL_SPECIES:
		t.eq(FocusSession.SPECIES_LABELS.get(sp, ""), EXPECTED_LABELS[sp], "label for %s" % sp)
		t.eq(UIFmtScript.species_name(sp), EXPECTED_LABELS[sp], "UIFmt.species_name(%s)" % sp)
		var v: Dictionary = LFValidation.validate_species(sp)
		t.eq(v.ok, true, "validate_species(%s) ok" % sp)
		t.eq(v.value, sp, "validate_species(%s) value" % sp)
		var sess := FocusSession.create({
			"id": "id_" + sp, "species": sp, "planned_ms": MIN,
			"start_utc_ms": BASE_UTC, "zone_id": "UTC", "boot_id": "boot-a",
		})
		t.eq(sess.species, sp, "FocusSession.create species %s" % sp)
		var restored := FocusSession.from_dict(JSON.parse_string(JSON.stringify(sess.to_dict())))
		t.eq(restored.species, sp, "FocusSession.from_dict species %s" % sp)
	for bad in ["cactus", "", "Pine", " pine", "sequoia", "sakura", null, 42, [], {}]:
		var r: Dictionary = LFValidation.validate_species(bad)
		t.eq(r.ok, false, "validate_species rejects %s" % str(bad))
		t.eq(r.error, "invalid_species", "invalid species error for %s" % str(bad))
	t.end()

	t.begin("SP02-settings", "selected_species для всех 9: apply_patch/from_dict/репозиторий/перезапуск; невалидный отклоняется")
	t.eq(AppSettings.DEFAULT_SPECIES, "pine", "default species still pine")
	t.eq(AppSettings.PRESETS.size(), 4, "4 duration presets unchanged")
	t.eq(AppSettings.DEFAULT_FOCUS_MS, 1_500_000, "default focus 1500000 unchanged")
	t.eq(AppSettings.DEFAULT_REST_MS, 300_000, "default rest 300000 unchanged")
	var dir: String = t.store_dir("SP02_settings")
	var path: String = dir.path_join("state.json")
	var st: Dictionary = SaveState.empty(SEED)
	st["forest"] = ForestState.defaults(SEED)
	SaveStore.new(path).save_state(st)
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	for sp in ALL_SPECIES:
		var patch: Dictionary = AppSettings.apply_patch(AppSettings.defaults(), {"selected_species": sp})
		t.eq(patch.ok, true, "apply_patch selected_species=%s ok" % sp)
		if bool(patch.get("ok", false)):
			t.eq(str(patch.settings.selected_species), sp, "apply_patch selected_species=%s" % sp)
		t.eq(AppSettings.from_dict({"selected_species": sp}).selected_species, sp, "from_dict selected_species=%s" % sp)
		var upd: Dictionary = repo.update_settings({"selected_species": sp})
		t.eq(upd.ok, true, "repo.update_settings selected_species=%s ok" % sp)
		t.eq(str(repo.get_settings().selected_species), sp, "repo settings selected_species=%s" % sp)
		var repo2 := ForestRepository.new(SaveStore.new(path))
		repo2.load()
		t.eq(str(repo2.get_settings().selected_species), sp, "reload selected_species=%s persisted" % sp)
	for bad in ["cactus", "", "Pine", null, 42]:
		var p: Dictionary = AppSettings.apply_patch(AppSettings.defaults(), {"selected_species": bad})
		t.eq(p.ok, false, "apply_patch rejects %s" % str(bad))
		t.eq(p.error, "invalid_species", "apply_patch error for %s" % str(bad))
		t.eq(AppSettings.from_dict({"selected_species": bad}).selected_species, "pine", "from_dict fallback pine for %s" % str(bad))
		var before: String = _norm(repo.get_settings())
		var upd_bad: Dictionary = repo.update_settings({"selected_species": bad})
		t.eq(upd_bad.ok, false, "repo.update_settings rejects %s" % str(bad))
		t.eq(upd_bad.error, "invalid_species", "repo.update_settings error for %s" % str(bad))
		t.eq(_norm(repo.get_settings()), before, "settings unchanged after invalid species %s" % str(bad))
	t.eq(SaveState.validate(repo.get_state()).ok, true, "state valid after species settings loop")
	t.end()


func _placement_and_growth(t) -> void:
	t.begin("SP05-plant", "Размещение 9 видов: детерминизм, land/без воды/скал/пересечений, id/ordinal, невалидный вид")
	for sp in ALL_SPECIES:
		var f1: Dictionary = ForestState.defaults(4242)
		var f2: Dictionary = ForestState.defaults(4242)
		var p1: Array = TreePlacement.place_rewards(f1, "sess_" + sp, sp, 2, BASE_UTC)
		var p2: Array = TreePlacement.place_rewards(f2, "sess_" + sp, sp, 2, BASE_UTC)
		t.eq(p1.size(), 2, "%s: place_rewards placed 2" % sp)
		t.eq(p1, p2, "%s: deterministic place_rewards" % sp)
		t.eq(f1.bounds, f2.bounds, "%s: deterministic bounds" % sp)
		for i in range(p1.size()):
			var tr: Dictionary = p1[i]
			t.eq(str(tr.species), sp, "%s tree %d species" % [sp, i])
			t.eq(str(tr.id), "tree:sess_%s:%d" % [sp, i], "%s tree %d id" % [sp, i])
			t.eq(int(tr.ordinal), i, "%s tree %d ordinal" % [sp, i])
			t.eq(int(tr.growth_floor), 0, "%s tree %d growth_floor 0" % [sp, i])
			t.eq(int(tr.planted_utc_ms), BASE_UTC, "%s tree %d planted" % [sp, i])
		_validate_placement(t, f1, 4242, "reward " + sp)
	# Смешанный лес: по 2 дерева каждого вида через place_trees.
	var mixed: Dictionary = ForestState.defaults(SEED)
	var mixed2: Dictionary = ForestState.defaults(SEED)
	var seen_species := {}
	for sp in ALL_SPECIES:
		var added: Array = TreePlacement.place_trees(mixed, 2, sp, BASE_UTC, "mix_" + sp)
		t.eq(added.size(), 2, "mixed: place_trees %s x2" % sp)
		for tr in added:
			seen_species[str(tr.species)] = int(seen_species.get(str(tr.species), 0)) + 1
		var added2: Array = TreePlacement.place_trees(mixed2, 2, sp, BASE_UTC, "mix_" + sp)
		t.eq(added2, added, "mixed: deterministic %s" % sp)
	t.eq(mixed.trees.size(), 18, "mixed forest 18 trees")
	t.eq(seen_species.size(), 9, "mixed forest contains 9 species")
	for sp in ALL_SPECIES:
		t.eq(int(seen_species.get(sp, 0)), 2, "mixed forest species count %s = 2" % sp)
	_validate_placement(t, mixed, SEED, "mixed forest")
	t.eq(mixed, mixed2, "mixed forest fully deterministic")
	# Невалидный вид отклоняется, лес не меняется.
	var invalid: Dictionary = ForestState.defaults(SEED)
	t.eq(TreePlacement.place_rewards(invalid, "sess_x", "cactus", 2, BASE_UTC).size(), 0, "place_rewards invalid species rejected")
	t.eq(TreePlacement.place_trees(invalid, 2, "cactus", BASE_UTC, "bad").size(), 0, "place_trees invalid species rejected")
	t.eq(invalid.trees.size(), 0, "invalid species leaves forest untouched")
	t.eq(TreePlacement.is_valid_position(invalid, 0.0, 0.0, "cactus"), false, "is_valid_position invalid species false")
	for sp in ALL_SPECIES:
		t.ok(TreePlacement.is_valid_position(ForestState.defaults(SEED), mixed.trees[0].x + 2.0, mixed.trees[0].z + 2.0, sp) in [true, false], "is_valid_position(%s) returns bool" % sp)
	t.end()

	t.begin("SP05-growth", "ForestGrowth: BASE_SCALES 9 видов (pine/oak/birch сохранены), рост/шкала/стадии/floor")
	t.eq(ForestGrowth.BASE_SCALES.size(), 9, "BASE_SCALES 9 entries")
	t.eq(float(ForestGrowth.BASE_SCALES.pine), 1.0, "pine scale 1.0 preserved")
	t.eq(float(ForestGrowth.BASE_SCALES.oak), 1.1, "oak scale 1.1 preserved")
	t.eq(float(ForestGrowth.BASE_SCALES.birch), 0.95, "birch scale 0.95 preserved")
	for sp in ALL_SPECIES:
		t.ok(ForestGrowth.BASE_SCALES.has(sp), "BASE_SCALES has %s" % sp)
		t.eq(float(ForestGrowth.BASE_SCALES.get(sp, 0.0)), float(EXPECTED_SCALES[sp]), "BASE_SCALES[%s] per spec" % sp)
		t.eq(ForestGrowth.growth_value(0), 0.0, "%s: growth_value(0)=0" % sp)
		t.eq(ForestGrowth.growth_value(ForestGrowth.FULL_AGE_MS), 1.0, "%s: growth_value(full)=1" % sp)
		t.eq(ForestGrowth.growth_value(ForestGrowth.FULL_AGE_MS * 2), 1.0, "%s: growth_value clamps to 1" % sp)
		var prev := -1.0
		var ages := [0, DAY, 3 * DAY, 6 * DAY, 7 * DAY]
		for a in ages:
			var sc: float = ForestGrowth.visual_scale(int(a), sp)
			t.ok(sc > 0.0 and sc >= prev, "%s: visual_scale non-decreasing at age %d" % [sp, int(a)], str(sc))
			prev = sc
		t.ok(ForestGrowth.visual_scale(7 * DAY, sp) > ForestGrowth.visual_scale(0, sp), "%s: adult scale > sprout scale" % sp)
		t.eq(ForestGrowth.stage(0), 0, "%s: stage(0)=0" % sp)
		t.eq(ForestGrowth.stage(DAY / 2), 1, "%s: stage(0.5d)=1" % sp)
		t.eq(ForestGrowth.stage(2 * DAY), 2, "%s: stage(2d)=2" % sp)
		t.eq(ForestGrowth.stage(5 * DAY), 3, "%s: stage(5d)=3" % sp)
	t.eq(ForestGrowth.age_ms(BASE_UTC, BASE_UTC + 1000, 5000), 5000, "age_ms respects floor")
	t.eq(ForestGrowth.updated_floor_ms(BASE_UTC, BASE_UTC - 1000, 3000), 3000, "clock rollback does not reduce floor")
	t.eq(ForestGrowth.updated_floor_ms(BASE_UTC, BASE_UTC + 4000, 3000), 4000, "floor advances with time")
	t.end()


func _sessions_and_state(t) -> void:
	t.begin("SP05-sessions", "Завершение 25-мин сессий по каждому из 9 видов: дерево вида в лесу, история, SaveState")
	var ctx = _new_ctx(t, "SP_sessions")
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	for sp in ALL_SPECIES:
		var res: Dictionary = fc.start_focus(sp, 25 * MIN, "")
		t.eq(res.get("ok", false), true, "start 25min %s ok" % sp)
		clock.advance(25 * MIN)
		var rec: Dictionary = fc.reconcile()
		t.eq(str(rec.get("outcome", "")), "completed", "25min %s completed" % sp)
	t.eq(repo.get_tree_count(), 9, "9 trees earned (one per species)")
	var trees: Array = repo.get_forest().trees
	var tree_species := {}
	for tr in trees:
		tree_species[str(tr.species)] = int(tree_species.get(str(tr.species), 0)) + 1
	for sp in ALL_SPECIES:
		t.eq(int(tree_species.get(sp, 0)), 1, "exactly 1 tree of species %s" % sp)
	var hist: Array = repo.get_history()
	var hist_species := {}
	for h in hist:
		hist_species[str(h.species)] = int(hist_species.get(str(h.species), 0)) + 1
	for sp in ALL_SPECIES:
		t.eq(int(hist_species.get(sp, 0)), 1, "exactly 1 completed session of species %s" % sp)
	t.eq(SaveState.validate(repo.get_state()).ok, true, "state valid with 9 species sessions/trees")
	t.eq(TreePlacement.is_valid_position(repo.get_forest(), float(trees[0].x) + 0.1, float(trees[0].z), str(trees[0].species)), false, "placed tree blocks too-close position")
	_validate_placement(t, repo.get_forest(), SEED, "earned 9 species forest")
	_free(ctx)
	t.end()


func _build_source_mixed(t, case_id: String) -> Dictionary:
	var ctx = _new_ctx(t, case_id)
	var fc: FocusController = ctx.fc
	var clock = ctx.clock
	var repo: ForestRepository = ctx.repo
	for sp in ALL_SPECIES:
		var res: Dictionary = fc.start_focus(sp, 25 * MIN, "")
		t.ok(res.get("ok", false), "source start %s ok" % sp)
		clock.advance(25 * MIN)
		fc.reconcile()
	# 1-минутная тестовая сессия: 1 взрослое дерево cherry, remainder не меняется, is_test в истории.
	var t1: Dictionary = fc.start_focus("cherry", MIN, "")
	t.ok(t1.get("ok", false), "source start 1-min cherry ok")
	clock.advance(MIN)
	var rec: Dictionary = fc.reconcile()
	t.eq(str(rec.get("outcome", "")), "completed", "source 1-min session completed")
	fc.update_settings({"selected_species": "cherry"})
	ctx["now"] = clock.wall_ms
	return ctx


func _backup_roundtrip(t) -> void:
	t.begin("SP08-backup", "Backup export/import roundtrip: 9 видов + тестовое взрослое дерево, 1-мин сессия planned_ms=60000/is_test, remainder 0, настройки")
	var src = _build_source_mixed(t, "SP08_src")
	var src_repo: ForestRepository = src.repo
	var src_fc: FocusController = src.fc
	var src_stats: StatisticsController = src.stats
	var now: int = int(src.now)
	var src_state: Dictionary = src_repo.get_state()
	t.eq(src_repo.get_tree_count(), 10, "source: 10 trees (9 ordinary + 1 test)")
	t.eq(src_repo.get_remainder_ms(), 0, "source: test session does not change remainder (0)")
	t.eq(src_repo.get_history().size(), 10, "source: history 10")
	var src_backup := BackupController.new(src_repo, src_fc, func(): return now)
	var exp: Dictionary = src_backup.build_export_text("0.2.4")
	t.eq(exp.get("ok", false), true, "export ok: %s" % str(exp.get("error", "")))
	var text: String = str(exp.get("text", ""))
	var env: Dictionary = JSON.parse_string(text)
	t.eq(str(env.format), "living-forest-backup", "envelope format")
	t.eq(int(env.metadata.treesCount), 10, "metadata treesCount 10")
	t.eq(int(env.metadata.sessionsCount), 10, "metadata sessionsCount 10")
	t.eq(int(env.metadata.rewardRemainderMs), 0, "metadata rewardRemainderMs 0")
	t.eq(BackupCodec.payload_checksum(env.payload), str(env.checksum.value), "checksum matches payload")
	var parsed: Dictionary = BackupCodec.parse_and_validate(text, now, BackupCodec.LIMITS)
	t.eq(parsed.get("ok", false), true, "parse_and_validate ok: %s" % str(parsed.get("error", "")))
	# Целевое состояние с другими данными.
	var target_ctx = _new_ctx(t, "SP08_target", 77)
	var trepo: ForestRepository = target_ctx.repo
	var tfc: FocusController = target_ctx.fc
	tfc.start_focus("pine", 25 * MIN, "")
	target_ctx.clock.advance(25 * MIN)
	tfc.reconcile()
	t.eq(trepo.get_tree_count(), 1, "target before import: 1 tree")
	var tbackup := BackupController.new(trepo, tfc, func(): return now)
	var before_bytes: String = FileAccess.get_file_as_string(target_ctx.path)
	var prep: Dictionary = tbackup.prepare_import(text)
	t.eq(prep.get("ok", false), true, "prepare_import ok: %s" % str(prep.get("error", "")))
	t.eq(int(prep.summary.treesCount), 10, "preview treesCount 10")
	t.eq(int(prep.summary.sessionsCount), 10, "preview sessionsCount 10")
	t.eq(FileAccess.get_file_as_string(target_ctx.path), before_bytes, "prepare_import does not touch state.json")
	var conf: Dictionary = tbackup.confirm_import(str(prep.get("token", "")))
	t.eq(conf.get("ok", false), true, "confirm_import ok: %s" % str(conf.get("error", "")))
	var tstate: Dictionary = trepo.get_state()
	t.eq(_norm(tstate.sessions), _norm(src_state.sessions), "imported sessions equal source")
	t.eq(_norm(tstate.forest.trees), _norm(src_state.forest.trees), "imported trees equal source")
	t.eq(_norm(tstate.settings), _norm(src_state.settings), "imported settings equal source")
	t.eq(int(tstate.forest.reward_remainder_ms), 0, "imported remainder 0")
	t.eq(str(tstate.settings.selected_species), "cherry", "imported selected_species cherry")
	var imported_trees: Array = tstate.forest.trees
	var imp_species := {}
	var adult_cherry := 0
	for tr in imported_trees:
		imp_species[str(tr.species)] = int(imp_species.get(str(tr.species), 0)) + 1
		if str(tr.species) == "cherry" and int(tr.growth_floor) == ForestGrowth.FULL_AGE_MS:
			adult_cherry += 1
	for sp in ALL_SPECIES:
		var expected_count: int = 2 if sp == "cherry" else 1
		t.eq(int(imp_species.get(sp, 0)), expected_count, "imported forest has species %s x%d" % [sp, expected_count])
	t.eq(adult_cherry, 1, "imported test cherry tree is fully grown")
	var session_60 := {}
	for s in tstate.sessions:
		if int(s.planned_ms) == MIN and str(s.status) == "completed":
			session_60 = s
	t.ok(not session_60.is_empty(), "imported 1-minute session present")
	if not session_60.is_empty():
		t.eq(int(session_60.successful_ms), MIN, "imported 1-min session successful_ms 60000")
		t.eq(str(session_60.species), "cherry", "imported 1-min session species cherry")
		t.eq(bool(session_60.get("is_test", false)), true, "imported 1-min session is_test=true")
		t.eq(int(session_60.reward_count), 1, "imported 1-min session reward_count 1")
	t.eq(tfc.get_state_name(), "idle", "focus controller idle after import")
	var tstats := StatisticsController.new(trepo, tfc)
	t.eq(_norm(tstats.get_statistics("month", now, 0)), _norm(src_stats.get_statistics("month", now, 0)), "statistics equal source after import")
	# Реэкспорт идентичен.
	var re: Dictionary = tbackup.build_export_text("0.2.4")
	t.eq(re.get("ok", false), true, "re-export ok")
	t.eq(str(re.get("text", "")), text, "re-export text identical")
	# Повторный импорт идемпотентен.
	var prep2: Dictionary = tbackup.prepare_import(text)
	t.eq(prep2.get("ok", false), true, "repeat prepare ok")
	var conf2: Dictionary = tbackup.confirm_import(str(prep2.get("token", "")))
	t.eq(conf2.get("ok", false), true, "repeat import ok")
	t.eq(_norm(trepo.get_state()), _norm(tstate), "repeat import idempotent, no duplicates")
	# Импорт при активной 1-мин сессии отклоняется до изменения файла.
	var sres: Dictionary = tfc.start_focus("oak", MIN, "")
	t.eq(sres.get("ok", false), true, "target starts 1-min focus")
	var bytes_focus: String = FileAccess.get_file_as_string(target_ctx.path)
	var prep_focus: Dictionary = tbackup.prepare_import(text)
	t.eq(prep_focus.get("ok", true), false, "import while focusing rejected")
	t.eq(str(prep_focus.get("error", "")), "active_session", "focusing error active_session")
	t.eq(FileAccess.get_file_as_string(target_ctx.path), bytes_focus, "rejected import leaves state.json unchanged")
	t.eq(tfc.get_state_name(), "focusing", "focusing session remains active")
	tfc.cancel_focus()
	tstats.free()
	src_backup.free()
	tbackup.free()
	_free(src)
	_free(target_ctx)
	t.end()


func _legacy_import(t) -> void:
	t.begin("SP08-legacy", "Импорт старого бэкапа/состояния с 3 видами (pine/oak/birch) без миграции формата")
	# Создаём legacy-состояние только с 3 старыми видами.
	var legacy_ctx = _new_ctx(t, "SP08_legacy_src", 33)
	var fc: FocusController = legacy_ctx.fc
	var clock = legacy_ctx.clock
	var repo: ForestRepository = legacy_ctx.repo
	for sp in LEGACY_SPECIES:
		fc.start_focus(sp, 25 * MIN, "")
		clock.advance(25 * MIN)
		fc.reconcile()
	fc.update_settings({"selected_species": "birch"})
	t.eq(repo.get_tree_count(), 3, "legacy source: 3 trees")
	var now: int = clock.wall_ms
	var backup := BackupController.new(repo, fc, func(): return now)
	var exp: Dictionary = backup.build_export_text("0.2.3")
	t.eq(exp.get("ok", false), true, "legacy export ok")
	var legacy_text: String = str(exp.text)
	var legacy_env: Dictionary = JSON.parse_string(legacy_text)
	for s in legacy_env.payload.state.sessions:
		t.ok(LEGACY_SPECIES.has(str(s.species)), "legacy session species is legacy: %s" % str(s.species))
	# Импорт в новую версию.
	var target = _new_ctx(t, "SP08_legacy_target", 44)
	var tbackup := BackupController.new(target.repo, target.fc, func(): return now)
	var prep: Dictionary = tbackup.prepare_import(legacy_text)
	t.eq(prep.get("ok", false), true, "legacy prepare_import ok: %s" % str(prep.get("error", "")))
	var conf: Dictionary = tbackup.confirm_import(str(prep.get("token", "")))
	t.eq(conf.get("ok", false), true, "legacy confirm_import ok: %s" % str(conf.get("error", "")))
	t.eq(_norm(target.repo.get_state()), _norm(repo.get_state()), "legacy state imported identically")
	t.eq(target.repo.get_tree_count(), 3, "legacy import: 3 trees")
	# Фикстура старого бэкапа (tests/fixtures/stage_008_legacy_3species_backup.json).
	var fixture_text := FileAccess.get_file_as_string("res://tests/fixtures/stage_008_legacy_3species_backup.json")
	t.ok(fixture_text.length() > 0, "legacy backup fixture exists")
	if fixture_text.length() > 0:
		var fixture_env: Dictionary = JSON.parse_string(fixture_text)
		t.eq(str(fixture_env.get("format", "")), "living-forest-backup", "fixture format")
		var fctx = _new_ctx(t, "SP08_legacy_fixture", 55)
		var fbackup := BackupController.new(fctx.repo, fctx.fc, func(): return int(fixture_env.get("exportedAtUtcMs", now)))
		var fprep: Dictionary = fbackup.prepare_import(fixture_text)
		t.eq(fprep.get("ok", false), true, "legacy fixture prepare_import ok: %s" % str(fprep.get("error", "")))
		var fconf: Dictionary = fbackup.confirm_import(str(fprep.get("token", "")))
		t.eq(fconf.get("ok", false), true, "legacy fixture confirm_import ok: %s" % str(fconf.get("error", "")))
		var ftrees: Array = fctx.repo.get_forest().trees
		t.eq(ftrees.size(), 3, "legacy fixture: 3 trees")
		for tr in ftrees:
			t.ok(LEGACY_SPECIES.has(str(tr.species)), "legacy fixture tree species legacy: %s" % str(tr.species))
		t.eq(str(fctx.repo.get_settings().selected_species), "birch", "legacy fixture selected_species birch")
		t.eq(fctx.repo.get_remainder_ms(), 0, "legacy fixture remainder 0")
		fbackup.free()
		_free(fctx)
	# Старое state.json-состояние (legacy_state.json) читается новым SaveStore.
	var legacy_state_path: String = "res://tests/fixtures/stage_008_legacy_3species_state.json"
	if FileAccess.file_exists(legacy_state_path):
		var sdir: String = t.store_dir("SP08_legacy_state")
		var spath: String = sdir.path_join("state.json")
		DirAccess.copy_absolute(ProjectSettings.globalize_path(legacy_state_path), spath)
		var lrepo := ForestRepository.new(SaveStore.new(spath))
		var linfo: Dictionary = lrepo.load()
		t.eq(linfo.get("ok", true), true, "legacy state.json loads: %s" % str(linfo.get("error", "")))
		t.eq(SaveState.validate(lrepo.get_state()).ok, true, "legacy state.json valid under 9-species code")
		t.eq(lrepo.get_tree_count(), 3, "legacy state.json: 3 trees")
		t.eq(str(lrepo.get_settings().selected_species), "birch", "legacy state.json selected_species birch")
	else:
		t.ok(false, "legacy state fixture exists")
	backup.free()
	tbackup.free()
	_free(legacy_ctx)
	_free(target)
	t.end()


func _resign(env: Dictionary) -> String:
	var e: Dictionary = env.duplicate(true)
	e["metadata"] = BackupCodec.metadata_for_state(e["payload"]["state"])
	e["checksum"]["value"] = BackupCodec.payload_checksum(e["payload"])
	return BackupCodec.serialize(e)


func _invalid_species(t) -> void:
	t.begin("SP08-invalid", "Невалидный species отвергается: SaveState и backup (session/tree/settings), состояние не меняется")
	var src = _new_ctx(t, "SP08_invalid_src", 66)
	var fc: FocusController = src.fc
	var clock = src.clock
	var repo: ForestRepository = src.repo
	fc.start_focus("maple", 25 * MIN, "")
	clock.advance(25 * MIN)
	fc.reconcile()
	fc.update_settings({"selected_species": "maple"})
	var now: int = clock.wall_ms
	var backup := BackupController.new(repo, fc, func(): return now)
	var env: Dictionary = JSON.parse_string(str(backup.build_export_text("0.2.4").text))
	var valid_text: String = _resign(env)
	t.eq(BackupCodec.parse_and_validate(valid_text, now, BackupCodec.LIMITS).ok, true, "re-signed valid envelope accepted")
	# 1) session species.
	var e1: Dictionary = env.duplicate(true)
	e1["payload"]["state"]["sessions"][0]["species"] = "cactus"
	var r1: Dictionary = BackupCodec.parse_and_validate(_resign(e1), now, BackupCodec.LIMITS)
	t.eq(r1.get("ok", true), false, "invalid session species rejected")
	t.eq(str(r1.get("error", "")), "invalid_session", "invalid session species error")
	# 2) tree species.
	var e2: Dictionary = env.duplicate(true)
	e2["payload"]["state"]["forest"]["trees"][0]["species"] = "sequoia"
	var r2: Dictionary = BackupCodec.parse_and_validate(_resign(e2), now, BackupCodec.LIMITS)
	t.eq(r2.get("ok", true), false, "invalid tree species rejected")
	t.eq(str(r2.get("error", "")), "invalid_tree", "invalid tree species error")
	# 3) settings selected_species.
	var e3: Dictionary = env.duplicate(true)
	e3["payload"]["state"]["settings"]["selected_species"] = "cactus"
	var r3: Dictionary = BackupCodec.parse_and_validate(_resign(e3), now, BackupCodec.LIMITS)
	t.eq(r3.get("ok", true), false, "invalid settings species rejected")
	t.eq(str(r3.get("error", "")), "invalid_settings", "invalid settings species error")
	# 4) Подмена без пересчёта checksum.
	var e4: Dictionary = env.duplicate(true)
	e4["payload"]["state"]["sessions"][0]["species"] = "cactus"
	var r4: Dictionary = BackupCodec.parse_and_validate(BackupCodec.serialize(e4), now, BackupCodec.LIMITS)
	t.eq(r4.get("ok", true), false, "mutated without checksum rejected")
	# Импорт через контроллер: отказ, state.json и память не меняются.
	var target = _new_ctx(t, "SP08_invalid_target", 67)
	var tbackup := BackupController.new(target.repo, target.fc, func(): return now)
	var before_file: String = FileAccess.get_file_as_string(target.path)
	var before_state: String = _norm(target.repo.get_state())
	for pair in [["session", _resign(e1), "invalid_session"], ["tree", _resign(e2), "invalid_tree"], ["settings", _resign(e3), "invalid_settings"]]:
		var prep: Dictionary = tbackup.prepare_import(str(pair[1]))
		t.eq(prep.get("ok", true), false, "controller rejects invalid %s species" % str(pair[0]))
		t.eq(str(prep.get("error", "")), str(pair[2]), "controller error for %s" % str(pair[0]))
		t.eq(tbackup.get_last_import_error(), str(pair[2]), "last_import_error for %s" % str(pair[0]))
		t.eq(FileAccess.get_file_as_string(target.path), before_file, "state.json unchanged after %s reject" % str(pair[0]))
		t.eq(_norm(target.repo.get_state()), before_state, "memory state unchanged after %s reject" % str(pair[0]))
	# SaveState.validate отвергает невалидный species в session/tree/settings.
	var base_state: Dictionary = repo.get_state().duplicate(true)
	var s1: Dictionary = base_state.duplicate(true)
	s1["sessions"][0]["species"] = "cactus"
	var v1: Dictionary = SaveState.validate(s1)
	t.eq(v1.ok, false, "SaveState rejects invalid session species")
	t.eq(str(v1.error), "invalid_session_species", "SaveState error invalid_session_species")
	var s2: Dictionary = base_state.duplicate(true)
	s2["forest"]["trees"][0]["species"] = "cactus"
	var v2: Dictionary = SaveState.validate(s2)
	t.eq(v2.ok, false, "SaveState rejects invalid tree species")
	t.eq(str(v2.error), "invalid_tree_species", "SaveState error invalid_tree_species")
	var s3: Dictionary = base_state.duplicate(true)
	s3["settings"]["selected_species"] = "cactus"
	var v3: Dictionary = SaveState.validate(s3)
	t.eq(v3.ok, false, "SaveState rejects invalid settings species")
	t.eq(str(v3.error), "invalid_settings_species", "SaveState error invalid_settings_species")
	# StateCodec.decode отвергает такой файл (checksum корректен, но состояние невалидно).
	var bad_text: String = StateCodec.encode(s3)
	var dec: Dictionary = StateCodec.decode(bad_text)
	t.eq(dec.get("ok", true), false, "StateCodec rejects invalid settings species")
	t.eq(str(dec.get("error", "")), "invalid_state", "StateCodec error invalid_state")
	t.eq(str(dec.get("detail", "")), "invalid_settings_species", "StateCodec detail invalid_settings_species")
	backup.free()
	tbackup.free()
	_free(target)
	_free(src)
	t.end()