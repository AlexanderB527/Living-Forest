class_name Diorama
extends Node3D
## Stage 003 visual baseline: procedural low-poly 8x8 slab, showcase fixture or saved trees,
## fixed orthographic isometric camera with auto-fit, constant warm lighting.
## Keeps smoke nodes: Diorama/Camera, Diorama/DioramaRoot.

signal visual_updated(showcase: bool, tree_count: int)

const DioramaBuilderScript = preload("res://src/forest/visual/diorama_builder.gd")
const DioramaCameraScript = preload("res://src/forest/visual/diorama_camera.gd")
const ForestViewScript = preload("res://src/forest/forest_view.gd")
const WildlifeViewScript = preload("res://src/forest/wildlife/wildlife_view.gd")

const CAMERA_MARGIN := 1.08

@export var showcase_seed := 20261228

var _root: Node3D
var _camera: Camera3D
var _material: StandardMaterial3D
var _info: Dictionary = {}
var _aabb := AABB(Vector3(-4.5, -1.4, -4.5), Vector3(9.0, 5.2, 9.0))
var _frame_rect := Rect2()
var _has_frame_rect := false
var _view_mode := "home"
var _state_signature := ""
var _triangles := 0
var _base_triangles := 0
var _tree_triangles := 0
var _forest_view: Node3D = null
var _wildlife_view: Node3D = null
var _last_forest: Dictionary = {}
var _wildlife_stats: Dictionary = {}


func _ready() -> void:
	RenderingServer.directional_shadow_atlas_set_size(2048, false)
	_root = get_node_or_null("DioramaRoot") as Node3D
	if _root == null:
		_root = Node3D.new()
		_root.name = "DioramaRoot"
		add_child(_root)
	_camera = get_node_or_null("Camera") as Camera3D
	if _camera != null:
		DioramaCameraScript.setup_camera(_camera)
	_configure_lights()
	_material = DioramaBuilderScript.make_material()
	_ensure_views()
	refresh_preview()
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)


func _ensure_views() -> void:
	if _root == null:
		return
	if _forest_view == null:
		_forest_view = ForestViewScript.new()
		_root.add_child(_forest_view)
		_forest_view.visible = false
	if _wildlife_view == null:
		_wildlife_view = WildlifeViewScript.new()
		_root.add_child(_wildlife_view)


func _configure_lights() -> void:
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun != null:
		sun.light_color = Color(1.0, 0.85098, 0.627451)
		sun.light_energy = 1.45
		sun.shadow_enabled = true
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 80.0
		sun.shadow_blur = 1.8
		sun.shadow_bias = 0.03
		sun.shadow_normal_bias = 1.2
	var fill := get_node_or_null("Fill") as DirectionalLight3D
	if fill != null:
		fill.light_color = Color(0.560784, 0.705882, 0.784314)
		fill.light_energy = 0.25
		fill.shadow_enabled = false


## Deterministic showcase fixture (explicitly not an earned forest).
func refresh_preview() -> void:
	_ensure_views()
	_state_signature = "showcase"
	_apply_showcase()
	visual_updated.emit(is_showcase(), get_tree_count())


func _apply_showcase() -> void:
	_last_forest = {}
	if _forest_view != null:
		_forest_view.visible = false
		_forest_view.call("clear_forest")
	if _wildlife_view != null:
		_wildlife_view.call("clear_wildlife")
		_wildlife_stats = _wildlife_view.call("get_render_stats")
	var info := DioramaBuilderScript.sync_from_state(_root, {}, _material, -1, showcase_seed)
	_set_showcase_nodes_visible(true)
	_apply_info(info)
	_refit_camera()


func _set_showcase_nodes_visible(show_nodes: bool) -> void:
	if _root == null:
		return
	var base_node := _root.get_node_or_null("Base") as Node3D
	if base_node != null:
		base_node.visible = show_nodes
	var trees_node := _root.get_node_or_null("Trees") as Node3D
	if trees_node != null:
		trees_node.visible = show_nodes


func set_forest_state(forest: Dictionary, now_utc_ms: int = -1) -> void:
	_ensure_views()
	var now_ms := now_utc_ms if now_utc_ms > 0 else int(Time.get_unix_time_from_system() * 1000.0)
	var signature := _make_signature(forest, now_ms)
	if signature == _state_signature:
		return
	_state_signature = signature
	if signature == "showcase":
		_apply_showcase()
		visual_updated.emit(is_showcase(), get_tree_count())
		return
	# Заработанный лес: реальные чанки/кольца, MultiMesh-батчи; showcase-узлы скрыты.
	_last_forest = forest.duplicate(true)
	_set_showcase_nodes_visible(false)
	var info: Dictionary = _forest_view.call("sync_from_state", forest, now_ms)
	_apply_info(info)
	_refit_camera()
	visual_updated.emit(is_showcase(), get_tree_count())


func _make_signature(forest: Dictionary, now_ms: int) -> String:
	if typeof(forest) != TYPE_DICTIONARY:
		return "showcase"
	var trees = forest.get("trees", [])
	if typeof(trees) != TYPE_ARRAY or (trees as Array).is_empty():
		return "showcase"
	var parts := PackedStringArray()
	# Growth changes slowly; rebuild at most once per hour when the state is refreshed.
	parts.append("t:%d" % int(maxi(now_ms, 0) / 3600000))
	parts.append("forest:%s:%s" % [str(forest.get("seed", 0)), str(forest.get("generator_version", 0))])
	var bounds = forest.get("bounds", {})
	if typeof(bounds) == TYPE_DICTIONARY:
		parts.append("b:%s,%s,%s,%s" % [str(bounds.get("min_x", 0)), str(bounds.get("max_x", 0)), str(bounds.get("min_z", 0)), str(bounds.get("max_z", 0))])
	for raw in trees:
		if typeof(raw) == TYPE_DICTIONARY:
			var tree: Dictionary = raw
			parts.append("%s|%s|%.2f|%.2f|%s|%s|%s" % [
				str(tree.get("id", "")),
				str(tree.get("species", "")),
				float(tree.get("x", 0.0)),
				float(tree.get("z", 0.0)),
				str(tree.get("variation_seed", 0)),
				str(tree.get("planted_utc_ms", 0)),
				str(tree.get("growth_floor", 0)),
			])
	return ";".join(parts)


func _apply_info(info: Dictionary) -> void:
	_info = info
	_aabb = info.get("aabb", _aabb)
	_triangles = int(info.get("triangles", 0))
	_base_triangles = int(info.get("triangles_base", 0))
	_tree_triangles = int(info.get("triangles_trees", 0))


func get_fit_bounds() -> Rect2:
	return _info.get("fit_bounds", Rect2())


func set_view_mode(mode: String) -> void:
	if mode != "home" and mode != "forest":
		mode = "home"
	if _view_mode == mode:
		return
	_view_mode = mode
	if not _has_frame_rect:
		_refit_camera()


## Called by LFApp with the effective viewport region (in canvas coordinates) for the diorama.
func set_frame_rect(rect: Rect2) -> void:
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		_has_frame_rect = false
	else:
		_frame_rect = rect
		_has_frame_rect = true
	_refit_camera()


func get_view_mode() -> String:
	return _view_mode


func get_frame_rect() -> Rect2:
	if _has_frame_rect:
		return _frame_rect
	var viewport := get_viewport()
	if viewport == null:
		return Rect2(16, 112, 688, 640)
	return _default_rect(viewport.get_visible_rect().size)


func _default_rect(viewport_size: Vector2) -> Rect2:
	if _view_mode == "forest":
		return Rect2(20.0, 120.0, viewport_size.x - 40.0, maxf(200.0, viewport_size.y - 260.0))
	return Rect2(16.0, 112.0, viewport_size.x - 32.0, maxf(200.0, viewport_size.y * 0.50))


func _refit_camera() -> void:
	if _camera == null:
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var viewport_size := viewport.get_visible_rect().size
	var rect := _frame_rect if _has_frame_rect else _default_rect(viewport_size)
	var fit_bounds: Rect2 = _info.get("fit_bounds", Rect2())
	if fit_bounds.size.x > 0.01 and fit_bounds.size.y > 0.01:
		DioramaCameraScript.fit_to_bounds(_camera, fit_bounds, rect, viewport_size, CAMERA_MARGIN)
	else:
		DioramaCameraScript.fit_to_aabb(_camera, _aabb, rect, viewport_size, CAMERA_MARGIN)


func _on_viewport_resized() -> void:
	_refit_camera()


func is_showcase() -> bool:
	return bool(_info.get("showcase", true))


func get_tree_count() -> int:
	return int(_info.get("tree_count", 0))


func get_aabb() -> AABB:
	return _aabb


func get_render_stats() -> Dictionary:
	var showcase := is_showcase()
	var wildlife_draw: int = int(_wildlife_stats.get("draw_calls_estimate", 0))
	var wildlife_tris: int = int(_wildlife_stats.get("triangles", 0))
	var stats := {
		"triangles": _triangles,
		"base_triangles": _base_triangles,
		"tree_triangles": _tree_triangles,
		"draw_calls_estimate": 4 if showcase else int(_info.get("draw_calls_estimate", 0)) + wildlife_draw,
		"mesh_instances": 2 if showcase else int(_info.get("mesh_instances", 0)) + int(_wildlife_stats.get("mesh_instances", 0)),
		"materials": 1,
		"textures": 0,
		"showcase": showcase,
		"tree_count": get_tree_count(),
		"species_counts": _info.get("species_counts", {}),
		"half_size": float(_info.get("half_size", 4.0)),
		"aabb": _aabb,
		"draw_calls_forest": 4 if showcase else int(_info.get("draw_calls_estimate", 0)),
		"draw_calls_wildlife": wildlife_draw,
		"triangles_forest": _triangles,
		"triangles_wildlife": wildlife_tris,
		"triangles_total": _triangles + wildlife_tris,
		"wildlife": _wildlife_stats.duplicate(true),
	}
	if not showcase:
		for key in ["triangles_ground", "triangles_water", "triangles_rocks", "triangles_undergrowth", "built_ring", "chunks_built", "tree_batches", "undergrowth_batches", "rocks_instances", "within_budget"]:
			if _info.has(key):
				stats[key] = _info[key]
	return stats


## Stage 005: снимок WildlifeController (agents + profile) или полный WildlifeState.
func set_wildlife_snapshot(snapshot: Dictionary, alpha: float = 1.0, dt: float = 0.25) -> void:
	_ensure_views()
	if _wildlife_view == null:
		return
	var forest: Dictionary = _last_forest if not _last_forest.is_empty() else {}
	_wildlife_view.call("sync_from_snapshot", snapshot, forest, alpha, dt)
	_wildlife_stats = _wildlife_view.call("get_render_stats")


func set_wildlife_state(wildlife_state: Dictionary, forest_seed: int, generator_version: int, now_utc_ms: int, alpha: float = 1.0) -> void:
	_ensure_views()
	if _wildlife_view == null:
		return
	var forest: Dictionary = _last_forest if not _last_forest.is_empty() else {"seed": forest_seed, "generator_version": generator_version}
	_wildlife_view.call("sync_from_state", wildlife_state, forest, forest_seed, generator_version, now_utc_ms, alpha)
	_wildlife_stats = _wildlife_view.call("get_render_stats")


func advance_wildlife(dt: float) -> void:
	if _wildlife_view != null:
		_wildlife_view.call("advance", dt)


func clear_wildlife() -> void:
	if _wildlife_view != null:
		_wildlife_view.call("clear_wildlife")
		_wildlife_stats = _wildlife_view.call("get_render_stats")


func get_wildlife_view() -> Node3D:
	return _wildlife_view


func get_wildlife_render_stats() -> Dictionary:
	return _wildlife_stats.duplicate(true)


func _process(delta: float) -> void:
	if _wildlife_view != null and (_wildlife_stats.get("active_agents", 0) as int) > 0:
		_wildlife_view.call("advance", delta)
