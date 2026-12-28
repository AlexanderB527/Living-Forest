extends RefCounted
class_name ForestHash
## Стабильный целочисленный хэш (32-bit FNV-1a + avalanche), не зависящий от версии движка.
## Возвращает неотрицательное 31-битное целое (пригодно для RNG seed и variation_seed).

const FNV_OFFSET := 2166136261
const FNV_PRIME := 16777619
const MIX_PRIME := 0x5bd1e995
const MASK32 := 0xFFFFFFFF


static func _mix(h: int, v: int) -> int:
	var x: int = v & MASK32
	h = (h ^ x) & MASK32
	h = (h * FNV_PRIME) & MASK32
	h = (h ^ (h >> 13)) & MASK32
	h = (h * MIX_PRIME) & MASK32
	h = (h ^ (h >> 15)) & MASK32
	return h & MASK32


static func hash_ints(values: Array, salt: int = 0) -> int:
	var h: int = FNV_OFFSET
	h = _mix(h, salt)
	for value in values:
		var x: int = int(value)
		h = _mix(h, x & MASK32)
		h = _mix(h, (x >> 32) & MASK32)
	return h & 0x7FFFFFFF


static func hash_ints5(a: int, b: int, c: int, d: int, e: int) -> int:
	# Быстрый вариант hash_ints для 5 аргументов без аллокации массива (латтис-шум).
	var h: int = FNV_OFFSET
	h = _mix(h, a)
	h = _mix(h, b)
	h = _mix(h, c)
	h = _mix(h, d)
	h = _mix(h, e)
	return h & 0x7FFFFFFF


static func hash_string(text: String) -> int:
	var h: int = FNV_OFFSET
	for i in range(text.length()):
		h = _mix(h, text.unicode_at(i))
	return h & 0x7FFFFFFF


static func rng_for(values: Array) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash_ints(values)
	return rng


static func rng_for_salt(values: Array, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash_ints(values, salt)
	return rng
