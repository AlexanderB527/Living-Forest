extends SceneTree
## Stage 009 screenshot capture (dev_5 zone, report tooling): реальный main.tcsn в 720x1280 SubViewport.
## Снимает главную и «Мой лес» для: пустого старта, обычной сессии 25 мин (саженец и взрослое),
## тестовой 1-мин сессии для всех 9 видов (взрослое дерево каждого вида).
## Run: <godot> --path . --script res://tests/dev_ui/capture_screens.gd -- <out_dir>

const TestClock = preload("res://tests/dev_ui/test_clock.gd")
const FakeBridge = preload("res://tests/dev_ui/fake_android_bridge.gd")
const MIN := 60000
const DAY := 86400000
const PORTRAIT_SIZE := Vector2i(720, 1280)
const SPECIES_9 := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]

var _out_dir := "user://ui_shots"
var _viewport: SubViewport


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var image := _viewport.get_texture().get_image()
	var path := _out_dir + "/" + name + ".png"
	image.save_png(path)
	print("SHOT ", path, " ", image.get_width(), "x", image.get_height())


func _press(node: Node) -> void:
	(node as BaseButton).pressed.emit()


func _run() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "CaptureViewport"
	_viewport.size = PORTRAIT_SIZE
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)

	var clock := TestClock.new()
	clock.utc_value = 1_800_000_000_000
	var bridge := FakeBridge.new()
	bridge.available = true
	bridge.permission = true
	bridge.status = "scheduled_exact"
	var dir := "user://ui_shots_store_%d" % Time.get_ticks_usec()
	var main: Node = (load("res://src/presentation/main.tscn") as PackedScene).instantiate()
	var ui := main.get_node("UI")
	ui.clock_override = clock
	ui.store_dir_override = dir
	ui.bridge_override = bridge
	_viewport.add_child(main)
	await process_frame
	await process_frame
	await process_frame

	var home: Control = main.get_node("UI/Screen")
	var focus: Control = main.get_node("UI/FocusScreen")
	var complete: Control = main.get_node("UI/CompleteScreen")
	var stub: Control = main.get_node("UI/StubScreen")
	var diorama := main.get_node("Diorama")

	# 1. Пустой старт: реальный участок-декор, 0 чужих деревьев, бейдж «Ваш лес · 0».
	await _shot("stage009_empty_home")
	_press(home.find_child("NavForest", true, false))
	await process_frame
	await _shot("stage009_empty_forest")
	_press(stub.find_child("BackButton", true, false))
	await process_frame

	# 2. Обычная сессия 25 мин: 1 саженец выбранного вида сразу после завершения, затем взросление 7 дней.
	_press(home.find_child("Species_oak", true, false))
	await process_frame
	_press(home.find_child("Duration25", true, false))
	await process_frame
	_press(home.find_child("StartButton", true, false))
	await process_frame
	await process_frame
	await _shot("stage009_focus_ordinary")
	clock.advance(25 * MIN)
	ui._process(0.3)
	await process_frame
	await process_frame
	await _shot("stage009_ordinary_complete")
	_press(complete.find_child("CompleteHomeButton", true, false))
	await process_frame
	await process_frame
	await _shot("stage009_ordinary_home")
	_press(home.find_child("NavForest", true, false))
	await process_frame
	await _shot("stage009_ordinary_forest")
	_press(stub.find_child("BackButton", true, false))
	await process_frame
	clock.advance(7 * DAY)
	ui._refresh_diorama()
	await process_frame
	await process_frame
	await _shot("stage009_ordinary_grown_home")

	# 3. Тестовая 1-мин сессия для всех 9 видов: каждое дерево появляется сразу взрослым.
	for i in range(SPECIES_9.size()):
		var sp: String = SPECIES_9[i]
		_press(home.find_child("Species_%s" % sp, true, false))
		await process_frame
		_press(home.find_child("Duration1Test", true, false))
		await process_frame
		_press(home.find_child("StartButton", true, false))
		await process_frame
		await process_frame
		if i == 0:
			await _shot("stage009_focus_1min_00")
		clock.advance(30000)
		ui._process(0.3)
		await process_frame
		if i == 0:
			await _shot("stage009_focus_1min_50")
		clock.advance(30000)
		ui._process(0.3)
		await process_frame
		await process_frame
		print("TEST ", sp, " trees=", diorama.get_tree_count())
		await _shot("stage009_test_complete_%s" % sp)
		_press(complete.find_child("CompleteHomeButton", true, false))
		await process_frame
		await process_frame
		await _shot("stage009_test_home_%s" % sp)
		_press(home.find_child("NavForest", true, false))
		await process_frame
		await process_frame
		await _shot("stage009_test_forest_%s" % sp)
		_press(stub.find_child("BackButton", true, false))
		await process_frame
		await process_frame

	# 4. Все 9 взрослых видов в одном лесу (после 9 тестовых сессий) + подросший обычный дуб.
	await _shot("stage009_all9_home")
	_press(home.find_child("NavForest", true, false))
	await process_frame
	await process_frame
	await _shot("stage009_all9_forest")

	main.queue_free()
	await process_frame
	quit(0)
