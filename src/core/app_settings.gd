extends RefCounted
class_name AppSettings
## Настройки приложения (P0 п.10, R05). Чистая модель.

const DEFAULT_FOCUS_MS := 1_500_000
const DEFAULT_REST_MS := 300_000
const DEFAULT_SPECIES := "pine"
const MAX_DURATION_MS := 86_400_000
const PRESETS := [
	{"id": "15_5", "focus_ms": 900_000, "rest_ms": 300_000},
	{"id": "25_5", "focus_ms": 1_500_000, "rest_ms": 300_000},
	{"id": "50_10", "focus_ms": 3_000_000, "rest_ms": 600_000},
	{"id": "90_20", "focus_ms": 5_400_000, "rest_ms": 1_200_000},
]

var focus_duration_ms: int = DEFAULT_FOCUS_MS
var rest_duration_ms: int = DEFAULT_REST_MS
var selected_species: String = DEFAULT_SPECIES
var selected_category_id: String = ""
var notifications_enabled: bool = true
var daily_goal_minutes: int = 0
var performance_profile: String = "balanced"
var last_preset_id: String = ""


static func defaults() -> Dictionary:
	return {
		"focus_duration_ms": DEFAULT_FOCUS_MS,
		"rest_duration_ms": DEFAULT_REST_MS,
		"selected_species": DEFAULT_SPECIES,
		"selected_category_id": "",
		"notifications_enabled": true,
		"daily_goal_minutes": 0,
		"performance_profile": "balanced",
		"last_preset_id": "",
	}


func to_dict() -> Dictionary:
	return {
		"focus_duration_ms": focus_duration_ms,
		"rest_duration_ms": rest_duration_ms,
		"selected_species": selected_species,
		"selected_category_id": selected_category_id,
		"notifications_enabled": notifications_enabled,
		"daily_goal_minutes": daily_goal_minutes,
		"performance_profile": performance_profile,
		"last_preset_id": last_preset_id,
	}


static func from_dict(data: Dictionary) -> AppSettings:
	# Толерантное чтение повреждённых/старых полей: невалидные значения → дефолт.
	var s := AppSettings.new()
	if typeof(data) != TYPE_DICTIONARY:
		return s
	var focus_check := LFValidation.validate_duration_ms(data.get("focus_duration_ms", DEFAULT_FOCUS_MS))
	if focus_check.ok:
		s.focus_duration_ms = int(focus_check.value)
	var rest_check := LFValidation.validate_duration_ms(data.get("rest_duration_ms", DEFAULT_REST_MS))
	if rest_check.ok:
		s.rest_duration_ms = int(rest_check.value)
	var species_check := LFValidation.validate_species(data.get("selected_species", DEFAULT_SPECIES))
	if species_check.ok:
		s.selected_species = str(species_check.value)
	var category = data.get("selected_category_id", "")
	if typeof(category) == TYPE_STRING:
		s.selected_category_id = category
	var notifications = data.get("notifications_enabled", true)
	if typeof(notifications) == TYPE_BOOL:
		s.notifications_enabled = notifications
	var goal_check := LFValidation.validate_daily_goal_minutes(data.get("daily_goal_minutes", 0))
	if goal_check.ok:
		s.daily_goal_minutes = int(goal_check.value)
	var profile = data.get("performance_profile", "balanced")
	if typeof(profile) == TYPE_STRING and LFValidation.PERFORMANCE_PROFILES.has(profile):
		s.performance_profile = profile
	var preset = data.get("last_preset_id", "")
	if typeof(preset) == TYPE_STRING:
		s.last_preset_id = preset
	return s


static func apply_patch(current: Dictionary, patch: Dictionary) -> Dictionary:
	var check := LFValidation.validate_settings_patch(patch)
	if not check.ok:
		return {"ok": false, "error": check.error, "settings": current.duplicate(true)}
	var merged := current.duplicate(true)
	for key in LFValidation.SETTING_KEYS:
		if patch.has(key):
			if key in ["focus_duration_ms", "rest_duration_ms", "daily_goal_minutes"]:
				merged[key] = LFValidation.as_whole_int(patch[key])
			else:
				merged[key] = patch[key]
	return {"ok": true, "error": "", "settings": from_dict(merged).to_dict()}
