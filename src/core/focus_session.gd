extends RefCounted
class_name FocusSession
## Модель сессии фокуса (контракт этапа 002). successful_ms — производное от status/planned_ms.

const STATUS_FOCUSING := "focusing"
const STATUS_COMPLETED := "completed"
const STATUS_CANCELLED := "cancelled"
const STATUSES := [STATUS_FOCUSING, STATUS_COMPLETED, STATUS_CANCELLED]
const TERMINAL_STATUSES := [STATUS_COMPLETED, STATUS_CANCELLED]
const SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const SPECIES_LABELS := {
	"pine": "Сосна",
	"spruce": "Ель",
	"oak": "Дуб",
	"birch": "Берёза",
	"maple": "Клён",
	"willow": "Ива",
	"larch": "Лиственница",
	"rowan": "Рябина",
	"cherry": "Вишня",
}
const CANCEL_REASONS := ["", "user", "clock_anomaly"]
const DEFAULT_POLICY_VERSION := "R01@1"

var id: String = ""
var planned_ms: int = 0
var start_utc_ms: int = 0
var deadline_utc_ms: int = 0
var end_utc_ms: int = -1
var zone_id: String = ""
var species: String = "pine"
var category_id: String = ""
var status: String = STATUS_FOCUSING
var reward_ids: Array = []
var reward_count: int = 0
var reward_policy_version: String = DEFAULT_POLICY_VERSION
var monotonic_anchor_ms: int = 0
var boot_id: String = "unknown"
var cancel_reason: String = ""
var is_test: bool = false


func successful_ms() -> int:
	return planned_ms if status == STATUS_COMPLETED else 0


func is_terminal() -> bool:
	return TERMINAL_STATUSES.has(status)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"planned_ms": planned_ms,
		"start_utc_ms": start_utc_ms,
		"deadline_utc_ms": deadline_utc_ms,
		"end_utc_ms": end_utc_ms,
		"zone_id": zone_id,
		"species": species,
		"category_id": category_id,
		"status": status,
		"reward_ids": reward_ids.duplicate(),
		"reward_count": reward_count,
		"reward_policy_version": reward_policy_version,
		"monotonic_anchor_ms": monotonic_anchor_ms,
		"boot_id": boot_id,
		"cancel_reason": cancel_reason,
		"is_test": is_test,
		"successful_ms": successful_ms(),
	}


static func from_dict(data: Dictionary) -> FocusSession:
	var s := FocusSession.new()
	if typeof(data) != TYPE_DICTIONARY:
		return s
	s.id = str(data.get("id", ""))
	s.planned_ms = int(data.get("planned_ms", 0))
	s.start_utc_ms = int(data.get("start_utc_ms", 0))
	s.deadline_utc_ms = int(data.get("deadline_utc_ms", s.start_utc_ms + s.planned_ms))
	s.end_utc_ms = int(data.get("end_utc_ms", -1))
	s.zone_id = str(data.get("zone_id", ""))
	s.species = str(data.get("species", "pine"))
	s.category_id = str(data.get("category_id", ""))
	var raw_status := str(data.get("status", STATUS_FOCUSING))
	s.status = raw_status if STATUSES.has(raw_status) else STATUS_FOCUSING
	s.reward_ids = []
	var raw_ids = data.get("reward_ids", [])
	if typeof(raw_ids) == TYPE_ARRAY:
		for rid in raw_ids:
			s.reward_ids.append(str(rid))
	s.reward_count = int(data.get("reward_count", s.reward_ids.size()))
	var version := str(data.get("reward_policy_version", DEFAULT_POLICY_VERSION))
	s.reward_policy_version = version if version != "" else DEFAULT_POLICY_VERSION
	s.monotonic_anchor_ms = int(data.get("monotonic_anchor_ms", 0))
	var boot := str(data.get("boot_id", "unknown"))
	s.boot_id = boot if boot != "" else "unknown"
	s.cancel_reason = str(data.get("cancel_reason", ""))
	var raw_test = data.get("is_test", false)
	s.is_test = typeof(raw_test) == TYPE_BOOL and raw_test
	return s


static func create(params: Dictionary) -> FocusSession:
	var s := FocusSession.from_dict(params)
	if s.deadline_utc_ms == 0 and s.start_utc_ms > 0 and s.planned_ms > 0:
		s.deadline_utc_ms = s.start_utc_ms + s.planned_ms
	s.end_utc_ms = -1
	s.status = STATUS_FOCUSING
	s.reward_ids = []
	s.reward_count = 0
	s.cancel_reason = ""
	return s
