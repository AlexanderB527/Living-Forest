extends RefCounted
## Clock adapter for Android: uses the AndroidBridge (elapsedRealtime + boot_id) when the
## plugin is available and falls back to SystemClock otherwise (desktop/headless/prebuilt).

const SystemClockScript = preload("res://src/core/system_clock.gd")

var _bridge: Variant = null
var _fallback: RefCounted


func _init(android_bridge: Variant = null) -> void:
	_bridge = android_bridge
	_fallback = SystemClockScript.new()


func wall_utc_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


func mono_ms() -> int:
	if _bridge != null and _bridge.is_available():
		var value := int(_bridge.get_elapsed_realtime_ms())
		if value >= 0:
			return value
	return _fallback.mono_ms()


func boot_id() -> String:
	if _bridge != null and _bridge.is_available():
		var value := str(_bridge.get_boot_id())
		if value != "":
			return value
	return _fallback.boot_id()


func zone_id() -> String:
	return _fallback.zone_id()
