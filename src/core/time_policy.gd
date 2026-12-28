extends RefCounted
class_name TimePolicy
## TimePolicy (контракт этапа 002): UTC deadline + monotonic anchor, консервативное восстановление.
## Решение только возвращается; коммиты делает репозиторий идемпотентно по session_id.

enum Decision { CONTINUE, COMPLETE, CANCEL_CLOCK_ANOMALY }


static func evaluate(planned_ms: int, start_utc_ms: int, deadline_utc_ms: int, monotonic_anchor_ms: int, anchor_boot_id: String, now_wall_ms: int, now_mono_ms: int, now_boot_id: String) -> Dictionary:
	if planned_ms <= 0:
		return {"decision": Decision.CONTINUE, "elapsed_ms": 0, "remaining_ms": 0, "end_utc_ms": -1, "reanchor": false}

	var stored_boot := anchor_boot_id if anchor_boot_id != null else "unknown"
	var current_boot := now_boot_id if now_boot_id != null else "unknown"
	var same_boot: bool = stored_boot != "unknown" and stored_boot != "" \
		and current_boot != "unknown" and current_boot != "" \
		and current_boot == stored_boot \
		and now_mono_ms >= monotonic_anchor_ms

	if same_boot:
		var elapsed_mono := now_mono_ms - monotonic_anchor_ms
		if elapsed_mono >= planned_ms:
			return {
				"decision": Decision.COMPLETE,
				"elapsed_ms": elapsed_mono,
				"remaining_ms": 0,
				"end_utc_ms": deadline_utc_ms,
				"reanchor": false,
			}
		return {
			"decision": Decision.CONTINUE,
			"elapsed_ms": elapsed_mono,
			"remaining_ms": planned_ms - elapsed_mono,
			"end_utc_ms": -1,
			"reanchor": false,
		}

	# Reboot / иная загрузка / unknown boot_id / монотонный откат: база — сохранённый UTC deadline.
	if now_wall_ms >= deadline_utc_ms:
		return {
			"decision": Decision.COMPLETE,
			"elapsed_ms": planned_ms,
			"remaining_ms": 0,
			"end_utc_ms": deadline_utc_ms,
			"reanchor": false,
		}
	if now_wall_ms < start_utc_ms:
		return {
			"decision": Decision.CANCEL_CLOCK_ANOMALY,
			"elapsed_ms": 0,
			"remaining_ms": 0,
			"end_utc_ms": start_utc_ms,
			"reanchor": false,
		}
	var remaining := deadline_utc_ms - now_wall_ms
	if remaining > planned_ms:
		remaining = planned_ms
	if remaining < 0:
		remaining = 0
	return {
		"decision": Decision.CONTINUE,
		"elapsed_ms": now_wall_ms - start_utc_ms,
		"remaining_ms": remaining,
		"end_utc_ms": -1,
		"reanchor": true,
	}


static func evaluate_session(session: Dictionary, clock) -> Dictionary:
	var boot := str(clock.boot_id()) if clock != null else "unknown"
	if boot == "":
		boot = "unknown"
	return evaluate(
		int(session.get("planned_ms", 0)),
		int(session.get("start_utc_ms", 0)),
		int(session.get("deadline_utc_ms", 0)),
		int(session.get("monotonic_anchor_ms", 0)),
		str(session.get("boot_id", "unknown")),
		int(clock.wall_utc_ms()),
		int(clock.mono_ms()),
		boot)
