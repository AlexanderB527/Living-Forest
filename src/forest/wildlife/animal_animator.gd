class_name AnimalAnimator
extends RefCounted
## Stage 005: процедурная анимация по состоянию WildlifeFsm. Цикл шага привязан к пройденной
## дистанции (нет скольжения при нулевой скорости). Без анимаций смерти/травм.

const MOVING_STATES := ["roam", "seek_food", "seek_water"]
const RUN_STATES := ["flee", "chase"]
const KNOWN_STATES := ["idle", "rest", "roam", "seek_food", "feed", "seek_water", "drink", "flee", "chase", "shelter"]

var _time: float = 0.0
var _phase: float = 0.0
var _bases: Dictionary = {}


func get_phase() -> float:
	return _phase


func _base_for(node: Node3D) -> Dictionary:
	var id: int = node.get_instance_id()
	if not _bases.has(id):
		_bases[id] = {
			"position": node.position,
			"rotation": node.rotation,
			"scale": node.scale,
		}
	return _bases[id]


static func _apply_node(node: Node3D, base: Dictionary, pos_off: Vector3, rot_off: Vector3, scale_mul: Vector3) -> void:
	node.position = (base.position as Vector3) + pos_off
	node.rotation = (base.rotation as Vector3) + rot_off
	node.scale = (base.scale as Vector3) * scale_mul


## parts: {"body": Node3D|null, "head": Node3D|null, "legs": Node3D|null, "size_m": float}.
func update(agent_state: String, velocity: Vector2, dt: float, parts: Dictionary) -> void:
	var delta: float = maxf(dt, 0.0)
	_time += delta
	var state_name: String = agent_state if KNOWN_STATES.has(agent_state) else "idle"
	var size_m: float = float(parts.get("size_m", 0.5))
	var speed: float = velocity.length()
	var is_moving: bool = speed > 0.01 and (MOVING_STATES.has(state_name) or RUN_STATES.has(state_name))
	var is_run: bool = RUN_STATES.has(state_name)
	var rate: float = 9.0 if is_run else 5.5
	if is_moving:
		_phase += speed * delta * rate
		if _phase > TAU * 1000.0:
			_phase = fmod(_phase, TAU)
	var body = parts.get("body", null)
	var head = parts.get("head", null)
	var legs = parts.get("legs", null)

	var body_pos := Vector3.ZERO
	var body_rot := Vector3.ZERO
	var body_scale := Vector3.ONE
	var head_pos := Vector3.ZERO
	var head_rot := Vector3.ZERO
	var legs_pos := Vector3.ZERO
	var legs_rot := Vector3.ZERO

	match state_name:
		"rest":
			body_pos.y -= 0.10 * size_m
			body_scale = Vector3(1.0, 0.86, 1.0)
			head_pos.y -= 0.07 * size_m
			legs_pos.y -= 0.03 * size_m
		"feed":
			body_pos.y += sin(_time * 3.2) * 0.006 * size_m
			body_rot.z = -0.05
			head_pos = Vector3(0.03 * size_m, -0.12 * size_m + sin(_time * 6.0) * 0.008 * size_m, 0.0)
			head_rot.z = -0.18
		"drink":
			body_pos.y -= 0.02 * size_m
			body_rot.z = -0.07
			head_pos = Vector3(0.03 * size_m, -0.15 * size_m, 0.0)
			head_rot.z = -0.22
		"shelter":
			body_pos.y -= 0.08 * size_m
			body_scale = Vector3(1.0, 0.82, 1.0)
			head_pos.y -= 0.05 * size_m
			legs_pos.y -= 0.02 * size_m
		"flee", "chase":
			var bob_run: float = absf(sin(_phase)) * 0.055 * size_m
			body_pos.y += bob_run
			body_rot.z = -0.05
			legs_rot.x = sin(_phase) * 0.55
			legs_pos.y = absf(sin(_phase)) * 0.02 * size_m
			head_pos = Vector3(0.025 * size_m, bob_run * 0.3, 0.0)
		"roam", "seek_food", "seek_water":
			if is_moving:
				var bob_walk: float = absf(sin(_phase)) * 0.032 * size_m
				body_pos.y += bob_walk
				legs_rot.x = sin(_phase) * 0.34
				legs_pos.y = absf(sin(_phase)) * 0.012 * size_m
				head_pos = Vector3(0.0, bob_walk * 0.25 + sin(_time * 1.6) * 0.006 * size_m, 0.0)
			else:
				body_pos.y += sin(_time * 2.0) * 0.008 * size_m
				head_pos = Vector3(0.0, sin(_time * 1.3) * 0.008 * size_m, 0.0)
		_:
			# idle (в т.ч. fallback для неизвестных состояний — без death/hurt анимаций)
			body_pos.y += sin(_time * 2.1) * 0.009 * size_m
			body_scale = Vector3(1.0, 1.0 + sin(_time * 2.1) * 0.012, 1.0)
			head_pos = Vector3(0.0, sin(_time * 1.4) * 0.010 * size_m, 0.0)
			head_rot.y = sin(_time * 0.9) * 0.10

	if body != null and body is Node3D:
		_apply_node(body as Node3D, _base_for(body as Node3D), body_pos, body_rot, body_scale)
	if head != null and head is Node3D:
		_apply_node(head as Node3D, _base_for(head as Node3D), head_pos, head_rot, Vector3.ONE)
	if legs != null and legs is Node3D:
		_apply_node(legs as Node3D, _base_for(legs as Node3D), legs_pos, legs_rot, Vector3.ONE)
