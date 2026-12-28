extends RefCounted
## Управляемый Android bridge double для F07/F10 (контракт AndroidBridge §6).

var available: bool = true
var schedule_status: String = "unavailable"
var permission: bool = false
var schedule_calls: Array = []
var cancel_calls: Array = []
var request_calls: int = 0


func is_available() -> bool:
	return available


func get_elapsed_realtime_ms() -> int:
	return 1000 if available else -1


func get_boot_id() -> String:
	return "boot-1" if available else ""


func has_notification_permission() -> bool:
	return permission


func request_notification_permission() -> void:
	request_calls += 1


func can_schedule_exact() -> bool:
	return available and schedule_status == "scheduled_exact"


func schedule_focus_end(session_id: String, trigger_at_utc_ms: int, title: String, body: String) -> String:
	schedule_calls.append({"session_id": session_id, "trigger": trigger_at_utc_ms, "title": title, "body": body})
	if not available:
		return "unavailable"
	return schedule_status


func cancel_focus_end(session_id: String) -> void:
	cancel_calls.append(session_id)
