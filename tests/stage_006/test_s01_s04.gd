extends RefCounted
## Приёмочные тесты этапа 006 (S01-S04): статистика день/неделя/месяц, отмены, категории/архив, цель.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const StatisticsController = preload("res://src/controllers/statistics_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")

const DAY := 86_400_000
const HOUR := 3_600_000
const MIN := 60_000


class FailingStore extends SaveStore:
	var fail: bool = false

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


func run(t) -> void:
	_calendar(t)
	_s01(t)
	_s02(t)
	_s03(t)
	_s04(t)


func _path(t, case_id: String) -> String:
	return t.store_dir(case_id).path_join("state.json")


## Независимый от CalendarMath расчёт UTC ms из локального времени с заданным смещением.
func _local_utc(y: int, mo: int, d: int, h: int, mi: int, s: int, ms: int, offset_min: int) -> int:
	var utc_sec: int = int(Time.get_unix_time_from_datetime_dict({"year": y, "month": mo, "day": d, "hour": h, "minute": mi, "second": s}))
	return utc_sec * 1000 + ms - offset_min * MIN


func _session(id: String, status: String, planned_ms: int, end_utc_ms: int, species: String = "pine", category_id: String = "", reward_count: int = 0, start_utc_ms: int = -1) -> Dictionary:
	var start_ms: int = start_utc_ms if start_utc_ms >= 0 else end_utc_ms - planned_ms
	var reward_ids: Array = []
	for i in range(reward_count):
		reward_ids.append("tree:%s:%d" % [id, i])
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
		"reward_ids": reward_ids,
		"reward_count": reward_count if status == "completed" else 0,
		"reward_policy_version": "R01@1",
		"monotonic_anchor_ms": 0,
		"boot_id": "boot",
		"cancel_reason": "user" if status == "cancelled" else "",
		"successful_ms": planned_ms if status == "completed" else 0,
	}


func _sum_buckets(q: Dictionary) -> int:
	var total := 0
	for b in q.activity:
		total += int(b.success_ms)
	return total


func _sum_breakdown(q: Dictionary) -> int:
	var total := 0
	for b in q.categories_breakdown:
		total += int(b.total_success_ms)
	return total


func _ids(q: Dictionary) -> Array:
	var out: Array = []
	for h in q.history:
		out.append(str(h.id))
	return out


func _calendar(t) -> void:
	t.begin("S00-calendar", "CalendarMath: civil-даты, високосный февраль, границы месяца/недели")
	t.eq(CalendarMath.days_from_civil(1970, 1, 1), 0, "epoch day 0")
	t.eq(CalendarMath.days_from_civil(2026, 6, 15) - CalendarMath.days_from_civil(2026, 6, 1), 14, "June 1 -> June 15 = 14 days")
	t.eq(int(CalendarMath.civil_from_days(CalendarMath.days_from_civil(2026, 6, 15)).weekday_iso), 1, "2026-06-15 is Monday (ISO 1)")
	var c := CalendarMath.civil_from_days(CalendarMath.days_from_civil(2028, 2, 29))
	t.eq([int(c.year), int(c.month), int(c.day)], [2028, 2, 29], "leap day 2028-02-29 roundtrip")
	t.eq(CalendarMath.days_in_month(2028, 2), 29, "Feb 2028 has 29 days")
	t.eq(CalendarMath.days_in_month(2026, 2), 28, "Feb 2026 has 28 days")
	t.eq(CalendarMath.days_in_month(2026, 4), 30, "Apr 2026 has 30 days")
	t.eq(CalendarMath.days_in_month(2026, 12), 31, "Dec 2026 has 31 days")
	# Неделя начинается в Пн 00:00 локально (offset +180).
	var now_w: int = _local_utc(2026, 6, 18, 12, 0, 0, 0, 180)
	var wb: Dictionary = CalendarMath.week_bounds_utc(now_w, 180)
	t.eq(int(wb.start), _local_utc(2026, 6, 15, 0, 0, 0, 0, 180), "week start = Monday 00:00 local")
	t.eq(int(wb.end) - int(wb.start), 7 * DAY, "week length 7 days")
	var mb: Dictionary = CalendarMath.month_bounds_utc(_local_utc(2028, 2, 15, 12, 0, 0, 0, 180), 180)
	t.eq(int(mb.start), _local_utc(2028, 2, 1, 0, 0, 0, 0, 180), "Feb 2028 month start")
	t.eq(int(mb.end), _local_utc(2028, 3, 1, 0, 0, 0, 0, 180), "Feb 2028 month end = Mar 1")
	t.eq(int(mb.end) - int(mb.start), 29 * DAY, "Feb 2028 month = 29 days")
	t.end()


func _s01(t) -> void:
	t.begin("S01", "Успех 25+50 и отмена 17: 75 мин, 2 успеха, отмена отдельно, 3 растения (R01)")
	var day_noон: int = _local_utc(2026, 6, 15, 12, 0, 0, 0, 0)
	var history := [
		_session("s_cancel", "cancelled", 17 * MIN, day_noон + 2 * HOUR, "pine", "", 0),
		_session("s_25", "completed", 25 * MIN, day_noон, "pine", "", 1),
		_session("s_50", "completed", 50 * MIN, day_noон - HOUR, "oak", "", 2),
	]
	var history_before: String = JSON.stringify(history)
	var q: Dictionary = StatisticsQuery.query(history, day_noон + 6 * HOUR, 0, {"period": "day"})
	t.eq(int(q.total_success_ms), 4_500_000, "S01 total_success_ms = 4_500_000")
	t.ok(absf(float(q.total_success_minutes) - 75.0) < 0.0001, "S01 total_success_minutes = 75")
	t.eq(int(q.successful_sessions), 2, "S01 successful_sessions = 2")
	t.eq(int(q.cancelled_sessions), 1, "S01 cancelled_sessions = 1")
	t.eq(int(q.plants_earned), 3, "S01 plants_earned = 3")
	t.eq(_sum_buckets(q), 4_500_000, "S01 activity buckets sum = total_success_ms")
	for b in q.activity:
		if str(b.label) == "12:00":
			t.eq(int(b.success_ms), 1_500_000, "S01 12:00 bucket = 25m")
		if str(b.label) == "11:00":
			t.eq(int(b.success_ms), 3_000_000, "S01 11:00 bucket = 50m")
	t.eq(_sum_breakdown(q), 4_500_000, "S01 category breakdown sums to total")
	var hist: Array = q.history
	t.eq(hist.size(), 3, "S01 history has 3 entries (2 completed + 1 cancelled)")
	t.eq(_ids(q), ["s_cancel", "s_25", "s_50"], "S01 history sorted newest first")
	var cancelled_entry: Dictionary = q.history[0]
	t.eq(str(cancelled_entry.status), "cancelled", "S01 cancelled marked in history")
	t.eq(int(cancelled_entry.success_ms), 0, "S01 cancelled success_ms = 0")
	t.eq(int(cancelled_entry.planned_ms), 17 * MIN, "S01 cancelled planned_ms kept as fact")
	t.eq(int(q.history[1].success_ms), 25 * MIN, "S01 completed 25m success_ms")
	t.eq(int(q.history[2].success_ms), 50 * MIN, "S01 completed 50m success_ms")
	t.eq(JSON.stringify(history), history_before, "S01 query does not mutate input history")
	# Стык с R01 через реальный FocusController/StatisticsController.
	var path: String = _path(t, "S01_controller")
	var clock = TestClock.new()
	clock.wall_ms = _local_utc(2026, 6, 15, 9, 0, 0, 0, 0)
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	c.start_focus("pine", 25 * MIN)
	clock.advance(25 * MIN)
	c.reconcile()
	c.start_focus("oak", 50 * MIN)
	clock.advance(50 * MIN)
	c.reconcile()
	c.start_focus("pine", 25 * MIN)
	clock.advance(17 * MIN)
	c.cancel_focus()
	var stats := StatisticsController.new(c.repository, c)
	var qc: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.eq(int(qc.total_success_ms), 4_500_000, "S01 controller total_success_ms = 75m")
	t.eq(int(qc.successful_sessions), 2, "S01 controller successful_sessions = 2")
	t.eq(int(qc.cancelled_sessions), 1, "S01 controller cancelled_sessions = 1")
	t.eq(int(qc.plants_earned), 3, "S01 controller plants_earned = 3")
	t.eq(qc.history.size(), 3, "S01 controller history 3 entries")
	t.eq(_sum_buckets(qc), 4_500_000, "S01 controller bucket sum")
	t.eq(_sum_breakdown(qc), 4_500_000, "S01 controller breakdown sum")
	var snap: Dictionary = c.get_snapshot()
	t.eq(snap.tree_count, 3, "S01 forest has 3 trees")
	t.eq(snap.reward_remainder_ms, 0, "S01 remainder 0 (75 min R01)")
	t.eq(qc.history.filter(func(h): return h.status == "cancelled")[0].success_ms, 0, "S01 cancelled not in minutes")
	t.note("all-time контроль: 25+50=75 мин, 3 completed-дерева; отмена 17 мин не входит")
	stats.free()
	c.free()
	t.end()


func _s02(t) -> void:
	t.begin("S02", "Категории: без категории, создание/переименование/архив, фильтры, неизвестный id, ошибки")
	var path: String = _path(t, "S02")
	var clock = TestClock.new()
	clock.wall_ms = _local_utc(2026, 6, 15, 9, 0, 0, 0, 0)
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	var stats := StatisticsController.new(c.repository, c)
	var changed_count := [0]
	stats.categories_changed.connect(func(): changed_count[0] += 1)
	# (a) сессия без категории.
	c.start_focus("pine", 25 * MIN, "")
	clock.advance(25 * MIN)
	c.reconcile()
	var now1: int = clock.wall_ms
	var q0: Dictionary = stats.get_statistics("day", now1, 0)
	t.eq(q0.history.size(), 1, "S02(a) one history entry")
	t.eq(str(q0.history[0].category_id), "", "S02(a) category_id empty")
	t.eq(str(q0.history[0].category_name), "Без категории", "S02(a) displayed as Без категории")
	t.eq(_sum_breakdown(q0), 1_500_000, "S02(a) breakdown суммирует 25m")
	# (b) создание категории и сессия с ней.
	var created: Dictionary = stats.create_category("  Учёба  ", "#4FA85A")
	t.ok(created.get("ok", false), "S02(b) create category ok", str(created.get("error", "")))
	var cat_id: String = str(created.get("category", {}).get("id", ""))
	t.ok(cat_id != "", "S02(b) category id assigned")
	t.eq(str(created.category.name), "Учёба", "S02(b) name trimmed")
	t.eq(str(created.category.color), "#4FA85A", "S02(b) color stored")
	t.eq(changed_count[0], 1, "S02(b) categories_changed emitted on create")
	var dup_create: Dictionary = stats.create_category("учёба", "#8FD16B")
	t.eq(dup_create.get("ok", true), false, "S02(b) duplicate name rejected")
	t.eq(dup_create.get("error", ""), "category_exists", "S02(b) duplicate error category_exists")
	var before_count: int = stats.get_categories(true).size()
	for bad in [["", "#4FA85A"], ["   ", "#4FA85A"], ["x".repeat(41), "#4FA85A"], ["Bad color", "green"], ["Bad hex", "#12345"], ["Bad hex2", "#GGGGGG"]]:
		var r: Dictionary = stats.create_category(bad[0], bad[1])
		t.eq(r.get("ok", true), false, "S02(b) invalid category rejected: %s/%s" % [bad[0], bad[1]])
		t.eq(r.get("error", ""), "invalid_category", "S02(b) invalid_category error")
	t.eq(stats.get_categories(true).size(), before_count, "S02(b) invalid creates do not change categories")
	var sel: Dictionary = c.update_settings({"selected_category_id": cat_id})
	t.ok(sel.get("ok", false), "S02(b) selected_category_id set ok")
	var s_cat: Dictionary = c.start_focus("oak", 50 * MIN, cat_id)
	t.ok(s_cat.get("ok", false), "S02(b) session with category start ok")
	clock.advance(50 * MIN)
	c.reconcile()
	var now2: int = clock.wall_ms
	var q_all: Dictionary = stats.get_statistics("day", now2, 0)
	t.eq(int(q_all.total_success_ms), 4_500_000, "S02(b) all metrics unchanged by category totals")
	t.eq(int(q_all.successful_sessions), 2, "S02(b) 2 successful")
	t.eq(int(q_all.plants_earned), 3, "S02(b) 3 plants")
	var q_cat: Dictionary = stats.get_statistics("day", now2, 0, {"category_id": cat_id})
	t.eq(int(q_cat.total_success_ms), 3_000_000, "S02(b) filter cat -> 50m only")
	t.eq(int(q_cat.successful_sessions), 1, "S02(b) filter cat -> 1 session")
	t.eq(int(q_cat.plants_earned), 2, "S02(b) filter cat -> 2 plants")
	t.eq(q_cat.history.size(), 1, "S02(b) filter cat -> 1 history entry")
	t.eq(str(q_cat.history[0].category_name), "Учёба", "S02(b) category name shown")
	t.eq(_sum_breakdown(q_cat), 3_000_000, "S02(b) filtered breakdown sums to filtered total")
	var q_none: Dictionary = stats.get_statistics("day", now2, 0, {"category_id": "__none__"})
	t.eq(int(q_none.total_success_ms), 1_500_000, "S02(b) filter __none__ -> 25m")
	t.eq(int(q_none.successful_sessions), 1, "S02(b) filter __none__ -> 1 session")
	t.eq(q_none.history.size(), 1, "S02(b) filter __none__ -> 1 entry")
	t.eq(str(q_none.history[0].category_id), "", "S02(b) __none__ entry has empty category")
	t.eq(int(q_cat.total_success_ms) + int(q_none.total_success_ms), int(q_all.total_success_ms), "S02(b) category + none == all")
	# (c) переименование и архивирование.
	var cat2: Dictionary = stats.create_category("Спорт", "#8FD16B")
	t.ok(cat2.get("ok", false), "S02(c) second category created")
	var renamed: Dictionary = stats.rename_category(cat_id, "Курс", "#8FD16B")
	t.ok(renamed.get("ok", false), "S02(c) rename ok")
	t.eq(str(renamed.category.name), "Курс", "S02(c) renamed")
	var q_renamed: Dictionary = stats.get_statistics("day", now2, 0, {"category_id": cat_id})
	t.eq(str(q_renamed.history[0].category_name), "Курс", "S02(c) old session shows new category name")
	var dup_rename: Dictionary = stats.rename_category(cat_id, "Спорт", "#8FD16B")
	t.eq(dup_rename.get("ok", true), false, "S02(c) rename to existing name rejected")
	t.eq(dup_rename.get("error", ""), "category_exists", "S02(c) rename duplicate error")
	var unknown_rename: Dictionary = stats.rename_category("cat:999", "Нет", "#8FD16B")
	t.eq(unknown_rename.get("error", ""), "category_not_found", "S02(c) rename unknown rejected")
	# start_focus ранее сохранил selected_category_id = cat_id; архивация должна сбросить его.
	var selected_before: String = str(c.get_settings().get("selected_category_id", ""))
	t.eq(selected_before, cat_id, "S02(c) selected_category_id currently cat_id")
	var archived: Dictionary = stats.archive_category(cat_id)
	t.ok(archived.get("ok", false), "S02(c) archive ok")
	t.eq(bool(archived.category.archived), true, "S02(c) archived flag true")
	t.eq(str(c.get_settings().get("selected_category_id", "x")), "", "S02(c) selected_category_id reset after archive")
	t.eq(stats.get_categories(false).filter(func(k): return k.id == cat_id).size(), 0, "S02(c) archived category not offered for new sessions")
	t.eq(stats.get_categories(true).filter(func(k): return k.id == cat_id).size(), 1, "S02(c) archived category available with include_archived")
	var q_arch: Dictionary = stats.get_statistics("day", now2, 0, {"category_id": cat_id})
	t.eq(int(q_arch.total_success_ms), 3_000_000, "S02(c) archived category old sessions still filterable/counted")
	t.eq(str(q_arch.history[0].category_name), "Курс", "S02(c) archived category name shown for old session")
	var sel_arch: Dictionary = c.update_settings({"selected_category_id": cat_id})
	t.eq(sel_arch.get("ok", true), false, "S02(c) selecting archived category rejected")
	t.eq(sel_arch.get("error", ""), "invalid_category", "S02(c) archived selection error invalid_category")
	t.eq(stats.archive_category("cat:999").get("error", ""), "category_not_found", "S02(c) archive unknown rejected")
	# (d) неизвестный category_id в истории отображается как «Без категории».
	var ghost_hist := [_session("s_ghost", "completed", 25 * MIN, now2, "pine", "cat:ghost", 1)]
	var q_ghost: Dictionary = StatisticsQuery.query(ghost_hist, now2, 0, {"period": "day", "categories": stats.get_categories(true)})
	t.eq(str(q_ghost.history[0].category_name), "Без категории", "S02(d) unknown category -> Без категории")
	t.eq(_sum_breakdown(q_ghost), 1_500_000, "S02(d) unknown category accounted as none")
	var q_ghost_none: Dictionary = StatisticsQuery.query(ghost_hist, now2, 0, {"period": "day", "category_id": "__none__", "categories": stats.get_categories(true)})
	t.eq(q_ghost_none.history.size(), 1, "S02(d) unknown category matched by __none__")
	# (e) сбой записи категорий/цели не меняет память и диск.
	var path_f: String = _path(t, "S02_fail")
	var store_f := FailingStore.new(path_f)
	var repo_f := ForestRepository.new(store_f)
	repo_f.load()
	var fc_f := FocusController.new(TestClock.new(), repo_f, null)
	var stats_f := StatisticsController.new(repo_f, fc_f)
	store_f.fail = true
	var cf: Dictionary = stats_f.create_category("Сбой", "#4FA85A")
	t.eq(cf.get("ok", true), false, "S02(e) create fails on write error")
	t.eq(cf.get("error", ""), "persist_failed", "S02(e) create error persist_failed")
	t.eq(stats_f.get_categories(true).size(), 0, "S02(e) memory categories unchanged on failed write")
	var gf: Dictionary = stats_f.set_daily_goal(30)
	t.eq(gf.get("ok", true), false, "S02(e) set_daily_goal fails on write error")
	t.eq(gf.get("error", ""), "persist_failed", "S02(e) goal error persist_failed")
	t.eq(int(repo_f.get_settings().get("daily_goal_minutes", -1)), 0, "S02(e) memory goal unchanged on failed write")
	store_f.fail = false
	var disk_repo := ForestRepository.new(SaveStore.new(path_f))
	disk_repo.load()
	t.eq(disk_repo.get_categories().size(), 0, "S02(e) disk categories unchanged after failed write")
	t.eq(int(disk_repo.get_settings().get("daily_goal_minutes", -1)), 0, "S02(e) disk goal unchanged after failed write")
	var ok_create: Dictionary = stats_f.create_category("Учёба", "#4FA85A")
	t.ok(ok_create.get("ok", false), "S02(e) create succeeds after storage recovers")
	var ok_archive: Dictionary = stats_f.archive_category(str(ok_create.category.id))
	t.ok(ok_archive.get("ok", false), "S02(e) archive succeeds after storage recovers")
	t.eq(changed_count[0] >= 3, true, "S02(b/c) categories_changed emitted for rename/archive too")
	stats.free()
	stats_f.free()
	c.free()
	fc_f.free()
	t.end()


func _s03(t) -> void:
	t.begin("S03", "UTC/zone: границы суток/недели/месяца, пересечение полуночи, смена offset, отмена на границе")
	var B_end: int = _local_utc(2026, 6, 14, 23, 59, 59, 999, 180) # completed 50m, предыдущий день
	var A_end: int = _local_utc(2026, 6, 15, 0, 0, 0, 0, 180) # completed 25m, ровно локальная полночь
	var E_end: int = _local_utc(2026, 6, 15, 0, 15, 0, 0, 180) # completed 25m, старт до полуночи
	var C_end: int = _local_utc(2026, 6, 15, 23, 59, 59, 999, 180) # cancelled 17m, конец локальных суток
	var D_end: int = _local_utc(2026, 6, 16, 0, 0, 0, 0, 180) # completed 10m, следующие сутки
	var F_end: int = _local_utc(2026, 7, 1, 0, 0, 0, 0, 180) # completed 25m, 1 июля локально
	var history := [
		_session("B", "completed", 50 * MIN, B_end, "pine", "", 2),
		_session("A", "completed", 25 * MIN, A_end, "oak", "", 1),
		_session("E", "completed", 25 * MIN, E_end, "birch", "", 1, _local_utc(2026, 6, 14, 23, 50, 0, 0, 180)),
		_session("C", "cancelled", 17 * MIN, C_end, "pine", "", 0),
		_session("D", "completed", 10 * MIN, D_end, "pine", "", 0),
		_session("F", "completed", 25 * MIN, F_end, "oak", "", 1),
	]
	var history_before: String = JSON.stringify(history)
	# offset +180 (UTC+3).
	var now_day: int = _local_utc(2026, 6, 15, 12, 0, 0, 0, 180)
	var qd: Dictionary = StatisticsQuery.query(history, now_day, 180, {"period": "day"})
	t.eq(int(qd.range_start_utc_ms), _local_utc(2026, 6, 15, 0, 0, 0, 0, 180), "S03 day start = local 00:00 (+180)")
	t.eq(int(qd.range_end_utc_ms), _local_utc(2026, 6, 16, 0, 0, 0, 0, 180), "S03 day end = next local 00:00")
	t.eq(int(qd.total_success_ms), 3_000_000, "S03 Jun15: A+E 50m (C cancelled excluded)")
	t.eq(int(qd.successful_sessions), 2, "S03 Jun15 successful 2")
	t.eq(int(qd.cancelled_sessions), 1, "S03 Jun15 cancelled 1")
	t.eq(int(qd.plants_earned), 2, "S03 Jun15 plants 2")
	t.eq(_ids(qd), ["C", "E", "A"], "S03 Jun15 history sorted newest first")
	t.eq(int(qd.history[0].success_ms), 0, "S03 cancelled on day boundary contributes 0 minutes")
	t.eq(_sum_buckets(qd), 3_000_000, "S03 Jun15 bucket sum")
	t.eq(int(qd.activity[0].success_ms), 3_000_000, "S03 Jun15 00:00 bucket has A+E")
	var q_prev: Dictionary = StatisticsQuery.query(history, _local_utc(2026, 6, 14, 12, 0, 0, 0, 180), 180, {"period": "day"})
	t.eq(int(q_prev.total_success_ms), 3_000_000, "S03 Jun14: B 50m only")
	t.eq(_ids(q_prev), ["B"], "S03 Jun14 history only B")
	var q_next: Dictionary = StatisticsQuery.query(history, _local_utc(2026, 6, 16, 12, 0, 0, 0, 180), 180, {"period": "day"})
	t.eq(int(q_next.total_success_ms), 600_000, "S03 Jun16: D 10m only")
	t.eq(_ids(q_next), ["D"], "S03 Jun16 history only D")
	# Неделя Пн-Вс.
	var qw: Dictionary = StatisticsQuery.query(history, _local_utc(2026, 6, 18, 12, 0, 0, 0, 180), 180, {"period": "week"})
	t.eq(int(qw.range_start_utc_ms), _local_utc(2026, 6, 15, 0, 0, 0, 0, 180), "S03 week starts Monday 00:00 local")
	t.eq(int(qw.range_end_utc_ms) - int(qw.range_start_utc_ms), 7 * DAY, "S03 week length 7 days")
	t.eq(int(qw.total_success_ms), 3_600_000, "S03 week: A+E+D = 60m (B prev week, C cancelled)")
	t.eq(int(qw.successful_sessions), 3, "S03 week successful 3")
	t.eq(int(qw.cancelled_sessions), 1, "S03 week cancelled 1")
	t.eq(qw.activity.size(), 7, "S03 week has 7 buckets")
	t.eq(_sum_buckets(qw), 3_600_000, "S03 week bucket sum")
	var qw_prev: Dictionary = StatisticsQuery.query(history, _local_utc(2026, 6, 10, 12, 0, 0, 0, 180), 180, {"period": "week"})
	t.eq(_ids(qw_prev), ["B"], "S03 Sun 23:59 belongs to previous week")
	t.eq(int(qw_prev.total_success_ms), 3_000_000, "S03 previous week total = B 50m")
	# Месяц календарный (июнь 2026 = 30 дней; июль = 31).
	var qm: Dictionary = StatisticsQuery.query(history, now_day, 180, {"period": "month"})
	t.eq(int(qm.range_start_utc_ms), _local_utc(2026, 6, 1, 0, 0, 0, 0, 180), "S03 June start = Jun 1 00:00 local")
	t.eq(int(qm.range_end_utc_ms), _local_utc(2026, 7, 1, 0, 0, 0, 0, 180), "S03 June end = Jul 1 00:00 local")
	t.eq(qm.activity.size(), 30, "S03 June has 30 buckets")
	t.eq(int(qm.total_success_ms), 6_600_000, "S03 June: B+A+E+D = 110m (F Jul 1 excluded, C cancelled)")
	t.eq(int(qm.successful_sessions), 4, "S03 June successful 4")
	t.eq(int(qm.cancelled_sessions), 1, "S03 June cancelled 1")
	t.eq(_sum_buckets(qm), 6_600_000, "S03 June bucket sum")
	var qjul: Dictionary = StatisticsQuery.query(history, _local_utc(2026, 7, 15, 12, 0, 0, 0, 180), 180, {"period": "month"})
	t.eq(int(qjul.range_start_utc_ms), _local_utc(2026, 7, 1, 0, 0, 0, 0, 180), "S03 July start")
	t.eq(qjul.activity.size(), 31, "S03 July has 31 buckets")
	t.eq(_ids(qjul), ["F"], "S03 Jul 1 00:00 belongs to July")
	# Смена offset на -300 (UTC-5): та же история пересчитывается консистентно.
	var now_minus: int = _local_utc(2026, 6, 15, 12, 0, 0, 0, -300)
	var qm5: Dictionary = StatisticsQuery.query(history, now_minus, -300, {"period": "day"})
	t.eq(int(qm5.range_start_utc_ms), _local_utc(2026, 6, 15, 0, 0, 0, 0, -300), "S03 offset -300 day start")
	t.eq(int(qm5.range_end_utc_ms), _local_utc(2026, 6, 16, 0, 0, 0, 0, -300), "S03 offset -300 day end")
	t.eq(int(qm5.total_success_ms), 600_000, "S03 offset -300 Jun15: D 10m only (C cancelled)")
	t.eq(int(qm5.cancelled_sessions), 1, "S03 offset -300 cancelled counted")
	t.eq(_ids(qm5), ["D", "C"], "S03 offset -300 history D+C")
	t.eq(_sum_buckets(qm5), 600_000, "S03 offset -300 bucket sum")
	# Полнота без дублей/потерь: сумма по локальным дням (+180) = сумма всех completed.
	var completed_total := 0
	for s in history:
		if s.status == "completed":
			completed_total += int(s.planned_ms)
	t.eq(completed_total, 8_100_000, "S03 fixture completed total 135m")
	var per_day_sum: int = 0
	var day_nows := [
		_local_utc(2026, 6, 14, 12, 0, 0, 0, 180), _local_utc(2026, 6, 15, 12, 0, 0, 0, 180),
		_local_utc(2026, 6, 16, 12, 0, 0, 0, 180), _local_utc(2026, 7, 1, 12, 0, 0, 0, 180),
	]
	for dn in day_nows:
		per_day_sum += int(StatisticsQuery.query(history, dn, 180, {"period": "day"}).total_success_ms)
	t.eq(per_day_sum, completed_total, "S03 per-day totals sum to all completed minutes (no loss/duplication)")
	# Отмена на границе: C входит в cancelled Jun15, не в минуты; при offset 0 тоже отмена без минут.
	var q0: Dictionary = StatisticsQuery.query(history, _local_utc(2026, 6, 15, 12, 0, 0, 0, 0), 0, {"period": "day"})
	var c_at_zero: Array = q0.history.filter(func(h): return h.id == "C")
	t.eq(c_at_zero.size(), 1, "S03 cancelled C present at offset 0 day")
	t.eq(int(c_at_zero[0].success_ms), 0, "S03 cancelled C success_ms 0 at offset 0")
	# При offset 0 окно Jun15 UTC [00:00Z, Jun16 00:00Z): C (20:59Z cancelled) + D (21:00Z completed 10m).
	t.eq(int(q0.total_success_ms), 600_000, "S03 offset 0 Jun15 UTC window: D 10m completed, C cancelled")
	t.eq(int(q0.cancelled_sessions), 1, "S03 offset 0 Jun15 cancelled 1")
	t.eq(_ids(q0), ["D", "C"], "S03 offset 0 Jun15 history D+C")
	# Пустой период.
	var q_empty: Dictionary = StatisticsQuery.query([], now_day, 180, {"period": "day", "goal_minutes": 30})
	t.eq(int(q_empty.total_success_ms), 0, "S03 empty: total 0")
	t.eq(int(q_empty.successful_sessions), 0, "S03 empty: successful 0")
	t.eq(int(q_empty.cancelled_sessions), 0, "S03 empty: cancelled 0")
	t.eq(int(q_empty.plants_earned), 0, "S03 empty: plants 0")
	t.eq(q_empty.history.size(), 0, "S03 empty: history []")
	t.eq(_sum_buckets(q_empty), 0, "S03 empty: activity all 0")
	var empty_bad := 0
	for b in q_empty.activity:
		if int(b.success_ms) != 0:
			empty_bad += 1
	t.eq(empty_bad, 0, "S03 empty: every bucket zero")
	t.eq(q_empty.goal.achieved, false, "S03 empty: goal achieved false")
	# Високосный февраль 2028: 29 бакетов.
	var qfeb: Dictionary = StatisticsQuery.query([], _local_utc(2028, 2, 15, 12, 0, 0, 0, 180), 180, {"period": "month"})
	t.eq(qfeb.activity.size(), 29, "S03 Feb 2028 has 29 buckets")
	t.eq(int(qfeb.range_start_utc_ms), _local_utc(2028, 2, 1, 0, 0, 0, 0, 180), "S03 Feb 2028 start")
	t.eq(int(qfeb.range_end_utc_ms), _local_utc(2028, 3, 1, 0, 0, 0, 0, 180), "S03 Feb 2028 end")
	t.eq(JSON.stringify(history), history_before, "S03 query does not mutate input history")
	t.end()


func _s04(t) -> void:
	t.begin("S04", "Дневная цель: вкл/выкл, прогресс, achieved, без штрафов, невалидные значения")
	var now: int = _local_utc(2026, 6, 15, 18, 0, 0, 0, 0)
	var hist := [
		_session("d25", "completed", 25 * MIN, _local_utc(2026, 6, 15, 10, 0, 0, 0, 0), "pine", "", 1),
		_session("d_cancel", "cancelled", 20 * MIN, _local_utc(2026, 6, 15, 11, 0, 0, 0, 0), "pine", "", 0),
	]
	# (a) цель выключена.
	var q0: Dictionary = StatisticsQuery.query(hist, now, 0, {"period": "day", "goal_minutes": 0})
	t.eq(q0.goal.enabled, false, "S04(a) goal disabled")
	t.eq(int(q0.goal.target_ms), 0, "S04(a) target_ms 0")
	t.eq(float(q0.goal.progress), 0.0, "S04(a) progress 0")
	t.eq(q0.goal.achieved, false, "S04(a) achieved false")
	t.eq(int(q0.goal.today_success_ms), 1_500_000, "S04(a) today_success_ms 25m (cancelled excluded)")
	# (b) цель 30 минут, 25 минут успеха.
	var qb: Dictionary = StatisticsQuery.query(hist, now, 0, {"period": "day", "goal_minutes": 30})
	t.eq(qb.goal.enabled, true, "S04(b) goal enabled")
	t.eq(int(qb.goal.target_ms), 1_800_000, "S04(b) target 30m")
	t.ok(absf(float(qb.goal.progress) - 25.0 / 30.0) < 0.000001, "S04(b) progress = 25/30")
	t.eq(qb.goal.achieved, false, "S04(b) achieved false")
	var qb_week: Dictionary = StatisticsQuery.query(hist, now, 0, {"period": "week", "goal_minutes": 30})
	t.ok(absf(float(qb_week.goal.progress) - 25.0 / 30.0) < 0.000001, "S04(b) goal always for today regardless of period")
	var qb_cat: Dictionary = StatisticsQuery.query(hist, now, 0, {"period": "day", "goal_minutes": 30, "category_id": "cat:x"})
	t.ok(absf(float(qb_cat.goal.today_success_ms) - 1_500_000.0) < 0.5, "S04(b) goal independent of category filter")
	# (c) +10 минут → 35 минут при цели 30: 117%, achieved=true.
	var hist35: Array = hist.duplicate(true)
	hist35.append(_session("d10", "completed", 10 * MIN, _local_utc(2026, 6, 15, 12, 0, 0, 0, 0), "oak", "", 0))
	var qc: Dictionary = StatisticsQuery.query(hist35, now, 0, {"period": "day", "goal_minutes": 30})
	t.ok(absf(float(qc.goal.progress) - 35.0 / 30.0) < 0.000001, "S04(c) progress = 35/30")
	t.ok(float(qc.goal.progress) > 1.0, "S04(c) progress > 1 (UI clamps to 100%)")
	t.eq(qc.goal.achieved, true, "S04(c) achieved true")
	t.eq(int(qc.goal.today_success_ms), 2_100_000, "S04(c) today_success_ms 35m")
	var qc_exact: Dictionary = StatisticsQuery.query(hist35, now, 0, {"period": "day", "goal_minutes": 35})
	t.ok(absf(float(qc_exact.goal.progress) - 1.0) < 0.000001 and qc_exact.goal.achieved, "S04(c) exact 35/35 -> progress 1.0 achieved")
	# Реальные контроллеры: цель не меняет лес/награды/историю; вкл/выкл/невалидные значения.
	var path: String = _path(t, "S04")
	var clock = TestClock.new()
	clock.wall_ms = _local_utc(2026, 6, 15, 9, 0, 0, 0, 0)
	clock.mono_value = 0
	var c := FocusController.new(clock, ForestRepository.new(SaveStore.new(path)), null)
	var stats := StatisticsController.new(c.repository, c)
	c.start_focus("pine", 25 * MIN)
	clock.advance(25 * MIN)
	c.reconcile()
	var before_goal: Dictionary = c.get_snapshot()
	var forest_before: String = JSON.stringify(before_goal.forest)
	var history_before: String = JSON.stringify(c.get_history())
	var rem_before: int = int(before_goal.reward_remainder_ms)
	t.eq(stats.get_statistics("day", clock.wall_ms, 0).goal.enabled, false, "S04 controller goal disabled by default")
	var set30: Dictionary = stats.set_daily_goal(30)
	t.ok(set30.get("ok", false), "S04 controller set_daily_goal(30) ok", str(set30.get("error", "")))
	t.eq(int(c.get_settings().get("daily_goal_minutes", -1)), 30, "S04 settings daily_goal_minutes = 30")
	var qg: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.ok(absf(float(qg.goal.progress) - 25.0 / 30.0) < 0.000001, "S04 controller progress 25/30")
	t.eq(qg.goal.achieved, false, "S04 controller achieved false")
	t.eq(JSON.stringify(c.get_snapshot().forest), forest_before, "S04 goal change does not change forest")
	t.eq(JSON.stringify(c.get_history()), history_before, "S04 goal change does not change history")
	t.eq(int(c.get_snapshot().reward_remainder_ms), rem_before, "S04 goal change does not change remainder")
	# Вторая сессия +10 минут → 35 мин.
	c.start_focus("oak", 10 * MIN)
	clock.advance(10 * MIN)
	c.reconcile()
	t.eq(int(c.get_snapshot().reward_remainder_ms), 10 * MIN, "S04 25m + 10m remainder = 10m (R01)")
	var qg2: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.ok(absf(float(qg2.goal.progress) - 35.0 / 30.0) < 0.000001, "S04 controller progress 35/30")
	t.eq(qg2.goal.achieved, true, "S04 controller achieved true")
	var forest_after_sessions: String = JSON.stringify(c.get_snapshot().forest)
	var history_after_sessions: String = JSON.stringify(c.get_history())
	# (d) отключение цели: метрики/история/лес те же.
	var set0: Dictionary = stats.set_daily_goal(0)
	t.ok(set0.get("ok", false), "S04(d) disable goal ok")
	var q_off: Dictionary = stats.get_statistics("day", clock.wall_ms, 0)
	t.eq(q_off.goal.enabled, false, "S04(d) goal disabled again")
	t.eq(int(q_off.total_success_ms), 2_100_000, "S04(d) total minutes unchanged after disabling goal")
	t.eq(int(q_off.successful_sessions), 2, "S04(d) successful sessions unchanged")
	t.eq(JSON.stringify(c.get_snapshot().forest), forest_after_sessions, "S04(d) forest unchanged after goal off")
	t.eq(JSON.stringify(c.get_history()), history_after_sessions, "S04(d) history unchanged after goal off")
	# (e) невалидные значения отвергаются без изменения состояния.
	for bad in [-1, 1441, 1.5, 2.5, "abc", null, NAN]:
		var r: Dictionary = stats.set_daily_goal(bad)
		t.eq(r.get("ok", true), false, "S04(e) invalid goal rejected: %s" % str(bad))
		t.eq(r.get("error", ""), "invalid_goal", "S04(e) invalid_goal error for %s" % str(bad))
		t.eq(int(c.get_settings().get("daily_goal_minutes", -1)), 0, "S04(e) settings unchanged after invalid goal")
	# Границы 1 и 1440 валидны; 0 = выкл.
	t.ok(stats.set_daily_goal(1).get("ok", false), "S04(e) goal 1 valid")
	t.eq(int(c.get_settings().get("daily_goal_minutes", -1)), 1, "S04(e) goal 1 saved")
	t.ok(stats.set_daily_goal(1440).get("ok", false), "S04(e) goal 1440 valid")
	t.ok(stats.set_daily_goal(0).get("ok", false), "S04(e) goal 0 valid (off)")
	t.eq(bool(stats.get_statistics("day", clock.wall_ms, 0).goal.enabled), false, "S04(e) goal off after 0")
	t.eq(JSON.stringify(c.get_snapshot().forest), forest_after_sessions, "S04(e) invalid/valid goal values do not change forest")
	t.eq(JSON.stringify(c.get_history()), history_after_sessions, "S04(e) invalid/valid goal values do not change history")
	stats.free()
	c.free()
	t.end()
