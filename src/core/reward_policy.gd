extends RefCounted
class_name RewardPolicy
## RewardPolicy R01 (рабочее допущение): 1 дерево за 25 успешных минут, остаток переносится.
## Версия R01@1. Награда только за completed-сессию по planned_ms; отмена остаток не меняет.

const VERSION := "R01@1"
const UNIT_MS := 1_500_000
const MS_PER_MINUTE := 60_000


static func apply(remainder_ms, completed_planned_ms, version = VERSION) -> Dictionary:
	# Контракт: {ok, error, reward_count, new_remainder_ms, version}
	if typeof(version) != TYPE_STRING or version != VERSION:
		return {"ok": false, "error": "unknown_policy_version", "reward_count": 0, "new_remainder_ms": 0, "version": str(version)}
	var rem := _as_whole_int(remainder_ms)
	if rem == _INVALID or rem < 0 or rem >= UNIT_MS:
		return {"ok": false, "error": "invalid_remainder", "reward_count": 0, "new_remainder_ms": 0, "version": VERSION}
	var dur := _as_whole_int(completed_planned_ms)
	if dur == _INVALID or dur <= 0:
		return {"ok": false, "error": "invalid_duration", "reward_count": 0, "new_remainder_ms": 0, "version": VERSION}
	var total := rem + dur
	return {
		"ok": true,
		"error": "",
		"reward_count": total / UNIT_MS,
		"new_remainder_ms": total % UNIT_MS,
		"version": VERSION,
	}


const _INVALID := -2147483648


static func _as_whole_int(value) -> int:
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT and is_finite(value) and value == floor(value) and abs(value) < 9.0e15:
		return int(value)
	return _INVALID
