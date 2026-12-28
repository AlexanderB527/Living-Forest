extends RefCounted
class_name CalendarMath
## Календарная арифметика для статистики (этап 006): UTC + фиксированное смещение offset_minutes.
## Ограничение: в Godot 4.4 нет tzdb/исторических переходов DST — используется фиксированное
## смещение на момент отчёта; при смене смещения история пересчитывается консистентно.

const DAY_MS := 86_400_000
const HOUR_MS := 3_600_000
const MINUTE_MS := 60_000


static func floor_div(a: int, b: int) -> int:
	var q: int = a / b
	if a % b != 0 and ((a < 0) != (b < 0)):
		q -= 1
	return q


static func days_from_civil(year: int, month: int, day: int) -> int:
	var y: int = year
	if month <= 2:
		y -= 1
	var era: int = floor_div(y, 400)
	var yoe: int = y - era * 400
	var mp: int = month + (-3 if month > 2 else 9)
	var doy: int = (153 * mp + 2) / 5 + day - 1
	var doe: int = yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468


static func civil_from_days(days: int) -> Dictionary:
	var z: int = days + 719468
	var era: int = floor_div(z, 146097)
	var doe: int = z - era * 146097
	var yoe: int = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
	var y: int = yoe + era * 400
	var doy: int = doe - (365 * yoe + yoe / 4 - yoe / 100)
	var mp: int = (5 * doy + 2) / 153
	var d: int = doy - (153 * mp + 2) / 5 + 1
	var m: int = mp + (3 if mp < 10 else -9)
	if m <= 2:
		y += 1
	var weekday_iso: int = posmod(days + 3, 7) + 1
	return {"year": y, "month": m, "day": d, "weekday_iso": weekday_iso}


static func local_ms(utc_ms: int, offset_minutes: int) -> int:
	return utc_ms + offset_minutes * MINUTE_MS


static func local_day_index(utc_ms: int, offset_minutes: int) -> int:
	return floor_div(local_ms(utc_ms, offset_minutes), DAY_MS)


static func _bounds(start_utc: int, end_utc: int) -> Dictionary:
	# Внимание: Vector2i в Godot 32-битный и переполняется на UTC ms (~1.7e12),
	# поэтому возвращаем Dictionary с x=start, y=end (плюс start/end) — совместимо с .x/.y.
	return {"x": start_utc, "y": end_utc, "start": start_utc, "end": end_utc}


static func day_bounds_utc(utc_ms: int, offset_minutes: int) -> Dictionary:
	var day_index: int = local_day_index(utc_ms, offset_minutes)
	var start_utc: int = day_index * DAY_MS - offset_minutes * MINUTE_MS
	return _bounds(start_utc, start_utc + DAY_MS)


static func week_bounds_utc(utc_ms: int, offset_minutes: int) -> Dictionary:
	var day_index: int = local_day_index(utc_ms, offset_minutes)
	var civil: Dictionary = civil_from_days(day_index)
	var weekday: int = int(civil.weekday_iso) # 1 = Пн .. 7 = Вс
	var week_start_day: int = day_index - (weekday - 1)
	var start_utc: int = week_start_day * DAY_MS - offset_minutes * MINUTE_MS
	return _bounds(start_utc, start_utc + 7 * DAY_MS)


static func month_bounds_utc(utc_ms: int, offset_minutes: int) -> Dictionary:
	var day_index: int = local_day_index(utc_ms, offset_minutes)
	var civil: Dictionary = civil_from_days(day_index)
	var y: int = int(civil.year)
	var m: int = int(civil.month)
	var first_day: int = days_from_civil(y, m, 1)
	var ny: int = y
	var nm: int = m + 1
	if nm > 12:
		nm = 1
		ny += 1
	var next_first_day: int = days_from_civil(ny, nm, 1)
	var start_utc: int = first_day * DAY_MS - offset_minutes * MINUTE_MS
	var end_utc: int = next_first_day * DAY_MS - offset_minutes * MINUTE_MS
	return _bounds(start_utc, end_utc)


static func days_in_month(year: int, month: int) -> int:
	var next_y: int = year
	var next_m: int = month + 1
	if next_m > 12:
		next_m = 1
		next_y += 1
	return days_from_civil(next_y, next_m, 1) - days_from_civil(year, month, 1)


static func week_weekday_name(weekday_iso: int) -> String:
	var names := ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
	return names[clamp(weekday_iso - 1, 0, 6)]


static func local_date(utc_ms: int, offset_minutes: int) -> Dictionary:
	var lms: int = local_ms(utc_ms, offset_minutes)
	var day_index: int = floor_div(lms, DAY_MS)
	var ms_of_day: int = lms - day_index * DAY_MS
	var civil: Dictionary = civil_from_days(day_index)
	civil["day_index"] = day_index
	civil["hour"] = ms_of_day / HOUR_MS
	civil["minute"] = (ms_of_day % HOUR_MS) / MINUTE_MS
	civil["second"] = (ms_of_day % MINUTE_MS) / 1000
	civil["millisecond"] = ms_of_day % 1000
	return civil
