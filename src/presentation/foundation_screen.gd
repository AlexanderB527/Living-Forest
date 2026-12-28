extends CanvasLayer

const TITLE_TEXT := "Living Forest"


func _ready() -> void:
	_build_screen()


func _build_screen() -> void:
	var screen := Control.new()
	screen.name = "Screen"
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(screen)

	var title := _make_label(TITLE_TEXT, "Title", 40)
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.offset_left = 24.0
	title.offset_top = 56.0
	title.offset_right = -24.0
	title.offset_bottom = 112.0
	screen.add_child(title)

	var subtitle := _make_label("Фундамент · этап 001", "Subtitle", 20)
	subtitle.set_anchors_preset(Control.PRESET_TOP_WIDE)
	subtitle.offset_left = 24.0
	subtitle.offset_top = 116.0
	subtitle.offset_right = -24.0
	subtitle.offset_bottom = 148.0
	screen.add_child(subtitle)

	var placeholder := _make_label("Пустая диорама", "DioramaPlaceholder", 18)
	placeholder.set_anchors_preset(Control.PRESET_CENTER_TOP)
	placeholder.offset_left = -160.0
	placeholder.offset_top = 780.0
	placeholder.offset_right = 160.0
	placeholder.offset_bottom = 820.0
	placeholder.modulate = Color(1.0, 1.0, 1.0, 0.65)
	screen.add_child(placeholder)

	var footer := _make_label("Таймер, лес и статистика — этапы 002–006", "Footer", 16)
	footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 24.0
	footer.offset_top = -92.0
	footer.offset_right = -24.0
	footer.offset_bottom = -56.0
	screen.add_child(footer)


func _make_label(text_value: String, node_name: String, font_size: int) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text_value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("f4f0df"))
	return label
