extends RefCounted
class_name WildlifeFsm
## Видоспецифичные переходы состояний животных (чистая функция; случайность только из seeded RNG).
## Без состояний dead/hurt: погоня/побег не удаляют и не травмируют агентов.


static func allowed_states(species: String) -> Array:
	var cfg: Dictionary = WildlifeConfig.get_species(species)
	var states = cfg.get("states", [])
	return states.duplicate() if typeof(states) == TYPE_ARRAY else []


static func _weighted_choice(choices: Array, weights: Array, rng: RandomNumberGenerator) -> String:
	if choices.is_empty():
		return "idle"
	var total := 0.0
	for w in weights:
		total += float(w)
	if total <= 0.0:
		return str(choices[0])
	var roll: float = rng.randf() * total
	var acc := 0.0
	for i in range(choices.size()):
		acc += float(weights[i])
		if roll <= acc:
			return str(choices[i])
	return str(choices[choices.size() - 1])


static func _next_need_state(agent: Dictionary, cfg: Dictionary, ctx: Dictionary, rng: RandomNumberGenerator) -> String:
	var allowed: Array = allowed_states(str(cfg.id))
	var sim_ms: int = int(ctx.get("sim_ms", 0))
	var has_food: bool = bool(ctx.get("has_food", true))
	var has_water: bool = bool(ctx.get("has_water", true))
	var choices: Array = []
	var weights: Array = []
	var food_due: bool = sim_ms >= int(agent.get("next_food_at_ms", 0))
	var water_due: bool = sim_ms >= int(agent.get("next_water_at_ms", 0))
	var rest_due: bool = sim_ms >= int(agent.get("next_rest_at_ms", 0))
	if allowed.has("seek_food") and has_food:
		choices.append("seek_food")
		weights.append(6.0 if food_due else 1.0)
	if allowed.has("seek_water") and has_water:
		choices.append("seek_water")
		weights.append(6.0 if water_due else 0.5)
	if allowed.has("rest"):
		choices.append("rest")
		weights.append(5.0 if rest_due else 1.0)
	if allowed.has("roam"):
		choices.append("roam")
		weights.append(3.5)
	if allowed.has("idle"):
		choices.append("idle")
		weights.append(2.0)
	if choices.is_empty():
		return "idle"
	return _weighted_choice(choices, weights, rng)


static func _after_timer(agent: Dictionary, cfg: Dictionary, ctx: Dictionary, rng: RandomNumberGenerator, prefer_water: bool = false) -> String:
	var allowed: Array = allowed_states(str(cfg.id))
	if prefer_water and allowed.has("seek_water") and bool(ctx.get("has_water", true)):
		return "seek_water"
	return _next_need_state(agent, cfg, ctx, rng)


static func next_state(agent: Dictionary, cfg: Dictionary, ctx: Dictionary, rng: RandomNumberGenerator) -> String:
	var allowed: Array = allowed_states(str(cfg.id))
	var current: String = str(agent.get("state", "idle"))
	if not allowed.has(current):
		return "idle"
	var sim_ms: int = int(ctx.get("sim_ms", 0))
	var timed_out: bool = sim_ms >= int(agent.get("state_until_ms", 0))
	var at_target: bool = bool(ctx.get("at_target", false))
	var has_food: bool = bool(ctx.get("has_food", true))
	var has_water: bool = bool(ctx.get("has_water", true))
	var predator_near: bool = bool(ctx.get("predator_near", false))
	var prey_available: bool = bool(ctx.get("prey_available", false))
	var prey_in_shelter: bool = bool(ctx.get("prey_in_shelter", false))

	if predator_near and allowed.has("flee") and current != "flee" and current != "shelter":
		return "flee"
	if prey_available and allowed.has("chase") and current != "chase" and current != "flee" and current != "shelter":
		return "chase"

	match current:
		"flee":
			if at_target:
				return "shelter" if allowed.has("shelter") else "idle"
			if timed_out or bool(ctx.get("predator_far", false)):
				return _after_timer(agent, cfg, ctx, rng)
		"chase":
			if timed_out or prey_in_shelter or not prey_available or bool(ctx.get("give_up", false)):
				return _after_timer(agent, cfg, ctx, rng, true)
		"shelter":
			if timed_out:
				return _after_timer(agent, cfg, ctx, rng)
		"seek_food":
			if at_target and allowed.has("feed"):
				return "feed"
			if timed_out or not has_food:
				return _after_timer(agent, cfg, ctx, rng)
		"feed":
			if timed_out:
				return _after_timer(agent, cfg, ctx, rng, true)
		"seek_water":
			if at_target and allowed.has("drink"):
				return "drink"
			if timed_out or not has_water:
				return _after_timer(agent, cfg, ctx, rng)
		"drink":
			if timed_out:
				return _after_timer(agent, cfg, ctx, rng)
		"rest":
			if timed_out:
				return _after_timer(agent, cfg, ctx, rng)
		"roam":
			if at_target or timed_out:
				return _after_timer(agent, cfg, ctx, rng)
		"idle":
			if timed_out:
				return _after_timer(agent, cfg, ctx, rng)
	return current


static func state_animation_hint(state_name: String) -> String:
	match state_name:
		"idle":
			return "idle_breathe"
		"rest":
			return "rest"
		"roam":
			return "walk"
		"seek_food", "seek_water":
			return "walk_alert"
		"feed":
			return "head_down"
		"drink":
			return "drink"
		"flee", "chase":
			return "run"
		"shelter":
			return "hide"
		_:
			return "idle_breathe"
