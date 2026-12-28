extends RefCounted
class_name LFValidation
## Валидация входных данных ядра. Целочисленные миллисекунды, 0 < ms <= 24 ч.

const MAX_DURATION_MS := 86_400_000
const MAX_DAILY_GOAL_MINUTES := 1440
const SETTING_KEYS := [
	"focus_duration_ms",
	"rest_duration_ms",
	"selected_species",
	"selected_category_id",
	"notifications_enabled",
	"daily_goal_minutes",
	"performance_profile",
	"last_preset_id",
]
const PERFORMANCE_PROFILES := ["saver", "balanced", "high"]
const INVALID_INT := -2147483648


static func as_whole_int(value) -> int:
	# Принимает int или целочисленный finite float; иначе INVALID_INT.
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT and is_finite(value) and value == floor(value) and abs(value) < 9.0e15:
		return int(value)
	return INVALID_INT


static func validate_duration_ms(value) -> Dictionary:
	var ms := as_whole_int(value)
	if ms == INVALID_INT or ms <= 0 or ms > MAX_DURATION_MS:
		return {"ok": false, "error": "invalid_duration", "value": 0}
	return {"ok": true, "error": "", "value": ms}


static func validate_species(value) -> Dictionary:
	if typeof(value) != TYPE_STRING or not FocusSession.SPECIES.has(value):
		return {"ok": false, "error": "invalid_species", "value": ""}
	return {"ok": true, "error": "", "value": value}


static func validate_daily_goal_minutes(value) -> Dictionary:
	var minutes := as_whole_int(value)
	if minutes == INVALID_INT or minutes < 0 or minutes > MAX_DAILY_GOAL_MINUTES:
		return {"ok": false, "error": "invalid_goal", "value": 0}
	return {"ok": true, "error": "", "value": minutes}


static func validate_goal_minutes(value) -> Dictionary:
	return validate_daily_goal_minutes(value)


static func validate_category_name(value) -> Dictionary:
	if typeof(value) != TYPE_STRING:
		return {"ok": false, "error": "invalid_category", "value": ""}
	var trimmed: String = value.strip_edges()
	if trimmed.length() < 1 or trimmed.length() > 40:
		return {"ok": false, "error": "invalid_category", "value": ""}
	if trimmed.contains("\n") or trimmed.contains("\t"):
		return {"ok": false, "error": "invalid_category", "value": ""}
	return {"ok": true, "error": "", "value": trimmed}


static func validate_category_color(value) -> Dictionary:
	if typeof(value) != TYPE_STRING:
		return {"ok": false, "error": "invalid_category", "value": ""}
	var c: String = value
	if c.length() != 7 or not c.begins_with("#"):
		return {"ok": false, "error": "invalid_category", "value": ""}
	for i in range(1, 7):
		var code: int = c.unicode_at(i)
		var is_digit: bool = code >= 48 and code <= 57
		var is_upper: bool = code >= 65 and code <= 70
		var is_lower: bool = code >= 97 and code <= 102
		if not (is_digit or is_upper or is_lower):
			return {"ok": false, "error": "invalid_category", "value": ""}
	return {"ok": true, "error": "", "value": c}


static func validate_settings_patch(patch) -> Dictionary:
	if typeof(patch) != TYPE_DICTIONARY:
		return {"ok": false, "error": "unknown_setting"}
	for key in patch:
		if typeof(key) != TYPE_STRING or not SETTING_KEYS.has(key):
			return {"ok": false, "error": "unknown_setting"}
	if patch.has("focus_duration_ms") and not validate_duration_ms(patch["focus_duration_ms"]).ok:
		return {"ok": false, "error": "invalid_duration"}
	if patch.has("rest_duration_ms") and not validate_duration_ms(patch["rest_duration_ms"]).ok:
		return {"ok": false, "error": "invalid_duration"}
	if patch.has("selected_species") and not validate_species(patch["selected_species"]).ok:
		return {"ok": false, "error": "invalid_species"}
	if patch.has("selected_category_id") and typeof(patch["selected_category_id"]) != TYPE_STRING:
		return {"ok": false, "error": "invalid_category"}
	if patch.has("notifications_enabled") and typeof(patch["notifications_enabled"]) != TYPE_BOOL:
		return {"ok": false, "error": "invalid_setting"}
	if patch.has("daily_goal_minutes") and not validate_daily_goal_minutes(patch["daily_goal_minutes"]).ok:
		return {"ok": false, "error": "invalid_goal"}
	if patch.has("performance_profile"):
		var profile = patch["performance_profile"]
		if typeof(profile) != TYPE_STRING or not PERFORMANCE_PROFILES.has(profile):
			return {"ok": false, "error": "invalid_profile"}
	if patch.has("last_preset_id") and typeof(patch["last_preset_id"]) != TYPE_STRING:
		return {"ok": false, "error": "invalid_setting"}
	return {"ok": true, "error": ""}
