extends SubViewportContainer
## Real 3D low-poly tree preview (SubViewport + Camera3D + SpeciesShapes mesh).
## Replaces the stage-002 2D polygon sapling illustration in species cards,
## focus growth scene and complete screen.

const SpeciesShapesScript = preload("res://src/forest/visual/species_shapes.gd")
const DioramaBuilderScript = preload("res://src/forest/visual/diorama_builder.gd")

var species_id := "pine":
	set(value):
		if species_id == value:
			return
		species_id = value
		_rebuild_mesh()
		_request_update()

## 0.0 = sprout, 1.0 = fully grown tree.
var growth := 1.0:
	set(value):
		growth = clampf(value, 0.0, 1.0)
		_apply_transform()
		_request_update()

## 0.0 = healthy, 1.0 = withered (brief cancel feedback).
var wither := 0.0:
	set(value):
		wither = clampf(value, 0.0, 1.0)
		_apply_wither()
		_request_update()

var variation_seed := 0
var tree_scale := 1.0

var _viewport: SubViewport
var _root: Node3D
var _tree: MeshInstance3D
var _camera: Camera3D
var _material: StandardMaterial3D
var _mesh: ArrayMesh
var _full_height := 2.5
var _built := false


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clip_contents = true


func _ready() -> void:
	if _built:
		return
	_built = true
	_build_scene()
	_rebuild_mesh()
	_apply_transform()
	_apply_wither()


func _build_scene() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "Viewport3D"
	_viewport.size = Vector2i(maxi(16, int(size.x)), maxi(16, int(size.y)))
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)

	_root = Node3D.new()
	_root.name = "PreviewRoot"
	_viewport.add_child(_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9FB7A0")
	env.ambient_light_energy = 0.55
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_root.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_color = Color("FFD9A0")
	sun.light_energy = 1.35
	sun.shadow_enabled = false
	_root.add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25.0, 140.0, 0.0)
	fill.light_color = Color("8FB4C8")
	fill.light_energy = 0.25
	_root.add_child(fill)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.current = true
	_root.add_child(_camera)

	_material = DioramaBuilderScript.make_material()
	_tree = MeshInstance3D.new()
	_tree.name = "Tree3D"
	_tree.material_override = _material
	_tree.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_root.add_child(_tree)


func _rebuild_mesh() -> void:
	if not _built or _tree == null:
		return
	var species := species_id if species_id in SpeciesShapesScript.SPECIES_IDS else "pine"
	_mesh = SpeciesShapesScript.build_tree(species, variation_seed)
	_tree.mesh = _mesh
	_full_height = maxf(_mesh.get_aabb().size.y, 0.6)
	_fit_camera()
	_apply_transform()


func _fit_camera() -> void:
	if _camera == null or _mesh == null:
		return
	var aabb := _mesh.get_aabb()
	var center := aabb.get_center()
	var height := maxf(aabb.size.y, 0.5) * maxf(tree_scale, 0.1)
	var width := maxf(maxf(aabb.size.x, aabb.size.z), 0.5) * maxf(tree_scale, 0.1)
	var aspect := maxf(0.2, float(_viewport.size.x) / float(maxi(1, _viewport.size.y)))
	var margin := 1.07
	var ortho_size := maxf(height * margin, (width * margin) / aspect)
	_camera.size = ortho_size
	_camera.position = center + Vector3(4.0, 3.0, 5.0).normalized() * 10.0
	_camera.look_at(center, Vector3.UP)
	_camera.near = 0.05
	_camera.far = 40.0


func _apply_transform() -> void:
	if _root == null:
		return
	var g := clampf(growth, 0.0, 1.0)
	var base_scale := maxf(0.02, lerpf(0.44, 1.0, g)) * tree_scale
	_root.scale = Vector3.ONE * base_scale
	# Keep the scaled tree centered on the camera target (mesh grows from its base).
	_root.position = Vector3(0.0, _full_height * (1.0 - base_scale) * 0.5, 0.0)


func _apply_wither() -> void:
	if _root == null:
		return
	var w := clampf(wither, 0.0, 1.0)
	_root.rotation_degrees = Vector3(0.0, 0.0, -18.0 * w)
	modulate = Color(1.0, 1.0 - 0.38 * w, 1.0 - 0.62 * w, 1.0)


func _request_update() -> void:
	if _viewport != null:
		call_deferred("_deferred_update")


func _deferred_update() -> void:
	if _viewport == null:
		return
	_fit_camera()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _built:
		_request_update()
