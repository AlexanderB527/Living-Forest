extends "res://src/core/clock.gd"
class_name SystemClock
## Системные часы по умолчанию (desktop/headless fallback).
## boot_id: /proc/sys/kernel/random/boot_id, иначе "unknown" (консервативно = смена загрузки).
## shortcut: mono_ms = Time.get_ticks_msec() (не включает deep sleep); Android-адаптер может
## подменить часы реализацией с elapsedRealtime/boot count.

var _boot_id: String = "unknown"


func _init() -> void:
	_boot_id = _read_boot_id()


func wall_utc_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


func mono_ms() -> int:
	return Time.get_ticks_msec()


func boot_id() -> String:
	return _boot_id


func zone_id() -> String:
	var info := Time.get_time_zone_from_system()
	return str(info.get("name", ""))


static func _read_boot_id() -> String:
	var path := "/proc/sys/kernel/random/boot_id"
	if not FileAccess.file_exists(path):
		return "unknown"
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "unknown"
	var value := file.get_as_text().strip_edges()
	file.close()
	return value if value != "" else "unknown"
