extends RefCounted
class_name FocusFsm
## Конечный автомат таймера: idle / focusing / completed / cancelled / resting / rest_finished.
## Чистые переходы без Node/UI. Приоритет дедлайна над отменой обеспечивают cancel_focus(deadline_reached).

const IDLE := "idle"
const FOCUSING := "focusing"
const COMPLETED := "completed"
const CANCELLED := "cancelled"
const RESTING := "resting"
const REST_FINISHED := "rest_finished"
const STATES := [IDLE, FOCUSING, COMPLETED, CANCELLED, RESTING, REST_FINISHED]

var state: String = IDLE


func _init(initial_state: String = IDLE) -> void:
	restore(initial_state)


static func is_valid_state(value) -> bool:
	return typeof(value) == TYPE_STRING and STATES.has(value)


func restore(value: String) -> bool:
	if not is_valid_state(value):
		return false
	state = value
	return true


func reset() -> void:
	state = IDLE


func can_start_focus() -> bool:
	return state in [IDLE, COMPLETED, CANCELLED, REST_FINISHED, RESTING]


func start_focus() -> bool:
	if not can_start_focus():
		return false
	state = FOCUSING
	return true


func complete_focus(deadline_reached: bool = true) -> bool:
	if state != FOCUSING or not deadline_reached:
		return false
	state = COMPLETED
	return true


func cancel_focus(deadline_reached: bool = false) -> bool:
	# При наступившем дедлайне отмена не применяется: сессия завершается успешно.
	if state != FOCUSING:
		return false
	state = COMPLETED if deadline_reached else CANCELLED
	return true


func cancel_clock_anomaly() -> bool:
	if state != FOCUSING:
		return false
	state = CANCELLED
	return true


func can_start_rest() -> bool:
	return state in [COMPLETED, CANCELLED, REST_FINISHED]


func start_rest() -> bool:
	if not can_start_rest():
		return false
	state = RESTING
	return true


func stop_rest() -> bool:
	if state != RESTING:
		return false
	state = REST_FINISHED
	return true


func can_dismiss() -> bool:
	return state in [COMPLETED, CANCELLED, REST_FINISHED]


func dismiss() -> bool:
	if not can_dismiss():
		return false
	state = IDLE
	return true
