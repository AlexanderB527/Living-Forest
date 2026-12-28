extends RefCounted
class_name PerformanceProfile
## Профили производительности и бюджеты этапа 007 для настроек/UI (данные, без UI).
## Значения — стартовые цели, подтверждаются замерами на устройстве (P01/P02).

const PROFILES := {
	"saver": {
		"id": "saver", "label": "Экономия энергии", "description": "Меньше активных животных и реже симуляция.",
		"max_active_agents": 10, "sim_tick_ms": 500, "path_budget_per_sec": 2, "max_offline_steps": 40,
	},
	"balanced": {
		"id": "balanced", "label": "Сбалансированный", "description": "Рекомендуемый режим для большинства устройств.",
		"max_active_agents": 24, "sim_tick_ms": 250, "path_budget_per_sec": 4, "max_offline_steps": 60,
	},
	"high": {
		"id": "high", "label": "Высокое качество", "description": "Больше животных и плавнее симуляция.",
		"max_active_agents": 40, "sim_tick_ms": 200, "path_budget_per_sec": 6, "max_offline_steps": 80,
	},
}

const PROFILE_ORDER := ["saver", "balanced", "high"]

const BUDGETS := {
	"target_fps": 30.0,
	"p95_frame_ms": 33.0,
	"forest_draw_calls_max": 35,
	"wildlife_draw_calls_max": 160,
	"total_draw_calls_max": 195,
	"forest_triangles_max": 180000,
	"wildlife_triangles_max": 20000,
	"memory_rss_mb_max": 250,
	"offline_reconcile_ms_max": 500,
	"save_retention_interval_ms": 15000,
}


static func profile_names() -> Array:
	return PROFILE_ORDER.duplicate()


static func is_valid(name) -> bool:
	return typeof(name) == TYPE_STRING and PROFILES.has(name)


static func get_profile(name: String) -> Dictionary:
	return PROFILES.get(name, PROFILES["balanced"]).duplicate(true)


static func all_profiles() -> Array:
	var result: Array = []
	for id in PROFILE_ORDER:
		result.append(get_profile(id))
	return result


static func budgets() -> Dictionary:
	return BUDGETS.duplicate(true)
