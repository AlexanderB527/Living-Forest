extends SceneTree
## Headless unit runner доменного ядра этапа 002.
## Запуск:
##   $env:APPDATA='D:\Living-Forest\.tools\appdata'
##   $env:LOCALAPPDATA='D:\Living-Forest\.tools\localappdata'
##   .tools\godot\Godot_v4.4.1-stable_win64_console.exe --headless --path D:\Living-Forest --script res://tests/unit/run_core_tests.gd

const TestCase = preload("res://tests/unit/test_case.gd")
const SUITES := [
	preload("res://tests/unit/test_models.gd"),
	preload("res://tests/unit/test_reward_policy.gd"),
	preload("res://tests/unit/test_focus_fsm.gd"),
	preload("res://tests/unit/test_time_policy.gd"),
	preload("res://tests/unit/test_repository.gd"),
	preload("res://tests/unit/test_focus_controller.gd"),
	preload("res://tests/unit/test_forest_stage004.gd"),
	preload("res://tests/unit/test_wildlife_stage005.gd"),
	preload("res://tests/unit/test_stats_stage006.gd"),
	preload("res://tests/unit/test_backup_stage007.gd"),
	preload("res://tests/unit/test_forest_visual_stage004_005.gd"),
	preload("res://tests/unit/test_update_controller.gd"),
	preload("res://tests/unit/test_species_stage008.gd"),
	preload("res://tests/unit/test_forest_sync_stage009.gd"),
]


func _initialize() -> void:
	var t = TestCase.new()
	var failure_count := 0
	for suite in SUITES:
		suite.run(t)
		for failure in t.failures:
			print("UNIT FAIL: ", failure)
			failure_count += 1
		t.failures.clear()
	t.remove_dir_recursive(t.run_root)
	if t.checks == 0:
		print("UNIT FAIL: no checks executed")
		quit(1)
		return
	if failure_count > 0:
		print("UNIT FAIL: %d of %d checks failed" % [failure_count, t.checks])
		quit(1)
		return
	print("UNIT PASS: %d checks" % t.checks)
	quit(0)
