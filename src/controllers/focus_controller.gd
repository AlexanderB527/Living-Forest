extends Node
class_name FocusController
## FocusController: оркестрация FocusFsm, TimePolicy, ForestRepository, уведомлений и сигналов UI.
## Контракт этапа 002 (docs/STAGE_002_CONTRACTS.md).
## Сигналы: state_changed(snapshot), session_started(session), session_completed(result),
## session_cancelled(result), rest_changed(rest), notification_warning(code).

signal state_changed(snapshot: Dictionary)
signal session_started(session: Dictionary)
signal session_completed(result: Dictionary)
signal session_cancelled(result: Dictionary)
signal rest_changed(rest)
signal notification_warning(code: String)

const TEST_DURATION_MS := 60_000

var fsm: FocusFsm
var clock
var repository: ForestRepository
var bridge
var _last_result: Dictionary = {}
var _notification_status: String = ""
var _notification_warning: String = ""


func _init(clock_ref = null, repository_ref = null, bridge_ref = null) -> void:
	fsm = FocusFsm.new()
	clock = clock_ref if clock_ref != null else SystemClock.new()
	repository = repository_ref if repository_ref != null else ForestRepository.new(SaveStore.new())
	bridge = bridge_ref
	repository.load()
	_sync_fsm_from_state()


func _sync_fsm_from_state() -> void:
	fsm.reset()
	if repository.get_active_session() != null:
		fsm.restore(FocusFsm.FOCUSING)
		return
	var rest = repository.get_active_rest()
	if rest != null:
		if str(rest.get("status", "")) == RestTimer.STATUS_RESTING:
			fsm.restore(FocusFsm.RESTING)
		elif str(rest.get("status", "")) == RestTimer.STATUS_REST_FINISHED:
			fsm.restore(FocusFsm.REST_FINISHED)


func _clock_boot() -> String:
	var boot := str(clock.boot_id())
	return "unknown" if boot == "" else boot


func _clock_zone() -> String:
	if clock.has_method("zone_id"):
		return str(clock.zone_id())
	return ""


func _evaluate_focus(active: Dictionary) -> Dictionary:
	return TimePolicy.evaluate(
		int(active.get("planned_ms", 0)),
		int(active.get("start_utc_ms", 0)),
		int(active.get("deadline_utc_ms", 0)),
		int(active.get("monotonic_anchor_ms", 0)),
		str(active.get("boot_id", "unknown")),
		int(clock.wall_utc_ms()),
		int(clock.mono_ms()),
		_clock_boot())


func _evaluate_rest(rest: Dictionary) -> Dictionary:
	return TimePolicy.evaluate(
		int(rest.get("planned_ms", 0)),
		int(rest.get("start_utc_ms", 0)),
		int(rest.get("deadline_utc_ms", 0)),
		int(rest.get("monotonic_anchor_ms", 0)),
		str(rest.get("boot_id", "unknown")),
		int(clock.wall_utc_ms()),
		int(clock.mono_ms()),
		_clock_boot())


func get_state_name() -> String:
	return fsm.state


func _progress(remaining_ms: int, planned_ms: int) -> float:
	if planned_ms <= 0:
		return 0.0
	return clampf(1.0 - float(remaining_ms) / float(planned_ms), 0.0, 1.0)


func get_snapshot() -> Dictionary:
	var state_name := fsm.state
	var active = repository.get_active_session()
	var active_rest = repository.get_active_rest()
	var remaining_ms := 0
	var planned_ms := 0
	var progress := 0.0

	if state_name == FocusFsm.FOCUSING and active != null:
		planned_ms = int(active.get("planned_ms", 0))
		var ev := _evaluate_focus(active)
		remaining_ms = max(0, int(ev.remaining_ms))
		progress = _progress(remaining_ms, planned_ms)
	elif state_name == FocusFsm.COMPLETED:
		progress = 1.0
	elif state_name == FocusFsm.CANCELLED:
		var last_session = _last_result.get("session", null)
		if typeof(last_session) == TYPE_DICTIONARY:
			var p := int(last_session.get("planned_ms", 0))
			if p > 0:
				var elapsed: int = clamp(int(last_session.get("end_utc_ms", 0)) - int(last_session.get("start_utc_ms", 0)), 0, p)
				progress = clampf(float(elapsed) / float(p), 0.0, 1.0)
	elif state_name == FocusFsm.RESTING and active_rest != null:
		planned_ms = int(active_rest.get("planned_ms", 0))
		var rest_ev := _evaluate_rest(active_rest)
		remaining_ms = max(0, int(rest_ev.remaining_ms))
		progress = _progress(remaining_ms, planned_ms)
	elif state_name == FocusFsm.REST_FINISHED:
		progress = 1.0 if active_rest != null else 0.0

	var forest: Dictionary = repository.get_forest()
	return {
		"state": state_name,
		"active_session": active.duplicate(true) if active != null else null,
		"active_rest": active_rest.duplicate(true) if active_rest != null else null,
		"remaining_ms": remaining_ms,
		"planned_ms": planned_ms,
		"progress": progress,
		"reward_remainder_ms": int(forest.get("reward_remainder_ms", 0)),
		"tree_count": ForestState.earned_count(forest),
		"forest": forest,
		"settings": repository.get_settings(),
		"species_list": FocusSession.SPECIES.duplicate(),
		"species_labels": FocusSession.SPECIES_LABELS.duplicate(),
		"notification_status": _notification_status,
		"notification_warning": _notification_warning,
		"last_result": _last_result.duplicate(true),
	}


func get_settings() -> Dictionary:
	return repository.get_settings()


func get_history() -> Array:
	return repository.get_history()


func get_categories() -> Array:
	return repository.get_categories()


func get_last_result() -> Dictionary:
	return _last_result.duplicate(true)


func _schedule_notification(session: Dictionary) -> void:
	_notification_warning = ""
	var settings: Dictionary = repository.get_settings()
	if not bool(settings.get("notifications_enabled", true)):
		_notification_status = "disabled"
		return
	if bridge == null or not bridge.has_method("schedule_focus_end"):
		_notification_status = "unavailable"
		_notification_warning = "unavailable"
		notification_warning.emit("unavailable")
		return
	var status := str(bridge.schedule_focus_end(
		str(session.get("id", "")),
		int(session.get("deadline_utc_ms", 0)),
		"Фокус завершён",
		"Сессия фокуса завершена. Лес ждёт вас."))
	if status == "":
		status = "unavailable"
	_notification_status = status
	if status == "no_permission" or status == "unavailable":
		_notification_warning = status
		notification_warning.emit(status)


func _cancel_notification(session_id: String) -> void:
	if bridge != null and bridge.has_method("cancel_focus_end"):
		bridge.cancel_focus_end(session_id)


func _decorate_result(result: Dictionary) -> Dictionary:
	var out := result.duplicate(true)
	out["state"] = fsm.state
	if not out.has("outcome"):
		out["outcome"] = "completed" if fsm.state == FocusFsm.COMPLETED else "cancelled"
	return out


func _emit_state_changed() -> void:
	state_changed.emit(get_snapshot())


func reconcile() -> Dictionary:
	if fsm.state == FocusFsm.FOCUSING:
		var active = repository.get_active_session()
		if active == null:
			fsm.reset()
			_emit_state_changed()
			return {"state": fsm.state, "changed": true, "error": "active_session_missing"}
		var ev := _evaluate_focus(active)
		var decision := int(ev.decision)
		if decision == TimePolicy.Decision.COMPLETE:
			return _finalize_completed(active, ev)
		if decision == TimePolicy.Decision.CANCEL_CLOCK_ANOMALY:
			return _finalize_cancelled(active, "clock_anomaly", int(clock.wall_utc_ms()))
		if bool(ev.reanchor):
			var anchor_res: Dictionary = repository.update_session_anchor(
				str(active.get("id", "")), int(clock.mono_ms()), _clock_boot(), int(ev.remaining_ms))
			if not anchor_res.ok:
				return {"state": fsm.state, "changed": false, "remaining_ms": int(ev.remaining_ms), "elapsed_ms": int(ev.elapsed_ms), "error": str(anchor_res.get("error", "persist_failed"))}
		return {
			"state": fsm.state,
			"changed": false,
			"remaining_ms": int(ev.remaining_ms),
			"elapsed_ms": int(ev.elapsed_ms),
		}

	if fsm.state == FocusFsm.RESTING:
		var rest = repository.get_active_rest()
		if rest == null:
			fsm.stop_rest()
			_emit_state_changed()
			return {"state": fsm.state, "changed": true, "outcome": "rest_finished"}
		var rest_ev := _evaluate_rest(rest)
		var rest_decision := int(rest_ev.decision)
		if rest_decision == TimePolicy.Decision.COMPLETE or rest_decision == TimePolicy.Decision.CANCEL_CLOCK_ANOMALY:
			var now_wall := int(clock.wall_utc_ms())
			var finish_ms: int = max(now_wall, int(rest.get("deadline_utc_ms", now_wall))) if rest_decision == TimePolicy.Decision.COMPLETE else now_wall
			var clear_res: Dictionary = repository.clear_rest(finish_ms)
			if not clear_res.ok:
				return {"state": fsm.state, "changed": false, "remaining_ms": int(rest_ev.remaining_ms), "error": str(clear_res.get("error", "persist_failed"))}
			fsm.stop_rest()
			rest_changed.emit(clear_res.get("rest", null))
			_emit_state_changed()
			return {"state": fsm.state, "changed": true, "outcome": "rest_finished"}
		if bool(rest_ev.reanchor):
			var rest_planned := int(rest.get("planned_ms", 0))
			var rem: int = clamp(int(rest_ev.remaining_ms), 0, rest_planned)
			rest["monotonic_anchor_ms"] = int(clock.mono_ms()) - (rest_planned - rem)
			rest["boot_id"] = _clock_boot()
			rest["status"] = RestTimer.STATUS_RESTING
			rest["end_utc_ms"] = -1
			var set_res: Dictionary = repository.set_rest(rest)
			if not set_res.ok:
				return {"state": fsm.state, "changed": false, "remaining_ms": rem, "error": str(set_res.get("error", "persist_failed"))}
		return {"state": fsm.state, "changed": false, "remaining_ms": int(rest_ev.remaining_ms), "elapsed_ms": int(rest_ev.elapsed_ms)}

	return {"state": fsm.state, "changed": false, "remaining_ms": 0}


func _finalize_completed(active: Dictionary, ev: Dictionary) -> Dictionary:
	var session_id := str(active.get("id", ""))
	var commit: Dictionary = repository.commit_completed(session_id, int(ev.get("end_utc_ms", int(active.get("deadline_utc_ms", 0)))))
	if not commit.ok:
		return {"state": fsm.state, "changed": false, "error": str(commit.get("error", "persist_failed"))}
	fsm.complete_focus(true)
	_cancel_notification(session_id)
	_last_result = _decorate_result(commit)
	_last_result["outcome"] = "completed"
	var payload := _last_result.duplicate(true)
	session_completed.emit(payload)
	_emit_state_changed()
	return {"state": fsm.state, "changed": true, "outcome": "completed", "result": payload}


func _finalize_cancelled(active: Dictionary, cancel_reason: String, now_wall_ms: int) -> Dictionary:
	var session_id := str(active.get("id", ""))
	var commit: Dictionary = repository.commit_cancelled(session_id, cancel_reason, now_wall_ms, cancel_reason)
	if not commit.ok:
		return {"state": fsm.state, "changed": false, "error": str(commit.get("error", "persist_failed"))}
	if str(commit.get("outcome", "cancelled")) == "completed":
		# Дедлайн уже завершён в журнале (приоритет завершения).
		if fsm.state == FocusFsm.FOCUSING:
			fsm.complete_focus(true)
		_cancel_notification(session_id)
		_last_result = _decorate_result(commit)
		_last_result["outcome"] = "completed"
		var completed_payload := _last_result.duplicate(true)
		session_completed.emit(completed_payload)
		_emit_state_changed()
		return {"state": fsm.state, "changed": true, "outcome": "completed", "result": completed_payload}
	fsm.cancel_focus(false)
	_cancel_notification(session_id)
	_last_result = _decorate_result(commit)
	_last_result["outcome"] = "cancelled"
	_last_result["cancel_reason"] = str(commit.get("cancel_reason", cancel_reason))
	var payload := _last_result.duplicate(true)
	session_cancelled.emit(payload)
	_emit_state_changed()
	return {"state": fsm.state, "changed": true, "outcome": "cancelled", "result": payload}


func start_focus(species = "", duration_ms = 0, category_id = "") -> Dictionary:
	if fsm.state == FocusFsm.FOCUSING:
		return {"ok": false, "error": "already_focusing", "state": fsm.state}

	var settings: Dictionary = repository.get_settings()
	var chosen = species
	if typeof(chosen) != TYPE_STRING:
		return {"ok": false, "error": "invalid_species", "state": fsm.state}
	if chosen == "":
		chosen = str(settings.get("selected_species", AppSettings.DEFAULT_SPECIES))
	var species_check := LFValidation.validate_species(chosen)
	if not species_check.ok:
		return {"ok": false, "error": "invalid_species", "state": fsm.state}

	var duration_check := LFValidation.validate_duration_ms(duration_ms)
	if not duration_check.ok:
		return {"ok": false, "error": "invalid_duration", "state": fsm.state}
	var planned := int(duration_check.value)

	var category = category_id
	if category == null:
		category = ""
	if typeof(category) != TYPE_STRING:
		return {"ok": false, "error": "invalid_category", "state": fsm.state}
	var clean_category: String = category.strip_edges().substr(0, 64)

	# Старт из отдыха завершает отдых без награды (один активный таймер).
	if fsm.state == FocusFsm.RESTING:
		if not _end_rest_for_focus():
			return {"ok": false, "error": "persist_failed", "state": fsm.state}

	var now_wall := int(clock.wall_utc_ms())
	var boot := _clock_boot()
	var sess := FocusSession.new()
	sess.id = repository.generate_session_id()
	sess.planned_ms = planned
	sess.start_utc_ms = now_wall
	sess.deadline_utc_ms = now_wall + planned
	sess.end_utc_ms = -1
	sess.zone_id = _clock_zone()
	sess.species = str(species_check.value)
	sess.category_id = clean_category
	sess.status = FocusSession.STATUS_FOCUSING
	sess.monotonic_anchor_ms = int(clock.mono_ms())
	sess.boot_id = boot
	sess.reward_policy_version = RewardPolicy.VERSION
	sess.is_test = planned == TEST_DURATION_MS

	# Тестовая 1-минутная сессия не должна подменять сохранённый пресет длительности.
	var settings_patch := {
		"selected_species": sess.species,
		"selected_category_id": clean_category,
	}
	if planned != TEST_DURATION_MS:
		settings_patch["focus_duration_ms"] = planned
	var begin_result: Dictionary = repository.begin_session(sess.to_dict(), settings_patch)
	if not begin_result.ok:
		if fsm.state == FocusFsm.REST_FINISHED:
			# Отдых уже снят, но сессия не началась: остаёмся в rest_finished без активного таймера.
			_emit_state_changed()
		return {"ok": false, "error": str(begin_result.get("error", "persist_failed")), "state": fsm.state}

	var stored: Dictionary = begin_result.session
	fsm.start_focus()
	_last_result = {}
	_schedule_notification(stored)
	_emit_state_changed()
	session_started.emit(stored.duplicate(true))
	return {"ok": true, "state": fsm.state, "session": stored.duplicate(true), "remaining_ms": planned}


func _end_rest_for_focus() -> bool:
	var clear_res: Dictionary = repository.clear_active_rest()
	if not clear_res.ok:
		return false
	fsm.stop_rest()
	rest_changed.emit(null)
	return true


func cancel_focus() -> Dictionary:
	if fsm.state != FocusFsm.FOCUSING:
		return {"ok": false, "error": "not_focusing", "state": fsm.state}
	var active = repository.get_active_session()
	if active == null:
		return {"ok": false, "error": "active_session_missing", "state": fsm.state}
	var ev := _evaluate_focus(active)
	var decision := int(ev.decision)
	if decision == TimePolicy.Decision.COMPLETE:
		# Приоритет дедлайна над отменой: один успешный результат.
		var done := _finalize_completed(active, ev)
		return {"ok": bool(done.get("changed", false)), "outcome": "completed", "state": fsm.state, "result": done.get("result", {}), "error": str(done.get("error", ""))}
	if decision == TimePolicy.Decision.CANCEL_CLOCK_ANOMALY:
		var anomaly := _finalize_cancelled(active, "clock_anomaly", int(clock.wall_utc_ms()))
		return {"ok": bool(anomaly.get("changed", false)), "outcome": str(anomaly.get("outcome", "cancelled")), "state": fsm.state, "result": anomaly.get("result", {}), "error": str(anomaly.get("error", ""))}
	var cancelled := _finalize_cancelled(active, "user", int(clock.wall_utc_ms()))
	return {"ok": bool(cancelled.get("changed", false)), "outcome": str(cancelled.get("outcome", "cancelled")), "state": fsm.state, "result": cancelled.get("result", {}), "error": str(cancelled.get("error", ""))}


func dismiss() -> void:
	if not fsm.can_dismiss():
		return
	if repository.get_active_rest() != null:
		repository.clear_active_rest()
	fsm.dismiss()
	_last_result = {}
	_emit_state_changed()


func start_rest(duration_ms = -1) -> Dictionary:
	if not fsm.can_start_rest():
		return {"ok": false, "error": "invalid_state", "state": fsm.state}
	var settings: Dictionary = repository.get_settings()
	var chosen
	if typeof(duration_ms) == TYPE_INT and duration_ms == -1:
		chosen = settings.get("rest_duration_ms", AppSettings.DEFAULT_REST_MS)
	elif duration_ms == null:
		chosen = settings.get("rest_duration_ms", AppSettings.DEFAULT_REST_MS)
	else:
		chosen = duration_ms
	var check := LFValidation.validate_duration_ms(chosen)
	if not check.ok:
		return {"ok": false, "error": "invalid_duration", "state": fsm.state}
	var planned := int(check.value)
	var now_wall := int(clock.wall_utc_ms())
	var rest := RestTimer.new()
	rest.planned_ms = planned
	rest.start_utc_ms = now_wall
	rest.deadline_utc_ms = now_wall + planned
	rest.end_utc_ms = -1
	rest.monotonic_anchor_ms = int(clock.mono_ms())
	rest.boot_id = _clock_boot()
	rest.status = RestTimer.STATUS_RESTING
	var set_res: Dictionary = repository.set_rest(rest.to_dict())
	if not set_res.ok:
		return {"ok": false, "error": str(set_res.get("error", "persist_failed")), "state": fsm.state}
	var stored: Dictionary = set_res.rest
	fsm.start_rest()
	rest_changed.emit(stored.duplicate(true))
	_emit_state_changed()
	return {"ok": true, "state": fsm.state, "remaining_ms": planned, "rest": stored.duplicate(true), "rest_deadline_utc_ms": int(stored.get("deadline_utc_ms", rest.deadline_utc_ms))}


func stop_rest() -> Dictionary:
	if fsm.state != FocusFsm.RESTING:
		return {"ok": false, "error": "not_resting", "state": fsm.state}
	var clear_res: Dictionary = repository.clear_rest(int(clock.wall_utc_ms()))
	if not clear_res.ok:
		return {"ok": false, "error": str(clear_res.get("error", "persist_failed")), "state": fsm.state}
	fsm.stop_rest()
	rest_changed.emit(clear_res.get("rest", null))
	_emit_state_changed()
	return {"ok": true, "state": fsm.state, "remaining_ms": 0, "rest": clear_res.get("rest", null)}


func update_settings(patch: Dictionary) -> Dictionary:
	var result: Dictionary = repository.update_settings(patch)
	if not result.ok:
		return {"ok": false, "error": str(result.get("error", "unknown_setting"))}
	return {"ok": true, "settings": result.settings.duplicate(true)}


func reset_after_import() -> void:
	# Синхронизирует FSM/снимок после замены состояния импортом (active_session=null).
	_sync_fsm_from_state()
	_last_result = {}
	_notification_status = ""
	_notification_warning = ""
	_emit_state_changed()


func touch_growth(now_utc_ms = -1) -> Dictionary:
	# Обновляет накопленный growth_floor деревьев (R02); идемпотентно, без награды/истории.
	var now_wall: int = int(clock.wall_utc_ms())
	if typeof(now_utc_ms) == TYPE_INT or typeof(now_utc_ms) == TYPE_FLOAT:
		if int(now_utc_ms) >= 0:
			now_wall = int(now_utc_ms)
	var result: Dictionary = repository.touch_growth(now_wall)
	if bool(result.get("ok", false)) and bool(result.get("changed", false)):
		_emit_state_changed()
	return result
