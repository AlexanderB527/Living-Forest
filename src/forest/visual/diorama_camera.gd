class_name DioramaCamera
extends RefCounted
## Fixed isometric orthographic camera with auto-fit into an effective viewport rectangle.

const YAW_DEG := 45.0
const PITCH_DEG := -35.264
const CAMERA_DISTANCE := 40.0
const NEAR := 0.1
const FAR := 100.0
const DEFAULT_MARGIN := 1.08


static func iso_basis() -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(PITCH_DEG), deg_to_rad(YAW_DEG), 0.0))


## Camera forward direction (from camera toward the scene), yaw 45 deg / pitch -35.264 deg.
static func iso_direction() -> Vector3:
	return -iso_basis().z


static func setup_camera(camera: Camera3D) -> void:
	if camera == null:
		return
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.near = NEAR
	camera.far = FAR
	camera.current = true


## Fits an AABB into view_rect (viewport pixels) of a viewport of size viewport_size.
## World AABB center is projected onto the center of view_rect; camera keeps the fixed iso basis.
static func fit_to_aabb(camera: Camera3D, aabb: AABB, view_rect: Rect2, viewport_size: Vector2, margin: float = DEFAULT_MARGIN) -> void:
	if camera == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var basis := iso_basis()
	var right := basis.x
	var up := basis.y
	var center := aabb.get_center()
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for i in 8:
		var corner := aabb.get_endpoint(i) - center
		var px := corner.dot(right)
		var py := corner.dot(up)
		min_x = minf(min_x, px)
		max_x = maxf(max_x, px)
		min_y = minf(min_y, py)
		max_y = maxf(max_y, py)
	var projected_center_offset := right * ((max_x + min_x) * 0.5) + up * ((max_y + min_y) * 0.5)
	var bounds2d := Rect2(min_x, min_y, max_x - min_x, max_y - min_y)
	_apply_fit(camera, bounds2d, center + projected_center_offset, view_rect, viewport_size, margin)


## Fits tight projected bounds (from actual geometry, camera right/up plane) into view_rect.
static func fit_to_bounds(camera: Camera3D, projected_bounds: Rect2, view_rect: Rect2, viewport_size: Vector2, margin: float = DEFAULT_MARGIN) -> void:
	if camera == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0 or projected_bounds.size.x <= 0.0 or projected_bounds.size.y <= 0.0:
		return
	var basis := iso_basis()
	var center_xy := projected_bounds.position + projected_bounds.size * 0.5
	var projected_center := basis.x * center_xy.x + basis.y * center_xy.y
	_apply_fit(camera, projected_bounds, projected_center, view_rect, viewport_size, margin)


static func _apply_fit(camera: Camera3D, bounds2d: Rect2, proj_center: Vector3, view_rect: Rect2, viewport_size: Vector2, margin: float) -> void:
	var basis := iso_basis()
	var right := basis.x
	var up := basis.y
	var forward := -basis.z
	var half_w := bounds2d.size.x * 0.5
	var half_h := bounds2d.size.y * 0.5

	var rect := view_rect
	var bounds := Rect2(Vector2.ZERO, viewport_size)
	if rect.size.x > 1.0 and rect.size.y > 1.0:
		rect = rect.intersection(bounds)
	else:
		rect = bounds
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		rect = bounds

	var world_per_px: float = maxf((2.0 * half_h * margin) / rect.size.y, (2.0 * half_w * margin) / rect.size.x)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = world_per_px * viewport_size.y

	var rect_center := rect.position + rect.size * 0.5
	var viewport_center := viewport_size * 0.5
	var dx := (rect_center.x - viewport_center.x) * world_per_px
	var dy_up := (viewport_center.y - rect_center.y) * world_per_px
	var target := proj_center - right * dx - up * dy_up
	camera.transform = Transform3D(basis, target - forward * CAMERA_DISTANCE)
	camera.near = NEAR
	camera.far = FAR


## Projects camera-plane bounds (Rect2 in right/up coordinates) into viewport pixels.
static func projected_bounds_pixel_rect(projected_bounds: Rect2, camera: Camera3D, viewport_size: Vector2) -> Rect2:
	if camera == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Rect2()
	var basis := camera.transform.basis
	var right := basis.x
	var up := basis.y
	var target := camera.transform.origin - (-basis.z) * CAMERA_DISTANCE
	var world_per_px: float = camera.size / viewport_size.y
	var corners: Array[Vector2] = [
		projected_bounds.position,
		projected_bounds.position + Vector2(projected_bounds.size.x, 0.0),
		projected_bounds.position + projected_bounds.size,
		projected_bounds.position + Vector2(0.0, projected_bounds.size.y),
	]
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for corner in corners:
		var world: Vector3 = right * corner.x + up * corner.y
		var rel: Vector3 = world - target
		var x: float = viewport_size.x * 0.5 + rel.dot(right) / world_per_px
		var y: float = viewport_size.y * 0.5 - rel.dot(up) / world_per_px
		min_x = minf(min_x, x)
		max_x = maxf(max_x, x)
		min_y = minf(min_y, y)
		max_y = maxf(max_y, y)
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)


## Projects an AABB into viewport pixel bounds for verification (min/max x/y).
static func projected_pixel_bounds(aabb: AABB, camera: Camera3D, viewport_size: Vector2) -> Rect2:
	if camera == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Rect2()
	var basis := camera.transform.basis
	var right := basis.x
	var up := basis.y
	var target := camera.transform.origin - (-basis.z) * CAMERA_DISTANCE
	var world_per_px: float = camera.size / viewport_size.y
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for i in 8:
		var corner := aabb.get_endpoint(i)
		var rel := corner - target
		var x := viewport_size.x * 0.5 + rel.dot(right) / world_per_px
		var y := viewport_size.y * 0.5 - rel.dot(up) / world_per_px
		min_x = minf(min_x, x)
		max_x = maxf(max_x, x)
		min_y = minf(min_y, y)
		max_y = maxf(max_y, y)
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)
