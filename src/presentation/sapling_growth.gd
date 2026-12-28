extends Control
## Original procedural low-poly sapling preview drawn with polygons.
## Used on the focus screen (growth follows focus progress) and in species cards.
## It is a stage 002 UI illustration; the 3D diorama baseline is a later stage.

const SPECIES := {
	"pine": {"name": "Сосна", "shape": "conifer", "dark": Color("2c6f43"), "mid": Color("3f9152"), "light": Color("63b063"), "trunk": Color("7a5236"), "tiers": 3},
	"spruce": {"name": "Ель", "shape": "conifer", "dark": Color("1f5f3d"), "mid": Color("2d7a4a"), "light": Color("4b9a5f"), "trunk": Color("5f4530"), "tiers": 4},
	"oak": {"name": "Дуб", "shape": "broad", "dark": Color("357242"), "mid": Color("4a8f4c"), "light": Color("6aad5c"), "trunk": Color("6b4a2f")},
	"birch": {"name": "Берёза", "shape": "slender", "dark": Color("6aa85a"), "mid": Color("8cc96a"), "light": Color("b2dd82"), "trunk": Color("e6e0cd")},
	"maple": {"name": "Клён", "shape": "broad", "dark": Color("b56b2e"), "mid": Color("d98b3a"), "light": Color("e8b45c"), "trunk": Color("6e4f38")},
	"willow": {"name": "Ива", "shape": "weeping", "dark": Color("4f8f6a"), "mid": Color("69a97c"), "light": Color("8cc794"), "trunk": Color("5d4a33")},
	"larch": {"name": "Лиственница", "shape": "conifer", "dark": Color("5e9e4e"), "mid": Color("7cb85e"), "light": Color("9fd07a"), "trunk": Color("7d5a3d"), "tiers": 3},
	"rowan": {"name": "Рябина", "shape": "broad", "dark": Color("3d7a45"), "mid": Color("4f9352"), "light": Color("6fb068"), "trunk": Color("6e5540"), "berries": Color("e0783a")},
	"cherry": {"name": "Сакура", "shape": "broad", "dark": Color("d98aa0"), "mid": Color("e8a0b4"), "light": Color("f3c3cf"), "trunk": Color("5a4335")},
}

const WITHER_DARK := Color("7d6b45")
const WITHER_LIGHT := Color("a08a58")

@export var species_id := "pine":
	set(value):
		species_id = value
		queue_redraw()

## 0.0 = freshly planted sprout, 1.0 = grown sapling.
@export_range(0.0, 1.0) var growth := 0.0:
	set(value):
		growth = clampf(value, 0.0, 1.0)
		queue_redraw()

## 0.0 = healthy, 1.0 = fully withered (brief cancel feedback).
@export_range(0.0, 1.0) var wither := 0.0:
	set(value):
		wither = clampf(value, 0.0, 1.0)
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if size.x < 8.0 or size.y < 8.0:
		return
	var data: Dictionary = SPECIES.get(species_id, SPECIES["pine"])
	var center_x := size.x * 0.5
	var base_y := size.y * 0.9
	var healthy := 1.0 - wither
	var full_height := size.y * 0.72 * (0.32 + 0.68 * growth)
	full_height *= 1.0 - 0.18 * wither
	var width := size.x * 0.72 * (0.55 + 0.45 * growth)

	if growth < 0.14:
		_draw_sprout(center_x, base_y, full_height, data, healthy)
		return

	var trunk_h := full_height * 0.3
	var trunk_w := maxf(4.0, width * 0.12)
	var trunk_color := _wither_color(data["trunk"], healthy)
	if data["shape"] == "slender":
		# birch-like white trunk with dark dashes
		draw_colored_polygon(PackedVector2Array([
			Vector2(center_x - trunk_w * 0.5, base_y),
			Vector2(center_x - trunk_w * 0.35, base_y - trunk_h),
			Vector2(center_x + trunk_w * 0.35, base_y - trunk_h),
			Vector2(center_x + trunk_w * 0.5, base_y),
		]), trunk_color)
		var dash_color := Color(0.25, 0.22, 0.18, 0.75 * healthy)
		for i in 3:
			var dy := base_y - trunk_h * (0.2 + 0.28 * float(i))
			draw_line(Vector2(center_x - trunk_w * 0.35, dy), Vector2(center_x + trunk_w * 0.15, dy), dash_color, 2.0)
	else:
		draw_colored_polygon(PackedVector2Array([
			Vector2(center_x - trunk_w * 0.55, base_y),
			Vector2(center_x - trunk_w * 0.35, base_y - trunk_h),
			Vector2(center_x + trunk_w * 0.35, base_y - trunk_h),
			Vector2(center_x + trunk_w * 0.55, base_y),
		]), trunk_color)

	match data["shape"]:
		"conifer":
			_draw_conifer(center_x, base_y - full_height, width, full_height - trunk_h * 0.55, data, healthy)
		"slender":
			_draw_broad(center_x, base_y - trunk_h, width * 0.72, full_height * 0.6, data, healthy, 3)
		"weeping":
			_draw_weeping(center_x, base_y - trunk_h, width * 0.95, full_height * 0.62, data, healthy)
		_:
			_draw_broad(center_x, base_y - trunk_h, width, full_height * 0.62, data, healthy, 4)

	if data.has("berries"):
		var berry_color := _wither_color(data["berries"], healthy)
		var ground_y := base_y - trunk_h - full_height * 0.28
		for offset in [Vector2(-0.28, 0.18), Vector2(0.22, 0.02), Vector2(-0.1, -0.12), Vector2(0.08, 0.28), Vector2(0.32, 0.24)]:
			draw_circle(Vector2(center_x + offset.x * width, ground_y + offset.y * full_height * 0.5), maxf(3.0, width * 0.035), berry_color)


func _draw_sprout(center_x: float, base_y: float, height: float, data: Dictionary, healthy: float) -> void:
	var stem_color := _wither_color(data["trunk"], healthy)
	var leaf_color := _wither_color(data["mid"], healthy)
	var top := Vector2(center_x, base_y - maxf(height * 1.4, 22.0))
	draw_line(Vector2(center_x, base_y), top, stem_color, 4.0)
	var leaf_len := maxf(16.0, height * 0.7)
	draw_colored_polygon(PackedVector2Array([
		top,
		top + Vector2(-leaf_len, -leaf_len * 0.55),
		top + Vector2(-leaf_len * 0.25, leaf_len * 0.15),
	]), leaf_color)
	draw_colored_polygon(PackedVector2Array([
		top,
		top + Vector2(leaf_len, -leaf_len * 0.4),
		top + Vector2(leaf_len * 0.3, leaf_len * 0.2),
	]), _wither_color(data["light"], healthy))


func _draw_conifer(center_x: float, top_y: float, width: float, height: float, data: Dictionary, healthy: float) -> void:
	var tiers: int = int(data.get("tiers", 3))
	var colors := [_wither_color(data["dark"], healthy), _wither_color(data["mid"], healthy), _wither_color(data["light"], healthy)]
	for i in tiers:
		var t := float(i) / float(maxi(tiers - 1, 1))
		var tier_bottom := top_y + height * (0.42 + 0.58 * t)
		var tier_top := top_y + height * (0.0 + 0.34 * t)
		var half_w := width * (0.38 + 0.62 * t)
		draw_colored_polygon(PackedVector2Array([
			Vector2(center_x, tier_top),
			Vector2(center_x - half_w, tier_bottom),
			Vector2(center_x + half_w, tier_bottom),
		]), colors[i % colors.size()])
		# lit right facet for a faceted low-poly look
		draw_colored_polygon(PackedVector2Array([
			Vector2(center_x, tier_top),
			Vector2(center_x, tier_bottom),
			Vector2(center_x + half_w, tier_bottom),
		]), Color(colors[(i + 1) % colors.size()], 0.55))


func _draw_broad(center_x: float, top_y: float, width: float, height: float, data: Dictionary, healthy: float, sides: int) -> void:
	var cy := top_y - height * 0.42
	var rx := width * 0.5
	var ry := height * 0.55
	var points: Array[Vector2] = []
	for i in sides * 2:
		var angle := -PI * 0.5 + PI * float(i) / float(sides)
		var wobble := 1.0 if i % 2 == 0 else 0.82
		points.append(Vector2(center_x + cos(angle) * rx * wobble, cy + sin(angle) * ry * wobble))
	var dark := _wither_color(data["dark"], healthy)
	var mid := _wither_color(data["mid"], healthy)
	var light := _wither_color(data["light"], healthy)
	draw_colored_polygon(PackedVector2Array(points), dark)
	# faceted canopy: upper-left lit cluster, right mid tones
	var lit := PackedVector2Array()
	var shade := PackedVector2Array()
	for i in points.size():
		var scaled := Vector2(center_x, cy) + (points[i] - Vector2(center_x, cy)) * 0.86
		if i < sides:
			lit.append(scaled)
		else:
			shade.append(scaled)
	draw_colored_polygon(lit, mid)
	draw_colored_polygon(shade, Color(dark, 0.75))
	# small top highlight facet
	var top_points := PackedVector2Array()
	for i in 3:
		var a := -PI * 0.85 + 0.45 * float(i)
		top_points.append(Vector2(center_x - rx * 0.18 + cos(a) * rx * 0.42, cy - ry * 0.28 + sin(a) * ry * 0.38))
	draw_colored_polygon(top_points, light)


func _draw_weeping(center_x: float, top_y: float, width: float, height: float, data: Dictionary, healthy: float) -> void:
	var cy := top_y - height * 0.5
	var dark := _wither_color(data["dark"], healthy)
	var mid := _wither_color(data["mid"], healthy)
	var light := _wither_color(data["light"], healthy)
	var crown := PackedVector2Array([
		Vector2(center_x, cy - height * 0.42),
		Vector2(center_x - width * 0.34, cy - height * 0.18),
		Vector2(center_x - width * 0.48, cy + height * 0.12),
		Vector2(center_x - width * 0.28, cy + height * 0.06),
		Vector2(center_x - width * 0.42, cy + height * 0.3),
		Vector2(center_x, cy + height * 0.12),
		Vector2(center_x + width * 0.42, cy + height * 0.3),
		Vector2(center_x + width * 0.28, cy + height * 0.06),
		Vector2(center_x + width * 0.48, cy + height * 0.12),
		Vector2(center_x + width * 0.34, cy - height * 0.18),
	])
	draw_colored_polygon(crown, mid)
	draw_colored_polygon(PackedVector2Array([
		Vector2(center_x, cy - height * 0.42),
		Vector2(center_x - width * 0.34, cy - height * 0.18),
		Vector2(center_x - width * 0.12, cy + height * 0.05),
	]), light)
	draw_colored_polygon(PackedVector2Array([
		Vector2(center_x, cy - height * 0.42),
		Vector2(center_x + width * 0.34, cy - height * 0.18),
		Vector2(center_x + width * 0.12, cy + height * 0.08),
	]), dark)


func _wither_color(color: Color, _healthy: float) -> Color:
	if wither <= 0.001:
		return color
	var target := WITHER_DARK if color.get_luminance() < 0.4 else WITHER_LIGHT
	return Color(color.lerp(target, wither), color.a * (1.0 - 0.45 * wither))
