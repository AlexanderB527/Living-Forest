extends RefCounted
## Android adapter interface for Living Forest (contract: docs/STAGE_002_CONTRACTS.md §6).
## Wraps the optional Godot Android plugin singleton "LivingForestAndroid".
## When the plugin is absent (desktop/headless/prebuilt template without Gradle) every method
## degrades to a safe no-op: the focus session works, notifications are simply unavailable.
## Kotlin methods are called with their exact names (Godot 4 plugin v2 has no snake_case mapping).

const SINGLETON_NAME := "LivingForestAndroid"

const STATUS_SCHEDULED_EXACT := "scheduled_exact"
const STATUS_SCHEDULED_INEXACT := "scheduled_inexact"
const STATUS_NO_PERMISSION := "no_permission"
const STATUS_UNAVAILABLE := "unavailable"

var _plugin: Variant = null


func _init() -> void:
	if Engine.has_singleton(SINGLETON_NAME):
		_plugin = Engine.get_singleton(SINGLETON_NAME)


func is_available() -> bool:
	return _plugin != null


func get_elapsed_realtime_ms() -> int:
	if _plugin == null:
		return -1
	return int(_plugin.getElapsedRealtimeMs())


func get_boot_id() -> String:
	if _plugin == null:
		return ""
	return str(_plugin.getBootId())


func has_notification_permission() -> bool:
	if _plugin == null:
		return false
	return bool(_plugin.hasNotificationPermission())


func request_notification_permission() -> void:
	if _plugin == null:
		return
	_plugin.requestNotificationPermission()


func can_schedule_exact() -> bool:
	if _plugin == null:
		return false
	return bool(_plugin.canScheduleExact())


func schedule_focus_end(session_id: String, trigger_at_utc_ms: int, title: String, body: String) -> String:
	if _plugin == null:
		return STATUS_UNAVAILABLE
	var result := str(_plugin.scheduleFocusEnd(session_id, float(trigger_at_utc_ms), title, body))
	if result in [STATUS_SCHEDULED_EXACT, STATUS_SCHEDULED_INEXACT, STATUS_NO_PERMISSION]:
		return result
	return STATUS_UNAVAILABLE


func cancel_focus_end(session_id: String) -> void:
	if _plugin == null:
		return
	_plugin.cancelFocusEnd(session_id)


## Stage 007 SAF: writes `content` to a user-chosen document (ACTION_CREATE_DOCUMENT).
## Returns {ok: bool, error: String}; errors: "unavailable" | "cancelled" | "file_too_large" | "io_error".
func pick_export_file(suggested_name: String, mime: String, content: String) -> Dictionary:
	if _plugin == null:
		return {"ok": false, "error": "unavailable"}
	var result = _plugin.pickExportFile(suggested_name, mime, content)
	if typeof(result) != TYPE_DICTIONARY:
		return {"ok": false, "error": "unavailable"}
	if bool(result.get("ok", false)):
		return {"ok": true}
	return {"ok": false, "error": str(result.get("error", "io_error"))}


## Stage 007 SAF: reads a user-chosen document (ACTION_OPEN_DOCUMENT), 32 MB limit in the plugin.
## Returns {ok: bool, content?: String, error?: String}.
func pick_import_file(mime: String) -> Dictionary:
	if _plugin == null:
		return {"ok": false, "error": "unavailable"}
	var result = _plugin.pickImportFile(mime)
	if typeof(result) != TYPE_DICTIONARY:
		return {"ok": false, "error": "unavailable"}
	if bool(result.get("ok", false)):
		return {"ok": true, "content": str(result.get("content", ""))}
	return {"ok": false, "error": str(result.get("error", "io_error"))}


## Auto-update: install a downloaded APK in-place via FileProvider + Android package installer.
## Requires the same package id and signing key as the installed app, so user data is kept.
func can_request_package_installs() -> bool:
	if _plugin == null:
		return false
	return bool(_plugin.canRequestPackageInstalls())


func open_install_permission_settings() -> void:
	if _plugin == null:
		return
	_plugin.openInstallPermissionSettings()


func install_update(apk_path: String) -> Dictionary:
	if _plugin == null:
		return {"ok": false, "error": "unavailable"}
	var result = _plugin.installUpdate(apk_path)
	if typeof(result) != TYPE_DICTIONARY:
		return {"ok": false, "error": "install_failed"}
	if bool(result.get("ok", false)):
		return {"ok": true}
	return {"ok": false, "error": str(result.get("error", "install_failed"))}
