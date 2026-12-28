extends RefCounted
class_name Clock
## Базовый интерфейс часов для TimePolicy/FocusController.
## Реализации: SystemClock (ОС), TestClock (тесты), Android-адаптер (elapsedRealtime/boot_id).


func wall_utc_ms() -> int:
	return 0


func mono_ms() -> int:
	return 0


func boot_id() -> String:
	return "unknown"


func zone_id() -> String:
	return ""
