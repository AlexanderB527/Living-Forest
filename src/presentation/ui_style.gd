extends RefCounted
## Shared palette and Control factories for the Living Forest UI.
## Original dark-green panels, light text, green CTA; touch targets >= 48 dp (~96 px at 720 px width).

const BG := Color("0b1a14")
const PANEL := Color("12291f")
const PANEL_SOLID := Color("12291f")
const PANEL_BORDER := Color("4f8a64")
const TEXT := Color("f4f0df")
const TEXT_MUTED := Color("a3bca9")
const CTA := Color("57b84a")
const CTA_HOVER := Color("69c95b")
const CTA_PRESSED := Color("3f9437")
const CTA_TEXT := Color("0b1a14")
const ACCENT := Color("e8b25a")
const DANGER := Color("d1664f")
const DANGER_BG := Color("3a2019")
const CARD := Color("173326")
const CARD_SELECTED := Color("1e4a31")
const CARD_BORDER := Color("528f6a")
const SELECTED_BORDER := Color("8fe07a")

const TOUCH_MIN := 96.0


static func flat_style(bg: Color, border: Color, radius: int = 24, border_width: int = 2, margin_h: int = 20, margin_v: int = 14) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_h
	style.content_margin_right = margin_h
	style.content_margin_top = margin_v
	style.content_margin_bottom = margin_v
	style.anti_aliasing = true
	return style


static func panel_style(bg: Color = PANEL, border: Color = PANEL_BORDER, radius: int = 32, margin: int = 24) -> StyleBoxFlat:
	return flat_style(bg, border, radius, 2, margin, margin)


static func make_label(text_value: String, font_size: int = 30, color: Color = TEXT, node_name: String = "") -> Label:
	var label := Label.new()
	if node_name != "":
		label.name = node_name
	label.text = text_value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


static func style_button(button: Button, kind: String = "secondary", min_height: float = TOUCH_MIN) -> void:
	button.custom_minimum_size = Vector2(0.0, min_height)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", 30)
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", TEXT)
	button.add_theme_color_override("font_pressed_color", TEXT)
	button.add_theme_color_override("font_focus_color", TEXT)
	button.add_theme_color_override("font_disabled_color", Color(TEXT, 0.45))
	var normal: StyleBoxFlat
	var hover: StyleBoxFlat
	var pressed: StyleBoxFlat
	var border: Color
	match kind:
		"primary":
			normal = flat_style(CTA, CTA, 32, 0, 28, 18)
			hover = flat_style(CTA_HOVER, CTA_HOVER, 32, 0, 28, 18)
			pressed = flat_style(CTA_PRESSED, CTA_PRESSED, 32, 0, 28, 18)
			border = CTA
			button.add_theme_color_override("font_color", CTA_TEXT)
			button.add_theme_color_override("font_hover_color", CTA_TEXT)
			button.add_theme_color_override("font_pressed_color", CTA_TEXT)
			button.add_theme_color_override("font_focus_color", CTA_TEXT)
		"danger":
			normal = flat_style(DANGER_BG, DANGER, 32, 2, 28, 18)
			hover = flat_style(Color("4a271e"), DANGER, 32, 3, 28, 18)
			pressed = flat_style(Color("2b1611"), DANGER, 32, 3, 28, 18)
			border = DANGER
		"ghost":
			normal = flat_style(Color(PANEL, 0.0), PANEL_BORDER, 32, 2, 28, 18)
			hover = flat_style(CARD, CARD_BORDER, 32, 2, 28, 18)
			pressed = flat_style(CARD_SELECTED, SELECTED_BORDER, 32, 2, 28, 18)
			border = PANEL_BORDER
		_:
			normal = flat_style(CARD, CARD_BORDER, 32, 2, 28, 18)
			hover = flat_style(CARD_SELECTED, SELECTED_BORDER, 32, 2, 28, 18)
			pressed = flat_style(CARD_SELECTED, SELECTED_BORDER, 32, 3, 28, 18)
			border = CARD_BORDER
	var focus_style := flat_style(Color(0, 0, 0, 0), SELECTED_BORDER, 32, 3, 28, 18)
	var disabled_style := flat_style(Color(CARD, 0.5), Color(border, 0.4), 32, 2, 28, 18)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", focus_style)
	button.add_theme_stylebox_override("disabled", disabled_style)


static func make_button(text_value: String, kind: String = "secondary", node_name: String = "", min_height: float = TOUCH_MIN) -> Button:
	var button := Button.new()
	if node_name != "":
		button.name = node_name
	button.text = text_value
	button.clip_text = false
	style_button(button, kind, min_height)
	return button


static func make_chip(text_value: String, selected: bool, node_name: String = "") -> Button:
	var chip := make_button(text_value, "secondary" if not selected else "primary", node_name)
	if selected:
		chip.add_theme_color_override("font_color", CTA_TEXT)
		chip.add_theme_color_override("font_hover_color", CTA_TEXT)
		chip.add_theme_color_override("font_pressed_color", CTA_TEXT)
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return chip
