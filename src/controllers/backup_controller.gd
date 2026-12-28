extends Node
class_name BackupController
## Ручной экспорт/импорт резервной копии (этап 007): валидация, предпросмотр, snapshot,
## атомарная замена через SaveStore, отказ при активном фокусе, SAF-интерфейс через bridge (no-op fallback).

var repository: ForestRepository
var focus_controller
var now_provider: Callable
var bridge
var _pending: Dictionary = {}
var _token_counter: int = 0
var _last_import_error: String = ""
var _last_export_summary: Dictionary = {}


func _init(repository_ref = null, focus_ref = null, provider: Callable = Callable(), bridge_ref = null) -> void:
	repository = repository_ref if repository_ref != null else ForestRepository.new(SaveStore.new())
	focus_controller = focus_ref
	now_provider = provider
	bridge = bridge_ref


func _now() -> int:
	if now_provider.is_valid():
		var v = now_provider.call()
		if LFValidation.as_whole_int(v) != LFValidation.INVALID_INT:
			return int(v)
	if focus_controller != null and focus_controller.get("clock") != null:
		return int(focus_controller.clock.wall_utc_ms())
	return int(Time.get_unix_time_from_system() * 1000.0)


func _is_focusing() -> bool:
	return focus_controller != null and focus_controller.get_state_name() == "focusing"


func can_export() -> Dictionary:
	if _is_focusing():
		return {"ok": false, "error": "active_session"}
	return {"ok": true, "error": ""}


func can_import() -> Dictionary:
	if _is_focusing():
		return {"ok": false, "error": "active_session"}
	return {"ok": true, "error": ""}


func build_export_text(app_version: String = "0.1.0") -> Dictionary:
	var check: Dictionary = can_export()
	if not bool(check.ok):
		return {"ok": false, "error": str(check.error)}
	var state: Dictionary = repository.get_state()
	var now: int = _now()
	var envelope: Dictionary = BackupCodec.build_envelope(state, now, app_version)
	var text: String = BackupCodec.serialize(envelope)
	if text.is_empty():
		return {"ok": false, "error": "io_error"}
	var summary: Dictionary = envelope.metadata.duplicate(true)
	summary["exportedAtUtcMs"] = now
	summary["appVersion"] = app_version
	summary["format"] = BackupCodec.FORMAT
	summary["schemaVersion"] = BackupCodec.SCHEMA_VERSION
	_last_export_summary = summary.duplicate(true)
	return {"ok": true, "text": text, "summary": summary, "error": ""}


func get_last_export_summary() -> Dictionary:
	return _last_export_summary.duplicate(true)


func prepare_import(text: String) -> Dictionary:
	_last_import_error = ""
	var check: Dictionary = can_import()
	if not bool(check.ok):
		_last_import_error = str(check.error)
		return {"ok": false, "error": _last_import_error, "summary": {}}
	var parsed: Dictionary = BackupCodec.parse_and_validate(text, _now(), BackupCodec.LIMITS)
	if not bool(parsed.ok):
		_last_import_error = str(parsed.error)
		return {"ok": false, "error": _last_import_error, "summary": {}}
	# Новый импорт вытесняет предыдущий pending-токен.
	_pending.clear()
	_token_counter += 1
	var token := "imp_%d_%d" % [_token_counter, _now()]
	_pending[token] = {
		"state": parsed.state.duplicate(true),
		"summary": parsed.summary.duplicate(true),
	}
	return {"ok": true, "token": token, "summary": parsed.summary.duplicate(true), "warnings": parsed.warnings.duplicate(true), "error": ""}


func confirm_import(token: String) -> Dictionary:
	_last_import_error = ""
	if not _pending.has(token):
		_last_import_error = "invalid_token"
		return {"ok": false, "error": _last_import_error}
	var pending_data: Dictionary = _pending[token]
	# Токен одноразовый.
	_pending.erase(token)
	var check: Dictionary = can_import()
	if not bool(check.ok):
		_last_import_error = str(check.error)
		return {"ok": false, "error": _last_import_error}
	var now: int = _now()
	# Snapshot текущего состояния до замены (ротация ≤ 3, app-private pre_import_<tag>.json).
	var current_state: Dictionary = repository.get_state()
	var snap: Dictionary = repository.store.write_import_snapshot(current_state, str(now))
	if not bool(snap.get("ok", false)):
		_last_import_error = "persist_failed"
		return {"ok": false, "error": _last_import_error}
	var new_state: Dictionary = pending_data.state.duplicate(true)
	new_state["active_session"] = null
	new_state["active_rest"] = null
	if not new_state.has("wildlife"):
		new_state["wildlife"] = null
	# Атомарная замена через SaveStore (temp+flush+replace+.bak); при сбое state.json остаётся прежним.
	if not repository.store.save_state(new_state):
		_last_import_error = "persist_failed"
		return {"ok": false, "error": _last_import_error}
	var load_info: Dictionary = repository.reload_from_disk()
	if not bool(load_info.get("ok", false)):
		_last_import_error = "io_error"
		return {"ok": false, "error": _last_import_error}
	if focus_controller != null and focus_controller.has_method("reset_after_import"):
		focus_controller.reset_after_import()
	return {"ok": true, "summary": pending_data.summary.duplicate(true), "error": ""}


func cancel_import(token: String) -> void:
	_pending.erase(token)


func get_last_import_error() -> String:
	return _last_import_error


func _resolve_bridge(bridge_override):
	if bridge_override != null:
		return bridge_override
	return bridge


func export_via_bridge(bridge_override = null, app_version: String = "0.1.0") -> Dictionary:
	var b = _resolve_bridge(bridge_override)
	if b == null or not b.has_method("pick_export_file"):
		return {"ok": false, "error": "unavailable"}
	var built: Dictionary = build_export_text(app_version)
	if not bool(built.ok):
		return {"ok": false, "error": str(built.error)}
	var filename: String = BackupCodec.suggested_filename(_now())
	var res = b.pick_export_file(filename, "application/json", str(built.text))
	if typeof(res) != TYPE_DICTIONARY:
		return {"ok": false, "error": "unavailable"}
	if bool(res.get("ok", false)):
		return {"ok": true, "filename": filename, "summary": built.summary, "error": ""}
	return {"ok": false, "error": str(res.get("error", "io_error")), "filename": filename}


func import_via_bridge(bridge_override = null) -> Dictionary:
	_last_import_error = ""
	var check: Dictionary = can_import()
	if not bool(check.ok):
		_last_import_error = str(check.error)
		return {"ok": false, "error": _last_import_error, "summary": {}}
	var b = _resolve_bridge(bridge_override)
	if b == null or not b.has_method("pick_import_file"):
		return {"ok": false, "error": "unavailable", "summary": {}}
	var picked = b.pick_import_file("application/json")
	if typeof(picked) != TYPE_DICTIONARY:
		return {"ok": false, "error": "unavailable", "summary": {}}
	if not bool(picked.get("ok", false)):
		var err: String = str(picked.get("error", "io_error"))
		_last_import_error = err
		return {"ok": false, "error": err, "summary": {}}
	if typeof(picked.get("content")) != TYPE_STRING:
		_last_import_error = "io_error"
		return {"ok": false, "error": "io_error", "summary": {}}
	var content: String = str(picked.content)
	if content.length() > BackupCodec.MAX_BACKUP_BYTES or content.to_utf8_buffer().size() > BackupCodec.MAX_BACKUP_BYTES:
		_last_import_error = "file_too_large"
		return {"ok": false, "error": "file_too_large", "summary": {}}
	var prepared: Dictionary = prepare_import(content)
	if not bool(prepared.ok):
		return {"ok": false, "error": str(prepared.error), "summary": {}}
	return {"ok": true, "token": str(prepared.token), "summary": prepared.summary, "warnings": prepared.warnings, "error": ""}
