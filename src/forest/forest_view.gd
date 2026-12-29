class_name ForestView
extends Node3D
## Stage 004 visual: рендер реального заработанного леса из ForestState (ForestConfig/ForestField/
## Undergrowth/ForestGrowth). Чанки/кольца: скрытые чанки не строятся; земля/вода/скалы/подлесок
## перестраиваются только при смене кольца/seed/version; деревья — MultiMesh-батчи по species/variant/LOD.
## Бюджеты 1000 деревьев: draw calls <= 70 (9 видов x 3 варианта x 2 LOD = до 54 батчей + мир),
## triangles <= 180k, без внешних ассетов/текстур.

const ChunkMesherScript = preload("res://src/forest/visual/chunk_mesher.gd")
const ForestBatchesScript = preload("res://src/forest/visual/forest_batches.gd")
const UndergrowthMesherScript = preload("res://src/forest/visual/undergrowth_mesher.gd")
const TreeMeshLibraryScript = preload("res://src/forest/visual/tree_mesh_library.gd")
const DioramaCameraScript = preload("res://src/forest/visual/diorama_camera.gd")
const LFPaletteScript = preload("res://src/forest/visual/lf_palette.gd")

const MAX_DRAW_CALLS := 70
const MAX_TRIANGLES := 180000
const GROUND_LOD0_MAX_RING := 2

var _material: Material
var _ground_lod0: MeshInstance3D
var _ground_lod1: MeshInstance3D
var _plinth: MeshInstance3D
var _water: MeshInstance3D
var _rocks: MultiMeshInstance3D
var _undergrowth_root: Node3D
var _trees_root: Node3D
var _world_key: String = ""
var _built_ring: int = 0
var _info: Dictionary = {}
var _last_forest: Dictionary = {}
var _last_now: int = 0
var _built_chunks: Array = []
var _field_rocks: Array = []
var _rim_rocks: Array = []
var _rock_mesh: ArrayMesh = null


func _init() -> void:
	name = "ForestView"
	_material = ChunkMesherScript.make_material()
	_ensure_nodes()


func _ensure_nodes() -> void:
	_ground_lod0 = get_node_or_null("GroundLod0") as MeshInstance3D
	if _ground_lod0 == null:
		_ground_lod0 = MeshInstance3D.new()
		_ground_lod0.name = "GroundLod0"
		add_child(_ground_lod0)
	_ground_lod0.material_override = _material
	_ground_lod0.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_ground_lod1 = get_node_or_null("GroundLod1") as MeshInstance3D
	if _ground_lod1 == null:
		_ground_lod1 = MeshInstance3D.new()
		_ground_lod1.name = "GroundLod1"
		add_child(_ground_lod1)
	_ground_lod1.material_override = _material
	_ground_lod1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_plinth = get_node_or_null("Plinth") as MeshInstance3D
	if _plinth == null:
		_plinth = MeshInstance3D.new()
		_plinth.name = "Plinth"
		add_child(_plinth)
	_plinth.material_override = _material
	_plinth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_water = get_node_or_null("Water") as MeshInstance3D
	if _water == null:
		_water = MeshInstance3D.new()
		_water.name = "Water"
		add_child(_water)
	_water.material_override = _material
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocks = get_node_or_null("Rocks") as MultiMeshInstance3D
	if _rocks == null:
		_rocks = MultiMeshInstance3D.new()
		_rocks.name = "Rocks"
		add_child(_rocks)
	_rocks.material_override = _material
	_rocks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_undergrowth_root = get_node_or_null("Undergrowth") as Node3D
	if _undergrowth_root == null:
		_undergrowth_root = Node3D.new()
		_undergrowth_root.name = "Undergrowth"
		add_child(_undergrowth_root)
	_trees_root = get_node_or_null("Trees") as Node3D
	if _trees_root == null:
		_trees_root = Node3D.new()
		_trees_root.name = "Trees"
		add_child(_trees_root)


static func _mesh_tris(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	if mesh is ArrayMesh:
		return (mesh as ArrayMesh).get_faces().size() / 3
	return 0


func _clear_node_meshes() -> void:
	_ground_lod0.mesh = null
	_ground_lod1.mesh = null
	_plinth.mesh = null
	_water.mesh = null
	_rocks.multimesh = null
	for child in _undergrowth_root.get_children():
		_undergrowth_root.remove_child(child)
		child.free()
	for child in _trees_root.get_children():
		_trees_root.remove_child(child)
		child.free()
	_world_key = ""
	_built_ring = 0
	_built_chunks = []


func clear_forest() -> void:
	_ensure_nodes()
	_clear_node_meshes()
	visible = false
	_info = {"showcase": false, "tree_count": 0, "triangles": 0, "draw_calls_estimate": 0, "mesh_instances": 0, "species_counts": ForestBatchesScript.empty_species_counts()}
	_last_forest = {}


func _rebuild_world(seed_value: int, version: int, ring: int) -> void:
	_built_chunks = ForestConfig.chunks_up_to_ring(ring)
	var inner_chunks: Array = []
	var outer_chunks: Array = []
	for chunk in _built_chunks:
		if ForestConfig.ring_of_chunk(chunk.x, chunk.y) <= GROUND_LOD0_MAX_RING:
			inner_chunks.append(chunk)
		else:
			outer_chunks.append(chunk)
	var inner_mesh = ChunkMesherScript.build_ground_mesh_for_chunks(seed_value, version, inner_chunks, 0)
	var outer_mesh = ChunkMesherScript.build_ground_mesh_for_chunks(seed_value, version, outer_chunks, 1)
	_ground_lod0.mesh = inner_mesh
	_ground_lod0.visible = inner_mesh != null
	_ground_lod1.mesh = outer_mesh
	_ground_lod1.visible = outer_mesh != null
	var bounds: Dictionary = ForestConfig.bounds_for_ring(ring)
	# Вода рисуется только там, где её даёт ForestField (height_at < WATER_LEVEL); мелкий шаг у ближних колец.
	var water_step: float = 0.25 if ring <= 2 else (0.5 if ring <= 4 else 1.0)
	var water_mesh = ChunkMesherScript.build_water_mesh(seed_value, version, bounds, water_step)
	_water.mesh = water_mesh
	_water.visible = water_mesh != null
	var plinth_mesh: ArrayMesh = ChunkMesherScript.build_plinth_mesh(seed_value, version, bounds)
	_plinth.mesh = plinth_mesh
	_plinth.visible = plinth_mesh != null
	# Скалы: один MultiMesh (<= 200 инстансов, один draw call): кластеры поля + мелкие камни по кромке ring1.
	_rock_mesh = ChunkMesherScript.build_rock_mesh()
	var rim_budget := 8
	_field_rocks = ChunkMesherScript.build_rock_instances(seed_value, version, _built_chunks, maxi(0, ChunkMesherScript.MAX_ROCKS - rim_budget))
	_rim_rocks = _build_rim_rock_transforms(seed_value, version, bounds)
	_apply_rock_instances([])
	# Подлесок: MultiMesh по видам (<= 7 draw calls), внешние кольца разрежены.
	for child in _undergrowth_root.get_children():
		_undergrowth_root.remove_child(child)
		child.free()
	var ug_batches: Dictionary = UndergrowthMesherScript.batch_transforms(seed_value, version, _built_chunks)
	for kind in ug_batches:
		var transforms: Array = ug_batches[kind]
		if transforms.is_empty():
			continue
		var mesh: ArrayMesh = UndergrowthMesherScript.get_mesh(str(kind))
		if mesh == null:
			continue
		var node: MultiMeshInstance3D = ForestBatchesScript.make_multimesh_node("UG_%s" % str(kind), mesh, transforms, _material, false)
		_undergrowth_root.add_child(node)
	_built_ring = ring
	_world_key = "%d:%d:%d" % [seed_value, version, ring]


## Мелкие камни-декор по кромке участка (ring1 визуально плотнее, §2.6); вне посадки, отсекаются у стволов.
static func _build_rim_rock_transforms(seed_value: int, version: int, bounds: Dictionary) -> Array:
	var min_x: float = float(bounds.min_x)
	var max_x: float = float(bounds.max_x)
	var min_z: float = float(bounds.min_z)
	var max_z: float = float(bounds.max_z)
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(ForestHash.hash_ints([seed_value, version, 823])) + 1
	var transforms: Array = []
	var edges: Array = [
		{"a": Vector2(min_x, max_z), "b": Vector2(max_x, max_z), "out": Vector2(0.0, 1.0)},
		{"a": Vector2(max_x, max_z), "b": Vector2(max_x, min_z), "out": Vector2(1.0, 0.0)},
		{"a": Vector2(max_x, min_z), "b": Vector2(min_x, min_z), "out": Vector2(0.0, -1.0)},
		{"a": Vector2(min_x, min_z), "b": Vector2(min_x, max_z), "out": Vector2(-1.0, 0.0)},
	]
	for edge in edges:
		var a: Vector2 = edge["a"]
		var b: Vector2 = edge["b"]
		var out: Vector2 = edge["out"]
		for k in 2:
			var t: float = (float(k) + rng.randf_range(0.2, 0.8)) / 2.0
			var p: Vector2 = a.lerp(b, t) - out * rng.randf_range(0.10, 0.17)
			var rad: float = rng.randf_range(0.10, 0.19)
			var y: float = ForestField.height_at(p.x, p.y, seed_value, version) - 0.02
			var yaw: float = rng.randf() * TAU
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(rad / 0.5, rad * 0.75 / 0.30, rad * 0.85 / 0.5))
			transforms.append(Transform3D(basis, Vector3(p.x, y, p.y)))
	return transforms


func _apply_rock_instances(trees_raw: Array) -> void:
	var transforms: Array = _field_rocks.duplicate()
	for rim_xf in _rim_rocks:
		var pos: Vector3 = (rim_xf as Transform3D).origin
		var blocked := false
		for raw in trees_raw:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var dx: float = float(raw.get("x", 0.0)) - pos.x
			var dz: float = float(raw.get("z", 0.0)) - pos.z
			if dx * dx + dz * dz < 0.32 * 0.32:
				blocked = true
				break
		if not blocked:
			transforms.append(rim_xf)
	if transforms.is_empty() or _rock_mesh == null:
		_rocks.multimesh = null
		_rocks.visible = false
	else:
		_rocks.multimesh = ForestBatchesScript.build_multimesh(_rock_mesh, transforms)
		_rocks.visible = true


static func _compute_fit_bounds(aabb: AABB) -> Rect2:
	var basis: Basis = DioramaCameraScript.iso_basis()
	var right: Vector3 = basis.x
	var up: Vector3 = basis.y
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for i in range(8):
		var corner: Vector3 = aabb.get_endpoint(i)
		min_x = minf(min_x, corner.dot(right))
		max_x = maxf(max_x, corner.dot(right))
		min_y = minf(min_y, corner.dot(up))
		max_y = maxf(max_y, corner.dot(up))
	if min_x == INF:
		return Rect2()
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)


func sync_from_state(forest_state: Dictionary, now_utc_ms: int = -1) -> Dictionary:
	_ensure_nodes()
	var state: Dictionary = forest_state if typeof(forest_state) == TYPE_DICTIONARY else {}
	var trees_raw = state.get("trees", [])
	if typeof(trees_raw) != TYPE_ARRAY:
		trees_raw = []
	# Единый источник: даже при 0 деревьев показывается реальный участок (террейн/вода/подлесок/скалы).
	visible = true
	var now_ms: int = now_utc_ms if now_utc_ms > 0 else int(Time.get_unix_time_from_system() * 1000.0)
	_last_forest = state.duplicate(true)
	_last_now = now_ms
	var seed_value: int = int(state.get("seed", 0))
	var version: int = int(state.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var ring: int = ForestConfig.ring_for_bounds(state.get("bounds", {}))
	ring = max(ring, ForestConfig.required_ring(trees_raw.size()))
	ring = max(ring, int(ForestState.cover_ring(trees_raw)))
	ring = max(1, ring)
	var world_key := "%d:%d:%d" % [seed_value, version, ring]
	if world_key != _world_key:
		_rebuild_world(seed_value, version, ring)
	_apply_rock_instances(trees_raw)
	var tree_stats: Dictionary = ForestBatchesScript.apply(_trees_root, trees_raw, state, now_ms, _material)

	# Метрики/бюджеты.
	var ground0_tris: int = _mesh_tris(_ground_lod0.mesh) if _ground_lod0.visible else 0
	var ground1_tris: int = _mesh_tris(_ground_lod1.mesh) if _ground_lod1.visible else 0
	var water_tris: int = _mesh_tris(_water.mesh) if _water.visible else 0
	var plinth_tris: int = _mesh_tris(_plinth.mesh) if _plinth.visible else 0
	var rock_tris: int = 0
	if _rocks.visible and _rocks.multimesh != null:
		rock_tris = _mesh_tris(_rocks.multimesh.mesh) * _rocks.multimesh.instance_count
	var ug_tris := 0
	var ug_nodes := 0
	for child in _undergrowth_root.get_children():
		if child is MultiMeshInstance3D:
			ug_nodes += 1
			var mm: MultiMesh = (child as MultiMeshInstance3D).multimesh
			if mm != null:
				ug_tris += _mesh_tris(mm.mesh) * mm.instance_count
	var batches: int = int(tree_stats.get("batches", 0))
	var tree_tris: int = int(tree_stats.get("triangles", 0))
	var draw_calls := 0
	if _ground_lod0.visible:
		draw_calls += 1
	if _ground_lod1.visible:
		draw_calls += 1
	if _plinth.visible:
		draw_calls += 1
	if _water.visible:
		draw_calls += 1
	if _rocks.visible:
		draw_calls += 1
	draw_calls += ug_nodes + batches
	var base_tris: int = ground0_tris + ground1_tris + plinth_tris + water_tris + rock_tris + ug_tris
	var total_tris: int = base_tris + tree_tris

	# AABB леса и проекция для auto-fit камеры (расширяется вместе с кольцом территории).
	var bounds: Dictionary = ForestConfig.bounds_for_ring(ring)
	var min_x: float = float(bounds.min_x)
	var max_x: float = float(bounds.max_x)
	var min_z: float = float(bounds.min_z)
	var max_z: float = float(bounds.max_z)
	var max_height: float = 1.0
	for child in _trees_root.get_children():
		if child is MultiMeshInstance3D:
			var mm2: MultiMesh = (child as MultiMeshInstance3D).multimesh
			if mm2 == null or mm2.mesh == null:
				continue
			var xforms = child.get_meta("instance_transforms", [])
			if typeof(xforms) == TYPE_ARRAY and not (xforms as Array).is_empty():
				for xf_v in xforms:
					var xf: Transform3D = xf_v
					max_height = maxf(max_height, xf.origin.y + mm2.mesh.get_aabb().size.y * maxf(xf.basis.get_scale().y, 0.1))
			else:
				for i in range(mm2.instance_count):
					max_height = maxf(max_height, mm2.mesh.get_aabb().size.y)
	var min_y: float = ChunkMesherScript.PLINTH_BOTTOM_Y if _plinth.visible else -0.35
	var aabb := AABB(Vector3(min_x, min_y, min_z), Vector3(max_x - min_x, max_height - min_y, max_z - min_z))
	var fit_bounds: Rect2 = _compute_fit_bounds(aabb)
	var tree_count: int = int(tree_stats.get("instance_count", 0))
	_info = {
		"showcase": false,
		"empty": tree_count == 0,
		"tree_count": tree_count,
		"species_counts": tree_stats.get("species_counts", ForestBatchesScript.empty_species_counts()),
		"triangles": total_tris,
		"triangles_base": base_tris,
		"triangles_trees": tree_tris,
		"triangles_ground": ground0_tris + ground1_tris,
		"triangles_plinth": plinth_tris,
		"triangles_water": water_tris,
		"triangles_rocks": rock_tris,
		"triangles_undergrowth": ug_tris,
		"draw_calls_estimate": draw_calls,
		"mesh_instances": draw_calls,
		"materials": 1,
		"textures": 0,
		"half_size": maxf(absf(min_x), absf(max_x)),
		"aabb": aabb,
		"fit_bounds": fit_bounds,
		"built_ring": ring,
		"chunks_built": _built_chunks.size(),
		"tree_batches": batches,
		"undergrowth_batches": ug_nodes,
		"rocks_instances": _rocks.multimesh.instance_count if (_rocks.visible and _rocks.multimesh != null) else 0,
		"within_budget": draw_calls <= MAX_DRAW_CALLS and total_tris <= MAX_TRIANGLES,
	}
	return _info


func refresh_growth(now_utc_ms: int) -> Dictionary:
	if _last_forest.is_empty():
		return _info
	return sync_from_state(_last_forest, now_utc_ms)


func get_info() -> Dictionary:
	return _info.duplicate(true)


func get_built_ring() -> int:
	return _built_ring


func get_chunks_built() -> int:
	return _built_chunks.size()


func get_tree_batch_nodes() -> Array:
	return _trees_root.get_children()
