extends Node
class_name StatisticsController
## Статистика/категории/цель для UI (этап 006). Ничего не кэширует: история и категории
## читаются из репозитория на каждый вызов. Не зависит от UI/рендера.

signal categories_changed

var repository: ForestRepository
var focus_controller


func _init(repository_ref = null, focus_ref = null) -> void:
	repository = repository_ref if repository_ref != null else ForestRepository.new(SaveStore.new())
	focus_controller = focus_ref


func _now(now_utc_ms = -1) -> int:
	if (typeof(now_utc_ms) == TYPE_INT or typeof(now_utc_ms) == TYPE_FLOAT) and int(now_utc_ms) >= 0:
		return int(now_utc_ms)
	if focus_controller != null and focus_controller.get("clock") != null:
		return int(focus_controller.clock.wall_utc_ms())
	return int(Time.get_unix_time_from_system() * 1000.0)


func get_statistics(period: String = "day", now_utc_ms = -1, offset_minutes: int = 0, options: Dictionary = {}) -> Dictionary:
	var now: int = _now(now_utc_ms)
	var opts: Dictionary = options.duplicate(true) if typeof(options) == TYPE_DICTIONARY else {}
	opts["period"] = period
	opts["categories"] = repository.get_categories()
	if not opts.has("goal_minutes"):
		opts["goal_minutes"] = int(repository.get_settings().get("daily_goal_minutes", 0))
	var result: Dictionary = StatisticsQuery.query(repository.get_history(), now, offset_minutes, opts)
	result["goal_minutes"] = int(opts["goal_minutes"])
	return result


func get_history(filter: Dictionary = {}) -> Array:
	var f: Dictionary = filter if typeof(filter) == TYPE_DICTIONARY else {}
	var now: int = _now(f.get("now_utc_ms", -1))
	var offset: int = int(f.get("offset_minutes", 0))
	var options := {
		"period": str(f.get("period", "day")),
		"category_id": str(f.get("category_id", "")),
		"status": str(f.get("status", "all")),
		"categories": repository.get_categories(),
		"goal_minutes": 0,
	}
	var query_options: Dictionary = f.duplicate(true)
	for key in options:
		if not query_options.has(key):
			query_options[key] = options[key]
	if not query_options.has("goal_minutes"):
		query_options["goal_minutes"] = 0
	var result: Dictionary = StatisticsQuery.query(repository.get_history(), now, offset, query_options)
	return result.history


func get_categories(include_archived: bool = false) -> Array:
	var all: Array = repository.get_categories()
	if include_archived:
		return all
	var active: Array = []
	for cat in all:
		if typeof(cat) == TYPE_DICTIONARY and not bool(cat.get("archived", false)):
			active.append(cat)
	return active


func create_category(name: String, color: String) -> Dictionary:
	var result: Dictionary = repository.create_category(name, color)
	if bool(result.get("ok", false)):
		categories_changed.emit()
	return result


func rename_category(id: String, name: String, color: String) -> Dictionary:
	var result: Dictionary = repository.update_category(id, {"name": name, "color": color})
	if bool(result.get("ok", false)):
		categories_changed.emit()
	return result


func archive_category(id: String) -> Dictionary:
	var result: Dictionary = repository.archive_category(id)
	if bool(result.get("ok", false)):
		categories_changed.emit()
	return result


func set_daily_goal(minutes) -> Dictionary:
	var result: Dictionary
	if focus_controller != null:
		result = focus_controller.update_settings({"daily_goal_minutes": minutes})
	else:
		result = repository.update_settings({"daily_goal_minutes": minutes})
	if bool(result.get("ok", false)):
		return {"ok": true, "goal_minutes": int(repository.get_settings().get("daily_goal_minutes", 0)), "settings": repository.get_settings()}
	return {"ok": false, "error": str(result.get("error", "invalid_goal"))}
