extends RefCounted
class_name StatisticsQuery
## Чистые статистические агрегаты из истории терминальных сессий (этап 006).
## Отмены исключены из минут/растений/активности/разбивки, но остаются в истории и cancelled_sessions.
## Атрибуция сессии — по end_utc_ms в отчётном поясе (UTC + offset_minutes).

const DAY_MS := CalendarMath.DAY_MS
const HOUR_MS := CalendarMath.HOUR_MS


static func query(history: Array, now_utc_ms: int, offset_minutes: int, options: Dictionary = {}) -> Dictionary:
	var period: String = str(options.get("period", "day"))
	if not ["day", "week", "month"].has(period):
		period = "day"
	var category_filter: String = str(options.get("category_id", ""))
	var status_filter: String = str(options.get("status", "all"))
	if not ["all", "completed", "cancelled"].has(status_filter):
		status_filter = "all"
	var goal_minutes: int = max(0, int(options.get("goal_minutes", 0)))

	var range
	match period:
		"week":
			range = CalendarMath.week_bounds_utc(now_utc_ms, offset_minutes)
		"month":
			range = CalendarMath.month_bounds_utc(now_utc_ms, offset_minutes)
		_:
			range = CalendarMath.day_bounds_utc(now_utc_ms, offset_minutes)
	var range_start: int = int(range.x)
	var range_end: int = int(range.y)

	# Справочник категорий (id -> {name, archived}) и множество известных id.
	var known_categories := {}
	var raw_categories = options.get("categories", [])
	if typeof(raw_categories) == TYPE_ARRAY:
		for cat in raw_categories:
			if typeof(cat) == TYPE_DICTIONARY:
				known_categories[str(cat.get("id", ""))] = {
					"name": str(cat.get("name", "")),
					"archived": bool(cat.get("archived", false)),
				}
	var has_catalog: bool = typeof(raw_categories) == TYPE_ARRAY

	var filtered_sessions: Array = []
	for raw_session in history:
		if typeof(raw_session) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = raw_session
		var status: String = str(s.get("status", ""))
		if status != FocusSession.STATUS_COMPLETED and status != FocusSession.STATUS_CANCELLED:
			continue
		var end_ms: int = int(s.get("end_utc_ms", 0))
		if end_ms < range_start or end_ms >= range_end:
			continue
		var raw_cat: String = str(s.get("category_id", ""))
		var effective_cat: String = raw_cat
		if raw_cat != "" and has_catalog and not known_categories.has(raw_cat):
			effective_cat = ""
		if category_filter != "":
			if category_filter == "__none__":
				if effective_cat != "":
					continue
			elif raw_cat != category_filter:
				continue
		if status_filter != "all" and status != status_filter:
			continue
		var copy: Dictionary = s.duplicate(true)
		copy["_effective_category"] = effective_cat
		filtered_sessions.append(copy)

	# Метрики/активность/разбивка.
	var total_success_ms := 0
	var successful_sessions := 0
	var cancelled_sessions := 0
	var plants_earned := 0
	var bucket_count: int = 24
	var bucket_ms: int = HOUR_MS
	var bucket_labels: Array = []
	if period == "day":
		bucket_count = 24
		bucket_ms = HOUR_MS
		for h in range(24):
			bucket_labels.append("%02d:00" % h)
	elif period == "week":
		bucket_count = 7
		bucket_ms = DAY_MS
		for i in range(7):
			bucket_labels.append(CalendarMath.week_weekday_name(i + 1))
	else:
		var civil: Dictionary = CalendarMath.civil_from_days(CalendarMath.local_day_index(now_utc_ms, offset_minutes))
		bucket_count = CalendarMath.days_in_month(int(civil.year), int(civil.month))
		bucket_ms = DAY_MS
		for i in range(bucket_count):
			bucket_labels.append(str(i + 1))
	var activity: Array = []
	for i in range(bucket_count):
		activity.append({
			"start_utc_ms": range_start + i * bucket_ms,
			"end_utc_ms": range_start + (i + 1) * bucket_ms,
			"label": str(bucket_labels[i]),
			"success_ms": 0,
			"successful_sessions": 0,
		})

	var breakdown_map := {}
	var history_out: Array = []
	for s in filtered_sessions:
		var status: String = str(s.status)
		var effective_cat: String = str(s.get("_effective_category", ""))
		var planned: int = int(s.get("planned_ms", 0))
		var success_ms: int = planned if status == FocusSession.STATUS_COMPLETED else 0
		var reward_count: int = int(s.get("reward_count", 0)) if status == FocusSession.STATUS_COMPLETED else 0
		if status == FocusSession.STATUS_COMPLETED:
			total_success_ms += success_ms
			successful_sessions += 1
			plants_earned += reward_count
			var end_ms: int = int(s.get("end_utc_ms", 0))
			var bucket_index: int = int((end_ms - range_start) / bucket_ms)
			bucket_index = clamp(bucket_index, 0, bucket_count - 1)
			activity[bucket_index]["success_ms"] = int(activity[bucket_index]["success_ms"]) + success_ms
			activity[bucket_index]["successful_sessions"] = int(activity[bucket_index]["successful_sessions"]) + 1
			if not breakdown_map.has(effective_cat):
				breakdown_map[effective_cat] = {"total_success_ms": 0, "successful_sessions": 0}
			breakdown_map[effective_cat]["total_success_ms"] = int(breakdown_map[effective_cat]["total_success_ms"]) + success_ms
			breakdown_map[effective_cat]["successful_sessions"] = int(breakdown_map[effective_cat]["successful_sessions"]) + 1
		else:
			cancelled_sessions += 1
		var category_name := "Без категории"
		if effective_cat != "":
			if known_categories.has(effective_cat):
				category_name = str(known_categories[effective_cat].name)
				if category_name == "":
					category_name = "Архивная категория"
			elif s.has("category_name") and str(s.category_name) != "":
				category_name = str(s.category_name)
			else:
				category_name = "Без категории"
		history_out.append({
			"id": str(s.get("id", "")),
			"status": status,
			"species": str(s.get("species", "")),
			"category_id": str(s.get("category_id", "")),
			"category_name": category_name,
			"planned_ms": planned,
			"success_ms": success_ms,
			"end_utc_ms": int(s.get("end_utc_ms", 0)),
			"started_utc_ms": int(s.get("start_utc_ms", 0)),
			"reward_count": reward_count,
			"cancel_reason": str(s.get("cancel_reason", "")),
		})
	history_out.sort_custom(func(a, b):
		if int(a.end_utc_ms) != int(b.end_utc_ms):
			return int(a.end_utc_ms) > int(b.end_utc_ms)
		return str(a.id) > str(b.id)
	)

	var categories_breakdown: Array = []
	for cat_id in breakdown_map:
		var name := "Без категории"
		if cat_id != "":
			if known_categories.has(cat_id):
				name = str(known_categories[cat_id].name)
			else:
				name = "Без категории"
		categories_breakdown.append({
			"category_id": cat_id,
			"name": name,
			"total_success_ms": int(breakdown_map[cat_id].total_success_ms),
			"successful_sessions": int(breakdown_map[cat_id].successful_sessions),
		})
	categories_breakdown.sort_custom(func(a, b):
		if int(a.total_success_ms) != int(b.total_success_ms):
			return int(a.total_success_ms) > int(b.total_success_ms)
		return str(a.category_id) < str(b.category_id)
	)

	# Дневная цель — всегда за текущие локальные сутки, независимо от периода/категории/статуса.
	var today_range: Dictionary = CalendarMath.day_bounds_utc(now_utc_ms, offset_minutes)
	var today_success_ms := 0
	for raw_session in history:
		if typeof(raw_session) != TYPE_DICTIONARY:
			continue
		var gs: Dictionary = raw_session
		if str(gs.get("status", "")) != FocusSession.STATUS_COMPLETED:
			continue
		var g_end: int = int(gs.get("end_utc_ms", 0))
		if g_end >= int(today_range.x) and g_end < int(today_range.y):
			today_success_ms += int(gs.get("planned_ms", 0))
	var goal_enabled: bool = goal_minutes > 0
	var target_ms: int = goal_minutes * 60000 if goal_enabled else 0
	var goal_progress: float = 0.0
	if goal_enabled and target_ms > 0:
		goal_progress = float(today_success_ms) / float(target_ms)
	var goal := {
		"enabled": goal_enabled,
		"target_ms": target_ms,
		"progress": goal_progress,
		"achieved": goal_enabled and today_success_ms >= target_ms,
		"today_success_ms": today_success_ms,
	}

	return {
		"period": period,
		"range_start_utc_ms": range_start,
		"range_end_utc_ms": range_end,
		"offset_minutes": offset_minutes,
		"total_success_ms": total_success_ms,
		"total_success_minutes": float(total_success_ms) / 60000.0,
		"successful_sessions": successful_sessions,
		"cancelled_sessions": cancelled_sessions,
		"plants_earned": plants_earned,
		"activity": activity,
		"goal": goal,
		"history": history_out,
		"categories_breakdown": categories_breakdown,
	}
