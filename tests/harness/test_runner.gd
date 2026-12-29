extends SceneTree
## Headless acceptance runner.
## Usage: godot --headless --path . --script res://tests/harness/test_runner.gd [-- <test_substring>]
## Exit codes: 0 = all PASS, 1 = any FAIL, 2 = no FAIL but BLOCKED cases.

const Harness = preload("res://tests/harness/harness.gd")
const SUITE_DIRS := [
	"res://tests/stage_002",
	"res://tests/stage_004",
	"res://tests/stage_005",
	"res://tests/stage_006",
	"res://tests/stage_007",
	"res://tests/stage_008",
	"res://tests/stage_009",
]

var _harness
var _filter := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_filter = args[0]
	_harness = Harness.new()
	_run.call_deferred()


func _run() -> void:
	var suites := _discover_suites()
	if suites.is_empty():
		print("ACCEPTANCE FAIL: no test_*.gd files found")
		quit(1)
		return
	for path in suites:
		var script := load(path) as GDScript
		if script == null:
			_harness.begin(path.get_file(), "load suite")
			_harness.ok(false, "suite failed to load: %s" % path)
			_harness.end()
			continue
		var suite = script.new()
		await suite.run(_harness)
		if not _harness._current.is_empty():
			_harness.end()
	var summary: Dictionary = _harness.print_report()
	_harness.cleanup_run_dir()
	if summary["fail"] > 0:
		quit(1)
	elif summary["blocked"] > 0:
		quit(2)
	else:
		quit(0)


func _discover_suites() -> Array[String]:
	var found: Array[String] = []
	for suite_dir in SUITE_DIRS:
		var dir := DirAccess.open(suite_dir)
		if dir == null:
			continue
		var names: Array[String] = []
		dir.list_dir_begin()
		var name := dir.get_next()
		while name != "":
			if not dir.current_is_dir() and name.begins_with("test_") and name.ends_with(".gd"):
				if _filter == "" or name.contains(_filter):
					names.append(name)
			name = dir.get_next()
		dir.list_dir_end()
		names.sort()
		for n in names:
			found.append(suite_dir + "/" + n)
	return found
