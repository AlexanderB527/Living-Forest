extends RefCounted
## Stage 008 UI acceptance (headless, real LFApp + real screens + deterministic clock/bridge):
## T02-ui-chip (home 1-min test chip, 0/50/100% growth, settings test button),
## SP07-ui-species (9 cards/settings options, selection persistence, focus/complete species, layout/no overflow).

const AppScript = preload("res://src/presentation/app.gd")
const TestClock = preload("res://tests/dev_ui/test_clock.gd")
const FakeBridge = preload("res://tests/dev_ui/fake_android_bridge.gd")

const MIN := 60_000
const ALL_SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const LABELS := {
	"pine": "Сосна", "spruce": "Ель", "oak": "Дуб", "birch": "Берёза",
	"maple": "Клён", "willow": "Ива", "larch": "Лиственница",
	"rowan": "Рябина", "cherry": "Вишня",
}
const BASE_UTC := 1_768_467_600_000 # 2026-01-15T09:00:00Z


func run(t) -> void:
	await _home_test_chip(t)
	await _settings_test_button(t)
	await _species_ui(t)


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _frame() -> void:
	await _tree().process_frame


func _frames(n: int = 2) -> void:
	for _i in range(n):
		await _tree().process_frame


func _out_dir(t, case_id: String) -> String:
	return ProjectSettings.globalize_path(t.store_dir(case_id))


func _make_app(t, case_id: String, clock_ref = null, dir_override: String = "") -> Dictionary:
	var clock = clock_ref if clock_ref != null else TestClock.new()
	if clock_ref == null:
		clock.utc_value = BASE_UTC
		clock.mono_value = 10_000
	var dir: String = dir_override if dir_override != "" else _out_dir(t, case_id)
	var root := _tree().root
	if root != null:
		root.size = Vector2i(720, 1280)
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	var app: CanvasLayer = AppScript.new()
	app.clock_override = clock
	app.store_dir_override = dir
	app.offset_minutes_override = 0
	app.bridge_override = bridge
	_tree().root.add_child(app)
	return {"app": app, "clock": clock, "bridge": bridge, "dir": dir}


func _free_app(ctx: Dictionary) -> void:
	var app: Node = ctx.app
	app.queue_free()
	await _frames(2)


func _press(node: Node) -> void:
	(node as BaseButton).pressed.emit()


func _home(app: CanvasLayer) -> Control:
	return app.get_node("Screen")


func _settings(app: CanvasLayer) -> Control:
	return app.get_node("SettingsScreen")


func _find_button(root: Node, node_name: String) -> Button:
	return root.find_child(node_name, true, false) as Button


func _rect_inside(inner: Rect2, outer: Rect2, tolerance: float = 1.5) -> bool:
	return inner.position.x >= outer.position.x - tolerance and inner.position.x + inner.size.x <= outer.position.x + outer.size.x + tolerance


func _check_home_layout(t, home: Control, label: String) -> void:
	var content := home.find_child("Content", true, false) as Control
	t.ok(content != null, "%s: home Content exists" % label)
	if content == null:
		return
	var row := home.find_child("DurationRow", true, false) as Control
	t.ok(row != null, "%s: DurationRow exists" % label)
	if row != null:
		t.ok(row.get_global_rect().position.x >= content.get_global_rect().position.x - 1.0 and row.get_global_rect().position.x + row.get_global_rect().size.x <= content.get_global_rect().position.x + content.get_global_rect().size.x + 1.0, "%s: DurationRow inside Content" % label, "row=%s content=%s" % [str(row.get_global_rect()), str(content.get_global_rect())])
	var buttons: Array = []
	for n in ["Duration15", "Duration25", "Duration50", "Duration90", "Duration1Test"]:
		var b := home.find_child(n, true, false) as Button
		t.ok(b != null, "%s: %s exists" % [label, n])
		if b != null:
			buttons.append(b)
			t.eq(b.disabled, false, "%s: %s enabled" % [label, n])
			t.ok(b.visible, "%s: %s visible" % [label, n])
			var r: Rect2 = b.get_global_rect()
			t.ok(_rect_inside(r, content.get_global_rect()), "%s: %s inside Content width" % [label, n], "btn=%s content=%s" % [str(r), str(content.get_global_rect())])
			t.ok(b.size.y >= 96.0 - 1.0, "%s: %s touch target height >=96" % [label, n], str(b.size.y))
	for i in range(buttons.size() - 1):
		var a: Rect2 = (buttons[i] as Control).get_global_rect()
		var b: Rect2 = (buttons[i + 1] as Control).get_global_rect()
		t.ok(a.position.x + a.size.x <= b.position.x + 1.5, "%s: duration buttons do not overlap (%d/%d)" % [label, i, i + 1], "%s vs %s" % [str(a), str(b)])


func _home_test_chip(t) -> void:
	t.begin("T02-ui-chip", "Главная: чип Duration1Test «1 мин · тест», 5 кнопок без переполнения, запуск 60с, рост 0/50/100%, 1 взрослое дерево, remainder не перезаписан, длительности не перезаписаны")
	var ctx = _make_app(t, "T02_home_chip")
	var app: CanvasLayer = ctx.app
	var clock = ctx.clock
	await _frames(2)
	var home := _home(app)
	var focus := app.get_node("FocusScreen") as Control
	var complete := app.get_node("CompleteScreen") as Control
	var start := _find_button(home, "StartButton")
	var chip := _find_button(home, "Duration1Test")
	t.ok(chip != null, "home test chip Duration1Test exists")
	t.ok(start != null, "home StartButton exists")
	if chip == null or start == null:
		await _free_app(ctx)
		t.end()
		return
	t.eq(chip.text.contains("1 мин") and chip.text.contains("тест"), true, "test chip text mentions 1 мин + тест")
	t.ok(chip.text == "1 мин · тест" or chip.text == "1 мин\nтест", "test chip text is «1 мин · тест»", chip.text)
	for n in ["Duration15", "Duration25", "Duration50", "Duration90"]:
		var b := _find_button(home, n)
		t.ok(b != null, "%s exists" % n)
		if b != null:
			t.eq(b.text, "%s мин" % n.trim_prefix("Duration"), "%s text «N мин»" % n)
	_check_home_layout(t, home, "home")
	# Выбор тестового чипа.
	_press(chip)
	await _frame()
	t.eq(int(home.get("selected_minutes")), 1, "pressing chip selects 1 minute")
	var rest_hint := home.find_child("RestHint", true, false) as Label
	t.ok(rest_hint != null and rest_hint.text.contains(LABELS.pine) and rest_hint.text.contains("отдых 5 мин"), "rest hint shows species + 5 min rest", rest_hint.text if rest_hint != null else "")
	var settings_after_select: Dictionary = app.controller.get_settings()
	t.eq(int(settings_after_select.focus_duration_ms), 1_500_000, "selecting test chip does not overwrite focus_duration_ms")
	t.eq(int(settings_after_select.rest_duration_ms), 300_000, "selecting test chip does not overwrite rest_duration_ms")
	# Запуск тестовой сессии с главной.
	_press(start)
	await _frames(2)
	t.eq(app.controller.get_state_name(), "focusing", "StartButton starts focusing")
	var snap: Dictionary = app.controller.get_snapshot()
	t.eq(int(snap.get("planned_ms", 0)), MIN, "planned_ms = 60000 from home chip")
	t.eq(str(snap.get("active_session", {}).get("species", "")), "pine", "session species pine")
	t.ok(focus.visible, "FocusScreen visible")
	var timer := focus.find_child("Timer", true, false) as Label
	var growth := focus.find_child("GrowthLabel", true, false) as Label
	var progress := focus.find_child("FocusProgress", true, false) as ProgressBar
	t.ok(timer != null and timer.text == "01:00", "timer starts at 01:00", timer.text if timer != null else "")
	t.ok(growth != null and growth.text == "Рост: 0%", "growth label starts at 0%", growth.text if growth != null else "")
	t.ok(progress != null and absf(progress.value - 0.0) < 0.01, "progress bar 0%")
	clock.advance(30_000)
	app._process(0.3)
	await _frame()
	t.eq(timer.text, "00:30", "timer 00:30 at half")
	t.eq(growth.text, "Рост: 50%", "growth 50% at 30s")
	t.ok(progress != null and absf(progress.value - 50.0) < 0.01, "progress bar 50 at half", str(progress.value if progress != null else -1))
	clock.advance(30_000)
	app._process(0.3)
	await _frames(2)
	t.eq(app.controller.get_state_name(), "completed", "1-minute session completes")
	t.ok(complete.visible, "CompleteScreen visible after 1-minute session")
	var snap_done: Dictionary = app.controller.get_snapshot()
	t.eq(int(snap_done.get("tree_count", -1)), 1, "1 fully grown tree after 1-minute test session")
	t.eq(int(snap_done.get("reward_remainder_ms", -1)), 0, "test session does not change remainder (0)")
	var test_trees: Array = snap_done.get("forest", {}).get("trees", [])
	var test_tree: Dictionary = test_trees[0] if test_trees.size() > 0 else {}
	t.eq(str(test_tree.get("species", "")), "pine", "test tree species pine")
	t.eq(int(test_tree.get("growth_floor", -1)), ForestGrowth.FULL_AGE_MS, "test tree fully grown")
	var complete_species := complete.find_child("SpeciesName", true, false) as Label
	t.ok(complete_species != null and complete_species.text == LABELS.pine, "CompleteScreen species label pine", complete_species.text if complete_species != null else "")
	var settings_after: Dictionary = app.controller.get_settings()
	t.eq(int(settings_after.focus_duration_ms), 1_500_000, "focus_duration_ms still 1500000 after test session")
	t.eq(int(settings_after.rest_duration_ms), 300_000, "rest_duration_ms still 300000 after test session")
	var home_btn := _find_button(complete, "CompleteHomeButton")
	t.ok(home_btn != null, "CompleteHomeButton exists")
	if home_btn != null:
		_press(home_btn)
		await _frames(2)
	t.ok(home.visible, "home visible after CompleteHomeButton")
	t.note("home selected_minutes after test: %s (saved preset 25/5 preserved; restart covered in SP07)" % str(home.get("selected_minutes")))
	t.eq(_find_button(home, "Duration25") != null, true, "Duration25 exists after return")
	await _free_app(ctx)
	t.end()


func _settings_test_button(t) -> void:
	t.begin("T02-ui-settings-test", "Настройки: StartTestFocusButton 1 мин с выбранным видом (willow), рост 50%/100%, 1 взрослое дерево willow, remainder не изменён")
	var ctx = _make_app(t, "T02_settings_test")
	var app: CanvasLayer = ctx.app
	var clock = ctx.clock
	await _frames(2)
	var home := _home(app)
	var settings := _settings(app)
	var focus := app.get_node("FocusScreen") as Control
	var complete := app.get_node("CompleteScreen") as Control
	var nav_settings := _find_button(home, "NavSettings")
	t.ok(nav_settings != null, "NavSettings exists")
	if nav_settings != null:
		_press(nav_settings)
		await _frames(2)
	t.ok(settings.visible, "settings visible after NavSettings")
	var test_btn := _find_button(settings, "StartTestFocusButton")
	t.ok(test_btn != null, "StartTestFocusButton exists in settings")
	if test_btn == null:
		await _free_app(ctx)
		t.end()
		return
	t.eq(test_btn.disabled, false, "test focus button enabled in idle")
	var willow_btn := _find_button(settings, "SpeciesOption_willow")
	t.ok(willow_btn != null, "SpeciesOption_willow exists")
	if willow_btn != null:
		_press(willow_btn)
		await _frame()
	t.eq(str(app.controller.get_settings().get("selected_species", "")), "willow", "selected_species willow saved")
	_press(test_btn)
	await _frames(2)
	t.eq(app.controller.get_state_name(), "focusing", "settings test button starts focusing")
	var snap: Dictionary = app.controller.get_snapshot()
	t.eq(int(snap.get("planned_ms", 0)), MIN, "settings test planned_ms 60000")
	t.eq(str(snap.get("active_session", {}).get("species", "")), "willow", "settings test uses selected willow")
	t.ok(focus.visible, "focus screen visible from settings test")
	var focus_species := focus.find_child("FocusSpecies", true, false) as Label
	t.ok(focus_species != null and focus_species.text == LABELS.willow, "FocusScreen shows species Ива", focus_species.text if focus_species != null else "")
	var sapling := focus.find_child("Sapling", true, false)
	t.ok(sapling != null and str(sapling.get("species_id")) == "willow", "FocusScreen sapling species willow")
	var growth := focus.find_child("GrowthLabel", true, false) as Label
	var timer := focus.find_child("Timer", true, false) as Label
	clock.advance(30_000)
	app._process(0.3)
	await _frame()
	t.eq(timer.text, "00:30", "settings test timer 00:30 at half")
	t.eq(growth.text, "Рост: 50%", "settings test growth 50% at half")
	clock.advance(30_000)
	app._process(0.3)
	await _frames(2)
	t.eq(app.controller.get_state_name(), "completed", "settings test completes in 60s")
	t.ok(complete.visible, "CompleteScreen visible after settings test")
	var done_snap: Dictionary = app.controller.get_snapshot()
	t.eq(int(done_snap.get("tree_count", -1)), 1, "1 fully grown tree after settings test")
	t.eq(int(done_snap.get("reward_remainder_ms", -1)), 0, "remainder unchanged (0) after settings test")
	var willow_trees: Array = done_snap.get("forest", {}).get("trees", [])
	var willow_tree: Dictionary = willow_trees[0] if willow_trees.size() > 0 else {}
	t.eq(str(willow_tree.get("species", "")), "willow", "settings test tree species willow")
	t.eq(int(willow_tree.get("growth_floor", -1)), ForestGrowth.FULL_AGE_MS, "settings test tree fully grown")
	var complete_species := complete.find_child("SpeciesName", true, false) as Label
	t.ok(complete_species != null and complete_species.text == LABELS.willow, "CompleteScreen shows Ива", complete_species.text if complete_species != null else "")
	var grown := complete.find_child("GrownSapling", true, false)
	t.ok(grown != null and str(grown.get("species_id")) == "willow", "CompleteScreen grown sapling species willow")
	await _free_app(ctx)
	t.end()


func _species_ui(t) -> void:
	t.begin("SP07-ui-species", "9 карточек/9 опций настроек, выбор и сохранение selected_species через перезапуск, фокус/завершение с новым видом, без overflow")
	var ctx = _make_app(t, "SP07_species")
	var app: CanvasLayer = ctx.app
	var home := _home(app)
	await _frames(2)
	# 9 карточек на главной.
	for sp in ALL_SPECIES:
		var card := _find_button(home, "Species_" + sp)
		t.ok(card != null, "home card Species_%s exists" % sp)
		if card == null:
			continue
		t.eq(card.disabled, false, "home card %s enabled (no lock)" % sp)
		t.ok(card.visible, "home card %s visible" % sp)
		t.ok(card.custom_minimum_size.x >= 100.0, "home card %s usable width" % sp, str(card.custom_minimum_size.x))
		var label := card.find_child("Name", true, false) as Label
		t.ok(label != null and label.text == LABELS[sp], "home card %s label" % sp, label.text if label != null else "missing")
		var preview := card.find_child("Preview", true, false)
		t.ok(preview != null, "home card %s has 3D preview" % sp)
		if preview != null:
			t.eq(str(preview.get("species_id")), sp, "home card %s preview species" % sp)
	# Настройки: 9 опций, сетка без горизонтального переполнения.
	var nav_settings := _find_button(home, "NavSettings")
	t.ok(nav_settings != null, "NavSettings exists")
	if nav_settings != null:
		_press(nav_settings)
		await _frames(2)
	var settings := _settings(app)
	t.ok(settings.visible, "settings visible")
	for sp in ALL_SPECIES:
		var opt := _find_button(settings, "SpeciesOption_" + sp)
		t.ok(opt != null, "settings SpeciesOption_%s exists" % sp)
		if opt != null:
			t.eq(opt.disabled, false, "settings SpeciesOption_%s enabled" % sp)
			t.eq(opt.text, LABELS[sp], "settings SpeciesOption_%s label" % sp)
	var scroll := settings.find_child("Scroll", true, false) as Control
	var content := settings.find_child("Content", true, false) as Control
	t.ok(scroll != null and content != null, "settings Scroll/Content exist")
	if scroll != null and content != null:
		t.ok(content.size.x <= scroll.size.x + 1.0, "settings content does not overflow horizontally", "content=%s scroll=%s" % [str(content.size.x), str(scroll.size.x)])
		var scroll_rect: Rect2 = scroll.get_global_rect()
		for sp in ALL_SPECIES:
			var opt := _find_button(settings, "SpeciesOption_" + sp)
			if opt != null:
				var r: Rect2 = opt.get_global_rect()
				t.ok(r.position.x >= scroll_rect.position.x - 1.0 and r.position.x + r.size.x <= scroll_rect.position.x + scroll_rect.size.x + 1.0, "SpeciesOption_%s inside scroll width" % sp, "opt=%s scroll=%s" % [str(r), str(scroll_rect)])
	# Вернуться на главную и перебрать все 9 видов.
	var nav_back := settings.find_child("NavHome", true, false) as Button
	if nav_back == null:
		nav_back = settings.find_child("BackButton", true, false) as Button
	if nav_back == null:
		# Настройки могут иметь кнопку «Назад» с другим именем — идём через навигацию приложения.
		app._on_navigate_requested("home")
	else:
		_press(nav_back)
	await _frames(2)
	t.ok(home.visible, "home visible for species loop")
	var rest_hint := home.find_child("RestHint", true, false) as Label
	for sp in ALL_SPECIES:
		var card := _find_button(home, "Species_" + sp)
		if card == null:
			continue
		_press(card)
		await _frame()
		t.eq(str(app.controller.get_settings().get("selected_species", "")), sp, "selecting %s persists selected_species" % sp)
		t.eq(str(home.get("selected_species")), sp, "home selected_species %s" % sp)
		t.ok(rest_hint != null and rest_hint.text.contains(LABELS[sp]), "rest hint shows %s" % sp, rest_hint.text if rest_hint != null else "")
	# Выбран последний вид (cherry): тестовый чип + запуск.
	var chip := _find_button(home, "Duration1Test")
	t.ok(chip != null, "Duration1Test chip available")
	if chip != null:
		_press(chip)
		await _frame()
	t.eq(int(app.controller.get_settings().get("focus_duration_ms", 0)), 1_500_000, "focus_duration_ms not overwritten after species loop")
	var start := _find_button(home, "StartButton")
	if chip != null and start != null:
		_press(start)
		await _frames(2)
		var focus := app.get_node("FocusScreen") as Control
		var complete := app.get_node("CompleteScreen") as Control
		t.eq(str(app.controller.get_snapshot().get("active_session", {}).get("species", "")), "cherry", "1-min session starts with selected cherry")
		var focus_species := focus.find_child("FocusSpecies", true, false) as Label
		t.ok(focus_species != null and focus_species.text == LABELS.cherry, "FocusScreen shows cherry label", focus_species.text if focus_species != null else "")
		var sapling := focus.find_child("Sapling", true, false)
		t.ok(sapling != null and str(sapling.get("species_id")) == "cherry", "FocusScreen sapling species cherry")
		t.ok(focus.visible, "focus visible for cherry")
		ctx.clock.advance(60_000)
		app._process(0.3)
		await _frames(2)
		t.eq(app.controller.get_state_name(), "completed", "cherry 1-min session completes")
		var complete_species := complete.find_child("SpeciesName", true, false) as Label
		t.ok(complete_species != null and complete_species.text == LABELS.cherry, "CompleteScreen shows cherry label", complete_species.text if complete_species != null else "")
		var grown := complete.find_child("GrownSapling", true, false)
		t.ok(grown != null and str(grown.get("species_id")) == "cherry", "CompleteScreen grown sapling species cherry")
		t.eq(int(app.controller.get_snapshot().get("reward_remainder_ms", -1)), 0, "cherry 1-min test keeps remainder 0")
		t.eq(int(app.controller.get_snapshot().get("tree_count", -1)), 1, "cherry 1-min test plants 1 tree")
		var cherry_trees: Array = app.controller.get_snapshot().get("forest", {}).get("trees", [])
		var cherry_tree: Dictionary = cherry_trees[0] if cherry_trees.size() > 0 else {}
		t.eq(str(cherry_tree.get("species", "")), "cherry", "cherry test tree species cherry")
		t.eq(int(cherry_tree.get("growth_floor", -1)), ForestGrowth.FULL_AGE_MS, "cherry test tree fully grown")
		var home_btn := _find_button(complete, "CompleteHomeButton")
		if home_btn != null:
			_press(home_btn)
			await _frames(2)
	# Перезапуск: вид сохранился, обычная длительность сохранена.
	var clock2 := TestClock.new()
	clock2.utc_value = BASE_UTC + 3_600_000
	clock2.mono_value = 10_000
	await _free_app(ctx)
	var ctx2 = _make_app(t, "SP07_species", clock2, ctx.dir)
	var app2: CanvasLayer = ctx2.app
	await _frames(2)
	var home2 := _home(app2)
	t.eq(str(app2.controller.get_settings().get("selected_species", "")), "cherry", "selected_species cherry persisted across restart")
	t.eq(str(home2.get("selected_species")), "cherry", "home selected_species cherry after restart")
	t.eq(int(home2.get("selected_minutes")), 25, "home selected preset still 25 after restart")
	var rest_hint2 := home2.find_child("RestHint", true, false) as Label
	t.ok(rest_hint2 != null and rest_hint2.text.contains(LABELS.cherry), "restart rest hint shows cherry", rest_hint2.text if rest_hint2 != null else "")
	t.eq(_find_button(home2, "Species_cherry") != null, true, "Species_cherry card present after restart")
	await _free_app(ctx2)
	t.end()