extends RefCounted
## Minimal headless acceptance harness: assertions, isolated temp storage, PASS/FAIL/BLOCKED cases.

const TMP_ROOT := "res://.tools/acceptance-tmp"

var run_id: String = ""
var results: Array[Dictionary] = []
var _current: Dictionary = {}


func _init(id: String = "") -> void:
	run_id = id if id != "" else str(Time.get_unix_time_from_system()) + "_" + str(randi() % 100000)


func begin(id: String, description: String) -> void:
	if not _current.is_empty():
		end()
	_current = {"id": id, "description": description, "failures": [], "notes": [], "started_ms": Time.get_ticks_msec()}


func end() -> void:
	if _current.is_empty():
		return
	_current["duration_ms"] = Time.get_ticks_msec() - int(_current["started_ms"])
	var status := "PASS" if _current["failures"].is_empty() else "FAIL"
	if _current.has("blocked_reason"):
		status = "BLOCKED"
	results.append({
		"id": _current["id"],
		"description": _current["description"],
		"status": status,
		"failures": _current["failures"],
		"notes": _current["notes"],
		"blocked_reason": _current.get("blocked_reason", ""),
		"duration_ms": _current["duration_ms"],
	})
	_current = {}


func ok(condition: bool, message: String, evidence: String = "") -> bool:
	if condition:
		if evidence != "":
			_current["notes"].append(evidence)
		return true
	var failure := message if evidence == "" else "%s [%s]" % [message, evidence]
	_current["failures"].append(failure)
	return false


func eq(actual: Variant, expected: Variant, message: String) -> bool:
	var a_num := typeof(actual) == TYPE_INT or typeof(actual) == TYPE_FLOAT
	var e_num := typeof(expected) == TYPE_INT or typeof(expected) == TYPE_FLOAT
	var same := false
	if a_num and e_num:
		same = float(actual) == float(expected)
	elif actual == null or expected == null:
		same = actual == expected
	elif typeof(actual) == typeof(expected):
		same = actual == expected
	return ok(same, "%s: expected %s (%s), got %s (%s)" % [message, str(expected), type_string(typeof(expected)), str(actual), type_string(typeof(actual))])


func note(text: String) -> void:
	if not _current.is_empty():
		_current["notes"].append(text)


func blocked(reason: String) -> void:
	if _current.is_empty():
		return
	_current["blocked_reason"] = reason
	end()


## Absolute path of a fresh, empty per-case storage directory under .tools/acceptance-tmp.
func store_dir(case_id: String) -> String:
	var abs_path := ProjectSettings.globalize_path("%s/%s/%s" % [TMP_ROOT, run_id, case_id])
	_remove_tree(abs_path)
	DirAccess.make_dir_recursive_absolute(abs_path)
	return abs_path


func fixture(name: String) -> Variant:
	var candidates: Array[String] = []
	if name.begins_with("res://"):
		candidates = [name]
	elif name.contains("/"):
		candidates = ["res://tests/" + name]
	else:
		candidates = ["res://tests/stage_002/fixtures/" + name, "res://tests/fixtures/" + name]
	for path in candidates:
		if FileAccess.file_exists(path):
			var text := FileAccess.get_file_as_string(path)
			if text != "":
				return JSON.parse_string(text)
	push_error("Fixture missing or empty: %s" % str(candidates))
	return null


func _remove_tree(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var dir := DirAccess.open(abs_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var child := abs_path.path_join(name)
		if dir.current_is_dir():
			dir.list_dir_end()
			_remove_tree(child)
			DirAccess.open(abs_path)
			dir = DirAccess.open(abs_path)
			if dir == null:
				return
			dir.list_dir_begin()
		else:
			DirAccess.remove_absolute(child)
		name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_path)


func cleanup_run_dir() -> void:
	_remove_tree(ProjectSettings.globalize_path("%s/%s" % [TMP_ROOT, run_id]))


func print_report() -> Dictionary:
	var passed := 0
	var failed := 0
	var blocked_n := 0
	print("")
	print("=== ACCEPTANCE REPORT (run %s) ===" % run_id)
	for r in results:
		var status: String = r["status"]
		if status == "PASS":
			passed += 1
		elif status == "FAIL":
			failed += 1
		else:
			blocked_n += 1
		print("%s | %s | %s | %d ms" % [status, r["id"], r["description"], r["duration_ms"]])
		for f in r["failures"]:
			print("    FAIL: %s" % f)
		if status == "BLOCKED":
			print("    BLOCKED: %s" % r["blocked_reason"])
		for n in r["notes"]:
			print("    evidence: %s" % n)
	print("SUMMARY: %d PASS, %d FAIL, %d BLOCKED, %d TOTAL" % [passed, failed, blocked_n, results.size()])
	return {"pass": passed, "fail": failed, "blocked": blocked_n, "total": results.size()}
