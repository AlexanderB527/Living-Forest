extends RefCounted
class_name WildlifeConfig
## Таблица видов, порогов R03, среды, скоростей, состояний и профилей производительности (этап 005).
## R03 — рабочее допущение, калибруется здесь, не в сценах.

const VERSION := "W01@1"
const VALID_STATES := ["idle", "rest", "roam", "seek_food", "feed", "seek_water", "drink", "flee", "chase", "shelter"]
const FORBIDDEN_STATES := ["dead", "hurt", "dying", "injured"]

const PROFILES := {
	"saver": {"max_active_agents": 10, "sim_tick_ms": 500, "path_budget_per_sec": 2, "max_offline_steps": 40},
	"balanced": {"max_active_agents": 24, "sim_tick_ms": 250, "path_budget_per_sec": 4, "max_offline_steps": 60},
	"high": {"max_active_agents": 40, "sim_tick_ms": 200, "path_budget_per_sec": 6, "max_offline_steps": 80},
}

const TIMERS := {
	"idle": [1000, 4000],
	"rest": [4000, 12000],
	"roam": [6000, 12000],
	"seek_food": [10000, 20000],
	"feed": [3000, 8000],
	"seek_water": [15000, 25000],
	"drink": [2000, 5000],
	"flee": [6000, 12000],
	"chase": [6000, 12000],
	"shelter": [3000, 8000],
}

const LAND_HERBIVORE_STATES := ["idle", "rest", "roam", "seek_food", "feed", "seek_water", "drink", "flee", "shelter"]
const LAND_PREDATOR_STATES := ["idle", "rest", "roam", "seek_food", "feed", "seek_water", "drink", "chase", "flee", "shelter"]
const WATER_STATES := ["idle", "rest", "roam", "seek_food", "feed", "flee", "shelter"]
const AIR_STATES := ["idle", "rest", "roam", "seek_food", "feed", "flee", "shelter"]

## Порядок заселения: базовые виды (заяц → лиса → олень), затем каталог по порогу.
const SPECIES_ORDER := ["rabbit", "fox", "deer", "butterfly", "small_bird", "squirrel", "hedgehog", "owl", "duck", "boar", "elk", "wolf", "bear"]

const SPECIES := {
	"rabbit": {
		"id": "rabbit", "role": "prey", "threshold": 10, "movement": "land", "size_m": 0.45,
		"states": LAND_HERBIVORE_STATES, "walk_speed": 0.8, "run_speed": 2.2,
		"detect_radius": 0.0, "fear_radius": 4.5, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 25000, "max_pop": 3, "pop_step": 60, "prey": [], "predators": ["fox", "wolf", "bear"],
	},
	"fox": {
		"id": "fox", "role": "predator", "threshold": 35, "movement": "land", "size_m": 0.85,
		"states": LAND_PREDATOR_STATES, "walk_speed": 0.7, "run_speed": 1.9,
		"detect_radius": 7.0, "fear_radius": 0.0, "chase_max_ms": 8000, "chase_cooldown_ms": 45000,
		"flee_cooldown_ms": 0, "max_pop": 2, "pop_step": 150, "prey": ["rabbit"], "predators": ["wolf", "bear"],
	},
	"deer": {
		"id": "deer", "role": "prey", "threshold": 75, "movement": "land", "size_m": 1.5,
		"states": LAND_HERBIVORE_STATES, "walk_speed": 0.75, "run_speed": 2.0,
		"detect_radius": 0.0, "fear_radius": 7.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 35000, "max_pop": 2, "pop_step": 200, "prey": [], "predators": ["wolf", "bear"],
	},
	"butterfly": {
		"id": "butterfly", "role": "background", "threshold": 1, "movement": "air", "size_m": 0.12,
		"states": AIR_STATES, "walk_speed": 0.6, "run_speed": 1.8,
		"detect_radius": 0.0, "fear_radius": 1.5, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 5000, "max_pop": 1, "pop_step": 1000, "prey": [], "predators": [],
	},
	"small_bird": {
		"id": "small_bird", "role": "background", "threshold": 3, "movement": "air", "size_m": 0.18,
		"states": AIR_STATES, "walk_speed": 0.9, "run_speed": 2.2,
		"detect_radius": 0.0, "fear_radius": 2.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 8000, "max_pop": 2, "pop_step": 200, "prey": [], "predators": [],
	},
	"squirrel": {
		"id": "squirrel", "role": "background", "threshold": 15, "movement": "land", "size_m": 0.28,
		"states": LAND_HERBIVORE_STATES, "walk_speed": 0.6, "run_speed": 2.0,
		"detect_radius": 0.0, "fear_radius": 3.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 20000, "max_pop": 2, "pop_step": 150, "prey": [], "predators": ["fox", "wolf", "bear"],
	},
	"hedgehog": {
		"id": "hedgehog", "role": "background", "threshold": 20, "movement": "land", "size_m": 0.25,
		"states": LAND_HERBIVORE_STATES, "walk_speed": 0.4, "run_speed": 1.0,
		"detect_radius": 0.0, "fear_radius": 2.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 15000, "max_pop": 2, "pop_step": 200, "prey": [], "predators": ["fox", "wolf", "bear"],
	},
	"owl": {
		"id": "owl", "role": "background", "threshold": 40, "movement": "air", "size_m": 0.45,
		"states": AIR_STATES, "walk_speed": 0.8, "run_speed": 2.0,
		"detect_radius": 0.0, "fear_radius": 0.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 0, "max_pop": 2, "pop_step": 180, "prey": [], "predators": [],
	},
	"duck": {
		"id": "duck", "role": "water", "threshold": 50, "movement": "water", "size_m": 0.45,
		"states": WATER_STATES, "walk_speed": 0.5, "run_speed": 1.6,
		"detect_radius": 0.0, "fear_radius": 3.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 20000, "max_pop": 2, "pop_step": 200, "prey": [], "predators": ["fox", "wolf", "bear"],
	},
	"boar": {
		"id": "boar", "role": "prey", "threshold": 100, "movement": "land", "size_m": 1.1,
		"states": LAND_HERBIVORE_STATES, "walk_speed": 0.6, "run_speed": 2.0,
		"detect_radius": 0.0, "fear_radius": 6.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 40000, "max_pop": 2, "pop_step": 150, "prey": [], "predators": ["wolf", "bear"],
	},
	"elk": {
		"id": "elk", "role": "prey", "threshold": 150, "movement": "land", "size_m": 1.7,
		"states": LAND_HERBIVORE_STATES, "walk_speed": 0.7, "run_speed": 2.1,
		"detect_radius": 0.0, "fear_radius": 7.0, "chase_max_ms": 0, "chase_cooldown_ms": 0,
		"flee_cooldown_ms": 40000, "max_pop": 1, "pop_step": 200, "prey": [], "predators": ["wolf", "bear"],
	},
	"wolf": {
		"id": "wolf", "role": "predator", "threshold": 200, "movement": "land", "size_m": 1.2,
		"states": LAND_PREDATOR_STATES, "walk_speed": 0.8, "run_speed": 2.4,
		"detect_radius": 9.0, "fear_radius": 0.0, "chase_max_ms": 10000, "chase_cooldown_ms": 70000,
		"flee_cooldown_ms": 0, "max_pop": 1, "pop_step": 200, "prey": ["deer", "elk", "boar"], "predators": [],
	},
	"bear": {
		"id": "bear", "role": "predator_prey", "threshold": 250, "movement": "land", "size_m": 1.6,
		"states": LAND_PREDATOR_STATES, "walk_speed": 0.6, "run_speed": 2.2,
		"detect_radius": 7.0, "fear_radius": 0.0, "chase_max_ms": 10000, "chase_cooldown_ms": 100000,
		"flee_cooldown_ms": 0, "max_pop": 1, "pop_step": 200, "prey": ["boar", "deer", "elk"], "predators": [],
	},
}


static func get_species(id: String) -> Dictionary:
	return SPECIES.get(id, {})


static func is_species(id) -> bool:
	return typeof(id) == TYPE_STRING and SPECIES.has(id)


static func get_profile(name: String) -> Dictionary:
	return PROFILES.get(name, PROFILES["balanced"])


static func profile_name(name: String) -> String:
	return name if PROFILES.has(name) else "balanced"


static func state_duration_range(state: String) -> Array:
	return TIMERS.get(state, [1000, 4000])


static func validate_species_table() -> Dictionary:
	var errors: Array = []
	for id in SPECIES_ORDER:
		if not SPECIES.has(id):
			errors.append("missing_species:%s" % id)
			continue
		var cfg: Dictionary = SPECIES[id]
		if str(cfg.get("id", "")) != id:
			errors.append("id_mismatch:%s" % id)
		if int(cfg.get("threshold", 0)) < 1:
			errors.append("invalid_threshold:%s" % id)
		if not ["land", "water", "air"].has(str(cfg.get("movement", ""))):
			errors.append("invalid_movement:%s" % id)
		if float(cfg.get("walk_speed", 0.0)) <= 0.0 or float(cfg.get("run_speed", 0.0)) <= 0.0:
			errors.append("invalid_speed:%s" % id)
		var states = cfg.get("states", [])
		if typeof(states) != TYPE_ARRAY or states.is_empty():
			errors.append("missing_states:%s" % id)
		else:
			for st in states:
				if not VALID_STATES.has(st) or FORBIDDEN_STATES.has(st):
					errors.append("invalid_state:%s:%s" % [id, str(st)])
	for id in SPECIES:
		if not SPECIES_ORDER.has(id):
			errors.append("species_not_in_order:%s" % id)
		var cfg2: Dictionary = SPECIES[id]
		for prey_id in cfg2.get("prey", []):
			if not SPECIES.has(prey_id):
				errors.append("unknown_prey:%s:%s" % [id, str(prey_id)])
	return {"ok": errors.is_empty(), "errors": errors}
