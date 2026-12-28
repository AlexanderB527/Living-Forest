extends RefCounted
## Computes safe-area insets in viewport pixels so content avoids notches and system bars.
## Returns zero on desktop/headless; caps insets so a bogus report cannot push content off-screen.


static func margins(viewport_size: Vector2) -> Dictionary:
	var zero := {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}
	if DisplayServer.get_name() == "headless":
		return zero
	var screen_size := Vector2(DisplayServer.screen_get_size())
	if screen_size.x <= 0.0 or screen_size.y <= 0.0:
		return zero
	if not OS.has_feature("mobile"):
		return zero
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return zero
	var scale_x := viewport_size.x / screen_size.x
	var scale_y := viewport_size.y / screen_size.y
	var max_inset := 96.0
	return {
		"left": clampf(float(safe.position.x) * scale_x, 0.0, max_inset),
		"top": clampf(float(safe.position.y) * scale_y, 0.0, max_inset),
		"right": clampf(float(screen_size.x - float(safe.end.x)) * scale_x, 0.0, max_inset),
		"bottom": clampf(float(screen_size.y - float(safe.end.y)) * scale_y, 0.0, max_inset),
	}
