extends RefCounted
## Этап 006: CalendarMath, StatisticsQuery, категории, StatisticsController, S01-S04.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const DAY := 86_400_000
const HOUR := 3_600_000
const MIN := 60_000


class FailingStore extends SaveStore:
	var fail: bool = false

	func _init(path: String) -> void:
		super(path)

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


static func _dir(t, name: String) -> String:
	var dir: String = t.unique_dir(name)
	t.remove_dir_recursive(dir)
	return dir


static func _path(t, name: String) -> String:
	return _dir(t, name) + "/state.json"


static func _utc(y: int, m: int, d: int, h: int = 0, mi: int = 0, s: int = 0, ms: int = 0, offset_minutes: int = 0) -> int:
	return CalendarMath.days_from_civil(y, m, d) * DAY + h * HOUR + mi * MIN + s * 1000 + ms - offset_minutes * MIN


static func _session(id: String, status: String, planned_ms: int, end_utc_ms: int, species: String = "pine", category_id: String = "", reward_count: int = 0, start_utc_ms: int = -999999999999) -> Dictionary:
	var start_ms: int = start_utc_ms
	if start_ms == -999999999999:
		start_ms = end_utc_ms - planned_ms
	var rewards: Array = []
	for i in range(reward_count):
		rewards.append("tree:%s:%d" % [id, i])
	return {
		"id": id,
		"planned_ms": planned_ms,
		"start_utc_ms": start_ms,
		"deadline_utc_ms": start_ms + planned_ms,
		"end_utc_ms": end_utc_ms,
		"zone_id": "UTC",
		"species": species,
		"category_id": category_id,
		"status": status,
		"reward_ids": rewards,
		"reward_count": reward_count if status == "completed" else 0,
		"reward_policy_version": "R01@1",
		"monotonic_anchor_ms": 0,
		"boot_id": "boot",
		"cancel_reason": "user" if status == "cancelled" else "",
	}


static func _sum_bucket_ms(query_result: Dictionary) -> int:
	var total := 0
	for b in query_result.activity:
		total += int(b.success_ms)
	return total


static func _sum_breakdown_ms(query_result: Dictionary) -> int:
	var total := 0
	for b in query_result.categories_breakdown:
		total += int(b.total_success_ms)
	return total


static func run(t) -> void:
	run_calendar(t)
	run_s01(t)
	run_s02(t)
	run_s03(t)
	run_s04(t)
	run_controller_and_failures(t)


static func run_calendar(t) -> void:
	t.begin("calendar/civil conversion")
	t.eq(CalendarMath.days_from_civil(1970, 1, 1), 0, "epoch day 0")
	var c0: Dictionary = CalendarMath.civil_from_days(0)
	t.eq([c0.year, c0.month, c0.day, c0.weekday_iso], [1970, 1, 1, 4], "1970-01-01 is Thursday ISO 4")
	var dates := [
		[1969, 12, 31], [1970, 1, 2], [2000, 2, 29], [2023, 2, 28], [2024, 2, 29],
		[2026, 3, 9], [2026, 3, 10], [2026, 12, 31], [2100, 3, 1], [1900, 3, 1],
	]
	for dt in dates:
		var days: int = CalendarMath.days_from_civil(dt[0], dt[1], dt[2])
		var back: Dictionary = CalendarMath.civil_from_days(days)
		t.eq([back.year, back.month, back.day], [dt[0], dt[1], dt[2]], "civil roundtrip %d-%d-%d" % [dt[0], dt[1], dt[2]])
	t.eq(CalendarMath.civil_from_days(-1).year, 1969, "negative day index -> 1969")
	t.eq(CalendarMath.days_from_civil(1970, 1, 2) - CalendarMath.days_from_civil(1970, 1, 1), 1, "consecutive days differ by 1")
	t.eq(CalendarMath.days_in_month(2024, 2), 29, "Feb 2024 = 29 days")
	t.eq(CalendarMath.days_in_month(2026, 2), 28, "Feb 2026 = 28 days")
	t.eq(CalendarMath.days_in_month(2026, 3), 31, "Mar = 31 days")
	t.eq(CalendarMath.days_in_month(2026, 4), 30, "Apr = 30 days")
	t.eq(CalendarMath.days_in_month(2000, 2), 29, "Feb 2000 leap")
	t.eq(CalendarMath.days_in_month(1900, 2), 28, "Feb 1900 not leap")
	t.eq(CalendarMath.civil_from_days(CalendarMath.days_from_civil(2026, 3, 9)).weekday_iso, 1, "2026-03-09 is Monday")
	t.eq(CalendarMath.civil_from_days(CalendarMath.days_from_civil(2026, 3, 15)).weekday_iso, 7, "2026-03-15 is Sunday")
	t.eq(CalendarMath.civil_from_days(CalendarMath.days_from_civil(2026, 3, 11)).weekday_iso, 3, "2026-03-11 is Wednesday")

	t.begin("calendar/day bounds and offsets")
	var now_local_noon: int = _utc(2026, 3, 10, 12, 0, 0, 0, 180)
	var db: Dictionary = CalendarMath.day_bounds_utc(now_local_noon, 180)
	t.eq(db.x, _utc(2026, 3, 10, 0, 0, 0, 0, 180), "day start local midnight +180")
	t.eq(db.x, _utc(2026, 3, 9, 21, 0, 0, 0, 0), "day start = 21:00 UTC previous day")
	t.eq(db.y, _utc(2026, 3, 10, 21, 0, 0, 0, 0), "day end = 21:00 UTC")
	t.eq(db.y - db.x, DAY, "day length 24h")
	t.eq(CalendarMath.day_bounds_utc(_utc(2026, 3, 10, 0, 0, 0, 0, 180), 180).x, db.x, "exact local midnight belongs new day")
	t.eq(CalendarMath.day_bounds_utc(_utc(2026, 3, 9, 23, 59, 59, 999, 180), 180).y, db.x, "23:59:59.999 local belongs previous day")
	t.eq(CalendarMath.day_bounds_utc(_utc(2026, 3, 10, 0, 0, 0, 0, 180) - 1, 180).y, db.x, "1ms before midnight previous day")
	var db0: Dictionary = CalendarMath.day_bounds_utc(now_local_noon, 0)
	t.eq(db0.x, CalendarMath.days_from_civil(2026, 3, 10) * DAY, "offset 0 day start UTC midnight")
	var dbm: Dictionary = CalendarMath.day_bounds_utc(_utc(2026, 3, 10, 12, 0, 0, 0, -300), -300)
	t.eq(dbm.x, _utc(2026, 3, 10, 0, 0, 0, 0, -300), "negative offset day start local midnight")
	t.eq(dbm.x, _utc(2026, 3, 10, 5, 0, 0, 0, 0), "offset -300 day start = 05:00 UTC")
	t.eq(dbm.y, _utc(2026, 3, 11, 5, 0, 0, 0, 0), "offset -300 day end = next 05:00 UTC")

	t.begin("calendar/week and month bounds")
	var wb: Dictionary = CalendarMath.week_bounds_utc(_utc(2026, 3, 11, 12, 0, 0, 0, 180), 180)
	t.eq(wb.x, _utc(2026, 3, 9, 0, 0, 0, 0, 180), "week starts Monday 00:00 local")
	t.eq(wb.x, _utc(2026, 3, 8, 21, 0, 0, 0, 0), "Monday 00:00 local +180 = Sunday 21:00 UTC")
	t.eq(wb.y - wb.x, 7 * DAY, "week length 7 days")
	var sunday_prev_week: int = _utc(2026, 3, 8, 23, 59, 59, 999, 180)
	t.check(sunday_prev_week < wb.x, "Sunday 23:59 belongs previous week")
	t.eq(CalendarMath.week_bounds_utc(_utc(2026, 3, 9, 0, 0, 0, 0, 180), 180).x, wb.x, "Monday 00:00 belongs current week")
	t.eq(CalendarMath.week_bounds_utc(_utc(2026, 3, 16, 0, 0, 0, 0, 180), 180).x, wb.y, "next Monday starts next week")
	var mb: Dictionary = CalendarMath.month_bounds_utc(_utc(2026, 3, 15, 12, 0, 0, 0, 180), 180)
	t.eq(mb.x, _utc(2026, 3, 1, 0, 0, 0, 0, 180), "month start = 1st 00:00 local")
	t.eq(mb.x, _utc(2026, 2, 28, 21, 0, 0, 0, 0), "March 1 local +180 = Feb 28 21:00 UTC")
	t.eq(mb.y, _utc(2026, 4, 1, 0, 0, 0, 0, 180), "month end = next month 1st 00:00 local")
	t.eq((mb.y - mb.x) / DAY, 31, "March has 31 local days")
	var feb_2026: Dictionary = CalendarMath.month_bounds_utc(_utc(2026, 2, 10, 12, 0, 0, 0, 0), 0)
	t.eq((feb_2026.y - feb_2026.x) / DAY, 28, "Feb 2026 has 28 days")
	var feb_2024: Dictionary = CalendarMath.month_bounds_utc(_utc(2024, 2, 10, 12, 0, 0, 0, 0), 0)
	t.eq((feb_2024.y - feb_2024.x) / DAY, 29, "Feb 2024 has 29 days")
	var local_date: Dictionary = CalendarMath.local_date(_utc(2026, 3, 10, 0, 0, 0, 0, 180), 180)
	t.eq([local_date.year, local_date.month, local_date.day, local_date.hour, local_date.minute], [2026, 3, 10, 0, 0], "local_date at local midnight")
	var local_date2: Dictionary = CalendarMath.local_date(_utc(2026, 3, 9, 23, 59, 59, 999, 180), 180)
	t.eq([local_date2.year, local_date2.month, local_date2.day, local_date2.hour, local_date2.minute, local_date2.second, local_date2.millisecond], [2026, 3, 9, 23, 59, 59, 999], "local_date ms precision")


static func run_s01(t) -> void:
	t.begin("S01 day totals, cancelled excluded, buckets/breakdown, R01 stitch")
	var day_start: int = CalendarMath.days_from_civil(2026, 3, 10) * DAY
	var now: int = day_start + 12 * HOUR
	var history: Array = [
		_session("s1", "completed", 25 * MIN, day_start + 12 * HOUR, "pine", "", 1),
		_session("s2", "completed", 50 * MIN, day_start + 11 * HOUR, "oak", "", 2),
		_session("s3", "cancelled", 17 * MIN, day_start + 10 * HOUR, "birch", "", 0),
	]
	var before_json: String = JSON.stringify(history)
	var res: Dictionary = StatisticsQuery.query(history, now, 0, {"period": "day"})
	t.eq(JSON.stringify(history), before_json, "S01 query does not mutate input history")
	t.eq(res.period, "day", "period day")
	t.eq(res.offset_minutes, 0, "offset echoed")
	t.eq(res.range_start_utc_ms, day_start, "range start")
	t.eq(res.range_end_utc_ms, day_start + DAY, "range end")
	t.eq(res.total_success_ms, 4_500_000, "total success 75 min")
	t.eq(res.total_success_minutes, 75.0, "total success minutes 75")
	t.eq(res.successful_sessions, 2, "successful sessions 2")
	t.eq(res.cancelled_sessions, 1, "cancelled sessions 1")
	t.eq(res.plants_earned, 3, "plants earned 3")
	t.eq(res.activity.size(), 24, "day activity 24 hourly buckets")
	t.eq(_sum_bucket_ms(res), 4_500_000, "activity buckets sum = total success")
	t.eq(int(res.activity[12].success_ms), 25 * MIN, "hour 12 bucket 25m")
	t.eq(int(res.activity[11].success_ms), 50 * MIN, "hour 11 bucket 50m")
	t.eq(int(res.activity[10].success_ms), 0, "cancelled 17m not in activity")
	t.eq(int(res.activity[12].successful_sessions), 1, "hour 12 sessions 1")
	t.eq(res.history.size(), 3, "history has 3 entries")
	t.eq(res.history[0].id, "s1", "history newest first (end desc)")
	t.eq(res.history[1].id, "s2", "history second")
	t.eq(res.history[2].id, "s3", "history third cancelled")
	t.eq(res.history[2].status, "cancelled", "cancelled status visible")
	t.eq(int(res.history[2].success_ms), 0, "cancelled success_ms 0")
	t.eq(int(res.history[2].planned_ms), 17 * MIN, "cancelled planned preserved")
	t.eq(res.history[0].category_name, "Без категории", "no category label")
	t.eq(res.categories_breakdown.size(), 1, "one breakdown row (no category)")
	t.eq(res.categories_breakdown[0].category_id, "", "breakdown no-category id")
	t.eq(res.categories_breakdown[0].name, "Без категории", "breakdown no-category name")
	t.eq(int(res.categories_breakdown[0].total_success_ms), 4_500_000, "breakdown sums total")
	t.eq(int(res.categories_breakdown[0].successful_sessions), 2, "breakdown sessions 2")
	t.eq(res.goal.enabled, false, "goal disabled by default")

	# Пустая история.
	var empty: Dictionary = StatisticsQuery.query([], now, 0, {"period": "day"})
	t.eq(empty.total_success_ms, 0, "empty total 0")
	t.eq(empty.successful_sessions, 0, "empty successful 0")
	t.eq(empty.cancelled_sessions, 0, "empty cancelled 0")
	t.eq(empty.plants_earned, 0, "empty plants 0")
	t.eq(empty.history, [], "empty history")
	t.eq(empty.activity.size(), 24, "empty activity 24 buckets")
	t.eq(_sum_bucket_ms(empty), 0, "empty activity sums 0")
	t.eq(empty.categories_breakdown, [], "empty breakdown")
	t.eq(empty.goal.enabled, false, "empty goal disabled")
	t.eq(empty.goal.achieved, false, "empty goal not achieved")

	# Стык с R01 через реальные сессии репозитория/контроллера.
	var path: String = _path(t, "s01_repo")
	var clock := FakeClock.new()
	var repo: ForestRepository = ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	clock.advance(0)
	var first: Dictionary = fc.start_focus("pine", 25 * MIN)
	t.check(first.ok, "S01 start 25m ok")
	clock.advance(25 * MIN)
	fc.reconcile()
	var second: Dictionary = fc.start_focus("oak", 50 * MIN)
	t.check(second.ok, "S01 start 50m ok")
	clock.advance(50 * MIN)
	fc.reconcile()
	var third: Dictionary = fc.start_focus("birch", 17 * MIN)
	t.check(third.ok, "S01 start 17m ok")
	clock.advance(5 * MIN)
	fc.cancel_focus()
	var sc := StatisticsController.new(repo, fc)
	var stats: Dictionary = sc.get_statistics("day", clock.wall_ms, 0)
	t.eq(stats.plants_earned, 3, "S01 repo plants 3 (R01)")
	t.eq(stats.successful_sessions, 2, "S01 repo successful 2")
	t.eq(stats.cancelled_sessions, 1, "S01 repo cancelled 1")
	t.eq(stats.total_success_ms, 4_500_000, "S01 repo total success 75 min")
	t.eq(stats.history.size(), 3, "S01 repo history 3")
	t.eq(fc.get_snapshot().tree_count, 3, "S01 forest has 3 trees")
	t.eq(fc.get_snapshot().reward_remainder_ms, 0, "S01 remainder 0")
	fc.free()
	t.remove_dir_recursive(_dir(t, "s01_repo"))

	# Случайные фикстуры: инвариант сумм бакетов/разбивки.
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var random_history: Array = []
	var base: int = _utc(2026, 1, 1, 0, 0, 0, 0, 0)
	for i in range(40):
		var planned: int = rng.randi_range(5, 90) * MIN
		var end_ms: int = base + rng.randi_range(0, 45) * DAY + rng.randi_range(0, 23) * HOUR + rng.randi_range(0, 59) * MIN
		var is_completed: bool = rng.randf() < 0.7
		random_history.append(_session("r%d" % i, "completed" if is_completed else "cancelled", planned, end_ms, "pine", "" if i % 2 == 0 else "cat:1", 1 if is_completed else 0))
	for period in ["day", "week", "month"]:
		for offset in [0, 180, -300]:
			var q: Dictionary = StatisticsQuery.query(random_history, base + 20 * DAY + 5 * HOUR, offset, {"period": period})
			t.eq(_sum_bucket_ms(q), int(q.total_success_ms), "random invariant buckets sum (%s, offset %d)" % [period, offset])
			t.eq(_sum_breakdown_ms(q), int(q.total_success_ms), "random invariant breakdown sum (%s, offset %d)" % [period, offset])
			var bucket_sessions := 0
			for b in q.activity:
				bucket_sessions += int(b.successful_sessions)
			t.eq(bucket_sessions, int(q.successful_sessions), "random bucket sessions = successful (%s)" % period)
			t.eq(q.range_end_utc_ms - q.range_start_utc_ms, (q.activity.size()) * (HOUR if period == "day" else DAY), "activity buckets cover range (%s)" % period)


static func run_s02(t) -> void:
	t.begin("S02 categories: create/rename/archive, filters, unknown category")
	var path: String = _path(t, "s02_cats")
	var store := SaveStore.new(path)
	var repo: ForestRepository = ForestRepository.new(store)
	repo.load()
	var clock := FakeClock.new()
	clock.wall_ms = _utc(2026, 3, 10, 12, 0, 0, 0, 0)
	var fc := FocusController.new(clock, repo, null)
	var sc := StatisticsController.new(repo, fc)
	var signal_count: Array = [0]
	sc.categories_changed.connect(func(): signal_count[0] = int(signal_count[0]) + 1)

	var created: Dictionary = sc.create_category("  Учёба  ", "#4FA85A")
	t.check(created.ok, "create category ok")
	var cat1: Dictionary = created.category
	t.eq(cat1.id, "cat:1", "category id cat:1")
	t.eq(cat1.name, "Учёба", "category name trimmed")
	t.eq(cat1.color, "#4FA85A", "category color kept")
	t.eq(cat1.archived, false, "category not archived")
	t.eq(int(signal_count[0]), 1, "categories_changed emitted on create")
	var created2: Dictionary = sc.create_category("Спорт", "#8FD16B")
	t.check(created2.ok, "second category ok")
	t.eq(created2.category.id, "cat:2", "category id cat:2 unique")
	t.eq(sc.get_categories().size(), 2, "two active categories")
	# Ошибки валидации не меняют состояние.
	var bad_names: Array = ["", "   ", "a".repeat(41), "bad\nname", 123, null]
	for bad in bad_names:
		var r: Dictionary
		if typeof(bad) == TYPE_STRING:
			r = sc.create_category(bad, "#4FA85A")
		else:
			r = repo.create_category(bad, "#4FA85A")
		t.check(not r.ok, "invalid name rejected (%s)" % str(bad))
		t.eq(r.error, "invalid_category", "invalid_category error for name")
	var bad_colors: Array = ["red", "#12345", "#1234567", "#GGGGGG", "4FA85A", "#4fa85g", 123, null]
	for bad_c in bad_colors:
		var r2: Dictionary
		if typeof(bad_c) == TYPE_STRING:
			r2 = sc.create_category("Новая", bad_c)
		else:
			r2 = repo.create_category("Новая", bad_c)
		t.check(not r2.ok, "invalid color rejected (%s)" % str(bad_c))
		t.eq(r2.error, "invalid_category", "invalid_category error for color")
	var dup: Dictionary = sc.create_category("учёба", "#FFFFFF")
	t.check(not dup.ok, "duplicate name rejected (case-insensitive)")
	t.eq(dup.error, "category_exists", "duplicate category error")
	t.eq(sc.get_categories().size(), 2, "failed creates do not change categories")
	t.eq(int(signal_count[0]), 2, "no signal for failed create")

	# Сессии: без категории и с категорией.
	clock.wall_ms = _utc(2026, 3, 10, 9, 0, 0, 0, 0)
	t.check(fc.start_focus("pine", 25 * MIN, "").ok, "start no-category session")
	clock.advance(25 * MIN)
	fc.reconcile()
	clock.wall_ms = _utc(2026, 3, 10, 10, 0, 0, 0, 0)
	t.check(fc.start_focus("oak", 50 * MIN, "cat:1").ok, "start cat:1 session")
	clock.advance(50 * MIN)
	fc.reconcile()
	var now: int = clock.wall_ms
	var all_before: Dictionary = sc.get_statistics("day", now, 0, {"goal_minutes": 0})
	t.eq(all_before.total_success_ms, 4_500_000, "S02 total 75m before archive")
	t.eq(all_before.categories_breakdown.size(), 2, "two breakdown groups")
	var study_name_ok := false
	for row in all_before.categories_breakdown:
		if row.category_id == "cat:1":
			study_name_ok = row.name == "Учёба" and int(row.total_success_ms) == 50 * MIN
	t.check(study_name_ok, "breakdown shows category name and 50m")
	t.eq(all_before.history[0].category_name, "Учёба", "history shows category name")
	t.eq(all_before.history[1].category_name, "Без категории", "no-category label")
	# Фильтры.
	var by_cat: Dictionary = sc.get_statistics("day", now, 0, {"category_id": "cat:1"})
	t.eq(by_cat.total_success_ms, 50 * MIN, "filter cat:1 total 50m")
	t.eq(by_cat.history.size(), 1, "filter cat:1 one history entry")
	var by_none: Dictionary = sc.get_statistics("day", now, 0, {"category_id": "__none__"})
	t.eq(by_none.total_success_ms, 25 * MIN, "filter __none__ total 25m")
	t.eq(by_none.history.size(), 1, "filter __none__ one history entry")
	t.eq(by_none.history[0].category_name, "Без категории", "filter none label")
	var all_after: Dictionary = sc.get_statistics("day", now, 0, {"goal_minutes": 0})
	t.eq(all_after.total_success_ms, all_before.total_success_ms, "filters do not change overall metrics")
	t.eq(all_after.successful_sessions, all_before.successful_sessions, "filters do not change overall sessions")

	# Переименование и архивирование.
	var renamed: Dictionary = sc.rename_category("cat:1", "Работа", "#112233")
	t.check(renamed.ok, "rename category ok")
	t.eq(renamed.category.name, "Работа", "renamed name")
	t.eq(renamed.category.color, "#112233", "renamed color")
	t.eq(int(signal_count[0]), 3, "categories_changed on rename")
	# selected_category_id: активная категория принимается, неизвестная/архивная — нет.
	t.check(fc.update_settings({"selected_category_id": "cat:1"}).ok, "select active category ok")
	t.eq(fc.get_settings().selected_category_id, "cat:1", "selected category saved")
	var bad_sel: Dictionary = fc.update_settings({"selected_category_id": "ghost"})
	t.check(not bad_sel.ok, "unknown selected category rejected")
	t.eq(bad_sel.error, "invalid_category", "invalid_category error code")
	var bad_sel2: Dictionary = fc.update_settings({"selected_category_id": 42})
	t.eq(bad_sel2.error, "invalid_category", "non-string selected category rejected")
	var archived: Dictionary = sc.archive_category("cat:1")
	t.check(archived.ok, "archive category ok")
	t.eq(archived.category.archived, true, "category archived")
	t.eq(fc.get_settings().selected_category_id, "", "archiving selected category resets setting")
	t.eq(int(signal_count[0]), 4, "categories_changed on archive")
	t.eq(sc.get_categories(false).size(), 1, "archived hidden from default list")
	t.eq(sc.get_categories(true).size(), 2, "include_archived returns archived")
	t.eq(fc.get_categories().size(), 2, "repository categories still stored")
	var arch_again: Dictionary = sc.archive_category("cat:1")
	t.check(arch_again.ok, "archive idempotent ok")
	t.eq(sc.archive_category("nope").error, "category_not_found", "archive unknown error")
	var sel_archived: Dictionary = fc.update_settings({"selected_category_id": "cat:1"})
	t.check(not sel_archived.ok, "archived category cannot be selected")
	t.eq(sel_archived.error, "invalid_category", "archived select invalid_category")
	var empty_sel: Dictionary = fc.update_settings({"selected_category_id": ""})
	t.check(empty_sel.ok, "empty selected category allowed")
	# Старые сессии сохраняют имя архивной категории и фильтр по id.
	var archived_stats: Dictionary = sc.get_statistics("day", now, 0, {"category_id": "cat:1"})
	t.eq(archived_stats.total_success_ms, 50 * MIN, "archived category sessions still filterable")
	t.eq(archived_stats.history.size(), 1, "archived category history entry")
	t.eq(archived_stats.history[0].category_name, "Работа", "archived category name preserved in history")
	t.eq(archived_stats.categories_breakdown[0].name, "Работа", "archived category name in breakdown")
	# S02(d): неизвестный category_id отображается как «Без категории».
	var repo_un: ForestRepository = repo
	t.check(repo_un.begin_session({
		"id": "unknown_cat_sess", "planned_ms": 10 * MIN, "start_utc_ms": now - 20 * MIN,
		"deadline_utc_ms": now - 10 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "birch", "category_id": "ghost-cat", "status": "focusing",
		"monotonic_anchor_ms": 0, "boot_id": "boot", "reward_policy_version": "R01@1",
	}).ok, "begin session with unknown category")
	var done_unknown: Dictionary = repo_un.commit_completed("unknown_cat_sess", now)
	t.check(done_unknown.ok, "complete session with unknown category")
	var stats_unknown: Dictionary = sc.get_statistics("day", now, 0, {})
	var found_unknown: Dictionary = {}
	for h in stats_unknown.history:
		if h.id == "unknown_cat_sess":
			found_unknown = h
	t.eq(found_unknown.get("category_name", ""), "Без категории", "unknown category shows Bez kategorii")
	t.eq(found_unknown.get("category_id", ""), "ghost-cat", "raw category id preserved")
	var none_after: Dictionary = sc.get_statistics("day", now, 0, {"category_id": "__none__"})
	var none_ids := {}
	for h in none_after.history:
		none_ids[h.id] = true
	t.check(none_ids.has("unknown_cat_sess"), "__none__ includes unknown category")
	# Неизвестный id не ломает разбивку/суммы.
	t.eq(_sum_breakdown_ms(stats_unknown), int(stats_unknown.total_success_ms), "breakdown sums total with unknown category")
	t.eq(sc.get_history({"category_id": "cat:1", "period": "day"}).size(), 1, "get_history filter by category")
	t.eq(sc.get_history({"category_id": "__none__", "period": "day"}).size(), 2, "get_history filter none")
	t.eq(sc.get_history({"status": "cancelled", "period": "day"}).size(), 0, "get_history status filter")
	fc.free()
	t.remove_dir_recursive(_dir(t, "s02_cats"))


static func run_s03(t) -> void:
	t.begin("S03 boundaries day/week/month offsets, attribution by end_utc")
	var off: int = 180
	# Локальные сутки 2026-03-10 (UTC+3): [2026-03-09 21:00 UTC, 2026-03-10 21:00 UTC).
	var d_start: int = _utc(2026, 3, 10, 0, 0, 0, 0, off)
	var now: int = _utc(2026, 3, 10, 12, 0, 0, 0, off)
	var s_prev: Dictionary = _session("prev23_59_59_999", "completed", 10 * MIN, _utc(2026, 3, 9, 23, 59, 59, 999, off), "pine", "", 0)
	var s_new_midnight: Dictionary = _session("midnight", "completed", 20 * MIN, _utc(2026, 3, 10, 0, 0, 0, 0, off), "pine", "", 0)
	var s_last_ms: Dictionary = _session("today23_59_59_999", "completed", 30 * MIN, _utc(2026, 3, 10, 23, 59, 59, 999, off), "pine", "", 0)
	var s_next_day: Dictionary = _session("next_midnight", "completed", 40 * MIN, _utc(2026, 3, 11, 0, 0, 0, 0, off), "pine", "", 0)
	var s_cancel_boundary: Dictionary = _session("cancel_at_midnight", "cancelled", 15 * MIN, _utc(2026, 3, 10, 0, 0, 0, 0, off), "oak", "", 0)
	# Сессия, начатая до локальной полуночи и завершённая после.
	var s_cross: Dictionary = _session("crossing_midnight", "completed", 40 * MIN, _utc(2026, 3, 10, 0, 10, 0, 0, off), "birch", "", 0, _utc(2026, 3, 9, 23, 30, 0, 0, off))
	var hist: Array = [s_prev, s_new_midnight, s_last_ms, s_next_day, s_cancel_boundary, s_cross]
	var day_res: Dictionary = StatisticsQuery.query(hist, now, off, {"period": "day"})
	t.eq(day_res.range_start_utc_ms, _utc(2026, 3, 9, 21, 0, 0, 0, 0), "offset+180 day start = 21:00 UTC prev day")
	t.eq(day_res.range_end_utc_ms, _utc(2026, 3, 10, 21, 0, 0, 0, 0), "offset+180 day end = 21:00 UTC")
	t.eq(day_res.range_start_utc_ms, d_start, "day start matches local midnight")
	# В локальные сутки 10 марта попадают: midnight(20m), crossing(40m), last_ms(30m) = 90m; 00:00 11-го — уже следующие.
	t.eq(day_res.total_success_ms, 90 * MIN, "S03 day total 90m (midnight + crossing + 23:59:59.999)")
	t.eq(day_res.successful_sessions, 3, "S03 day completed count 3")
	t.eq(day_res.cancelled_sessions, 1, "S03 cancelled at midnight in day")
	t.eq(day_res.history.size(), 4, "S03 history includes 3 completed + 1 cancelled")
	var ids := {}
	for h in day_res.history:
		ids[h.id] = true
	t.check(ids.has("midnight"), "local 00:00 belongs new day")
	t.check(ids.has("today23_59_59_999"), "local 23:59:59.999 belongs current day")
	t.check(ids.has("crossing_midnight"), "session crossing midnight attributed by end_utc to end day")
	t.check(ids.has("cancel_at_midnight"), "cancelled at boundary in history")
	t.check(not ids.has("prev23_59_59_999"), "23:59:59.999 previous local day excluded")
	t.check(not ids.has("next_midnight"), "next local midnight excluded")
	t.eq(_sum_bucket_ms(day_res), 90 * MIN, "S03 activity sum equals total, cancelled excluded")
	var prev_day_res: Dictionary = StatisticsQuery.query(hist, _utc(2026, 3, 9, 12, 0, 0, 0, off), off, {"period": "day"})
	t.eq(prev_day_res.total_success_ms, 10 * MIN, "previous local day has 10m (23:59:59.999)")
	t.check(prev_day_res.history[0].id == "prev23_59_59_999", "previous day only prev session")
	t.eq(prev_day_res.cancelled_sessions, 0, "cancelled at new day boundary not in previous day")
	# UTC 21:00 = local midnight next day; 20:59:59.999 UTC = local 23:59:59.999 current.
	t.eq(CalendarMath.local_date(_utc(2026, 3, 10, 21, 0, 0, 0, 0), off).day, 11, "21:00 UTC = 00:00 next local day")
	t.eq(CalendarMath.local_date(_utc(2026, 3, 10, 20, 59, 59, 999, 0), off).day, 10, "20:59:59.999 UTC = 23:59:59.999 local same day")

	# Неделя: 2026-03-09 (Пн) .. 2026-03-15 (Вс).
	var week_now: int = _utc(2026, 3, 11, 12, 0, 0, 0, off)
	var week_res: Dictionary = StatisticsQuery.query(hist, week_now, off, {"period": "week"})
	t.eq(week_res.range_start_utc_ms, _utc(2026, 3, 9, 0, 0, 0, 0, off), "week starts local Monday 00:00")
	t.eq(week_res.activity.size(), 7, "week has 7 day buckets")
	t.eq(_sum_bucket_ms(week_res), int(week_res.total_success_ms), "week activity sum invariant")
	# Воскресенье 2026-03-08 23:59:59.999 лок. — прошлая неделя; понедельник 00:00 — текущая.
	var s_sun: Dictionary = _session("sun_prev_week", "completed", 5 * MIN, _utc(2026, 3, 8, 23, 59, 59, 999, off), "pine", "", 0)
	var s_mon: Dictionary = _session("mon_week_start", "completed", 6 * MIN, _utc(2026, 3, 9, 0, 0, 0, 0, off), "pine", "", 0)
	var hist_w: Array = [s_sun, s_mon]
	var week_w: Dictionary = StatisticsQuery.query(hist_w, week_now, off, {"period": "week"})
	t.eq(week_w.history.size(), 1, "week contains Monday only, not previous Sunday")
	t.eq(week_w.history[0].id, "mon_week_start", "Monday 00:00 in current week")
	t.eq(int(week_w.activity[0].success_ms), 6 * MIN, "Monday bucket has 6m")
	var prev_week: Dictionary = StatisticsQuery.query(hist_w, _utc(2026, 3, 4, 12, 0, 0, 0, off), off, {"period": "week"})
	t.eq(prev_week.history[0].id, "sun_prev_week", "Sunday 23:59 belongs previous week")

	# Месяц: март 2026 (31 день) и февраль 2024 (29 дней).
	var march_now: int = _utc(2026, 3, 15, 12, 0, 0, 0, off)
	var s_feb_last: Dictionary = _session("feb28_2359", "completed", 7 * MIN, _utc(2026, 2, 28, 23, 59, 59, 999, off), "pine", "", 0)
	var s_mar1: Dictionary = _session("mar1_0000", "completed", 8 * MIN, _utc(2026, 3, 1, 0, 0, 0, 0, off), "pine", "", 0)
	var s_mar31: Dictionary = _session("mar31_2359", "completed", 9 * MIN, _utc(2026, 3, 31, 23, 59, 59, 999, off), "pine", "", 0)
	var s_apr1: Dictionary = _session("apr1_0000", "completed", 11 * MIN, _utc(2026, 4, 1, 0, 0, 0, 0, off), "pine", "", 0)
	var hist_m: Array = [s_feb_last, s_mar1, s_mar31, s_apr1]
	var march: Dictionary = StatisticsQuery.query(hist_m, march_now, off, {"period": "month"})
	t.eq(march.range_start_utc_ms, _utc(2026, 3, 1, 0, 0, 0, 0, off), "month start 1st local 00:00")
	t.eq(march.range_end_utc_ms, _utc(2026, 4, 1, 0, 0, 0, 0, off), "month end next 1st local 00:00")
	t.eq(march.activity.size(), 31, "March has 31 buckets")
	t.eq(march.history.size(), 2, "March contains Mar1 and Mar31 only")
	t.eq(march.total_success_ms, 17 * MIN, "March total 8m+9m")
	t.eq(_sum_bucket_ms(march), 17 * MIN, "March buckets sum invariant")
	t.eq(int(march.activity[0].success_ms), 8 * MIN, "Mar1 in bucket 0")
	t.eq(int(march.activity[30].success_ms), 9 * MIN, "Mar31 in bucket 30")
	var feb24: Dictionary = StatisticsQuery.query([], _utc(2024, 2, 10, 12, 0, 0, 0, 0), 0, {"period": "month"})
	t.eq(feb24.activity.size(), 29, "Feb 2024 month activity 29 days")

	# Смена offset на -300: та же история пересчитывается консистентно.
	var s_inside_a: Dictionary = _session("inside_a", "completed", 12 * MIN, _utc(2026, 3, 10, 12, 0, 0, 0, 0), "pine", "", 0)
	var s_inside_b: Dictionary = _session("inside_b", "completed", 13 * MIN, _utc(2026, 3, 10, 16, 0, 0, 0, 0), "pine", "", 0)
	var hist_off: Array = [s_inside_a, s_inside_b]
	var q_plus: Dictionary = StatisticsQuery.query(hist_off, _utc(2026, 3, 10, 12, 0, 0, 0, 0), 180, {"period": "day"})
	var q_minus: Dictionary = StatisticsQuery.query(hist_off, _utc(2026, 3, 10, 12, 0, 0, 0, 0), -300, {"period": "day"})
	t.eq(q_plus.total_success_ms, 25 * MIN, "offset+180 day includes both sessions")
	t.eq(q_minus.total_success_ms, 25 * MIN, "offset-300 day includes both sessions (consistent recount)")
	t.eq(q_plus.range_start_utc_ms, _utc(2026, 3, 9, 21, 0, 0, 0, 0), "+180 day start UTC")
	t.eq(q_minus.range_start_utc_ms, _utc(2026, 3, 10, 5, 0, 0, 0, 0), "-300 day start UTC")
	# Граница при offset -300: 04:59:59.999 UTC — прошлые сутки, 05:00 UTC — новые.
	var s_before_minus: Dictionary = _session("minus_before", "completed", 4 * MIN, _utc(2026, 3, 10, 4, 59, 59, 999, 0), "pine", "", 0)
	var s_at_minus: Dictionary = _session("minus_at", "completed", 5 * MIN, _utc(2026, 3, 10, 5, 0, 0, 0, 0), "pine", "", 0)
	var minus_day: Dictionary = StatisticsQuery.query([s_before_minus, s_at_minus], _utc(2026, 3, 10, 12, 0, 0, 0, 0), -300, {"period": "day"})
	t.eq(minus_day.history.size(), 1, "offset -300 boundary keeps one session")
	t.eq(minus_day.history[0].id, "minus_at", "05:00 UTC belongs new local day at -300")
	# Пустой период — нули.
	var no_sessions: Dictionary = StatisticsQuery.query([s_mar1], _utc(2026, 5, 1, 12, 0, 0, 0, off), off, {"period": "day"})
	t.eq(no_sessions.total_success_ms, 0, "empty period total 0")
	t.eq(no_sessions.history.size(), 0, "empty period no history")
	t.eq(no_sessions.cancelled_sessions, 0, "empty period no cancelled")


static func run_s04(t) -> void:
	t.begin("S04 daily goal progress, validation, no penalties")
	var path: String = _path(t, "s04_goal")
	var store := SaveStore.new(path)
	var repo: ForestRepository = ForestRepository.new(store)
	repo.load()
	var clock := FakeClock.new()
	clock.wall_ms = _utc(2026, 3, 10, 18, 0, 0, 0, 180)
	var fc := FocusController.new(clock, repo, null)
	var sc := StatisticsController.new(repo, fc)
	var now: int = clock.wall_ms
	var stats_disabled: Dictionary = sc.get_statistics("day", now, 180)
	t.eq(stats_disabled.goal.enabled, false, "goal disabled by default")
	t.eq(stats_disabled.goal.target_ms, 0, "disabled target 0")
	t.eq(stats_disabled.goal.progress, 0.0, "disabled progress 0")
	t.eq(stats_disabled.goal.achieved, false, "disabled achieved false")
	t.eq(sc.set_daily_goal(30).ok, true, "set goal 30 ok")
	t.eq(fc.get_settings().daily_goal_minutes, 30, "goal saved in settings")
	t.eq(sc.set_daily_goal(30).get("goal_minutes", -1), 30, "set_daily_goal returns goal_minutes")
	# 25 минут успеха сегодня.
	t.check(fc.start_focus("pine", 25 * MIN).ok, "start 25m goal session")
	clock.advance(25 * MIN)
	fc.reconcile()
	var tree_count_25: int = fc.get_snapshot().tree_count
	var remainder_25: int = fc.get_snapshot().reward_remainder_ms
	var history_25: Array = sc.get_history({"period": "day", "now_utc_ms": clock.wall_ms, "offset_minutes": 180})
	var stats_25: Dictionary = sc.get_statistics("day", clock.wall_ms, 180)
	t.eq(stats_25.goal.enabled, true, "goal enabled")
	t.eq(stats_25.goal.target_ms, 30 * MIN, "goal target 1_800_000")
	t.check(absf(float(stats_25.goal.progress) - 25.0 / 30.0) < 0.0001, "goal progress 25/30")
	t.eq(stats_25.goal.achieved, false, "goal not achieved at 25/30")
	t.eq(int(stats_25.goal.today_success_ms), 25 * MIN, "goal today success 25m")
	# +10 минут -> 35/30.
	t.check(fc.start_focus("pine", 10 * MIN).ok, "start 10m goal session")
	clock.advance(10 * MIN)
	fc.reconcile()
	var stats_35: Dictionary = sc.get_statistics("day", clock.wall_ms, 180)
	t.check(absf(float(stats_35.goal.progress) - 35.0 / 30.0) < 0.0001, "goal progress 35/30")
	t.eq(stats_35.goal.achieved, true, "goal achieved at 35/30")
	t.eq(stats_35.total_success_ms, 35 * MIN, "metrics total 35m")
	t.eq(stats_35.successful_sessions, 2, "metrics sessions 2")
	# Выключение цели не меняет метрики/историю/лес/награды.
	var trees_before: int = fc.get_snapshot().tree_count
	var remainder_before: int = fc.get_snapshot().reward_remainder_ms
	var forest_before: Dictionary = fc.get_snapshot().forest.duplicate(true)
	t.check(sc.set_daily_goal(0).ok, "disable goal 0 valid")
	t.eq(fc.get_settings().daily_goal_minutes, 0, "goal disabled in settings")
	var stats_off: Dictionary = sc.get_statistics("day", clock.wall_ms, 180)
	t.eq(stats_off.goal.enabled, false, "goal disabled in stats")
	t.eq(stats_off.goal.achieved, false, "disabled goal not achieved")
	t.eq(stats_off.total_success_ms, 35 * MIN, "metrics same after disabling goal")
	t.eq(stats_off.successful_sessions, 2, "sessions same after disabling goal")
	t.eq(sc.get_history({"period": "day", "now_utc_ms": clock.wall_ms, "offset_minutes": 180}).size(), 2, "history same after disabling goal")
	t.eq(fc.get_snapshot().forest, forest_before, "forest unchanged by goal")
	t.eq(fc.get_snapshot().tree_count, trees_before, "trees unchanged by goal")
	t.eq(fc.get_snapshot().reward_remainder_ms, remainder_before, "remainder unchanged by goal")
	t.check(trees_before == tree_count_25 + 0 or trees_before >= 1, "trees consistent")
	# Невалидные значения.
	for bad in [-1, 1441, 1.5, "abc", null, NAN]:
		var r: Dictionary = sc.set_daily_goal(bad)
		t.check(not r.ok, "invalid goal rejected: %s" % str(bad))
		t.eq(r.error, "invalid_goal", "invalid_goal error for %s" % str(bad))
	var bad_fc: Dictionary = fc.update_settings({"daily_goal_minutes": -5})
	t.eq(bad_fc.error, "invalid_goal", "FocusController invalid_goal code")
	t.eq(fc.get_settings().daily_goal_minutes, 0, "settings unchanged after invalid goals")
	t.eq(fc.get_snapshot().forest, forest_before, "forest unchanged after invalid goals")
	# Валидные границы 1 и 1440.
	t.check(sc.set_daily_goal(1).ok, "goal 1 valid")
	t.check(sc.set_daily_goal(1440).ok, "goal 1440 valid")
	t.check(sc.set_daily_goal(0).ok, "goal 0 valid off")
	# Цель всегда за сегодня и не зависит от периода/категории/статуса.
	t.check(sc.set_daily_goal(30).ok, "goal 30 again")
	var week_goal: Dictionary = sc.get_statistics("week", clock.wall_ms, 180, {"category_id": "__none__", "status": "completed"})
	t.eq(week_goal.goal.enabled, true, "goal independent of filters")
	t.eq(int(week_goal.goal.today_success_ms), 35 * MIN, "goal uses today all categories")
	t.eq(week_goal.goal.achieved, true, "goal achieved independent of category filter")
	# Цель за вчерашние сессии не попадает в сегодняшнюю цель.
	var yesterday_end: int = _utc(2026, 3, 9, 12, 0, 0, 0, 180)
	var hist_y: Array = [_session("yest", "completed", 60 * MIN, yesterday_end, "pine", "", 0)]
	var goal_y: Dictionary = StatisticsQuery.query(hist_y, clock.wall_ms, 180, {"goal_minutes": 30})
	t.eq(int(goal_y.goal.today_success_ms), 0, "yesterday session not counted in today's goal")
	t.eq(goal_y.goal.achieved, false, "goal not achieved by yesterday session")
	fc.free()
	t.remove_dir_recursive(_dir(t, "s04_goal"))


static func run_controller_and_failures(t) -> void:
	t.begin("statistics/controller no cache, write failure rollback, signals")
	var path: String = _path(t, "stats_ctrl")
	var store := FailingStore.new(path)
	var repo: ForestRepository = ForestRepository.new(store)
	repo.load()
	var clock := FakeClock.new()
	clock.wall_ms = _utc(2026, 3, 10, 12, 0, 0, 0, 0)
	var fc := FocusController.new(clock, repo, null)
	var sc := StatisticsController.new(repo, fc)
	var cat_signal := [0]
	sc.categories_changed.connect(func(): cat_signal[0] = int(cat_signal[0]) + 1)
	# Успешная сессия 25 мин.
	t.check(fc.start_focus("pine", 25 * MIN, "").ok, "start session for controller")
	clock.advance(25 * MIN)
	fc.reconcile()
	var now: int = clock.wall_ms
	var stats1: Dictionary = sc.get_statistics("day", now, 0)
	t.eq(stats1.total_success_ms, 25 * MIN, "controller stats 25m")
	# Вторая сессия появляется без кэша.
	t.check(fc.start_focus("oak", 25 * MIN, "").ok, "start second session")
	clock.advance(25 * MIN)
	fc.reconcile()
	var stats2: Dictionary = sc.get_statistics("day", clock.wall_ms, 0)
	t.eq(stats2.total_success_ms, 50 * MIN, "controller stats updates without cache")
	t.eq(stats2.successful_sessions, 2, "controller stats sessions 2")
	# Сбой записи: категория/цель/архивация не меняют память/диск.
	var before_state: Dictionary = repo.get_state()
	store.fail = true
	var fail_create: Dictionary = sc.create_category("Фейл", "#112233")
	t.check(not fail_create.ok, "create_category fails on write error")
	t.eq(fail_create.error, "persist_failed", "persist_failed code")
	t.eq(repo.get_categories(), before_state.categories, "categories unchanged after failed create")
	t.eq(int(cat_signal[0]), 0, "no categories_changed on failed create")
	var fail_goal: Dictionary = sc.set_daily_goal(45)
	t.check(not fail_goal.ok, "set_daily_goal fails on write error")
	t.eq(fail_goal.error, "persist_failed", "goal persist_failed code")
	t.eq(fc.get_settings().daily_goal_minutes, 0, "goal unchanged in memory after failed save")
	store.fail = false
	# Успешное создание/архивация + сигнал.
	var ok_cat: Dictionary = sc.create_category("Учёба", "#4FA85A")
	t.check(ok_cat.ok, "create category after recovery")
	t.eq(int(cat_signal[0]), 1, "categories_changed emitted")
	store.fail = true
	var fail_archive: Dictionary = sc.archive_category("cat:1")
	t.check(not fail_archive.ok, "archive fails on write error")
	t.eq(fail_archive.error, "persist_failed", "archive persist_failed")
	t.eq(sc.get_categories(true)[0].archived, false, "category not archived after failed save")
	store.fail = false
	t.check(sc.archive_category("cat:1").ok, "archive succeeds after recovery")
	t.eq(int(cat_signal[0]), 2, "categories_changed on archive")
	# Перезагрузка сохраняет категории/цель/историю.
	t.check(sc.set_daily_goal(30).ok, "goal saved 30")
	var reloaded: ForestRepository = ForestRepository.new(SaveStore.new(path))
	reloaded.load()
	t.eq(reloaded.get_categories().size(), 1, "category persisted")
	t.eq(bool(reloaded.get_categories()[0].archived), true, "archived persisted")
	t.eq(int(reloaded.get_settings().daily_goal_minutes), 30, "goal persisted")
	var sc2 := StatisticsController.new(reloaded, null)
	var stats_r: Dictionary = sc2.get_statistics("day", clock.wall_ms, 0)
	t.eq(stats_r.successful_sessions, 2, "history persisted")
	t.eq(stats_r.goal.enabled, true, "goal from settings in controller")
	t.eq(stats_r.goal.target_ms, 30 * MIN, "goal target from settings")
	t.eq(stats_r.goal_minutes, 30, "goal_minutes included in result")
	# get_history wrapper: сортировка новыми первыми, фильтр по статусу/периоду.
	var hist_day: Array = sc2.get_history({"period": "day", "now_utc_ms": clock.wall_ms, "offset_minutes": 0})
	t.eq(hist_day.size(), 2, "get_history day has 2")
	t.check(int(hist_day[0].end_utc_ms) >= int(hist_day[1].end_utc_ms), "get_history newest first")
	t.eq(sc2.get_history({"period": "day", "now_utc_ms": clock.wall_ms, "status": "cancelled"}).size(), 0, "no cancelled sessions")
	fc.free()
	t.remove_dir_recursive(_dir(t, "stats_ctrl"))
