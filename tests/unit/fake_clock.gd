extends "res://src/core/clock.gd"
## Тестовые часы: управляемые wall UTC, монотонные, boot_id, zone_id.

var wall_ms: int = 1_700_000_000_000
var mono_value: int = 10_000
var boot: String = "boot-a"
var zone: String = "Europe/Moscow"


func wall_utc_ms() -> int:
	return wall_ms


func mono_ms() -> int:
	return mono_value


func boot_id() -> String:
	return boot


func zone_id() -> String:
	return zone


func advance(delta_ms: int) -> void:
	wall_ms += delta_ms
	mono_value += delta_ms


func reboot(new_boot: String = "boot-b", new_mono: int = 0) -> void:
	boot = new_boot
	mono_value = new_mono
