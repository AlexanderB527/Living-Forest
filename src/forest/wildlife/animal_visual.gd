class_name AnimalVisual
extends Node3D
## Stage 005: узел одного животного: body/head/legs (<= 3 MeshInstance3D) + AnimalAnimator.
## Модель ориентирована вперёд по +X; интерполяция prev->current; высота из ForestField.

const AnimalShapesScript = preload("res://src/forest/wildlife/animal_shapes.gd")
const AnimalAnimatorScript = preload("res://src/forest/wildlife/animal_animator.gd")
const ChunkMesherScript = preload("res://src/forest/visual/chunk_mesher.gd")

var species: String = "rabbit"
var variation_seed: int = 0
var size_m: float = 0.5
var agent_id: int = -1
var _material: Material
var _body: MeshInstance3D
var _head: MeshInstance3D
var _legs: MeshInstance3D
var _animator
var _heading: Vector2 = Vector2(1.0, 0.0)
var _state: String = "idle"


func _init() -> void:
	_animator = AnimalAnimatorScript.new()


func setup(species_id: String, variation_seed_value: int, material: Material = null) -> void:
	species = species_id if COLORS_HAS(species_id) else "rabbit"
	variation_seed = variation_seed_value
	_material = material if material != null else ChunkMesherScript.make_material()
	name = "Animal_%s_%d" % [species, absi(variation_seed) % 3]
	var data: Dictionary = AnimalShapesScript.build(species, variation_seed)
	size_m = float(data.get("size_m", 0.5))
	_body = _make_part("Body", data.get("body", null))
	_head = _make_part("Head", data.get("head", null))
	_legs = _make_part("Legs", data.get("legs", null))
	visible = true


static func COLORS_HAS(id: String) -> bool:
	return AnimalShapesScript.COLORS.has(id)


func _make_part(part_name: String, mesh: ArrayMesh) -> MeshInstance3D:
	if mesh == null:
		return null
	var node := MeshInstance3D.new()
	node.name = part_name
	node.mesh = mesh
	node.material_override = _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(node)
	return node


func set_active_agent(id: int) -> void:
	agent_id = id


func get_animator() -> RefCounted:
	return _animator


func get_parts() -> Dictionary:
	return {"body": _body, "head": _head, "legs": _legs, "size_m": size_m}


func get_mesh_instance_count() -> int:
	var count := 0
	for part in [_body, _head, _legs]:
		if part != null:
			count += 1
	return count


func get_triangles() -> int:
	var total := 0
	for part in [_body, _head, _legs]:
		if part != null and part.mesh is ArrayMesh:
			total += (part.mesh as ArrayMesh).get_faces().size() / 3
	return total


func get_state_name() -> String:
	return _state


func get_heading() -> Vector2:
	return _heading


func apply(agent: Dictionary, alpha: float = 1.0, dt: float = 0.25, forest_seed: int = 0, generator_version: int = 2) -> void:
	var x: float = float(agent.get("x", 0.0))
	var z: float = float(agent.get("z", 0.0))
	var px: float = float(agent.get("prev_x", x))
	var pz: float = float(agent.get("prev_z", z))
	var a: float = clampf(alpha, 0.0, 1.0)
	var ix: float = lerpf(px, x, a)
	var iz: float = lerpf(pz, z, a)
	var y: float = ForestField.height_at(ix, iz, forest_seed, generator_version)
	var cfg: Dictionary = WildlifeConfig.get_species(species)
	var movement: String = str(cfg.get("movement", "land"))
	if species == "duck":
		y = maxf(y, ForestField.WATER_LEVEL)
	elif movement == "air":
		y += 0.35 + float(cfg.get("size_m", 0.2)) * 1.1
	position = Vector3(ix, y + 0.015, iz)

	var hx: float = float(agent.get("heading_x", agent.get("direction_x", _heading.x)))
	var hz: float = float(agent.get("heading_z", agent.get("direction_z", _heading.y)))
	if is_finite(hx) and is_finite(hz) and (absf(hx) + absf(hz)) > 0.0001:
		_heading = Vector2(hx, hz).normalized()
	# Модель смотрит в +X; поворот вокруг Y: (cos yaw, -sin yaw) = heading.
	rotation.y = atan2(-_heading.y, _heading.x)

	var state_name: String = str(agent.get("state", "idle"))
	_state = state_name if AnimalAnimatorScript.KNOWN_STATES.has(state_name) else "idle"
	# Скорость по фактическому смещению prev->current (без скольжения при остановке).
	var displacement := Vector2(x - px, z - pz)
	var dt_safe: float = maxf(dt, 0.001)
	var velocity: Vector2 = displacement / dt_safe if dt > 0.0 else displacement * 4.0
	var anim_dt: float = dt if dt > 0.0 else 0.25
	_animator.call("update", _state, velocity, anim_dt, get_parts())


func set_visual_alpha(_alpha: float) -> void:
	pass
