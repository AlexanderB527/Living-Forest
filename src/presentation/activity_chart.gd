extends Control
## Minimal bar chart for StatisticsScreen (drawn with Control primitives, no external assets).

const UiStyle = preload("res://src/presentation/ui_style.gd")

var _buckets: Array = []
var _period := "day"
var _font: Font
var _has_data := false


func _ready() -> void:
	custom_minimum_size = Vector2(0, 196)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func set_data(buckets: Array, period: String) -> void:
	_buckets = buckets if typeof(buckets) == TYPE_ARRAY else []
	_period = period
	_has_data = false
	for bucket in _buckets:
		if typeof(bucket) == TYPE_DICTIONARY and int(bucket.get("success_ms", 0)) > 0:
			_has_data = true
			break
	queue_redraw()


func _draw() -> void:
	_font = ThemeDB.fallback_font
	var rect := Rect2(Vector2.ZERO, size)
	var pad_left := 10.0
	var pad_right := 10.0
	var pad_top := 10.0
	var pad_bottom := 34.0
	var plot := Rect2(pad_left, pad_top, maxf(10.0, rect.size.x - pad_left - pad_right), maxf(10.0, rect.size.y - pad_top - pad_bottom))
	# baseline
	draw_line(Vector2(plot.position.x, plot.end.y), Vector2(plot.end.x, plot.end.y), Color(UiStyle.PANEL_BORDER), 2.0)
	if _buckets.is_empty() or not _has_data:
		return
	var max_ms := 1
	for bucket in _buckets:
		if typeof(bucket) == TYPE_DICTIONARY:
			max_ms = maxi(max_ms, int(bucket.get("success_ms", 0)))
	var count := _buckets.size()
	var gap := 2.0 if count > 10 else 10.0
	var bar_w: float = maxf(2.0, (plot.size.x - gap * float(count - 1)) / float(count))
	var label_step := 1
	if _period == "day":
		label_step = 3
	elif _period == "month":
		label_step = 5
	for i in count:
		var bucket: Dictionary = _buckets[i] if typeof(_buckets[i]) == TYPE_DICTIONARY else {}
		var value: int = int(bucket.get("success_ms", 0))
		var x := plot.position.x + float(i) * (bar_w + gap)
		var h := 0.0
		if value > 0:
			h = maxf(4.0, plot.size.y * float(value) / float(max_ms))
		if h > 0.0:
			var bar_rect := Rect2(x, plot.end.y - h, bar_w, h)
			draw_rect(bar_rect, UiStyle.CTA, true)
			# lighter cap facet
			draw_rect(Rect2(bar_rect.position.x, bar_rect.position.y, bar_rect.size.x, minf(4.0, bar_rect.size.y)), UiStyle.SELECTED_BORDER, true)
		# labels
		if _font != null and (i % label_step == 0 or (_period == "month" and i == count - 1) or _period == "week"):
			var raw_label := str(bucket.get("label", ""))
			var label := raw_label
			if _period == "day" and raw_label.contains(":"):
				label = raw_label.substr(0, 2)
			elif _period == "month":
				label = raw_label
			var text_size := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
			var lx := x + bar_w * 0.5 - text_size.x * 0.5
			lx = clampf(lx, 0.0, maxf(0.0, rect.size.x - text_size.x))
			draw_string(_font, Vector2(lx, rect.size.y - 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, UiStyle.TEXT_MUTED)
