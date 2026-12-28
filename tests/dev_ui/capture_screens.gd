extends SceneTree
## Stage 003 screenshot capture for V01/V02 review (dev-2 zone, manual/report tooling).
## Renders the real main scene inside a 720x1280 SubViewport so screenshots are exact portrait
## regardless of the desktop window size. Works on desktop (Vulkan mobile renderer or
## gl_compatibility) and on the Android emulator (with runtime flags gl_compatibility/opengl3).
##
## Run locally:
##   <godot> --path . --script res://tests/dev_ui/capture_screens.gd -- <out_dir>
## On the emulator (after build-android.ps1 -Install):
##   adb shell am start ... --esa command_line_params "--rendering-method,gl_compatibility,..."
##   and capture via adb exec-out screencap (lead/tester).

const TestClock = preload("res://tests/dev_ui/test_clock.gd")
const FakeBridge = preload("res://tests/dev_ui/fake_android_bridge.gd")
const MIN := 60000
const PORTRAIT_SIZE := Vector2i(720, 1280)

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
	clock.utc_value = int(Time.get_unix_time_from_system() * 1000.0)
	var bridge := FakeBridge.new()
	bridge.available = true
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
	await _shot("stage003_main")

	var home: Control = main.get_node("UI/Screen")
	var focus: Control = main.get_node("UI/FocusScreen")
	var complete: Control = main.get_node("UI/CompleteScreen")
	var stub: Control = main.get_node("UI/StubScreen")

	# "Мой лес" observation mode: transparent overlay over the diorama, no camera controls.
	_press(home.find_child("NavForest", true, false))
	await process_frame
	await process_frame
	await _shot("stage003_forest")
	_press(stub.find_child("BackButton", true, false))
	await process_frame

	# Focus screen: 25 min session, 10 min elapsed.
	_press(home.find_child("StartButton", true, false))
	await process_frame
	clock.advance(10 * MIN)
	ui._process(0.3)
	await process_frame
	await process_frame
	await _shot("stage003_focus")

	# Completion screen.
	clock.advance(15 * MIN)
	ui._process(0.3)
	await process_frame
	await process_frame
	await _shot("stage003_complete")

	# Earn three trees of three species and capture the earned forest on the main screen.
	_press(complete.find_child("CompleteHomeButton", true, false))
	await process_frame
	for species in ["oak", "birch"]:
		_press(home.find_child("Species_%s" % species, true, false))
		await process_frame
		_press(home.find_child("StartButton", true, false))
		await process_frame
		clock.advance(25 * MIN)
		ui._process(0.3)
		await process_frame
		_press(complete.find_child("CompleteHomeButton", true, false))
		await process_frame

	# Stage 006-007 screens while today's history is populated (3 completed sessions = 75 min).
	ui._stats_controller.set_daily_goal(120)
	ui._stats_controller.create_category("Учёба", "#4FA85A")
	_press(home.find_child("NavStatistics", true, false))
	await process_frame
	await process_frame
	await _shot("stage006_statistics")
	var stats_screen: Control = main.get_node("UI/StatisticsScreen")
	_press(stats_screen.find_child("PeriodWeek", true, false))
	await process_frame
	await process_frame
	await _shot("stage006_statistics_week")
	_press(stats_screen.find_child("NavSettings", true, false))
	await process_frame
	await process_frame
	await _shot("stage006_settings_top")
	var settings_screen: Control = main.get_node("UI/SettingsScreen")
	var settings_scroll := settings_screen.find_child("Scroll", true, false) as ScrollContainer
	settings_scroll.scroll_vertical = 820
	await process_frame
	await process_frame
	await _shot("stage006_settings_mid")
	settings_scroll.scroll_vertical = 100000
	await process_frame
	await process_frame
	await _shot("stage006_settings_bottom")
	_press(settings_screen.find_child("AddCategoryButton", true, false))
	await process_frame
	await process_frame
	await _shot("stage006_category_editor")
	_press(settings_screen.find_child("CategoryCancelButton", true, false))
	await process_frame
	_press(settings_screen.find_child("NavHome", true, false))
	await process_frame
	await process_frame

	# Age the three earned trees by the full growth window (7 days) and capture the earned forest.
	clock.advance(7 * 24 * 60 * 60 * 1000)
	ui._refresh_diorama()
	await process_frame
	await process_frame
	await _shot("stage003_main_earned")

	_press(home.find_child("NavForest", true, false))
	await process_frame
	await process_frame
	await _shot("stage003_forest_earned")

	main.queue_free()
	await process_frame
	quit(0)
