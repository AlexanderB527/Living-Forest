class_name AnimalShapes
extends RefCounted
## Stage 005: процедурные low-poly животные (13 видов), оригинальные, без внешних ассетов.
## Модель ориентирована вперёд по +X, стоит на y=0. Возвращает части: body/head/legs (ArrayMesh|null).
## Бюджет: заяц <=180, лиса <=260, олень <=380, каталог <=300 треугольников.

const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")

const COLORS := {
	"rabbit": [Color("A98E6E"), Color("C9B394"), Color("E9E2D2")],
	"fox": [Color("C56A2E"), Color("E08A45"), Color("F2E6D0")],
	"deer": [Color("8C5C38"), Color("B07A4C"), Color("E6D3B0")],
	"butterfly": [Color("E59A3A"), Color("F2C14E"), Color("6B4A8C")],
	"small_bird": [Color("6D8CA8"), Color("9BB6CC"), Color("E8B85A")],
	"squirrel": [Color("9A5A32"), Color("C47C45"), Color("E7D5B8")],
	"hedgehog": [Color("6E5540"), Color("8C6E54"), Color("D9C2A0")],
	"owl": [Color("7D6448"), Color("A58A66"), Color("EDE2C8")],
	"duck": [Color("8A7450"), Color("B3986A"), Color("E8B93E")],
	"boar": [Color("59483B"), Color("7A6454"), Color("E4D8C2")],
	"elk": [Color("6F4E33"), Color("946B46"), Color("DCC6A4")],
	"wolf": [Color("70757D"), Color("9BA1AA"), Color("D8DCE0")],
	"bear": [Color("5A4030"), Color("7D5B42"), Color("C9B08C")],
}

const TRI_BUDGETS := {"rabbit": 180, "fox": 260, "deer": 380, "default": 300}
const SIZES := {"rabbit": 0.45, "fox": 0.85, "deer": 1.5}

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func budget_for(species: String) -> int:
	return int(TRI_BUDGETS.get(species, TRI_BUDGETS["default"]))


static func _colors(species: String, variation: int) -> Array:
	var base: Array = COLORS.get(species, COLORS["rabbit"])
	var tint: float = 0.92 + float(variation) * 0.05
	return [base[0].darkened(0.02) * Color(tint, tint, tint, 1.0), base[1] * Color(tint, tint, tint, 1.0), base[2]]


static func _add_blob(builder, center: Vector3, radii: Vector3, low: Color, high: Color, rng: RandomNumberGenerator, jitter: float = 0.13) -> void:
	LFLowPolyScript.add_icosahedron(builder, center, radii, rng, low, high, jitter, rng.randf() * TAU)


static func _add_box(builder, center: Vector3, half: Vector3, color: Color, rng: RandomNumberGenerator) -> void:
	var c: Color = color.lightened(rng.randf_range(-0.04, 0.05))
	var x0 := center.x - half.x
	var x1 := center.x + half.x
	var y0 := center.y - half.y
	var y1 := center.y + half.y
	var z0 := center.z - half.z
	var z1 := center.z + half.z
	var p000 := Vector3(x0, y0, z0)
	var p100 := Vector3(x1, y0, z0)
	var p010 := Vector3(x0, y1, z0)
	var p110 := Vector3(x1, y1, z0)
	var p001 := Vector3(x0, y0, z1)
	var p101 := Vector3(x1, y0, z1)
	var p011 := Vector3(x0, y1, z1)
	var p111 := Vector3(x1, y1, z1)
	builder.add_quad(p000, p100, p110, p010, c, Vector3(0, 0, -1))
	builder.add_quad(p001, p011, p111, p101, c, Vector3(0, 0, 1))
	builder.add_quad(p000, p001, p101, p100, c.darkened(0.05), Vector3(0, -1, 0))
	builder.add_quad(p010, p110, p111, p011, c.lightened(0.05), Vector3(0, 1, 0))
	builder.add_quad(p000, p010, p011, p001, c.darkened(0.02), Vector3(-1, 0, 0))
	builder.add_quad(p100, p101, p111, p110, c.darkened(0.02), Vector3(1, 0, 0))


static func _add_pyramid(builder, base_center: Vector3, half_x: float, half_z: float, height: float, color: Color, rng: RandomNumberGenerator, tip_offset: Vector3 = Vector3.ZERO) -> void:
	var c: Color = color.lightened(rng.randf_range(-0.04, 0.05))
	var p0 := base_center + Vector3(-half_x, 0, -half_z)
	var p1 := base_center + Vector3(half_x, 0, -half_z)
	var p2 := base_center + Vector3(half_x, 0, half_z)
	var p3 := base_center + Vector3(-half_x, 0, half_z)
	var tip := base_center + Vector3(0, height, 0) + tip_offset
	builder.add_tri(p0, p1, tip, c, Vector3(0, 0.2, -1))
	builder.add_tri(p1, p2, tip, c.lightened(0.04), Vector3(1, 0.2, 0))
	builder.add_tri(p2, p3, tip, c.darkened(0.03), Vector3(0, 0.2, 1))
	builder.add_tri(p3, p0, tip, c.darkened(0.06), Vector3(-1, 0.2, 0))
	builder.add_quad(p0, p3, p2, p1, c.darkened(0.1), Vector3.DOWN)


static func _add_legs(builder, positions: Array, top_y: float, bottom_y: float, thickness: float, color: Color, rng: RandomNumberGenerator) -> void:
	var mid_y: float = (top_y + bottom_y) * 0.5
	var half_h: float = absf(top_y - bottom_y) * 0.5
	for pos in positions:
		_add_box(builder, Vector3(float(pos[0]), mid_y, float(pos[1])), Vector3(thickness, half_h, thickness), color, rng)


static func build(species: String, variation_seed: int = 0) -> Dictionary:
	var variant: int = absi(variation_seed) % 3
	var key := "%s:%d" % [species, variant]
	if _cache.has(key):
		return _cache[key]
	var sp: String = species if COLORS.has(species) else "rabbit"
	var colors: Array = _colors(sp, variant)
	var low: Color = colors[0]
	var mid: Color = colors[1]
	var light: Color = colors[2]
	var cfg: Dictionary = WildlifeConfig.get_species(sp)
	var size_m: float = float(cfg.get("size_m", SIZES.get(sp, 0.5)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 9100 + absi(ForestHash.hash_string(sp)) % 1000 + variant * 37
	var body = LFLowPolyScript.begin()
	var head = LFLowPolyScript.begin()
	var legs = LFLowPolyScript.begin()
	var has_head := true
	var has_legs := true

	match sp:
		"rabbit":
			var s: float = size_m
			_add_blob(body, Vector3(0.0, 0.30 * s, 0.0), Vector3(0.30 * s, 0.21 * s, 0.20 * s), low, mid, rng)
			_add_blob(body, Vector3(-0.30 * s, 0.34 * s, 0.0), Vector3(0.075 * s, 0.075 * s, 0.075 * s), light, light, rng, 0.08)
			_add_blob(head, Vector3(0.27 * s, 0.46 * s, 0.0), Vector3(0.145 * s, 0.13 * s, 0.125 * s), mid, light, rng)
			_add_pyramid(head, Vector3(0.24 * s, 0.55 * s, -0.06 * s), 0.035 * s, 0.025 * s, 0.26 * s, mid, rng, Vector3(-0.04 * s, 0, -0.02 * s))
			_add_pyramid(head, Vector3(0.24 * s, 0.55 * s, 0.06 * s), 0.035 * s, 0.025 * s, 0.26 * s, mid, rng, Vector3(-0.04 * s, 0, 0.02 * s))
			_add_legs(legs, [[-0.17 * s, -0.10 * s], [-0.17 * s, 0.10 * s], [0.18 * s, -0.10 * s], [0.18 * s, 0.10 * s]], 0.20 * s, 0.0, 0.045 * s, low, rng)
		"fox":
			var s2: float = size_m
			_add_blob(body, Vector3(0.0, 0.34 * s2, 0.0), Vector3(0.34 * s2, 0.17 * s2, 0.15 * s2), low, mid, rng)
			_add_blob(body, Vector3(-0.42 * s2, 0.33 * s2, 0.0), Vector3(0.20 * s2, 0.10 * s2, 0.10 * s2), mid, low, rng, 0.16)
			_add_blob(body, Vector3(-0.58 * s2, 0.34 * s2, 0.0), Vector3(0.075 * s2, 0.065 * s2, 0.065 * s2), light, light, rng, 0.08)
			_add_blob(head, Vector3(0.34 * s2, 0.44 * s2, 0.0), Vector3(0.14 * s2, 0.12 * s2, 0.115 * s2), mid, light, rng)
			_add_pyramid(head, Vector3(0.46 * s2, 0.42 * s2, 0.0), 0.065 * s2, 0.055 * s2, 0.0, light, rng)
			_add_box(head, Vector3(0.47 * s2, 0.41 * s2, 0.0), Vector3(0.09 * s2, 0.045 * s2, 0.05 * s2), mid, rng)
			_add_pyramid(head, Vector3(0.30 * s2, 0.52 * s2, -0.075 * s2), 0.045 * s2, 0.03 * s2, 0.15 * s2, low, rng, Vector3(-0.02 * s2, 0, -0.03 * s2))
			_add_pyramid(head, Vector3(0.30 * s2, 0.52 * s2, 0.075 * s2), 0.045 * s2, 0.03 * s2, 0.15 * s2, low, rng, Vector3(-0.02 * s2, 0, 0.03 * s2))
			_add_legs(legs, [[-0.19 * s2, -0.09 * s2], [-0.19 * s2, 0.09 * s2], [0.20 * s2, -0.09 * s2], [0.20 * s2, 0.09 * s2]], 0.23 * s2, 0.0, 0.042 * s2, low, rng)
		"deer", "elk":
			var s3: float = size_m
			var big: bool = sp == "elk"
			_add_blob(body, Vector3(0.0, 0.52 * s3, 0.0), Vector3(0.31 * s3, 0.14 * s3, 0.115 * s3), low, mid, rng)
			_add_blob(body, Vector3(-0.30 * s3, 0.56 * s3, 0.0), Vector3(0.06 * s3, 0.06 * s3, 0.06 * s3), light, light, rng, 0.08)
			_add_box(body, Vector3(0.30 * s3, 0.64 * s3, 0.0), Vector3(0.055 * s3, 0.13 * s3, 0.055 * s3), mid, rng)
			_add_blob(head, Vector3(0.40 * s3, 0.78 * s3, 0.0), Vector3(0.115 * s3, 0.095 * s3, 0.085 * s3), mid, light, rng)
			_add_box(head, Vector3(0.50 * s3, 0.745 * s3, 0.0), Vector3(0.085 * s3, 0.045 * s3, 0.05 * s3), low, rng)
			_add_pyramid(head, Vector3(0.35 * s3, 0.85 * s3, -0.075 * s3), 0.04 * s3, 0.028 * s3, 0.11 * s3, mid, rng, Vector3(-0.01 * s3, 0, -0.045 * s3))
			_add_pyramid(head, Vector3(0.35 * s3, 0.85 * s3, 0.075 * s3), 0.04 * s3, 0.028 * s3, 0.11 * s3, mid, rng, Vector3(-0.01 * s3, 0, 0.045 * s3))
			# Рога: у части вариаций (самец); у лося — крупнее.
			if variant != 1:
				var horn_h: float = 0.34 * s3 if big else 0.25 * s3
				for side in [-1.0, 1.0]:
					_add_box(head, Vector3(0.37 * s3, 0.92 * s3, 0.085 * s3 * side), Vector3(0.02 * s3, horn_h * 0.5, 0.018 * s3), light, rng)
					_add_box(head, Vector3(0.39 * s3, 0.94 * s3 + horn_h * 0.4, 0.16 * s3 * side), Vector3(0.018 * s3, 0.09 * s3, 0.11 * s3), light, rng)
			_add_legs(legs, [[-0.22 * s3, -0.075 * s3], [-0.22 * s3, 0.075 * s3], [0.22 * s3, -0.075 * s3], [0.22 * s3, 0.075 * s3]], 0.42 * s3, 0.0, 0.034 * s3, low, rng)
		"butterfly":
			var s4: float = size_m * 2.2
			_add_box(body, Vector3(0.0, 0.12, 0.0), Vector3(0.045 * s4, 0.03 * s4, 0.03 * s4), low, rng)
			_add_blob(head, Vector3(0.06 * s4, 0.12, 0.0), Vector3(0.04 * s4, 0.035 * s4, 0.035 * s4), mid, low, rng, 0.08)
			for side in [-1.0, 1.0]:
				# Крылья: плоские ромбы сверху и снизу (видны в изометрии с обеих сторон).
				var w0 := Vector3(0.0, 0.11, 0.0)
				var w1 := Vector3(-0.02 * s4, 0.22 * s4, 0.26 * s4 * side)
				var w2 := Vector3(-0.10 * s4, 0.12, 0.14 * s4 * side)
				var w3 := Vector3(-0.14 * s4, 0.03, 0.22 * s4 * side)
				body.add_quad(w0, w1, w2, w3, mid, Vector3.UP)
				body.add_quad(w3, w2, w1, w0, low, Vector3.DOWN)
				var w4 := Vector3(-0.12 * s4, 0.06, 0.17 * s4 * side)
				body.add_tri(w2, w4, w3, light, Vector3.UP)
				body.add_tri(w3, w4, w2, light.darkened(0.1), Vector3.DOWN)
			has_legs = false
		"small_bird":
			var s5: float = size_m * 1.2
			_add_blob(body, Vector3(0.0, 0.42 * s5, 0.0), Vector3(0.26 * s5, 0.17 * s5, 0.14 * s5), low, mid, rng)
			_add_blob(body, Vector3(-0.28 * s5, 0.43 * s5, 0.0), Vector3(0.13 * s5, 0.045 * s5, 0.07 * s5), low, low, rng, 0.12)
			_add_blob(head, Vector3(0.26 * s5, 0.55 * s5, 0.0), Vector3(0.12 * s5, 0.11 * s5, 0.10 * s5), mid, light, rng)
			_add_pyramid(head, Vector3(0.37 * s5, 0.54 * s5, 0.0), 0.045 * s5, 0.035 * s5, 0.10 * s5, Color("E8B85A"), rng, Vector3(0.06 * s5, 0, 0))
			for side2 in [-1.0, 1.0]:
				body.add_tri(Vector3(0.05 * s5, 0.46 * s5, 0.10 * s5 * side2), Vector3(-0.20 * s5, 0.42 * s5, 0.24 * s5 * side2), Vector3(-0.22 * s5, 0.34 * s5, 0.08 * s5 * side2), low.darkened(0.08), Vector3(0, 0.3, side2).normalized())
			_add_legs(legs, [[-0.04 * s5, 0.0], [0.06 * s5, 0.0]], 0.26 * s5, 0.0, 0.018 * s5, light.darkened(0.2), rng)
		"squirrel":
			var s6: float = size_m
			_add_blob(body, Vector3(0.0, 0.40 * s6, 0.0), Vector3(0.28 * s6, 0.17 * s6, 0.14 * s6), low, mid, rng)
			_add_blob(body, Vector3(-0.26 * s6, 0.66 * s6, 0.0), Vector3(0.16 * s6, 0.26 * s6, 0.11 * s6), mid, low, rng, 0.16)
			_add_blob(head, Vector3(0.26 * s6, 0.54 * s6, 0.0), Vector3(0.125 * s6, 0.115 * s6, 0.11 * s6), mid, light, rng)
			_add_pyramid(head, Vector3(0.22 * s6, 0.63 * s6, -0.06 * s6), 0.035 * s6, 0.025 * s6, 0.10 * s6, low, rng)
			_add_pyramid(head, Vector3(0.22 * s6, 0.63 * s6, 0.06 * s6), 0.035 * s6, 0.025 * s6, 0.10 * s6, low, rng)
			_add_legs(legs, [[-0.14 * s6, -0.08 * s6], [-0.14 * s6, 0.08 * s6], [0.15 * s6, -0.08 * s6], [0.15 * s6, 0.08 * s6]], 0.28 * s6, 0.0, 0.035 * s6, low, rng)
		"hedgehog":
			var s7: float = size_m
			_add_blob(body, Vector3(0.0, 0.22 * s7, 0.0), Vector3(0.34 * s7, 0.20 * s7, 0.24 * s7), low, mid, rng)
			for i in range(5):
				var ang: float = -0.9 + 0.45 * float(i)
				_add_pyramid(body, Vector3(-0.10 * s7, 0.38 * s7, sin(ang) * 0.16 * s7), 0.06 * s7, 0.06 * s7, 0.16 * s7, low.darkened(0.08), rng)
			_add_blob(head, Vector3(0.30 * s7, 0.22 * s7, 0.0), Vector3(0.12 * s7, 0.10 * s7, 0.10 * s7), light, mid, rng)
			_add_pyramid(head, Vector3(0.40 * s7, 0.21 * s7, 0.0), 0.04 * s7, 0.04 * s7, 0.0, light.darkened(0.1), rng)
			_add_legs(legs, [[-0.15 * s7, -0.13 * s7], [-0.15 * s7, 0.13 * s7], [0.16 * s7, -0.13 * s7], [0.16 * s7, 0.13 * s7]], 0.10 * s7, 0.0, 0.035 * s7, low.darkened(0.1), rng)
		"owl":
			var s8: float = size_m
			_add_blob(body, Vector3(0.0, 0.50 * s8, 0.0), Vector3(0.22 * s8, 0.30 * s8, 0.20 * s8), low, mid, rng)
			_add_blob(head, Vector3(0.05 * s8, 0.80 * s8, 0.0), Vector3(0.18 * s8, 0.16 * s8, 0.17 * s8), mid, light, rng)
			for side3 in [-1.0, 1.0]:
				_add_pyramid(head, Vector3(0.03 * s8, 0.92 * s8, 0.10 * s8 * side3), 0.04 * s8, 0.03 * s8, 0.12 * s8, low, rng, Vector3(0, 0, 0.03 * s8 * side3))
				_add_blob(body, Vector3(-0.02 * s8, 0.52 * s8, 0.20 * s8 * side3), Vector3(0.10 * s8, 0.22 * s8, 0.05 * s8), low, mid, rng, 0.1)
			_add_pyramid(head, Vector3(0.22 * s8, 0.78 * s8, 0.0), 0.035 * s8, 0.03 * s8, 0.06 * s8, Color("E8B85A"), rng, Vector3(0.05 * s8, 0, 0))
			_add_legs(legs, [[0.0, -0.07 * s8], [0.0, 0.07 * s8]], 0.24 * s8, 0.0, 0.025 * s8, Color("E8B85A").darkened(0.2), rng)
		"duck":
			var s9: float = size_m * 1.15
			_add_blob(body, Vector3(0.0, 0.30 * s9, 0.0), Vector3(0.34 * s9, 0.16 * s9, 0.19 * s9), low, mid, rng)
			_add_blob(body, Vector3(-0.34 * s9, 0.34 * s9, 0.0), Vector3(0.10 * s9, 0.07 * s9, 0.09 * s9), mid, low, rng, 0.1)
			_add_box(body, Vector3(0.17 * s9, 0.38 * s9, 0.0), Vector3(0.08 * s9, 0.10 * s9, 0.06 * s9), Color("2F6B45"), rng)
			_add_blob(head, Vector3(0.23 * s9, 0.52 * s9, 0.0), Vector3(0.115 * s9, 0.105 * s9, 0.10 * s9), Color("2F6B45"), mid, rng)
			_add_box(head, Vector3(0.35 * s9, 0.50 * s9, 0.0), Vector3(0.075 * s9, 0.03 * s9, 0.05 * s9), Color("E8B93E"), rng)
			for side4 in [-1.0, 1.0]:
				body.add_tri(Vector3(0.02 * s9, 0.36 * s9, 0.14 * s9 * side4), Vector3(-0.18 * s9, 0.33 * s9, 0.22 * s9 * side4), Vector3(-0.20 * s9, 0.28 * s9, 0.10 * s9 * side4), mid.darkened(0.08), Vector3(0, 0.4, side4).normalized())
			_add_legs(legs, [[-0.04 * s9, -0.06 * s9], [0.04 * s9, 0.06 * s9]], 0.18 * s9, 0.0, 0.022 * s9, Color("E8B93E"), rng)
		"boar", "bear":
			var s10: float = size_m
			var bear: bool = sp == "bear"
			var body_h: float = 0.30 * s10 if bear else 0.30 * s10
			_add_blob(body, Vector3(0.0, body_h + 0.24 * s10, 0.0), Vector3(0.36 * s10 if bear else 0.34 * s10, 0.24 * s10, 0.22 * s10), low, mid, rng)
			_add_blob(head, Vector3(0.36 * s10, body_h + 0.22 * s10, 0.0), Vector3(0.18 * s10, 0.16 * s10, 0.15 * s10), mid, light, rng)
			if bear:
				for side5 in [-1.0, 1.0]:
					_add_blob(head, Vector3(0.30 * s10, body_h + 0.37 * s10, 0.11 * s10 * side5), Vector3(0.055 * s10, 0.055 * s10, 0.035 * s10), low, mid, rng, 0.08)
				_add_blob(head, Vector3(0.53 * s10, body_h + 0.19 * s10, 0.0), Vector3(0.06 * s10, 0.045 * s10, 0.05 * s10), light, light, rng, 0.08)
			else:
				_add_box(head, Vector3(0.52 * s10, body_h + 0.18 * s10, 0.0), Vector3(0.09 * s10, 0.06 * s10, 0.065 * s10), light, rng)
				for side6 in [-1.0, 1.0]:
					_add_pyramid(head, Vector3(0.46 * s10, body_h + 0.16 * s10, 0.05 * s10 * side6), 0.018 * s10, 0.018 * s10, 0.11 * s10, Color("E4D8C2"), rng, Vector3(0.02 * s10, 0.07 * s10, 0.04 * s10 * side6))
					_add_pyramid(head, Vector3(0.31 * s10, body_h + 0.36 * s10, 0.10 * s10 * side6), 0.04 * s10, 0.03 * s10, 0.10 * s10, low, rng)
			_add_legs(legs, [[-0.22 * s10, -0.12 * s10], [-0.22 * s10, 0.12 * s10], [0.22 * s10, -0.12 * s10], [0.22 * s10, 0.12 * s10]], body_h + 0.12 * s10, 0.0, 0.058 * s10, low.darkened(0.05), rng)
		"wolf":
			var s11: float = size_m
			_add_blob(body, Vector3(0.0, 0.50 * s11, 0.0), Vector3(0.34 * s11, 0.18 * s11, 0.15 * s11), low, mid, rng)
			_add_blob(body, Vector3(-0.42 * s11, 0.48 * s11, 0.0), Vector3(0.19 * s11, 0.10 * s11, 0.09 * s11), mid, low, rng, 0.15)
			_add_blob(head, Vector3(0.35 * s11, 0.64 * s11, 0.0), Vector3(0.14 * s11, 0.12 * s11, 0.11 * s11), mid, light, rng)
			_add_box(head, Vector3(0.48 * s11, 0.60 * s11, 0.0), Vector3(0.09 * s11, 0.05 * s11, 0.055 * s11), light.darkened(0.08), rng)
			for side7 in [-1.0, 1.0]:
				_add_pyramid(head, Vector3(0.31 * s11, 0.74 * s11, 0.075 * s11 * side7), 0.045 * s11, 0.03 * s11, 0.15 * s11, low, rng, Vector3(-0.02 * s11, 0, 0.02 * s11 * side7))
			_add_legs(legs, [[-0.19 * s11, -0.09 * s11], [-0.19 * s11, 0.09 * s11], [0.20 * s11, -0.09 * s11], [0.20 * s11, 0.09 * s11]], 0.36 * s11, 0.0, 0.045 * s11, low, rng)
		_:
			# fallback rabbit-like generic
			var sf: float = size_m
			_add_blob(body, Vector3(0.0, 0.30 * sf, 0.0), Vector3(0.30 * sf, 0.20 * sf, 0.18 * sf), low, mid, rng)
			_add_blob(head, Vector3(0.28 * sf, 0.46 * sf, 0.0), Vector3(0.14 * sf, 0.12 * sf, 0.12 * sf), mid, light, rng)
			_add_legs(legs, [[-0.16 * sf, -0.09 * sf], [-0.16 * sf, 0.09 * sf], [0.17 * sf, -0.09 * sf], [0.17 * sf, 0.09 * sf]], 0.20 * sf, 0.0, 0.045 * sf, low, rng)

	var body_mesh: ArrayMesh = body.commit()
	var head_mesh: ArrayMesh = head.commit() if has_head else null
	var legs_mesh: ArrayMesh = legs.commit() if has_legs else null
	var tris: int = body.triangle_count()
	if head_mesh != null:
		tris += head.triangle_count()
	if legs_mesh != null:
		tris += legs.triangle_count()
	var result := {
		"species": sp,
		"variation_seed": variation_seed,
		"body": body_mesh,
		"head": head_mesh,
		"legs": legs_mesh,
		"triangles": tris,
		"size_m": size_m,
	}
	_cache[key] = result
	return result
