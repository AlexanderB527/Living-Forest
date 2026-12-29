extends RefCounted
class_name ForestGrowth
## Рост дерева по календарному времени (R02, рабочее допущение: взросление за 7 дней).
## Чистые функции; время (UTC ms) передаётся аргументом.

const GROWTH_DAYS := 7.0
const DAY_MS := 86_400_000
const FULL_AGE_MS := 604_800_000 # 7 * DAY_MS
const SPROUT_BASE_SCALE := 0.50
const BASE_SCALES := {
	"pine": 1.0,
	"spruce": 1.05,
	"oak": 1.1,
	"birch": 0.95,
	"maple": 1.05,
	"willow": 0.92,
	"larch": 1.02,
	"rowan": 0.82,
	"cherry": 0.90,
}


static func age_ms(planted_utc_ms: int, now_utc_ms: int, floor_ms: int = 0) -> int:
	# Накопленный максимум возраста: floor не даёт уменьшить рост при переводе часов назад.
	return max(max(0, floor_ms), max(0, now_utc_ms - planted_utc_ms))


static func growth_value(age_ms_value: int) -> float:
	if age_ms_value <= 0:
		return 0.0
	return clampf(float(age_ms_value) / float(FULL_AGE_MS), 0.0, 1.0)


static func stage(age_ms_value: int) -> int:
	# 0 sprout [0, 0.5 сут), 1 sapling [0.5, 2), 2 young [2, 5), 3 adult [>= 5 сут).
	if age_ms_value <= 0:
		return 0
	var half_day: int = DAY_MS / 2
	if age_ms_value < half_day:
		return 0
	if age_ms_value < 2 * DAY_MS:
		return 1
	if age_ms_value < 5 * DAY_MS:
		return 2
	return 3


static func updated_floor_ms(planted_utc_ms: int, now_utc_ms: int, old_floor_ms: int) -> int:
	return max(max(0, old_floor_ms), max(0, now_utc_ms - planted_utc_ms))


static func visual_scale(age_ms_value: int, species: String = "pine") -> float:
	var base: float = float(BASE_SCALES.get(species, 1.0))
	return base * lerpf(SPROUT_BASE_SCALE, 1.0, growth_value(age_ms_value))
