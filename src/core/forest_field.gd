extends RefCounted
class_name ForestField
## Глобальные детерминированные поля мира (высота, вода, скалы, биом, уклон) как функции
## мировых координат (x, z) и (seed, generator_version). Без времени/рендера/состояния.
## Бесшовность между чанками: значения зависят только от мировых координат.

const WATER_LEVEL := -0.12
const MEADOW_FULL_R := 2.5
const MEADOW_BLEND_R := 4.5
const WATER_FREE_R := 3.0
const ROCK_FREE_R := 1.5
const SHORE_DISTANCE := 1.0
const ROCK_NEAR_DISTANCE := 0.9
const HILL_HEIGHT := 0.35
const SLOPE_EPS := 0.25
const MAX_ROCK_RADIUS := 0.9
## Стартовый пруд в одном из углов ring1 (вне центральной поляны r<=3.0).
const POND_INNER := 3.0
const POND_CENTER := 3.6
const POND_CORE_R := 0.40
const POND_OUTER_R := 0.50
const POND_BOTTOM := -0.24

static var _rock_cache_seed: int = -2147483647
static var _rock_cache_version: int = -1
static var _rock_cache: Dictionary = {}
static var _pond_corner_seed: int = -2147483647
static var _pond_corner_version: int = -1
static var _pond_sx: float = 1.0
static var _pond_sz: float = 1.0


static func _lattice(ix: int, iz: int, seed_value: int, version: int, salt: int) -> float:
	var h: int = ForestHash.hash_ints5(seed_value, version, ix, iz, salt)
	return float(h & 0xFFFF) / 65535.0


static func _value_noise(x: float, z: float, seed_value: int, version: int, salt: int) -> float:
	var x0: float = floor(x)
	var z0: float = floor(z)
	var ix: int = int(x0)
	var iz: int = int(z0)
	var fx: float = x - x0
	var fz: float = z - z0
	var u: float = fx * fx * (3.0 - 2.0 * fx)
	var v: float = fz * fz * (3.0 - 2.0 * fz)
	var a: float = _lattice(ix, iz, seed_value, version, salt)
	var b: float = _lattice(ix + 1, iz, seed_value, version, salt)
	var c: float = _lattice(ix, iz + 1, seed_value, version, salt)
	var d: float = _lattice(ix + 1, iz + 1, seed_value, version, salt)
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


static func _pond_depth(x: float, z: float, seed_value: int, version: int) -> float:
	if maxf(absf(x), absf(z)) <= POND_INNER:
		return 0.0
	if seed_value != _pond_corner_seed or version != _pond_corner_version:
		var corner: int = ForestHash.hash_ints([seed_value, version, 733]) & 3
		# Задний угол (-1,-1) скрыт плитой/фоном в фиксированной изометрии — переносим в передний.
		if corner == 3:
			corner = 0
		_pond_sx = -1.0 if (corner & 1) != 0 else 1.0
		_pond_sz = -1.0 if (corner & 2) != 0 else 1.0
		_pond_corner_seed = seed_value
		_pond_corner_version = version
	var u: float = x * _pond_sx
	var v: float = z * _pond_sz
	if u <= POND_INNER or v <= POND_INNER:
		return 0.0
	var d: float = sqrt((u - POND_CENTER) * (u - POND_CENTER) + (v - POND_CENTER) * (v - POND_CENTER))
	if d >= POND_OUTER_R:
		return 0.0
	if d <= POND_CORE_R:
		return 1.0
	return 1.0 - smoothstep(POND_CORE_R, POND_OUTER_R, d)


static func height_at(x: float, z: float, seed_value: int, version: int = ForestConfig.GENERATOR_VERSION) -> float:
	var n1: float = _value_noise(x * 0.14, z * 0.14, seed_value, version, 21)
	var n2: float = _value_noise(x * 0.31, z * 0.31, seed_value, version, 22)
	var n3: float = _value_noise(x * 0.67, z * 0.67, seed_value, version, 23)
	var combined: float = 0.58 * n1 + 0.29 * n2 + 0.13 * n3
	var outer: float = 0.78 * combined - 0.25 # [-0.25, 0.53]
	var meadow: float = 0.15 * _value_noise(x * 0.45, z * 0.45, seed_value, version, 24)
	var r: float = max(absf(x), absf(z))
	var t: float = smoothstep(MEADOW_FULL_R, MEADOW_BLEND_R, r)
	var base: float = lerpf(meadow, outer, t)
	var depth: float = _pond_depth(x, z, seed_value, version)
	if depth > 0.0:
		return lerpf(base, POND_BOTTOM, depth)
	return base


static func _is_water(x: float, z: float, seed_value: int, version: int) -> bool:
	if max(absf(x), absf(z)) <= WATER_FREE_R:
		return false
	return height_at(x, z, seed_value, version) < WATER_LEVEL


static func is_water(x: float, z: float, seed_value: int, version: int = ForestConfig.GENERATOR_VERSION) -> bool:
	return _is_water(x, z, seed_value, version)


static func _near_water(x: float, z: float, radius: float, seed_value: int, version: int) -> bool:
	# 4 стороны (достаточно для береговой полосы и проверки отступа).
	for i in range(4):
		var angle: float = TAU * float(i) / 4.0
		if _is_water(x + cos(angle) * radius, z + sin(angle) * radius, seed_value, version):
			return true
	return false


static func rock_clusters_for_chunk(seed_value: int, version: int, cx: int, cz: int) -> Array:
	# Детерминированные кластеры скал чанка: [{x, z, radius}], только на суше вне центральной поляны.
	if seed_value != _rock_cache_seed or version != _rock_cache_version:
		_rock_cache.clear()
		_rock_cache_seed = seed_value
		_rock_cache_version = version
	var key := Vector2i(cx, cz)
	if _rock_cache.has(key):
		return _rock_cache[key]
	if _rock_cache.size() > 12000:
		_rock_cache.clear()
	var clusters: Array = []
	var roll: int = ForestHash.hash_ints([seed_value, version, cx, cz, 501]) % 10
	var count: int = 0
	if roll < 4:
		count = 0
	elif roll < 8:
		count = 1
	else:
		count = 2
	for i in range(count):
		var rng: RandomNumberGenerator = ForestHash.rng_for([seed_value, version, cx, cz, 502, i])
		var px: float = float(cx) * ForestConfig.CHUNK_SIZE_M + rng.randf_range(0.4, ForestConfig.CHUNK_SIZE_M - 0.4)
		var pz: float = float(cz) * ForestConfig.CHUNK_SIZE_M + rng.randf_range(0.4, ForestConfig.CHUNK_SIZE_M - 0.4)
		var radius: float = rng.randf_range(0.35, MAX_ROCK_RADIUS)
		# Не в воде и не в центральной поляне (включая радиус).
		if _is_water(px, pz, seed_value, version):
			continue
		if absf(px) <= ROCK_FREE_R + radius and absf(pz) <= ROCK_FREE_R + radius:
			continue
		var water_overlap := false
		for i2 in range(4):
			var angle: float = TAU * float(i2) / 4.0
			if _is_water(px + cos(angle) * radius, pz + sin(angle) * radius, seed_value, version):
				water_overlap = true
				break
		if water_overlap:
			continue
		clusters.append({"x": px, "z": pz, "radius": radius})
	_rock_cache[key] = clusters
	return clusters


static func is_rock(x: float, z: float, seed_value: int, version: int = ForestConfig.GENERATOR_VERSION) -> bool:
	if absf(x) <= ROCK_FREE_R and absf(z) <= ROCK_FREE_R:
		return false
	var cx: int = int(floor(x / ForestConfig.CHUNK_SIZE_M))
	var cz: int = int(floor(z / ForestConfig.CHUNK_SIZE_M))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var clusters: Array = rock_clusters_for_chunk(seed_value, version, cx + dx, cz + dz)
			for cluster in clusters:
				var ddx: float = x - float(cluster.x)
				var ddz: float = z - float(cluster.z)
				if ddx * ddx + ddz * ddz <= float(cluster.radius) * float(cluster.radius):
					return true
	return false


static func _near_rock(x: float, z: float, radius: float, seed_value: int, version: int) -> bool:
	for i in range(4):
		var angle: float = TAU * float(i) / 4.0
		if is_rock(x + cos(angle) * radius, z + sin(angle) * radius, seed_value, version):
			return true
	return false


static func slope_at(x: float, z: float, seed_value: int, version: int = ForestConfig.GENERATOR_VERSION) -> float:
	var e: float = SLOPE_EPS
	var dx: float = (height_at(x + e, z, seed_value, version) - height_at(x - e, z, seed_value, version)) / (2.0 * e)
	var dz: float = (height_at(x, z + e, seed_value, version) - height_at(x, z - e, seed_value, version)) / (2.0 * e)
	return sqrt(dx * dx + dz * dz)


static func nature_at(x: float, z: float, seed_value: int, version: int = ForestConfig.GENERATOR_VERSION) -> Dictionary:
	# Лёгкий вариант surface_at без уклона (для подлеска/проверок биома).
	var h: float = height_at(x, z, seed_value, version)
	if _is_water(x, z, seed_value, version):
		return {"height": h, "kind": "water", "biome": "shore"}
	if is_rock(x, z, seed_value, version):
		return {"height": h, "kind": "rock", "biome": "rocky"}
	var r: float = max(absf(x), absf(z))
	if _near_water(x, z, SHORE_DISTANCE, seed_value, version):
		return {"height": h, "kind": "shore", "biome": "shore"}
	var biome := "forest"
	if r <= MEADOW_FULL_R:
		biome = "meadow"
	elif _near_rock(x, z, ROCK_NEAR_DISTANCE, seed_value, version):
		biome = "rocky"
	elif h > HILL_HEIGHT:
		biome = "hill"
	return {"height": h, "kind": "land", "biome": biome}


static func surface_at(x: float, z: float, seed_value: int, version: int = ForestConfig.GENERATOR_VERSION) -> Dictionary:
	var nature: Dictionary = nature_at(x, z, seed_value, version)
	nature["slope"] = slope_at(x, z, seed_value, version)
	return nature


static func clear_cache() -> void:
	_rock_cache.clear()
	_rock_cache_seed = -2147483647
	_rock_cache_version = -1
	_pond_corner_seed = -2147483647
	_pond_corner_version = -1
