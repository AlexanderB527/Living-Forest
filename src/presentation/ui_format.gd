class_name UIFmt
extends RefCounted
## Shared UI formatting and human-readable error messages (Stage 006–007).

const SPECIES_IDS := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]
const SPECIES_LABELS := {
	"pine": "Сосна", "spruce": "Ель", "oak": "Дуб", "birch": "Берёза", "maple": "Клён",
	"willow": "Ива", "larch": "Лиственница", "rowan": "Рябина", "cherry": "Вишня",
}


static func species_name(species: String) -> String:
	return str(FocusSession.SPECIES_LABELS.get(species, SPECIES_LABELS.get(species, species)))


## "X ч Y мин" / "Y мин" from milliseconds (rounded to nearest minute, at least 0).
static func duration_text(ms: int) -> String:
	var total_minutes: int = int(round(float(maxi(ms, 0)) / 60000.0))
	if total_minutes <= 0:
		return "0 мин"
	var hours := total_minutes / 60
	var minutes := total_minutes % 60
	if hours > 0:
		if minutes > 0:
			return "%d ч %d мин" % [hours, minutes]
		return "%d ч" % hours
	return "%d мин" % minutes


## Exact minutes for history rows ("<1 мин" for short cancellations).
static func elapsed_text(ms: int) -> String:
	var clamped := maxi(ms, 0)
	if clamped > 0 and clamped < 60000:
		return "<1 мин"
	return duration_text(clamped)


static func percent(ratio: float) -> String:
	return "%d%%" % int(round(clampf(ratio, 0.0, 10.0) * 100.0))


static func utc_offset_minutes() -> int:
	var local_dt: Dictionary = Time.get_datetime_dict_from_system(false)
	var utc_dt: Dictionary = Time.get_datetime_dict_from_system(true)
	var local_sec: int = int(Time.get_unix_time_from_datetime_dict(local_dt))
	var utc_sec: int = int(Time.get_unix_time_from_datetime_dict(utc_dt))
	return int(round(float(local_sec - utc_sec) / 60.0))


static func offset_label(offset_minutes: int) -> String:
	var sign_str := "+" if offset_minutes >= 0 else "-"
	var abs_min: int = absi(offset_minutes)
	return "UTC%s%02d:%02d" % [sign_str, abs_min / 60, abs_min % 60]


## Local date/time "DD.MM.YYYY HH:MM" (or "DD.MM HH:MM") for a UTC ms timestamp.
static func date_time_label(utc_ms: int, offset_minutes: int, with_year: bool = true) -> String:
	var local_sec: int = int((utc_ms + int(offset_minutes) * 60000) / 1000)
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(local_sec)
	if with_year:
		return "%02d.%02d.%04d %02d:%02d" % [int(dt.day), int(dt.month), int(dt.year), int(dt.hour), int(dt.minute)]
	return "%02d.%02d %02d:%02d" % [int(dt.day), int(dt.month), int(dt.hour), int(dt.minute)]


static func category_error_text(code: String) -> String:
	match code:
		"invalid_category":
			return "Введите название (1–40 символов) и выберите цвет."
		"category_exists":
			return "Категория с таким названием уже существует."
		"category_not_found":
			return "Категория не найдена."
		"persist_failed":
			return "Не удалось сохранить изменения. Попробуйте ещё раз."
		_:
			return "Не удалось сохранить категорию."


static func settings_error_text(code: String) -> String:
	match code:
		"invalid_duration":
			return "Недопустимая длительность."
		"invalid_species":
			return "Неизвестный вид растения."
		"invalid_category":
			return "Категория недоступна."
		"invalid_goal":
			return "Недопустимая цель дня (0–1440 минут)."
		"invalid_profile":
			return "Неизвестный профиль производительности."
		"persist_failed", "storage_write_failed":
			return "Не удалось сохранить настройки."
		_:
			return "Не удалось сохранить настройки."


static func backup_error_text(code: String) -> String:
	match code:
		"unavailable":
			return "Системный выбор файла недоступен на этом устройстве."
		"cancelled":
			return "Действие отменено."
		"active_session":
			return "Сначала завершите или отмените фокус."
		"file_too_large":
			return "Файл слишком большой (максимум 32 МБ)."
		"invalid_json":
			return "Файл не является корректным JSON."
		"unsupported_format":
			return "Это не файл резервной копии Living Forest."
		"unsupported_version":
			return "Версия резервной копии не поддерживается."
		"checksum_mismatch":
			return "Файл повреждён: контрольная сумма не совпадает."
		"metadata_mismatch":
			return "Файл повреждён: метаданные не совпадают с данными."
		"invalid_schema":
			return "Структура резервной копии некорректна."
		"unknown_field":
			return "Файл содержит неизвестные поля."
		"limit_exceeded":
			return "Превышен допустимый размер или количество записей."
		"invalid_session":
			return "Резервная копия содержит некорректную сессию."
		"invalid_tree":
			return "Резервная копия содержит некорректные данные леса."
		"invalid_category":
			return "Резервная копия содержит некорректную категорию."
		"invalid_settings":
			return "Резервная копия содержит некорректные настройки."
		"invalid_wildlife":
			return "Резервная копия содержит некорректные данные животных."
		"invalid_token":
			return "Подтверждение устарело. Выберите файл заново."
		"io_error":
			return "Не удалось прочитать или записать файл."
		"persist_failed":
			return "Не удалось сохранить данные. Текущее сохранение не изменено."
		_:
			return "Не удалось выполнить операцию с резервной копией."
