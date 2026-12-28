extends RefCounted
## Фейковый Android-мост для unit-тестов FocusController.

var status: String = "scheduled_exact"
var schedules: Array = []
var cancels: Array = []


func schedule_focus_end(session_id: String, trigger_at_utc_ms: int, _title: String, _body: String) -> String:
	schedules.append([session_id, trigger_at_utc_ms])
	return status


func cancel_focus_end(session_id: String) -> void:
	cancels.append(session_id)
