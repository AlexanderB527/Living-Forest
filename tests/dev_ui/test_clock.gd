extends RefCounted
## Deterministic clock for UI tests (implements the src/core/clock.gd interface).

var utc_value := 1_800_000_000_000
var mono_value := 10_000
var boot := "ui-test-boot"
var zone := "Europe/Moscow"


func wall_utc_ms() -> int:
	return utc_value


func mono_ms() -> int:
	return mono_value


func boot_id() -> String:
	return boot


func zone_id() -> String:
	return zone


func advance(ms: int) -> void:
	utc_value += ms
	mono_value += ms
