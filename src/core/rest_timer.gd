extends RefCounted
class_name RestTimer
## Таймер отдыха: не создаёт FocusSession, не пишется в историю, не влияет на награду/лес.

const STATUS_RESTING := "resting"
const STATUS_REST_FINISHED := "rest_finished"
const STATUSES := [STATUS_RESTING, STATUS_REST_FINISHED]

var planned_ms: int = 0
var start_utc_ms: int = 0
var deadline_utc_ms: int = 0
var end_utc_ms: int = -1
var monotonic_anchor_ms: int = 0
var boot_id: String = "unknown"
var status: String = STATUS_RESTING


func to_dict() -> Dictionary:
	return {
		"planned_ms": planned_ms,
		"start_utc_ms": start_utc_ms,
		"deadline_utc_ms": deadline_utc_ms,
		"end_utc_ms": end_utc_ms,
		"monotonic_anchor_ms": monotonic_anchor_ms,
		"boot_id": boot_id,
		"status": status,
	}


static func from_dict(data: Dictionary) -> RestTimer:
	var r := RestTimer.new()
	if typeof(data) != TYPE_DICTIONARY:
		return r
	r.planned_ms = int(data.get("planned_ms", 0))
	r.start_utc_ms = int(data.get("start_utc_ms", 0))
	r.deadline_utc_ms = int(data.get("deadline_utc_ms", r.start_utc_ms + r.planned_ms))
	r.end_utc_ms = int(data.get("end_utc_ms", -1))
	r.monotonic_anchor_ms = int(data.get("monotonic_anchor_ms", 0))
	var boot := str(data.get("boot_id", "unknown"))
	r.boot_id = boot if boot != "" else "unknown"
	var raw_status := str(data.get("status", STATUS_RESTING))
	r.status = raw_status if STATUSES.has(raw_status) else STATUS_RESTING
	return r
