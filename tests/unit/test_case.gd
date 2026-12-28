extends RefCounted
## Минимальный тест-раннер без внешних зависимостей.

var failures: Array = []
var checks: int = 0
var current: String = ""
var run_root: String = ""


func _init() -> void:
	# Уникальный корень на процесс: параллельные запуски тестов не делят каталоги.
	run_root = "user://_lf_unit_tests/run_%d_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec(), randi()]


func unique_dir(name: String) -> String:
	return run_root + "/" + name


func begin(name: String) -> void:
	current = name


func check(condition: bool, message: String) -> bool:
	checks += 1
	if not condition:
		failures.append("%s: %s" % [current, message])
	return condition


func eq(actual, expected, message: String) -> bool:
	var same: bool
	if typeof(actual) == TYPE_DICTIONARY or typeof(expected) == TYPE_DICTIONARY or typeof(actual) == TYPE_ARRAY or typeof(expected) == TYPE_ARRAY:
		same = JSON.stringify(actual) == JSON.stringify(expected)
	else:
		same = actual == expected
	return check(same, "%s (expected %s, got %s)" % [message, str(expected), str(actual)])


func remove_dir_recursive(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var child := path + "/" + entry
		if dir.current_is_dir():
			remove_dir_recursive(child)
		else:
			DirAccess.remove_absolute(child)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)
