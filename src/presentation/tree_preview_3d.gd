extends SubViewportContainer
## Real 3D low-poly tree preview (SubViewport + Camera3D + SpeciesShapes mesh).
## Replaces the stage-002 2D polygon sapling illustration in species cards,
## focus growth scene and complete screen.

const SpeciesShapesScript = preload("res://src/forest/visual/species_shapes.gd")
const DioramaBuilderScript = preload("res://src/forest/visual/diorama_builder.gd")
const LFLowPolyScript = preload("res://src/forest/visual/low_poly_builder.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")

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
var show_base := false:
	set(value):
		if show_base == value:
			return
		show_base = value
		_rebuild_base()
		_apply_transform()
		_request_update()

const BASE_HALF := 0.78
const BASE_DEPTH := 0.22

var _viewport: SubViewport
var _root: Node3D
var _tree_holder: Node3D
var _tree: MeshInstance3D
var _base: MeshInstance3D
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
	_tree_holder = Node3D.new()
	_tree_holder.name = "TreeHolder"
	_root.add_child(_tree_holder)
	_tree = MeshInstance3D.new()
	_tree.name = "Tree3D"
	_tree.material_override = _material
	_tree.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_tree_holder.add_child(_tree)
	_base = MeshInstance3D.new()
	_base.name = "Base3D"
	_base.material_override = _material
	_base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_base.visible = false
	_root.add_child(_base)
	_rebuild_base()


func _rebuild_base() -> void:
	if _base == null:
		return
	if not show_base:
		_base.visible = false
		_base.mesh = null
		return
	var b = LFLowPolyScript.begin()
	var h := BASE_HALF
	var d := BASE_DEPTH
	var turf := 0.055
	var grass := [LFPaletteScript.GRASS_MID, LFPaletteScript.GRASS_LIGHT, LFPaletteScript.GRASS_DARK, LFPaletteScript.GRASS_LIT]
	var c := Vector3(0.0, 0.02, 0.0)
	var corners := [
		Vector3(-h, 0.0, -h), Vector3(h, 0.0, -h),
		Vector3(h, 0.0, h), Vector3(-h, 0.0, h),
	]
	for i in 4:
		var a: Vector3 = corners[i]
		var bpt: Vector3 = corners[(i + 1) % 4]
		b.add_tri(c, a, bpt, grass[i % grass.size()], Vector3.UP)
	var side_dirs := [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]
	for i in 4:
		var a: Vector3 = corners[i]
		var bpt: Vector3 = corners[(i + 1) % 4]
		var n: Vector3 = side_dirs[i]
		var a_t = a + Vector3(0, -turf, 0)
		var b_t = bpt + Vector3(0, -turf, 0)
		var a_b = a + Vector3(0, -d, 0)
		var b_b = bpt + Vector3(0, -d, 0)
		b.add_quad(a, bpt, b_t, a_t, LFPaletteScript.TURF_SIDE, n)
		b.add_quad(a_t, b_t, b_b, a_b, LFPaletteScript.SOIL_UPPER, n)
		b.add_quad(a_t.lerp(a_b, 0.55), b_t.lerp(b_b, 0.55), b_b, a_b, LFPaletteScript.SOIL_DEEP, n)
	b.add_quad(corners[3] + Vector3(0, -d, 0), corners[2] + Vector3(0, -d, 0), corners[1] + Vector3(0, -d, 0), corners[0] + Vector3(0, -d, 0), LFPaletteScript.SOIL_BOTTOM, Vector3.DOWN)
	_base.mesh = b.commit()
	_base.visible = true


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
	if show_base:
		height = maxf(aabb.size.y * maxf(tree_scale, 0.1) + BASE_DEPTH, 0.8)
		center = Vector3(0.0, (aabb.size.y * maxf(tree_scale, 0.1) - BASE_DEPTH) * 0.5, 0.0)
		width = maxf(width, BASE_HALF * 2.0 * 1.41421356)
	var aspect := maxf(0.2, float(_viewport.size.x) / float(maxi(1, _viewport.size.y)))
	var margin := 1.07 if not show_base else 1.03
	var ortho_size := maxf(height * margin, (width * margin) / aspect)
	_camera.size = ortho_size
	_camera.position = center + Vector3(4.0, 3.0, 5.0).normalized() * 10.0
	_camera.look_at(center, Vector3.UP)
	_camera.near = 0.05
	_camera.far = 40.0


func _apply_transform() -> void:
	if _tree_holder == null:
		return
	var g := clampf(growth, 0.0, 1.0)
	var base_scale := maxf(0.02, lerpf(0.44, 1.0, g)) * tree_scale
	_tree_holder.scale = Vector3.ONE * base_scale
	# With a soil base the tree stays rooted on it; without it keep the scaled tree centered.
	_tree_holder.position = Vector3.ZERO if show_base else Vector3(0.0, _full_height * (1.0 - base_scale) * 0.5, 0.0)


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
