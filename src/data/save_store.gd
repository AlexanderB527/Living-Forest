extends RefCounted
class_name SaveStore
## Атомарное хранилище state.json: temp+flush+close, ротация main→.bak, rename tmp→main.
## Загрузка: main → .bak; повреждённые файлы сохраняются как .corrupt-<unix_ms>.
## shortcut: в GDScript нет fsync; потеря последнего коммита при отключении питания ограничена .bak.

const DEFAULT_PATH := "user://living_forest/state.json"

var state_path: String = DEFAULT_PATH
var last_error: String = ""


func _init(path: String = DEFAULT_PATH) -> void:
	state_path = path


func get_state_path() -> String:
	return state_path


func write_import_snapshot(state: Dictionary, tag: String) -> Dictionary:
	# Атомарный pre-import снапшот в user://living_forest/pre_import_<tag>.json; ротация ≤ 3.
	if typeof(state) != TYPE_DICTIONARY or state.is_empty():
		return {"ok": false, "error": "persist_failed", "path": ""}
	var clean_tag := ""
	for i in range(tag.length()):
		var ch: String = tag[i]
		if (ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or ch == "_" or ch == "-":
			clean_tag += ch
	if clean_tag == "":
		clean_tag = str(int(Time.get_unix_time_from_system() * 1000.0))
	if clean_tag.length() > 64:
		clean_tag = clean_tag.substr(0, 64)
	var dir: String = state_path.get_base_dir()
	var snapshot_path: String = dir + "/pre_import_" + clean_tag + ".json"
	var snap_store := SaveStore.new(snapshot_path)
	if not snap_store.save_state(state):
		return {"ok": false, "error": "persist_failed", "path": ""}
	_rotate_snapshots(dir, 3)
	return {"ok": true, "error": "", "path": snapshot_path}


func _rotate_snapshots(dir: String, keep: int) -> void:
	var snaps: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not d.current_is_dir() and entry.begins_with("pre_import_") and entry.ends_with(".json"):
			snaps.append(entry)
		entry = d.get_next()
	d.list_dir_end()
	snaps.sort()
	while snaps.size() > keep:
		var oldest: String = snaps.pop_front()
		DirAccess.remove_absolute(dir + "/" + oldest)


func tmp_path() -> String:
	return state_path + ".tmp"


func bak_path() -> String:
	return state_path + ".bak"


func load_state() -> Dictionary:
	last_error = ""
	var recovered_corrupt := false
	var errors: Array = []

	# 1) основной файл
	if FileAccess.file_exists(state_path):
		var main_text := FileAccess.get_file_as_string(state_path)
		var decoded := StateCodec.decode(main_text)
		if decoded.ok:
			return {
				"ok": true,
				"state": decoded.state,
				"source": "main",
				"recovered_corrupt": false,
				"error": "",
			}
		errors.append("main:%s" % str(decoded.error))
		_quarantine(state_path)
		recovered_corrupt = true

	# 2) резервная копия
	if FileAccess.file_exists(bak_path()):
		var bak_text := FileAccess.get_file_as_string(bak_path())
		var decoded_bak := StateCodec.decode(bak_text)
		if decoded_bak.ok:
			_restore_main(bak_text)
			return {
				"ok": true,
				"state": decoded_bak.state,
				"source": "backup",
				"recovered_corrupt": recovered_corrupt,
				"error": "",
			}
		errors.append("backup:%s" % str(decoded_bak.error))
		_quarantine(bak_path())
		recovered_corrupt = true

	# 3) валидных данных нет: пустой state, файлы не перезаписываем до первого save (seed создаст репозиторий).
	last_error = "; ".join(errors) if not errors.is_empty() else "no_state"
	return {
		"ok": false,
		"state": {},
		"source": "fresh",
		"recovered_corrupt": recovered_corrupt,
		"error": last_error,
	}


func save_state(state: Dictionary) -> bool:
	last_error = ""
	var validation := SaveState.validate(state)
	if not validation.ok:
		last_error = validation.error
		return false
	var base_dir := state_path.get_base_dir()
	if base_dir != "" and not DirAccess.dir_exists_absolute(base_dir):
		if DirAccess.make_dir_recursive_absolute(base_dir) != OK:
			last_error = "mkdir_failed"
			return false
	var text := StateCodec.encode(state)
	if not _write_verified(tmp_path(), text):
		last_error = "temp_write_failed"
		return false

	if FileAccess.file_exists(state_path):
		if FileAccess.file_exists(bak_path()):
			_rename_with_retry(bak_path(), "")
		if _rename_with_retry(state_path, bak_path()) != OK:
			last_error = "backup_rename_failed"
			return false

	if _rename_with_retry(tmp_path(), state_path) != OK:
		# Откат: вернуть предыдущую версию на место основного файла.
		if not FileAccess.file_exists(state_path) and FileAccess.file_exists(bak_path()):
			_rename_with_retry(bak_path(), state_path)
		last_error = "commit_rename_failed"
		return false

	# Первая успешная запись: .bak создаётся сразу как копия рабочей версии,
	# чтобы повреждение единственного state.json не приводило к потере леса.
	if not FileAccess.file_exists(bak_path()):
		var first_bak_tmp := bak_path() + ".tmp"
		if _write_verified(first_bak_tmp, text):
			if _rename_with_retry(first_bak_tmp, bak_path()) != OK:
				DirAccess.remove_absolute(first_bak_tmp)
	return true


static func _rename_with_retry(from_path: String, to_path: String) -> int:
	# Windows: антивирус/индексатор может кратковременно блокировать файл — несколько retry.
	if to_path == "":
		for _attempt in range(5):
			if not FileAccess.file_exists(from_path):
				return OK
			DirAccess.remove_absolute(from_path)
			if not FileAccess.file_exists(from_path):
				return OK
			OS.delay_msec(5)
		return FAILED
	var last_err: int = FAILED
	for attempt in range(5):
		last_err = DirAccess.rename_absolute(from_path, to_path)
		if last_err == OK:
			return OK
		OS.delay_msec(5 * (attempt + 1))
	return last_err


func _write_verified(path: String, text: String) -> bool:
	for attempt in range(5):
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(text)
			file.flush()
			file.close()
			if FileAccess.get_file_as_string(path) == text:
				return true
		OS.delay_msec(5 * (attempt + 1))
	return false


func _restore_main(text: String) -> void:
	if not _write_verified(tmp_path(), text):
		return
	_rename_with_retry(tmp_path(), state_path)


func _quarantine(path: String) -> void:
	var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
	var target := "%s.corrupt-%d" % [state_path, now_ms]
	var suffix := 1
	while FileAccess.file_exists(target):
		target = "%s.corrupt-%d-%d" % [state_path, now_ms, suffix]
		suffix += 1
	DirAccess.rename_absolute(path, target)
