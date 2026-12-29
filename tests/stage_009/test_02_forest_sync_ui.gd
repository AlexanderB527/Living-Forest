extends RefCounted
## Stage 009 (ForestSync): headless UI acceptance on real main.tscn (Diorama + ForestView + LFApp):
## FS01-empty (0 trees, natural plot, no showcase/«Демо-участок», badge «Ваш лес · 0»),
## FS02 ordinary 25min visible on home and «Мой лес» immediately/persisted/restart/growth,
## FS03 test 1min via home chip and settings button for all 9 species -> adult tree visible immediately,
## persisted/imported; FS04 badge/counter, screen switching home<->forest, auto-fit, kill recovery, growth live.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FakeBridge = preload("res://tests/dev_ui/fake_android_bridge.gd")
const DioramaCameraScript = preload("res://src/forest/visual/diorama_camera.gd")

const MIN := 60_000
const DAY := 86_400_000
const FULL_AGE_MS := 604_800_000
const BASE_UTC := 1_800_000_000_000
const ALL_SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const LABELS := {
	"pine": "Сосна", "spruce": "Ель", "oak": "Дуб", "birch": "Берёза",
	"maple": "Клён", "willow": "Ива", "larch": "Лиственница",
	"rowan": "Рябина", "cherry": "Вишня",
}


func run(t) -> void:
	await _empty_start_and_switching(t)
	await _ordinary_session_ui(t)
	await _test_all_species_ui_and_import(t)
	await _growth_live_and_kill(t)


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _frames(n: int = 2) -> void:
	for _i in range(n):
		await _tree().process_frame


func _make_main(t, case_id: String, clock_ref = null, dir_override: String = "") -> Dictionary:
	var root := _tree().root
	root.size = Vector2i(720, 1280)
	var clock = clock_ref if clock_ref != null else TestClock.new()
	if clock_ref == null:
		clock.wall_ms = BASE_UTC
		clock.mono_value = 10_000
	var dir: String = dir_override if dir_override != "" else ProjectSettings.globalize_path(t.store_dir(case_id))
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	var main: Node = (load("res://src/presentation/main.tscn") as PackedScene).instantiate()
	var ui := main.get_node("UI")
	ui.clock_override = clock
	ui.store_dir_override = dir
	ui.offset_minutes_override = 0
	ui.bridge_override = bridge
	root.add_child(main)
	await _frames(3)
	return {"main": main, "app": ui, "diorama": main.get_node("Diorama"), "clock": clock, "bridge": bridge, "dir": dir}


func _free_main(ctx: Dictionary) -> void:
	var main: Node = ctx.main
	main.queue_free()
	await _frames(2)


func _press(node: Node) -> void:
	(node as BaseButton).pressed.emit()


func _btn(root: Node, node_name: String) -> Button:
	return root.find_child(node_name, true, false) as Button


func _label(root: Node, node_name: String) -> Label:
	return root.find_child(node_name, true, false) as Label


func _all_text(root: Node) -> String:
	var parts: PackedStringArray = []
	for node in root.find_children("*", "Label", true, false):
		parts.append((node as Label).text)
	for node in root.find_children("*", "Button", true, false):
		parts.append((node as Button).text)
	return " | ".join(parts)


func _forest_view(diorama: Node):
	return diorama.get("_forest_view")


func _check_budget(t, diorama: Node, label: String) -> void:
	var stats: Dictionary = diorama.get_render_stats()
	t.eq(bool(stats.get("showcase", true)), false, "%s: showcase false" % label)
	t.eq(int(stats.get("textures", 1)), 0, "%s: 0 textures" % label)
	t.ok(int(stats.get("triangles", 999999)) <= 180000, "%s: triangles within 180k" % label, str(stats.get("triangles", -1)))
	t.ok(int(stats.get("draw_calls_estimate", 999)) <= 70, "%s: draw calls within 70" % label, str(stats.get("draw_calls_estimate", -1)))
	t.eq(bool(stats.get("within_budget", false)), true, "%s: within_budget true" % label)


func _check_fit(t, main: Node, diorama: Node, label: String) -> void:
	var camera := main.get_node_or_null("Diorama/Camera") as Camera3D
	t.ok(camera != null, "%s: Camera exists" % label)
	if camera == null:
		return
	var viewport_size: Vector2 = main.get_viewport().get_visible_rect().size
	var frame_rect: Rect2 = diorama.get_frame_rect()
	var fit_bounds: Rect2 = diorama.get_fit_bounds()
	var projected: Rect2 = DioramaCameraScript.projected_bounds_pixel_rect(fit_bounds, camera, viewport_size)
	t.ok(projected.size.x > 50.0 and projected.size.y > 50.0, "%s: fit geometry non-trivial" % label, str(projected))
	t.ok(frame_rect.grow(1.5).encloses(projected), "%s: projected fits frame_rect" % label, "frame=%s projected=%s" % [str(frame_rect), str(projected)])
	var fits_95 := projected.size.x <= frame_rect.size.x * 0.95 + 0.5 and projected.size.y <= frame_rect.size.y * 0.95 + 0.5
	t.ok(fits_95, "%s: auto-fit leaves margin (<=95%% of frame)" % label, "proj=%s frame=%s" % [str(projected.size), str(frame_rect.size)])
	var pc := projected.position + projected.size * 0.5
	var fc := frame_rect.position + frame_rect.size * 0.5
	t.ok(absf(pc.x - fc.x) < 2.5 and absf(pc.y - fc.y) < 2.5, "%s: centered in frame_rect" % label, "proj_center=%s frame_center=%s" % [str(pc), str(fc)])


func _empty_start_and_switching(t) -> void:
	t.begin("FS01-empty-ui", "Пустой старт: реальный участок 0 деревьев (без showcase/«Демо-участок»), бейдж «Ваш лес · 0» на главной и в «Мой лес», один Diorama")
	var ctx = await _make_main(t, "FS01_empty")
	var app: CanvasLayer = ctx.app
	var diorama: Node = ctx.diorama
	var home := app.get_node("Screen") as Control
	var stub := app.get_node("StubScreen") as Control
	var snap: Dictionary = app.controller.get_snapshot()
	t.eq(int(snap.get("tree_count", -1)), 0, "empty: snapshot tree_count 0")
	t.eq((snap.get("forest", {}).get("trees", []) as Array).size(), 0, "empty: forest.trees empty")
	t.eq(int(diorama.get_tree_count()), 0, "empty: diorama tree_count 0")
	t.eq(bool(diorama.is_showcase()), false, "empty: diorama.is_showcase() false")
	t.eq(bool(diorama.get_render_stats().get("showcase", true)), false, "empty: render stats showcase false")
	_check_budget(t, diorama, "empty")
	var fv = _forest_view(diorama)
	t.ok(fv != null and bool(fv.get("visible")), "empty: ForestView exists and visible")
	if fv != null:
		var info: Dictionary = fv.get_info()
		t.eq(int(info.get("tree_count", -1)), 0, "empty: ForestView tree_count 0")
		t.eq(bool(info.get("showcase", true)), false, "empty: ForestView showcase false")
		t.eq(bool(info.get("empty", false)), true, "empty: ForestView reports empty=true")
		t.ok(int(info.get("triangles_base", 0)) > 0, "empty: terrain/decor built from field", str(info.get("triangles_base", 0)))
	var badge_home := _label(home, "ForestBadge")
	t.ok(badge_home != null, "empty: home ForestBadge exists")
	if badge_home != null:
		t.eq(badge_home.text, "Ваш лес · 0", "empty: home badge «Ваш лес · 0»")
	t.ok(not _all_text(home).contains("Демо-участок"), "empty: home has no «Демо-участок»")
	t.ok(not _all_text(home).contains("Демо"), "empty: home has no demo label")
	t.ok(not _all_text(stub).contains("Демо-участок"), "empty: forest screen has no «Демо-участок»")
	# Авто-фит пустого участка на главной.
	_check_fit(t, ctx.main, diorama, "empty home")
	var home_rect: Rect2 = diorama.get_frame_rect()
	var diorama_id: int = diorama.get_instance_id()
	t.eq(app.get_node_or_null("StubScreen") != null, true, "forest screen node exists")
	# Переход на «Мой лес».
	_press(_btn(home, "NavForest"))
	await _frames(3)
	t.ok(stub.visible, "forest screen visible")
	var stub_badge := _label(stub, "ForestBadge")
	t.ok(stub_badge != null and stub_badge.text == "Ваш лес · 0", "empty forest screen badge «Ваш лес · 0»", stub_badge.text if stub_badge != null else "")
	var overlay := stub.find_child("Overlay", true, false) as ColorRect
	t.ok(overlay == null or not overlay.visible, "forest screen has no opaque overlay")
	t.eq(diorama.get_view_mode(), "forest", "diorama switches to forest framing")
	t.eq(int(diorama.get_tree_count()), 0, "forest screen diorama tree_count 0")
	var forest_rect: Rect2 = diorama.get_frame_rect()
	t.ok(forest_rect.size.y > home_rect.size.y + 1.0, "forest framing taller than home framing", "%s vs %s" % [str(forest_rect.size), str(home_rect.size)])
	_check_fit(t, ctx.main, diorama, "empty forest")
	# Назад на главную: тот же Diorama, тот же лес.
	_press(_btn(stub, "BackButton"))
	await _frames(3)
	t.ok(home.visible, "home visible after BackButton")
	t.eq(diorama.get_instance_id(), diorama_id, "same Diorama instance after screen switch")
	t.eq(diorama.get_view_mode(), "home", "diorama back to home framing")
	t.eq(int(diorama.get_tree_count()), 0, "diorama still 0 trees after switch")
	t.eq(_label(home, "ForestBadge").text, "Ваш лес · 0", "home badge still «Ваш лес · 0»")
	# Панель главной не перекрывает область диорамы.
	var panel := home.find_child("FocusSetupPanel", true, false) as Control
	var diorama_rect: Rect2 = home.get_diorama_rect()
	t.ok(panel != null and panel.get_global_rect().position.y >= diorama_rect.position.y + diorama_rect.size.y - 2.0, "home panel does not overlap diorama rect", "panel=%s diorama=%s" % [str(panel.get_global_rect()) if panel != null else "null", str(diorama_rect)])
	await _free_main(ctx)
	t.end()


func _ordinary_session_ui(t) -> void:
	t.begin("FS02-ordinary-ui", "Обычная 25 мин через UI: дерево видно на главной/«Мой лес» сразу, бейдж «Ваш лес · 1», рост R02, restart")
	var ctx = await _make_main(t, "FS02_ordinary_ui")
	var app: CanvasLayer = ctx.app
	var diorama: Node = ctx.diorama
	var clock = ctx.clock
	var home := app.get_node("Screen") as Control
	var complete := app.get_node("CompleteScreen") as Control
	t.eq(int(diorama.get_tree_count()), 0, "ordinary pre: 0 trees")
	_press(_btn(home, "StartButton"))
	await _frames(2)
	t.eq(app.controller.get_state_name(), "focusing", "ordinary: focusing started from home")
	t.eq(int(app.controller.get_snapshot().get("planned_ms", 0)), 25 * MIN, "ordinary: planned 25 min")
	clock.advance(25 * MIN)
	app._process(0.3)
	await _frames(2)
	t.eq(app.controller.get_state_name(), "completed", "ordinary: completed after 25 min")
	t.eq(int(diorama.get_tree_count()), 1, "ordinary: diorama shows the new tree immediately (before dismiss)")
	t.ok(complete.visible, "ordinary: CompleteScreen visible")
	var snap: Dictionary = app.controller.get_snapshot()
	var trees: Array = snap.get("forest", {}).get("trees", [])
	t.eq(int(snap.get("tree_count", -1)), 1, "ordinary: snapshot tree_count 1")
	t.eq(trees.size(), 1, "ordinary: ForestState has 1 tree")
	if trees.size() == 1:
		t.eq(str(trees[0].species), "pine", "ordinary: tree species pine")
		t.eq(int(trees[0].growth_floor), 0, "ordinary: tree growth_floor 0")
	if _forest_view(diorama) != null:
		t.eq(int(_forest_view(diorama).get_info().get("tree_count", -1)), 1, "ordinary: ForestView instance_count 1")
	t.eq(_label(home, "ForestBadge").text, "Ваш лес · 1", "ordinary: home badge updates to «Ваш лес · 1» while complete screen")
	var complete_species := _label(complete, "SpeciesName")
	t.ok(complete_species != null and complete_species.text == LABELS.pine, "ordinary: CompleteScreen species Сосна", complete_species.text if complete_species != null else "")
	var complete_minutes := _label(complete, "Minutes")
	t.ok(complete_minutes != null and complete_minutes.text == "25 мин", "ordinary: CompleteScreen minutes 25 мин", complete_minutes.text if complete_minutes != null else "")
	var grown := complete.find_child("GrownSapling", true, false)
	t.ok(grown != null and str(grown.get("species_id")) == "pine", "ordinary: GrownSapling species pine")
	_press(_btn(complete, "CompleteHomeButton"))
	await _frames(3)
	t.ok(home.visible, "ordinary: home visible after CompleteHomeButton")
	t.eq(int(diorama.get_tree_count()), 1, "ordinary: home still shows 1 tree")
	t.eq(_label(home, "ForestBadge").text, "Ваш лес · 1", "ordinary: home badge «Ваш лес · 1»")
	_check_fit(t, ctx.main, diorama, "ordinary 1 tree home")
	# «Мой лес»: тот же лес, бейдж, full-viewport кадрирование.
	_press(_btn(home, "NavForest"))
	await _frames(3)
	var stub := app.get_node("StubScreen") as Control
	var forest_badge := _label(stub, "ForestBadge")
	t.ok(forest_badge != null and forest_badge.text == "Ваш лес · 1", "ordinary: forest screen badge «Ваш лес · 1»", forest_badge.text if forest_badge != null else "")
	t.eq(int(diorama.get_tree_count()), 1, "ordinary: forest screen shows same 1 tree")
	t.eq(diorama.get_view_mode(), "forest", "ordinary: forest view mode")
	_check_fit(t, ctx.main, diorama, "ordinary 1 tree forest")
	var forest_rect: Rect2 = diorama.get_frame_rect()
	_press(_btn(stub, "BackButton"))
	await _frames(3)
	t.ok(home.visible and diorama.get_view_mode() == "home", "ordinary: back to home")
	t.ok(diorama.get_frame_rect().size.y < forest_rect.size.y, "ordinary: home framing smaller than forest framing")
	# Restart (kill/relaunch): дерево и бейдж сохраняются.
	var trees_before: String = JSON.stringify(snap.forest.trees)
	var clock2 = TestClock.new()
	clock2.wall_ms = clock.wall_ms + 60_000
	clock2.mono_value = 10_000
	await _free_main(ctx)
	var ctx2 = await _make_main(t, "FS02_ordinary_ui", clock2, ctx.dir)
	var app2: CanvasLayer = ctx2.app
	var diorama2: Node = ctx2.diorama
	var home2 := app2.get_node("Screen") as Control
	t.eq(int(diorama2.get_tree_count()), 1, "ordinary restart: diorama shows 1 tree")
	t.eq(_label(home2, "ForestBadge").text, "Ваш лес · 1", "ordinary restart: badge «Ваш лес · 1»")
	t.eq(JSON.stringify(app2.controller.get_snapshot().forest.trees), trees_before, "ordinary restart: same tree coordinates/species")
	_check_fit(t, ctx2.main, diorama2, "ordinary restart home")
	await _free_main(ctx2)
	t.end()


func _complete_test_focus(t, app: CanvasLayer, clock, label: String) -> void:
	t.eq(app.controller.get_state_name(), "focusing", "%s: focusing" % label)
	var snap: Dictionary = app.controller.get_snapshot()
	t.eq(int(snap.get("planned_ms", 0)), MIN, "%s: planned_ms 60000" % label)
	t.eq(bool(snap.get("active_session", {}).get("is_test", false)), true, "%s: active session is_test=true" % label)
	clock.advance(MIN)
	app._process(0.3)
	await _frames(2)
	t.eq(app.controller.get_state_name(), "completed", "%s: completed at 60s" % label)


func _test_all_species_ui_and_import(t) -> void:
	t.begin("FS03-test-all9-ui", "1-мин тест через чип на главной (8 видов) и кнопку настроек (cherry): 9 взрослых деревьев в реальном лесу сразу, бейдж 0→9, restart, импорт")
	var ctx = await _make_main(t, "FS03_all9_ui")
	var app: CanvasLayer = ctx.app
	var diorama: Node = ctx.diorama
	var clock = ctx.clock
	var home := app.get_node("Screen") as Control
	var complete := app.get_node("CompleteScreen") as Control
	var settings := app.get_node("SettingsScreen") as Control
	var chip := _btn(home, "Duration1Test")
	var start := _btn(home, "StartButton")
	t.ok(chip != null and start != null, "home chip Duration1Test and StartButton exist")
	if chip == null or start == null:
		await _free_main(ctx)
		t.end()
		return
	for idx in range(ALL_SPECIES.size()):
		var sp: String = ALL_SPECIES[idx]
		if idx < ALL_SPECIES.size() - 1:
			_press(chip)
			await _frames(1)
			var card := _btn(home, "Species_" + sp)
			t.ok(card != null, "home card Species_%s exists" % sp)
			if card != null:
				_press(card)
			await _frames(1)
			_press(start)
		else:
			# Последний вид (cherry) — через кнопку тестового фокуса в настройках.
			_press(_btn(home, "NavSettings"))
			await _frames(2)
			var opt := _btn(settings, "SpeciesOption_" + sp)
			t.ok(opt != null, "settings SpeciesOption_cherry exists")
			if opt != null:
				_press(opt)
			await _frames(1)
			_press(_btn(settings, "StartTestFocusButton"))
		await _frames(2)
		await _complete_test_focus(t, app, clock, "test %s" % sp)
		t.eq(int(diorama.get_tree_count()), idx + 1, "%s: diorama shows %d tree(s) immediately" % [sp, idx + 1])
		var snap: Dictionary = app.controller.get_snapshot()
		t.eq(int(snap.get("tree_count", -1)), idx + 1, "%s: snapshot tree_count %d" % [sp, idx + 1])
		var trees: Array = snap.get("forest", {}).get("trees", [])
		var last: Dictionary = trees[trees.size() - 1] if trees.size() > 0 else {}
		t.eq(str(last.get("species", "")), sp, "%s: newly planted tree has selected species" % sp)
		t.eq(int(last.get("growth_floor", -1)), FULL_AGE_MS, "%s: newly planted tree fully grown" % sp)
		t.eq(int(snap.get("reward_remainder_ms", -1)), 0, "%s: test session does not change remainder" % sp)
		t.eq(_label(home, "ForestBadge").text, "Ваш лес · %d" % (idx + 1), "%s: home badge count %d" % [sp, idx + 1])
		t.ok(complete.visible, "%s: CompleteScreen visible" % sp)
		var cspecies := _label(complete, "SpeciesName")
		t.ok(cspecies != null and cspecies.text == LABELS[sp], "%s: CompleteScreen species label" % sp, cspecies.text if cspecies != null else "")
		var cmin := _label(complete, "Minutes")
		t.ok(cmin != null and cmin.text == "1 мин", "%s: CompleteScreen minutes 1 мин" % sp, cmin.text if cmin != null else "")
		var grown := complete.find_child("GrownSapling", true, false)
		t.ok(grown != null and str(grown.get("species_id")) == sp and absf(float(grown.get("growth")) - 1.0) < 0.001, "%s: GrownSapling fully grown" % sp)
		var reward_text := _label(complete, "RewardSummary")
		if reward_text != null:
			t.ok(reward_text.text.contains("1") and (reward_text.text.contains("дерев") or reward_text.text.contains("растен")), "%s: reward summary mentions 1 tree" % sp, reward_text.text)
		if idx < ALL_SPECIES.size() - 1:
			_press(_btn(complete, "CompleteHomeButton"))
			await _frames(2)
			t.ok(home.visible, "%s: returned home" % sp)
	# После cherry (запуск из настроек) — на главную.
	_press(_btn(complete, "CompleteHomeButton"))
	await _frames(3)
	t.ok(home.visible, "all9: home visible after last complete")
	t.eq(int(diorama.get_tree_count()), 9, "all9: diorama shows 9 trees")
	t.eq(_label(home, "ForestBadge").text, "Ваш лес · 9", "all9: home badge «Ваш лес · 9»")
	var snap9: Dictionary = app.controller.get_snapshot()
	var trees9: Array = snap9.get("forest", {}).get("trees", [])
	t.eq(trees9.size(), 9, "all9: ForestState 9 trees")
	var species_seen := {}
	for tr in trees9:
		species_seen[str(tr.species)] = int(species_seen.get(str(tr.species), 0)) + 1
		t.eq(int(tr.growth_floor), FULL_AGE_MS, "all9: %s tree fully grown" % str(tr.species))
	for sp in ALL_SPECIES:
		t.eq(int(species_seen.get(sp, 0)), 1, "all9: exactly 1 tree of %s" % sp)
	if _forest_view(diorama) != null:
		var info: Dictionary = _forest_view(diorama).get_info()
		t.eq(int(info.get("tree_count", -1)), 9, "all9: ForestView has 9 instances")
		t.eq(bool(info.get("within_budget", false)), true, "all9: ForestView within budget")
		for sp in ALL_SPECIES:
			t.eq(int(info.get("species_counts", {}).get(sp, 0)), 1, "all9: ForestView species_counts %s=1" % sp)
	_check_budget(t, diorama, "all9 home")
	_check_fit(t, ctx.main, diorama, "all9 home")
	var stats: Dictionary = app.get("_stats_controller").get_statistics("day", clock.wall_ms, 0)
	t.eq(int(stats.get("total_success_ms", -1)), 9 * MIN, "all9: stats 9 successful test minutes")
	t.eq(int(stats.get("plants_earned", -1)), 9, "all9: stats 9 plants earned")
	# «Мой лес» с 9 деревьями.
	_press(_btn(home, "NavForest"))
	await _frames(3)
	var stub := app.get_node("StubScreen") as Control
	t.eq(_label(stub, "ForestBadge").text, "Ваш лес · 9", "all9 forest badge «Ваш лес · 9»")
	t.eq(int(diorama.get_tree_count()), 9, "all9 forest: 9 trees visible")
	_check_fit(t, ctx.main, diorama, "all9 forest")
	_press(_btn(stub, "BackButton"))
	await _frames(3)
	# Экспорт и импорт в чистый профиль через SettingsScreen (FakeBridge SAF).
	var backup_ctrl = app.get("_backup_controller")
	var built: Dictionary = backup_ctrl.build_export_text("0.4.0")
	t.eq(built.get("ok", false), true, "export for UI import ok: %s" % str(built.get("error", "")))
	var export_text: String = str(built.get("text", ""))
	var trees_snapshot: String = JSON.stringify(snap9.forest.trees)
	# Restart перед импортом: 9 деревьев сохраняются.
	var clock2 = TestClock.new()
	clock2.wall_ms = clock.wall_ms + 60_000
	clock2.mono_value = 10_000
	await _free_main(ctx)
	var ctx2 = await _make_main(t, "FS03_all9_restart", clock2)
	var app2: CanvasLayer = ctx2.app
	var diorama2: Node = ctx2.diorama
	var home2 := app2.get_node("Screen") as Control
	t.eq(int(diorama2.get_tree_count()), 0, "import target starts empty")
	t.eq(_label(home2, "ForestBadge").text, "Ваш лес · 0", "import target empty badge")
	var fake2: FakeBridge = ctx2.bridge
	fake2.import_result = {"ok": true, "content": export_text}
	_press(_btn(home2, "NavSettings"))
	await _frames(2)
	var settings2 := app2.get_node("SettingsScreen") as Control
	_press(_btn(settings2, "ImportBackupButton"))
	await _frames(2)
	var modal := settings2.find_child("ImportModal", true, false) as Control
	t.ok(modal != null and modal.visible, "import: preview modal visible")
	_press(_btn(settings2, "ImportConfirmButton"))
	await _frames(3)
	t.eq(int(app2.controller.get_snapshot().get("tree_count", -1)), 9, "import: state has 9 trees")
	t.eq(int(diorama2.get_tree_count()), 9, "import: diorama updated immediately to 9 trees")
	t.eq(JSON.stringify(app2.controller.get_snapshot().forest.trees), trees_snapshot, "import: imported trees identical to exported")
	t.eq(_label(home2, "ForestBadge").text, "Ваш лес · 9", "import: home badge updated immediately to «Ваш лес · 9»")
	t.eq(int(app2.controller.get_snapshot().get("reward_remainder_ms", -1)), 0, "import: remainder 0 preserved")
	_press(_btn(settings2, "NavHome"))
	await _frames(3)
	t.ok(home2.visible, "import: back on home")
	t.eq(int(diorama2.get_tree_count()), 9, "import: home forest shows 9 trees")
	t.eq(_label(home2, "ForestBadge").text, "Ваш лес · 9", "import: home badge «Ваш лес · 9»")
	_check_fit(t, ctx2.main, diorama2, "after import home")
	# kill/restart after import: деревья и бейдж сохраняются.
	var clock3 = TestClock.new()
	clock3.wall_ms = clock2.wall_ms + 60_000
	clock3.mono_value = 10_000
	await _free_main(ctx2)
	var ctx3 = await _make_main(t, "FS03_all9_restart", clock3, ctx2.dir)
	t.eq(int(ctx3.diorama.get_tree_count()), 9, "restart after import: 9 trees")
	t.eq(_label(ctx3.app.get_node("Screen"), "ForestBadge").text, "Ваш лес · 9", "restart after import: badge «Ваш лес · 9»")
	await _free_main(ctx3)
	t.end()


func _growth_live_and_kill(t) -> void:
	t.begin("FS06-growth-live+kill", "Рост во времени: обновление на экране без событий, touch_growth сохраняет floor, откат часов не уменьшает рост; kill во время фокуса")
	var ctx = await _make_main(t, "FS06_growth")
	var app: CanvasLayer = ctx.app
	var diorama: Node = ctx.diorama
	var clock = ctx.clock
	var home := app.get_node("Screen") as Control
	# Обычная сессия 25 мин -> саженец.
	_press(_btn(home, "StartButton"))
	await _frames(2)
	clock.advance(25 * MIN)
	app._process(0.3)
	await _frames(2)
	_press(_btn(app.get_node("CompleteScreen"), "CompleteHomeButton"))
	await _frames(3)
	t.eq(int(diorama.get_tree_count()), 1, "growth: 1 ordinary sprout planted")
	var planted_now: int = clock.wall_ms
	# Симуляция времени на главной: +3 дня, периодический refresh в _process.
	clock.advance(3 * DAY)
	app._process(61.0)
	await _frames(2)
	var fv = _forest_view(diorama)
	if fv != null:
		t.ok(int(fv.get("_last_now")) >= clock.wall_ms, "growth live: diorama refreshed at new time without events", str(fv.get("_last_now")))
	# touch_growth на pause: floor сохраняется.
	app.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await _frames(1)
	var repo = app.controller.repository
	t.eq(int(repo.get_forest().trees[0].growth_floor), 3 * DAY, "growth live: pause persists growth_floor (3 days)")
	# Откат часов назад не уменьшает накопленный рост.
	clock.wall_ms -= DAY
	var tg: Dictionary = app.controller.touch_growth()
	t.eq(bool(tg.get("ok", false)), true, "growth live: touch_growth ok after clock rollback")
	t.eq(int(repo.get_forest().trees[0].growth_floor), 3 * DAY, "growth live: clock rollback does not reduce growth_floor")
	var age_back: int = ForestGrowth.age_ms(int(repo.get_forest().trees[0].planted_utc_ms), clock.wall_ms, int(repo.get_forest().trees[0].growth_floor))
	t.ok(ForestGrowth.growth_value(age_back) >= float(3 * DAY) / float(FULL_AGE_MS) - 0.0001, "growth live: growth value not reduced after rollback")
	# Kill во время активной сессии -> restart -> reconcile завершает и дерево появляется.
	clock.wall_ms = BASE_UTC + 2 * DAY
	app.controller.dismiss()
	var sres: Dictionary = app.controller.start_focus("oak", 25 * MIN, "")
	t.eq(sres.get("ok", false), true, "kill: 25min session starts")
	clock.advance(10 * MIN)
	app.controller.reconcile()
	_await_noop()
	var clock2 = TestClock.new()
	clock2.wall_ms = clock.wall_ms
	clock2.mono_value = 10_000
	await _free_main(ctx)
	var ctx2 = await _make_main(t, "FS06_growth", clock2, ctx.dir)
	var app2: CanvasLayer = ctx2.app
	t.eq(app2.controller.get_state_name(), "focusing", "kill: focusing restored after restart")
	clock2.advance(15 * MIN)
	app2._process(0.3)
	await _frames(3)
	t.eq(app2.controller.get_state_name(), "completed", "kill: session completes after restart")
	t.eq(int(ctx2.diorama.get_tree_count()), 2, "kill: completed session adds tree visible in diorama (2 total)")
	t.eq(_label(app2.get_node("Screen"), "ForestBadge").text, "Ваш лес · 2", "kill: badge «Ваш лес · 2»")
	await _free_main(ctx2)
	t.end()


func _await_noop() -> void:
	pass