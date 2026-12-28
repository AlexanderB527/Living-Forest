extends RefCounted
## Scripted Android bridge double for UI tests (F10 paths).

var status := "unavailable"
var available := false
var permission := false
var permission_requests := 0
var scheduled := []
var cancelled := []
var elapsed_ms := -1
var boot := ""
# Stage 007 SAF doubles.
var export_result: Dictionary = {"ok": false, "error": "unavailable"}
var import_result: Dictionary = {"ok": false, "error": "unavailable"}
var export_calls: Array = []
var import_calls: Array = []
var cancelled_imports: Array = []


func pick_export_file(suggested_name: String, mime: String, content: String) -> Dictionary:
	export_calls.append({"name": suggested_name, "mime": mime, "content": content})
	return export_result.duplicate()


func pick_import_file(mime: String) -> Dictionary:
	import_calls.append(mime)
	return import_result.duplicate()


func cancel_import(token: String) -> void:
	cancelled_imports.append(token)


func is_available() -> bool:
	return available


func get_elapsed_realtime_ms() -> int:
	return elapsed_ms


func get_boot_id() -> String:
	return boot


func has_notification_permission() -> bool:
	return permission


func request_notification_permission() -> void:
	permission_requests += 1


func can_schedule_exact() -> bool:
	return false


func schedule_focus_end(session_id: String, trigger_at_utc_ms: int, _title: String, _body: String) -> String:
	scheduled.append([session_id, trigger_at_utc_ms])
	if status == "no_permission":
		return "no_permission"
	if status == "unavailable" or not available:
		return "unavailable"
	return status


func cancel_focus_end(session_id: String) -> void:
	cancelled.append(session_id)
