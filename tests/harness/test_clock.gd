extends "res://src/core/clock.gd"
## Управляемые часы для приёмочных тестов (контракт Clock: wall_utc_ms/mono_ms/boot_id/zone_id).

var wall_ms: int = 1_800_000_000_000
var mono_value: int = 0
var boot: String = "boot-1"
var zone: String = "Europe/Moscow"


func wall_utc_ms() -> int:
	return wall_ms


func mono_ms() -> int:
	return mono_value


func boot_id() -> String:
	return boot


func zone_id() -> String:
	return zone


func advance(ms: int) -> void:
	wall_ms += ms
	mono_value += ms


func advance_mono(ms: int) -> void:
	mono_value += ms


func advance_wall(ms: int) -> void:
	wall_ms += ms


## Имитация перезапуска/перезагрузки: новый boot_id, монотонный счётчик с нуля.
func reboot(new_boot: String = "boot-2", wall_delta_ms: int = 0) -> void:
	boot = new_boot
	mono_value = 0
	wall_ms += wall_delta_ms
