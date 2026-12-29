extends RefCounted
## Этап 005: WildlifeConfig/Habitat/State/Pathfinder/Fsm/Simulator/Controller, A01-A05.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const BASE_UTC := 1_700_000_000_000
const DAY := 86_400_000
const MIN := 60_000


class FailingStore extends SaveStore:
	var fail: bool = false

	func _init(path: String) -> void:
		super(path)

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


static func _state_file(t, name: String) -> String:
	var dir: String = t.unique_dir(name)
	t.remove_dir_recursive(dir)
	return dir + "/state.json"


static func _repo(path: String, store = null) -> ForestRepository:
	var s = store if store != null else SaveStore.new(path)
	var r := ForestRepository.new(s)
	r.load()
	return r


static func _forest(seed_value: int, tree_count: int) -> Dictionary:
	var forest: Dictionary = ForestState.defaults(seed_value)
	if tree_count > 0:
		TreePlacement.place_trees(forest, tree_count, "pine", BASE_UTC, "wlife")
	return forest


static func _manual_wildlife(seed_value: int, now_utc: int, agents_list: Array) -> Dictionary:
	var w: Dictionary = WildlifeState.empty(seed_value)
	w["last_sim_utc_ms"] = now_utc
	var next_id: int = 1
	for agent in agents_list:
		w.species[agent.species] = w.species.get(agent.species, {"population": 0, "agents": []})
		w.species[agent.species].agents.append(agent)
		next_id = max(next_id, int(agent.id) + 1)
	for sp in w.species:
		w.species[sp]["population"] = w.species[sp].agents.size()
	w.next_agent_id = next_id
	return w


static func _make_agent(species: String, id: int, x: float, z: float, sim_ms: int = 0) -> Dictionary:
	var a: Dictionary = WildlifeState.make_agent(id, species, 12345, x, z, sim_ms, ForestHash.rng_for([12345, id]))
	a.next_food_at_ms = sim_ms + 999999
	a.next_water_at_ms = sim_ms + 999999
	a.next_rest_at_ms = sim_ms + 999999
	a.state_until_ms = sim_ms + 2000
	a.cooldown_until_ms = 0
	a.flee_cooldown_until_ms = 0
	return a


static func run(t) -> void:
	ForestField.clear_cache()
	WildlifeHabitat.clear_cache()
	WildlifePathfinder.clear_cache()
	WildlifeSimulator.clear_cache()
	run_config_and_habitat(t)
	run_a01(t)
	run_a02(t)
	run_a03(t)
	run_a04(t)
	run_a05(t)
	run_controller_and_persistence(t)


static func run_config_and_habitat(t) -> void:
	t.begin("wildlife/config table")
	var check: Dictionary = WildlifeConfig.validate_species_table()
	t.check(check.ok, "species table valid: %s" % str(check.errors))
	t.eq(WildlifeConfig.VERSION, "W01@1", "wildlife version")
	t.eq(WildlifeConfig.SPECIES_ORDER.size(), 13, "13 species")
	var expected_thresholds := {
		"rabbit": 10, "fox": 35, "deer": 75, "butterfly": 1, "small_bird": 3, "squirrel": 15,
		"hedgehog": 20, "owl": 40, "duck": 50, "boar": 100, "elk": 150, "wolf": 200, "bear": 250,
	}
	for id in expected_thresholds:
		t.check(WildlifeConfig.SPECIES.has(id), "species %s exists" % id)
		t.eq(int(WildlifeConfig.get_species(id).threshold), int(expected_thresholds[id]), "threshold %s" % id)
		var states: Array = WildlifeConfig.get_species(id).states
		t.check(not states.is_empty(), "states present %s" % id)
		for st in states:
			t.check(WildlifeConfig.VALID_STATES.has(st), "state %s valid for %s" % [str(st), id])
			t.check(not WildlifeConfig.FORBIDDEN_STATES.has(st), "no dead/hurt state %s" % str(st))
		t.check(float(WildlifeConfig.get_species(id).walk_speed) > 0.0, "walk speed %s" % id)
		t.check(float(WildlifeConfig.get_species(id).run_speed) > 0.0, "run speed %s" % id)
		t.check(float(WildlifeConfig.get_species(id).size_m) > 0.0, "size %s" % id)
	# видоспецифичность состояний
	for st in ["chase", "flee", "shelter"]:
		t.check(WildlifeConfig.get_species("fox").states.has("chase"), "fox has chase")
		t.check(WildlifeConfig.get_species("rabbit").states.has("flee"), "rabbit has flee")
		t.check(not WildlifeConfig.get_species("rabbit").states.has("chase"), "rabbit cannot chase")
		t.check(WildlifeConfig.get_species("deer").states.has("flee"), "deer has flee")
	t.check(WildlifeConfig.get_species("deer").states.has("drink"), "deer can drink")
	t.check(not WildlifeConfig.get_species("duck").states.has("drink"), "duck has no drink state")
	t.check(not WildlifeConfig.get_species("butterfly").states.has("drink"), "butterfly has no drink state")
	t.check(float(WildlifeConfig.get_species("rabbit").run_speed) > float(WildlifeConfig.get_species("fox").run_speed), "rabbit faster than fox in flee/chase")
	t.check(float(WildlifeConfig.get_species("fox").detect_radius) > float(WildlifeConfig.get_species("rabbit").fear_radius), "fox detect > rabbit fear")

	t.begin("wildlife/profiles")
	var saver: Dictionary = WildlifeConfig.get_profile("saver")
	t.eq(int(saver.max_active_agents), 10, "saver agents")
	t.eq(int(saver.sim_tick_ms), 500, "saver tick")
	t.eq(int(saver.path_budget_per_sec), 2, "saver path budget")
	t.eq(int(saver.max_offline_steps), 40, "saver offline steps")
	var balanced: Dictionary = WildlifeConfig.get_profile("balanced")
	t.eq(int(balanced.max_active_agents), 24, "balanced agents")
	t.eq(int(balanced.sim_tick_ms), 250, "balanced tick")
	t.eq(int(balanced.path_budget_per_sec), 4, "balanced path budget")
	t.eq(int(balanced.max_offline_steps), 60, "balanced offline steps")
	var high: Dictionary = WildlifeConfig.get_profile("high")
	t.eq(int(high.max_active_agents), 40, "high agents")
	t.eq(int(high.sim_tick_ms), 200, "high tick")
	t.eq(int(high.path_budget_per_sec), 6, "high path budget")
	t.eq(int(high.max_offline_steps), 80, "high offline steps")
	t.eq(WildlifeConfig.profile_name("unknown"), "balanced", "unknown profile falls back balanced")

	t.begin("wildlife/habitat metrics")
	ForestField.clear_cache()
	WildlifeHabitat.clear_cache()
	var forest_w: Dictionary = _forest(1, 50)
	var m: Dictionary = WildlifeHabitat.metrics(forest_w)
	for key in ["trees_total", "water_cells", "shore_cells", "land_cells", "meadow_cells", "forest_cells", "bushes", "flowers", "rocks"]:
		t.check(m.has(key), "metrics has %s" % key)
	t.eq(int(m.trees_total), 50, "trees_total metric")
	t.check(int(m.water_cells) >= 4, "seed 1 water cells >= 4")
	t.check(int(m.shore_cells) >= 2, "seed 1 shore cells >= 2")
	t.check(int(m.land_cells) > 0 and int(m.meadow_cells) > 0 and int(m.forest_cells) > 0, "land/meadow/forest positive")
	t.eq(m, WildlifeHabitat.metrics(forest_w), "metrics deterministic/cached")
	var forest_dry: Dictionary = _forest(6, 50)
	var m_dry: Dictionary = WildlifeHabitat.metrics(forest_dry)
	t.eq(int(m_dry.water_cells), 3, "seed 6 has start-pond 3 water cells in ring3 (<4 duck threshold)")
	t.check(int(m_dry.shore_cells) >= 2, "seed 6 has start-pond shore cells in ring3")
	t.eq(WildlifeHabitat.metrics(_forest(0, 0)).trees_total, 0, "zero trees metric")


static func _env_ok_manual(id: String, m: Dictionary, present: Dictionary) -> bool:
	var trees: int = int(m.trees_total)
	var threshold: int = int(WildlifeConfig.get_species(id).threshold)
	if trees < threshold:
		return false
	match id:
		"rabbit":
			return int(m.land_cells) > 0 and int(m.meadow_cells) + int(m.bushes) >= threshold
		"fox":
			return int(m.land_cells) > 0 and int(m.forest_cells) + int(m.meadow_cells) > 0 and int(present.get("rabbit", 0)) > 0
		"deer":
			return int(m.land_cells) > 0 and int(m.forest_cells) > 0
		"butterfly":
			return int(m.meadow_cells) > 0 and int(m.flowers) >= 1
		"small_bird":
			return int(m.land_cells) > 0 and trees >= 3
		"squirrel":
			return int(m.land_cells) > 0 and trees >= 15
		"hedgehog":
			return int(m.land_cells) > 0 and int(m.forest_cells) + int(m.meadow_cells) > 0
		"owl":
			return trees >= 40 and int(m.forest_cells) > 0
		"duck":
			return int(m.water_cells) >= 4 and int(m.shore_cells) >= 2
		"boar", "elk", "bear":
			return int(m.land_cells) > 0 and int(m.forest_cells) > 0
		"wolf":
			return int(m.land_cells) > 0 and int(m.forest_cells) > 0 and (int(present.get("deer", 0)) > 0 or int(present.get("elk", 0)) > 0 or int(present.get("boar", 0)) > 0)
	return false


static func run_a01(t) -> void:
	t.begin("A01 thresholds and environment")
	var thresholds := [0, 1, 3, 10, 15, 20, 35, 40, 50, 75, 100, 150, 200, 250]
	var seed_value: int = 12345
	for n in thresholds:
		var forest: Dictionary = _forest(seed_value, n)
		var m: Dictionary = WildlifeHabitat.metrics(forest)
		var counts: Dictionary = WildlifeHabitat.desired_counts(forest, "high")
		var present := {}
		var total := 0
		for id in counts:
			present[id] = int(counts[id])
			total += int(counts[id])
			var cfg: Dictionary = WildlifeConfig.get_species(id)
			t.check(n >= int(cfg.threshold), "A01 N=%d: %s spawned only at/after threshold" % [n, id])
			t.check(_env_ok_manual(id, m, present), "A01 N=%d: %s env satisfied" % [n, id])
			t.check(int(counts[id]) >= 1 and int(counts[id]) <= int(cfg.max_pop), "A01 N=%d: %s population in 1..max_pop" % [n, id])
		t.check(total <= 40, "A01 N=%d: high profile cap respected" % n)
		# Виды с достигнутым порогом и выполненной средой обязаны присутствовать (high budget достаточен).
		var check_present := {}
		for id in WildlifeConfig.SPECIES_ORDER:
			var ok_env: bool = _env_ok_manual(id, m, check_present)
			if ok_env:
				t.check(counts.has(id), "A01 N=%d: %s should be present when threshold+env ok" % [n, id])
				check_present[id] = int(counts.get(id, 1))
			else:
				t.check(not counts.has(id), "A01 N=%d: %s absent when env/threshold not met" % [n, id])
		if n == 0:
			t.eq(counts, {}, "A01 0 trees -> no species")
		if n >= 75:
			t.check(counts.has("deer"), "A01 N=%d deer present" % n)
		if n >= 35:
			t.check(counts.has("fox"), "A01 N=%d fox present" % n)
		if n >= 10:
			t.check(counts.has("rabbit"), "A01 N=%d base rabbit present" % n)

	t.begin("A01 duck water dependency and profile caps")
	var wet: Dictionary = _forest(1, 50)
	var dry: Dictionary = _forest(6, 50)
	var dry_counts: Dictionary = WildlifeHabitat.desired_counts(dry, "high")
	t.check(not dry_counts.has("duck"), "50 trees without water -> no duck")
	var wet_counts: Dictionary = WildlifeHabitat.desired_counts(wet, "high")
	t.check(wet_counts.has("duck"), "50 trees with water>=4 and shore>=2 -> duck present")
	# Порог 50: до 50 деревьев утки нет даже при воде.
	var below: Dictionary = _forest(1, 35)
	t.check(not WildlifeHabitat.desired_counts(below, "high").has("duck"), "35 trees < threshold 50 -> no duck")
	# Профили: лимит активных агентов и приоритет базовых видов.
	var forest250: Dictionary = _forest(seed_value, 250)
	for profile_name in ["saver", "balanced", "high"]:
		var counts_p: Dictionary = WildlifeHabitat.desired_counts(forest250, profile_name)
		var total_p := 0
		for id in counts_p:
			total_p += int(counts_p[id])
		var cap: int = int(WildlifeConfig.get_profile(profile_name).max_active_agents)
		t.check(total_p <= cap, "A01 %s population %d <= cap %d" % [profile_name, total_p, cap])
		t.check(counts_p.has("rabbit"), "A01 %s base rabbit present" % profile_name)
		if profile_name == "saver":
			t.check(total_p == 10, "saver fills full profile budget (priority)")
			t.check(counts_p.has("fox") and counts_p.has("deer"), "saver keeps base species priority")
			t.check(not counts_p.has("bear"), "saver drops low-priority bear")
	var high_total := 0
	for id in WildlifeHabitat.desired_counts(forest250, "high"):
		high_total += int(WildlifeHabitat.desired_counts(forest250, "high")[id])
	t.check(high_total >= total_of(WildlifeHabitat.desired_counts(forest250, "balanced")), "high total >= balanced total")
	t.check(total_of(WildlifeHabitat.desired_counts(forest250, "balanced")) >= total_of(WildlifeHabitat.desired_counts(forest250, "saver")), "balanced total >= saver total")

	t.begin("A01 reconcile population, idempotency, independency from focus timer")
	var forest50: Dictionary = _forest(1, 50)
	var w0: Dictionary = WildlifeSimulator.create_initial(forest50, "balanced", BASE_UTC)
	t.check(not w0.is_empty(), "create_initial returns state")
	t.eq(WildlifeSimulator.validate(w0, forest50, "balanced").ok, true, "initial wildlife valid")
	var agents0: Array = WildlifeState.all_agents(w0)
	t.check(agents0.size() > 0, "agents spawned")
	var ids0 := {}
	for a in agents0:
		ids0[int(a.id)] = true
		t.check(WildlifePathfinder.is_passable(str(a.species), float(a.x), float(a.z), forest50), "spawn position passable %s" % str(a.species))
	t.eq(ids0.size(), agents0.size(), "unique agent ids")
	var w1: Dictionary = WildlifeSimulator.reconcile(w0, forest50, "balanced", BASE_UTC)
	t.eq(JSON.stringify(w1), JSON.stringify(w0), "repeat reconcile same now is idempotent")
	var w_new: Dictionary = WildlifeSimulator.reconcile({}, forest50, "balanced", BASE_UTC)
	t.eq(WildlifeState.all_agents(w_new).size(), WildlifeState.all_agents(w0).size(), "reconcile from empty same population")
	t.eq(w_new.seed, w0.seed, "deterministic wildlife seed")
	# Режим saver уменьшает популяцию, high увеличивает без наград/истории.
	var w_saver: Dictionary = WildlifeSimulator.reconcile(w0, forest50, "saver", BASE_UTC)
	t.check(WildlifeState.all_agents(w_saver).size() <= 10, "saver reconcile <= 10 agents")
	t.eq(WildlifeSimulator.validate(w_saver, forest50, "saver").ok, true, "saver state valid")


static func total_of(counts: Dictionary) -> int:
	var total := 0
	for id in counts:
		total += int(counts[id])
	return total


static func run_a02(t) -> void:
	t.begin("A02 species FSM cycles rabbit/fox/deer over 10 sim minutes")
	var forest: Dictionary = _forest(12345, 75)
	var w: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	t.eq(WildlifeSimulator.validate(w, forest, "balanced").ok, true, "initial valid")
	var seen := {"rabbit": {}, "fox": {}, "deer": {}}
	var states_used := {}
	var cur: Dictionary = w
	var step_count: int = 2400 # 10 минут при tick 250 мс
	for i in range(step_count):
		cur = WildlifeSimulator.step(cur, forest, "balanced", 250)
		for a in WildlifeState.all_agents(cur):
			var sp: String = str(a.species)
			if seen.has(sp):
				seen[sp][str(a.state)] = true
			states_used[str(a.state)] = true
		if i % 60 == 0:
			var v: Dictionary = WildlifeSimulator.validate(cur, forest, "balanced")
			if not v.ok:
				t.check(false, "validate failed at step %d: %s" % [i, str(v.errors)])
				break
	t.eq(WildlifeSimulator.validate(cur, forest, "balanced").ok, true, "validate ok after 10 sim minutes")
	for sp in ["rabbit", "fox", "deer"]:
		var allowed: Array = WildlifeFsm.allowed_states(sp)
		t.check(seen[sp].size() > 0, "A02 %s observed states" % sp)
		for st in seen[sp]:
			t.check(allowed.has(st), "A02 %s state %s allowed" % [sp, st])
		t.check(seen[sp].has("roam"), "A02 %s demonstrates roam" % sp)
		t.check(seen[sp].has("idle") or seen[sp].has("rest"), "A02 %s demonstrates idle/rest" % sp)
		t.check(seen[sp].has("feed"), "A02 %s demonstrates feeding" % sp)
		t.check(seen[sp].has("flee") or seen[sp].has("chase") or sp == "deer", "A02 %s flee/chase observed where expected" % sp)
	t.check(seen["deer"].has("seek_water"), "A02 deer seeks water when available")
	t.check(seen["deer"].has("drink"), "A02 deer drinks when available")
	t.check(seen["fox"].has("chase"), "A02 fox hunts rabbit (chase observed)")
	for forbidden in ["dead", "hurt"]:
		t.check(not states_used.has(forbidden), "A02 no %s state" % forbidden)
	# Население не изменилось от симуляции.
	t.eq(total_of_species(cur), total_of_species(w), "A02 population unchanged by simulation")
	t.eq(cur.species.keys().size(), w.species.keys().size(), "A02 species set unchanged")
	# Детерминизм шага: одинаковые входы -> одинаковое состояние.
	var w_a: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	var w_b: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	for i in range(120):
		w_a = WildlifeSimulator.step(w_a, forest, "balanced", 250)
		w_b = WildlifeSimulator.step(w_b, forest, "balanced", 250)
	t.eq(JSON.stringify(w_a), JSON.stringify(w_b), "A02 step deterministic for identical inputs")
	# FSM next_state: запрещённые состояния не возвращаются.
	var cfg: Dictionary = WildlifeConfig.get_species("rabbit")
	var agent: Dictionary = _make_agent("rabbit", 1, 0.25, 0.25)
	var rng: RandomNumberGenerator = ForestHash.rng_for([1, 2])
	agent.state = "idle"
	agent.state_until_ms = 100
	var next: String = WildlifeFsm.next_state(agent, cfg, {"sim_ms": 200, "has_water": true, "has_food": true}, rng)
	t.check(WildlifeFsm.allowed_states("rabbit").has(next), "FSM returns allowed state for rabbit")


static func total_of_species(wildlife: Dictionary) -> int:
	return WildlifeState.all_agents(wildlife).size()


static func run_a03(t) -> void:
	t.begin("A03 fox+rabbit chase/flee, no death, cooldown")
	var forest: Dictionary = _forest(12345, 35)
	var rp: Vector2 = WildlifePathfinder.nearest_passable("rabbit", 0.0, 0.0, forest, 8)
	var fp: Vector2 = WildlifePathfinder.nearest_passable("fox", rp.x + 0.8, rp.y, forest, 8)
	t.check(is_finite(rp.x) and is_finite(fp.x), "found spawn points near center")
	var fseed: int = 111
	var rabbit: Dictionary = _make_agent("rabbit", 1, rp.x, rp.y)
	var fox: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	var w: Dictionary = _manual_wildlife(fseed, BASE_UTC, [rabbit, fox])
	var citizens_before: int = WildlifeState.all_agents(w).size()
	var chase_seen := false
	var flee_seen := false
	var shelter_seen := false
	var gave_up_at := -1
	var cooldown_set_after_chase := false
	for i in range(160): # 40 секунд
		w = WildlifeSimulator.step(w, forest, "balanced", 250)
		var fa: Dictionary = w.species.fox.agents[0]
		var ra: Dictionary = w.species.rabbit.agents[0]
		if fa.state == "chase":
			chase_seen = true
		if ra.state == "flee":
			flee_seen = true
		if ra.state == "shelter":
			shelter_seen = true
		if chase_seen and fa.state != "chase" and gave_up_at < 0:
			gave_up_at = i
			if int(fa.cooldown_until_ms) > int(w.sim_ms):
				cooldown_set_after_chase = true
		if gave_up_at >= 0 and int(fa.cooldown_until_ms) > int(w.sim_ms):
			# В течение cooldown хищник не начинает новую погоню.
			if fa.state == "chase":
				t.check(false, "fox restarted chase during cooldown at step %d" % i)
				break
		var v: Dictionary = WildlifeSimulator.validate(w, forest, "balanced")
		if not v.ok:
			t.check(false, "A03 validate failed at step %d: %s" % [i, str(v.errors)])
			break
	t.check(chase_seen, "fox entered chase")
	t.check(flee_seen, "rabbit entered flee")
	t.check(shelter_seen, "rabbit reached shelter (not killed)")
	t.check(gave_up_at >= 0, "chase ended")
	t.check(cooldown_set_after_chase, "chase cooldown set after giving up")
	t.eq(WildlifeState.all_agents(w).size(), citizens_before, "no agent removed by chase/flee")
	t.eq(int(w.species.fox.population), 1, "fox population unchanged")
	t.eq(int(w.species.rabbit.population), 1, "rabbit population unchanged")
	var v_end: Dictionary = WildlifeSimulator.validate(w, forest, "balanced")
	t.eq(v_end.ok, true, "A03 final state valid: %s" % str(v_end.errors))

	t.begin("A03 no chase during cooldown, chase possible after cooldown")
	# Ручная сцена: лиса в cooldown рядом с кроликом не должна начинать chase.
	var rabbit2: Dictionary = _make_agent("rabbit", 1, rp.x, rp.y)
	rabbit2.flee_cooldown_until_ms = 0
	var fox2: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	fox2.cooldown_until_ms = 1000000 # cooldown active
	var w_cd: Dictionary = _manual_wildlife(fseed, BASE_UTC, [rabbit2, fox2])
	w_cd = WildlifeSimulator.step(w_cd, forest, "balanced", 250)
	t.check(w_cd.species.fox.agents[0].state != "chase", "no chase while cooldown active")
	# После истечения cooldown погоня возможна снова.
	fox2.cooldown_until_ms = 0
	rabbit2.state = "idle"
	rabbit2.state_until_ms = 2000
	var w_ready: Dictionary = _manual_wildlife(fseed, BASE_UTC, [rabbit2, fox2])
	w_ready = WildlifeSimulator.step(w_ready, forest, "balanced", 250)
	t.eq(w_ready.species.fox.agents[0].state, "chase", "chase starts when cooldown expired and prey near")
	# Добыча в shelter недоступна для погони.
	var rabbit3: Dictionary = _make_agent("rabbit", 1, rp.x, rp.y)
	rabbit3.state = "shelter"
	rabbit3.state_until_ms = 5000
	var fox3: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	var w_shelter: Dictionary = _manual_wildlife(fseed, BASE_UTC, [rabbit3, fox3])
	w_shelter = WildlifeSimulator.step(w_shelter, forest, "balanced", 250)
	t.check(w_shelter.species.fox.agents[0].state != "chase", "no chase on prey in shelter")
	# Вне detect_radius погоня не начинается.
	var rabbit4: Dictionary = _make_agent("rabbit", 1, 0.25, 0.25)
	var fox4: Dictionary = _make_agent("fox", 2, 0.25 + 12.0, 0.25) # далеко за пределами detect 7м, если клетка проходима
	var far: Vector2 = WildlifePathfinder.nearest_passable("fox", 12.0, 12.0, forest, 16)
	fox4.x = far.x
	fox4.z = far.y
	var w_far: Dictionary = _manual_wildlife(fseed, BASE_UTC, [rabbit4, fox4])
	if Vector2(far.x, far.y).distance_to(Vector2(rabbit4.x, rabbit4.z)) > float(WildlifeConfig.get_species("fox").detect_radius):
		w_far = WildlifeSimulator.step(w_far, forest, "balanced", 250)
		t.check(w_far.species.fox.agents[0].state != "chase", "no chase outside detect radius")

	t.begin("A03 fox does not chase deer; wolf chases deer")
	var deer: Dictionary = _make_agent("deer", 1, rp.x, rp.y)
	var fox_d: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	var w_fd: Dictionary = _manual_wildlife(fseed, BASE_UTC, [deer, fox_d])
	w_fd = WildlifeSimulator.step(w_fd, forest, "balanced", 250)
	t.check(w_fd.species.fox.agents[0].state != "chase", "fox does not chase deer")
	# Волк + олень рядом (если в пределах detect 9м).
	var deer_w: Dictionary = _make_agent("deer", 1, rp.x, rp.y)
	var wolf: Dictionary = _make_agent("wolf", 2, fp.x, fp.y)
	var w_wd: Dictionary = _manual_wildlife(fseed, BASE_UTC, [deer_w, wolf])
	var w_wd_next: Dictionary = WildlifeSimulator.step(w_wd, forest, "balanced", 250)
	t.eq(w_wd_next.species.wolf.agents[0].state, "chase", "wolf chases deer")
	t.eq(w_wd_next.species.deer.agents[0].state, "flee", "deer flees wolf")
	# Погоня не создаёт наград/истории/изменений деревьев (симулятор не трогает forest).
	t.eq(int(forest.trees.size()), 35, "forest trees unchanged by chase")


static func run_a04(t) -> void:
	t.begin("A04 pathfinder passability and A* around obstacles")
	ForestField.clear_cache()
	WildlifePathfinder.clear_cache()
	var forest: Dictionary = _forest(1, 50) # ring3, есть вода и скалы
	var seed_value: int = int(forest.seed)
	var version: int = 2
	# Центральная поляна: наземный проходим, утка нет.
	t.check(WildlifePathfinder.is_passable("rabbit", 0.25, 0.25, forest), "rabbit passable on central land")
	t.check(not WildlifePathfinder.is_passable("duck", 0.25, 0.25, forest), "duck cannot walk on central land")
	# Находим водную клетку и клетку скалы.
	var water_center: Vector2 = Vector2(-INF, -INF)
	var rock_center: Vector2 = Vector2(-INF, -INF)
	var bounds: Dictionary = forest.bounds
	var cs: float = 0.5
	var gx0: int = int(floor(float(bounds.min_x) / cs))
	var gx1: int = int(ceil(float(bounds.max_x) / cs))
	var gz0: int = int(floor(float(bounds.min_z) / cs))
	var gz1: int = int(ceil(float(bounds.max_z) / cs))
	for gx in range(gx0, gx1):
		if water_center.x > -INF and rock_center.x > -INF:
			break
		for gz in range(gz0, gz1):
			var c := Vector2((float(gx) + 0.5) * cs, (float(gz) + 0.5) * cs)
			if not WildlifePathfinder.is_passable("rabbit", c.x, c.y, forest) and water_center.x == -INF:
				# различаем воду и скалу
				if ForestField.is_water(c.x, c.y, seed_value, version):
					water_center = c
					continue
			if water_center.x == -INF and ForestField.is_water(c.x, c.y, seed_value, version):
				water_center = c
			if rock_center.x == -INF and ForestField.is_rock(c.x, c.y, seed_value, version):
				rock_center = c
			if water_center.x > -INF and rock_center.x > -INF:
				break
	t.check(water_center.x > -INF, "found water cell center")
	t.check(rock_center.x > -INF, "found rock cell center")
	if water_center.x > -INF:
		t.check(not WildlifePathfinder.is_passable("rabbit", water_center.x, water_center.y, forest), "rabbit cannot enter water")
		t.check(not WildlifePathfinder.is_passable("deer", water_center.x, water_center.y, forest), "deer cannot enter water")
		t.check(WildlifePathfinder.is_passable("duck", water_center.x, water_center.y, forest), "duck passable on water")
	if rock_center.x > -INF:
		t.check(not WildlifePathfinder.is_passable("rabbit", rock_center.x, rock_center.y, forest), "rabbit cannot enter rock")
		t.check(not WildlifePathfinder.is_passable("duck", rock_center.x, rock_center.y, forest), "duck cannot enter rock")
		# Путь в обход скалы: старт и цель — проходимые клетки по разные стороны.
		var left := Vector2(-INF, -INF)
		var right := Vector2(-INF, -INF)
		for d in range(1, 8):
			if left.x == -INF:
				var lc := Vector2(rock_center.x - float(d) * 0.5, rock_center.y)
				if WildlifePathfinder.is_passable("rabbit", lc.x, lc.y, forest):
					left = lc
			if right.x == -INF:
				var rc := Vector2(rock_center.x + float(d) * 0.5, rock_center.y)
				if WildlifePathfinder.is_passable("rabbit", rc.x, rc.y, forest):
					right = rc
		if left.x > -INF and right.x > -INF:
			var path: Array = WildlifePathfinder.find_path("rabbit", left, right, forest, 512)
			t.check(not path.is_empty(), "path around rock found")
			for pt in path:
				t.check(WildlifePathfinder.is_passable("rabbit", float(pt.x), float(pt.z), forest), "path point passable (not water/rock)")
			var tiny: Array = WildlifePathfinder.find_path("rabbit", left, right, forest, 2)
			if left.distance_to(right) > 1.0:
				t.check(tiny.is_empty(), "A* returns empty when max_nodes exceeded")
	# nearest_passable
	var near_rabbit: Vector2 = WildlifePathfinder.nearest_passable("rabbit", water_center.x, water_center.y, forest, 16)
	t.check(near_rabbit.x > -1.0e20, "nearest_passable rabbit near water found")
	if near_rabbit.x > -1.0e20:
		t.check(WildlifePathfinder.is_passable("rabbit", near_rabbit.x, near_rabbit.y, forest), "nearest_passable rabbit valid")
	var near_duck_far: Vector2 = WildlifePathfinder.nearest_passable("duck", 0.25, 0.25, forest, 0)
	t.eq(near_duck_far, Vector2(-INF, -INF), "nearest_passable radius 0 at impassable -> -INF")
	var near_duck: Vector2 = WildlifePathfinder.nearest_passable("duck", 0.25, 0.25, forest, 40)
	t.check(near_duck.x > -1.0e20, "nearest_passable duck found within ring")
	if near_duck.x > -1.0e20:
		t.check(WildlifePathfinder.is_passable("duck", near_duck.x, near_duck.y, forest), "nearest_passable duck valid")

	t.begin("A04 movement never enters water/rock; duck stays water/shore; invalid spawn sanitized")
	# Наземные: ручной агент идёт к дальней точке через 300 шагов, каждый шаг проходим.
	var start_r: Vector2 = WildlifePathfinder.nearest_passable("rabbit", 0.25, 0.25, forest, 8)
	var goal_r: Vector2 = WildlifePathfinder.nearest_passable("rabbit", 5.0, 5.0, forest, 10)
	var ra: Dictionary = _make_agent("rabbit", 1, start_r.x, start_r.y)
	ra.state = "roam"
	ra.state_until_ms = 10_000_000
	ra.target_x = goal_r.x
	ra.target_z = goal_r.y
	var w_land: Dictionary = _manual_wildlife(321, BASE_UTC, [ra])
	var moved := false
	for i in range(120):
		w_land = WildlifeSimulator.step(w_land, forest, "balanced", 250)
		var a: Dictionary = w_land.species.rabbit.agents[0]
		if Vector2(float(a.x), float(a.z)).distance_to(start_r) > 0.2:
			moved = true
		if not WildlifePathfinder.is_passable("rabbit", float(a.x), float(a.z), forest):
			t.check(false, "rabbit ended in impassable cell at step %d" % i)
			break
	t.check(moved, "rabbit moved toward roam target")
	t.eq(WildlifeSimulator.validate(w_land, forest, "balanced").ok, true, "land agent valid after movement")
	# Утка: плавает между водными/береговыми клетками, не выходит на land.
	if water_center.x > -INF:
		var duck_goal: Vector2 = WildlifePathfinder.nearest_passable("duck", water_center.x + 2.0, water_center.y, forest, 16)
		var duck: Dictionary = _make_agent("duck", 1, water_center.x, water_center.y)
		duck.state = "roam"
		duck.state_until_ms = 10_000_000
		duck.target_x = duck_goal.x
		duck.target_z = duck_goal.y
		var w_duck: Dictionary = _manual_wildlife(322, BASE_UTC, [duck])
		for i in range(120):
			w_duck = WildlifeSimulator.step(w_duck, forest, "balanced", 250)
			var da: Dictionary = w_duck.species.duck.agents[0]
			if not WildlifePathfinder.is_passable("duck", float(da.x), float(da.z), forest):
				t.check(false, "duck entered land/rock at step %d" % i)
				break
			var nat: Dictionary = ForestField.nature_at(float(da.x), float(da.z), seed_value, version)
			if nat.kind != "water" and nat.kind != "shore":
				t.check(false, "duck nature kind %s at step %d" % [str(nat.kind), i])
				break
		t.eq(WildlifeSimulator.validate(w_duck, forest, "balanced").ok, true, "duck valid after movement")
	# Искусственно невалидные позиции санитизируются шагом.
	var bad_rabbit: Dictionary = _make_agent("rabbit", 1, water_center.x if water_center.x > -INF else 0.0, water_center.y if water_center.x > -INF else 0.0)
	var bad_duck: Dictionary = _make_agent("duck", 2, 0.25, 0.25)
	var w_bad: Dictionary = _manual_wildlife(323, BASE_UTC, [bad_rabbit, bad_duck])
	w_bad = WildlifeSimulator.step(w_bad, forest, "balanced", 250)
	t.check(WildlifePathfinder.is_passable("rabbit", float(w_bad.species.rabbit.agents[0].x), float(w_bad.species.rabbit.agents[0].z), forest), "invalid rabbit position relocated")
	t.check(WildlifePathfinder.is_passable("duck", float(w_bad.species.duck.agents[0].x), float(w_bad.species.duck.agents[0].z), forest), "invalid duck position relocated")
	t.eq(WildlifeSimulator.validate(w_bad, forest, "balanced").ok, true, "sanitized state valid")
	# Reload: сохранение wildlife без путей и валидная загрузка.
	var path: String = _state_file(t, "a04_reload")
	var store := SaveStore.new(path)
	var st: Dictionary = SaveState.empty(seed_value)
	st["forest"] = forest
	var repo: ForestRepository = _repo(path, store)
	t.check(repo.set_wildlife(w_land, BASE_UTC).ok, "wildlife saved")
	var repo2: ForestRepository = _repo(path)
	var loaded_w: Dictionary = repo2.get_wildlife()
	t.check(not loaded_w.is_empty(), "wildlife loaded")
	for a in WildlifeState.all_agents(loaded_w):
		t.check(typeof(a.path) == TYPE_ARRAY and a.path.is_empty(), "path empty after load")
		t.check(WildlifePathfinder.is_passable(str(a.species), float(a.x), float(a.z), forest), "loaded position passable")
	t.eq(WildlifeSimulator.validate(loaded_w, forest, "balanced").ok, true, "loaded wildlife valid")
	t.remove_dir_recursive(t.unique_dir("a04_reload"))


static func run_a05(t) -> void:
	t.begin("A05 bounded offline reconcile 24h/10m/clock rollback")
	var forest: Dictionary = _forest(1, 50)
	var w0: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	var agents_before: int = WildlifeState.all_agents(w0).size()
	# 24 часа
	var t0: int = Time.get_ticks_msec()
	var w_day: Dictionary = WildlifeSimulator.reconcile(w0, forest, "balanced", BASE_UTC + DAY)
	var elapsed_ms: int = Time.get_ticks_msec() - t0
	t.check(elapsed_ms < 500, "A05 24h reconcile under 500ms (actual %d ms)" % elapsed_ms)
	var extra_sim: int = int(w_day.sim_ms) - int(w0.sim_ms)
	t.check(extra_sim <= 60 * 250, "A05 steps bounded by max_offline_steps (sim delta %d <= 15000)" % extra_sim)
	t.eq(int(w_day.last_sim_utc_ms), BASE_UTC + DAY, "A05 last_sim_utc updated")
	t.eq(WildlifeSimulator.validate(w_day, forest, "balanced").ok, true, "A05 valid after 24h offline")
	var desired: Dictionary = WildlifeHabitat.desired_counts(forest, "balanced")
	for sp in w_day.species:
		t.eq(int(w_day.species[sp].population), int(desired.get(sp, 0)), "A05 population matches desired after 24h (%s)" % sp)
	for sp in desired:
		t.check(w_day.species.has(sp), "A05 desired species present after 24h (%s)" % sp)
	for a in WildlifeState.all_agents(w_day):
		var cfg: Dictionary = WildlifeConfig.get_species(str(a.species))
		t.check(WildlifeFsm.allowed_states(str(a.species)).has(str(a.state)), "A05 state allowed")
		t.check(str(a.state) != "dead" and str(a.state) != "hurt", "A05 no dead/hurt")
		t.check(int(a.state_until_ms) <= int(w_day.sim_ms) + 12000, "A05 state timer clamped")
		t.check(int(a.cooldown_until_ms) <= int(w_day.sim_ms) + int(cfg.chase_cooldown_ms) + 1000, "A05 chase cooldown clamped")
		t.check(int(a.next_food_at_ms) <= int(w_day.sim_ms) + 60000, "A05 food timer clamped")
		t.check(int(a.next_water_at_ms) <= int(w_day.sim_ms) + 70000, "A05 water timer clamped")
		t.check((a.path as Array).is_empty(), "A05 path cleared after offline")
		t.check(WildlifePathfinder.is_passable(str(a.species), float(a.x), float(a.z), forest), "A05 offline position passable")
	# Детерминизм: одинаковые входы -> одинаковый результат.
	var w_day2: Dictionary = WildlifeSimulator.reconcile(w0.duplicate(true), forest, "balanced", BASE_UTC + DAY)
	t.eq(JSON.stringify(w_day2), JSON.stringify(w_day), "A05 offline reconcile deterministic")
	# 10 минут
	var w_10m: Dictionary = WildlifeSimulator.reconcile(w0, forest, "balanced", BASE_UTC + 10 * MIN)
	var delta_10m: int = int(w_10m.sim_ms) - int(w0.sim_ms)
	t.check(delta_10m > 0 and delta_10m <= 60 * 250, "A05 10m offline bounded (%d)" % delta_10m)
	t.eq(WildlifeSimulator.validate(w_10m, forest, "balanced").ok, true, "A05 valid after 10m offline")
	# Откат часов: 0 шагов, sim_ms не уменьшается, состояние валидно.
	var w_back: Dictionary = WildlifeSimulator.reconcile(w_day, forest, "balanced", BASE_UTC + DAY - 3600_000)
	t.eq(int(w_back.sim_ms), int(w_day.sim_ms), "A05 clock rollback makes 0 steps (sim_ms unchanged)")
	t.eq(int(w_back.last_sim_utc_ms), BASE_UTC + DAY - 3600_000, "A05 last_sim_utc follows new wall clock")
	t.eq(WildlifeSimulator.validate(w_back, forest, "balanced").ok, true, "A05 valid after clock rollback")
	# Профили: разные лимиты шагов.
	for profile_name in ["saver", "high"]:
		var prof: Dictionary = WildlifeConfig.get_profile(profile_name)
		var w_p: Dictionary = WildlifeSimulator.create_initial(forest, profile_name, BASE_UTC)
		var w_off: Dictionary = WildlifeSimulator.reconcile(w_p, forest, profile_name, BASE_UTC + 10 * DAY)
		var delta_p: int = int(w_off.sim_ms) - int(w_p.sim_ms)
		t.check(delta_p <= int(prof.max_offline_steps) * int(prof.sim_tick_ms), "A05 %s offline steps bounded" % profile_name)
		t.eq(WildlifeSimulator.validate(w_off, forest, profile_name).ok, true, "A05 %s offline valid" % profile_name)
	# После reconcile обычная симуляция продолжается.
	var cont: Dictionary = w_day
	for i in range(20):
		cont = WildlifeSimulator.step(cont, forest, "balanced", 250)
	t.eq(WildlifeSimulator.validate(cont, forest, "balanced").ok, true, "A05 simulation continues after reconcile")
	t.eq(WildlifeState.all_agents(cont).size(), total_of_species(cont), "A05 agent count consistent after continuation")

	t.begin("A05 wildlife does not affect rewards/history/trees/remainder")
	var path: String = _state_file(t, "a05_repo")
	var store_a05 := SaveStore.new(path)
	var st_a05: Dictionary = SaveState.empty(1)
	st_a05["forest"] = forest
	t.check(store_a05.save_state(st_a05), "A05 forest state saved")
	var repo: ForestRepository = _repo(path)
	t.check(repo.set_wildlife(w0, BASE_UTC).ok, "save wildlife seed state")
	var forest_before: Dictionary = repo.get_forest()
	var sessions_before: Array = repo.get_sessions()
	var remainder_before: int = repo.get_remainder_ms()
	var w_load: Dictionary = repo.get_wildlife()
	var reconciled: Dictionary = WildlifeSimulator.reconcile(w_load, forest_before, "balanced", BASE_UTC + DAY)
	t.check(repo.set_wildlife(reconciled, BASE_UTC + DAY).ok, "save reconciled wildlife")
	t.eq(repo.get_forest(), forest_before, "wildlife reconcile leaves forest unchanged")
	t.eq(repo.get_sessions(), sessions_before, "wildlife reconcile leaves history unchanged")
	t.eq(repo.get_remainder_ms(), remainder_before, "wildlife reconcile leaves reward remainder unchanged")
	t.eq(WildlifeSimulator.validate(repo.get_wildlife(), forest_before, "balanced").ok, true, "persisted reconciled wildlife valid")
	var repo_reload: ForestRepository = _repo(path)
	t.eq(WildlifeSimulator.validate(repo_reload.get_wildlife(), forest_before, "balanced").ok, true, "wildlife valid after reload")
	t.eq(repo_reload.get_forest(), forest_before, "forest unchanged after wildlife reload")
	t.remove_dir_recursive(t.unique_dir("a05_repo"))


static func run_controller_and_persistence(t) -> void:
	t.begin("wildlife/repository set_wildlife atomicity and write failure")
	var path: String = _state_file(t, "wlife_repo")
	var store := FailingStore.new(path)
	var repo: ForestRepository = _repo(path, store)
	var forest: Dictionary = _forest(10, 10) # только rabbit по порогу (10 деревьев)
	store.fail = false
	# Сохраняем лес с 10 деревьями как bulk-лес без сессий (валидно для SaveState).
	var st: Dictionary = SaveState.empty(10)
	st["forest"] = forest
	t.check(store.save_state(st), "forest state saved")
	repo = _repo(path, store)
	var w: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	t.check(w.species.has("rabbit"), "10 trees -> rabbit seeded")
	var forest_before: Dictionary = repo.get_forest()
	var sessions_before: Array = repo.get_sessions()
	var remainder_before: int = repo.get_remainder_ms()
	store.fail = true
	var failed: Dictionary = repo.set_wildlife(w, BASE_UTC)
	t.check(not failed.ok, "set_wildlife fails on write error")
	t.eq(failed.error, "persist_failed", "persist_failed code")
	t.eq(repo.get_wildlife(), {}, "memory wildlife unchanged on failed write")
	store.fail = false
	var saved: Dictionary = repo.set_wildlife(w, BASE_UTC)
	t.check(saved.ok, "set_wildlife ok after recovery")
	t.check(not repo.get_wildlife().is_empty(), "wildlife stored")
	t.eq(repo.get_forest(), forest_before, "set_wildlife keeps forest unchanged")
	t.eq(repo.get_sessions(), sessions_before, "set_wildlife keeps history unchanged")
	t.eq(repo.get_remainder_ms(), remainder_before, "set_wildlife keeps remainder unchanged")
	for a in WildlifeState.all_agents(repo.get_wildlife()):
		t.check((a.path as Array).is_empty(), "stored agent path empty")
	var repo_reload: ForestRepository = _repo(path)
	t.eq(WildlifeSimulator.validate(repo_reload.get_wildlife(), forest_before, "balanced").ok, true, "stored wildlife valid after reload")
	# Legacy state без поля wildlife валиден и грузится с wildlife = {}.
	var path_legacy: String = _state_file(t, "wlife_legacy")
	var legacy_state: Dictionary = SaveState.empty(5)
	legacy_state.erase("wildlife")
	var legacy_store := SaveStore.new(path_legacy)
	t.check(legacy_store.save_state(legacy_state), "legacy state without wildlife field valid")
	var legacy_repo: ForestRepository = _repo(path_legacy)
	t.eq(legacy_repo.get_wildlife(), {}, "legacy save -> empty wildlife")
	t.eq(legacy_repo.load_info.ok, true, "legacy save loads ok")
	# Невалидный wildlife отвергается SaveState.validate / SaveStore.save_state.
	var bad_state: Dictionary = SaveState.empty(5)
	var bad_w: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	bad_w.species.rabbit.agents[0].state = "dead"
	bad_state["wildlife"] = bad_w
	t.check(not SaveState.validate(bad_state).ok, "dead state rejected by SaveState.validate")
	bad_w.species.rabbit.agents[0].state = "idle"
	bad_w.species.rabbit.population = 99
	bad_state["wildlife"] = bad_w
	t.check(not SaveState.validate(bad_state).ok, "population mismatch rejected")
	t.remove_dir_recursive(t.unique_dir("wlife_repo"))
	t.remove_dir_recursive(t.unique_dir("wlife_legacy"))

	t.begin("wildlife/commit_completed auto-reconcile preserves reward and updates wildlife")
	var path_c: String = _state_file(t, "wlife_commit")
	var repo_c: ForestRepository = _repo(path_c)
	var forest_c: Dictionary = _forest(10, 10)
	var st_c: Dictionary = SaveState.empty(10)
	st_c["forest"] = forest_c
	t.check(SaveStore.new(path_c).save_state(st_c), "commit test forest saved")
	repo_c = _repo(path_c)
	var w_c: Dictionary = WildlifeSimulator.reconcile({}, forest_c, "balanced", BASE_UTC)
	t.check(repo_c.set_wildlife(w_c, BASE_UTC).ok, "initial wildlife saved")
	var begin_c: Dictionary = repo_c.begin_session({
		"id": "wlife_sess", "planned_ms": 25 * MIN, "start_utc_ms": BASE_UTC,
		"deadline_utc_ms": BASE_UTC + 25 * MIN, "end_utc_ms": -1, "zone_id": "UTC",
		"species": "pine", "category_id": "", "status": "focusing",
		"monotonic_anchor_ms": 1000, "boot_id": "boot-a", "reward_policy_version": "R01@1",
	})
	t.check(begin_c.ok, "begin session with wildlife ok")
	var done_c: Dictionary = repo_c.commit_completed("wlife_sess", BASE_UTC + 25 * MIN)
	t.check(done_c.ok, "commit completed with wildlife ok")
	t.eq(repo_c.get_tree_count(), 11, "tree awarded (10 bulk + 1 session)")
	t.eq(done_c.reward_count, 1, "reward computed independently of wildlife")
	t.check(not repo_c.get_wildlife().is_empty(), "wildlife still present after commit")
	t.eq(WildlifeSimulator.validate(repo_c.get_wildlife(), repo_c.get_forest(), "balanced").ok, true, "wildlife valid after commit")
	t.eq(repo_c.get_sessions().size(), 1, "session history updated")
	t.remove_dir_recursive(t.unique_dir("wlife_commit"))

	t.begin("wildlife/controller reconcile, advance max 2 ticks, signal, save_if_due, profile")
	var path_ctrl: String = _state_file(t, "wlife_ctrl")
	var store_ctrl := SaveStore.new(path_ctrl)
	var repo_ctrl: ForestRepository = _repo(path_ctrl, store_ctrl)
	var forest_ctrl: Dictionary = _forest(1, 50)
	var st_ctrl: Dictionary = SaveState.empty(1)
	st_ctrl["forest"] = forest_ctrl
	t.check(store_ctrl.save_state(st_ctrl), "controller test forest saved")
	repo_ctrl = _repo(path_ctrl)
	var clock := FakeClock.new()
	clock.wall_ms = BASE_UTC
	var ctrl := WildlifeController.new(repo_ctrl, clock, Callable())
	var snapshots: Array = []
	ctrl.wildlife_changed.connect(func(s): snapshots.append(s))
	var rec_res: Dictionary = ctrl.reconcile(BASE_UTC)
	t.check(rec_res.ok, "controller reconcile ok")
	t.check(snapshots.size() >= 1, "wildlife_changed emitted on reconcile")
	var snap: Dictionary = ctrl.get_snapshot()
	t.eq(snap.profile, "balanced", "snapshot profile balanced")
	t.eq(snap.version, "W01@1", "snapshot version")
	t.eq(snap.last_sim_utc_ms, BASE_UTC, "snapshot last_sim_utc")
	t.check(snap.active_agents > 0, "snapshot active agents > 0")
	t.check(snap.species.has("duck"), "50 trees with water -> duck in snapshot")
	t.check(not snap.species.has("bear"), "250 threshold not reached -> no bear")
	var agents_ctrl: Array = ctrl.get_active_agents()
	t.eq(agents_ctrl.size(), snap.active_agents, "get_active_agents matches snapshot count")
	for a in agents_ctrl:
		for key in ["id", "species", "x", "z", "state", "heading_x", "heading_z", "animation", "moving"]:
			t.check(a.has(key), "visual agent field %s" % key)
		t.check(WildlifeFsm.allowed_states(str(a.species)).has(str(a.state)), "visual agent state allowed")
	# advance: не более 2 тиков за кадр.
	var sim_before: int = int(ctrl._wildlife.sim_ms)
	ctrl.advance(1000) # tick 250 -> 2 тика (500 мс), излишек отбрасывается
	var sim_after: int = int(ctrl._wildlife.sim_ms)
	t.eq(sim_after - sim_before, 500, "advance clamps to max 2 ticks per frame")
	t.check(snapshots.size() >= 1, "advance emits signal")
	var sim_before2: int = int(ctrl._wildlife.sim_ms)
	ctrl.advance(250)
	t.eq(int(ctrl._wildlife.sim_ms) - sim_before2, 250, "advance single tick")
	# save_if_due: не чаще интервала.
	var last_saved: int = int(ctrl._last_save_utc_ms)
	ctrl.save_if_due(BASE_UTC + 1000)
	t.eq(int(ctrl._last_save_utc_ms), last_saved, "save_if_due skips within 15s interval")
	ctrl.save_if_due(BASE_UTC + 16000)
	t.eq(int(ctrl._last_save_utc_ms), BASE_UTC + 16000, "save_if_due saves after interval")
	t.check(not repo_ctrl.get_wildlife().is_empty(), "wildlife persisted by save_if_due")
	# Смена профиля через настройки: saver уменьшает число активных.
	var upd: Dictionary = repo_ctrl.update_settings({"performance_profile": "saver"})
	t.check(upd.ok, "profile setting updated")
	var rec_saver: Dictionary = ctrl.reconcile(BASE_UTC + 16000)
	t.check(rec_saver.ok, "reconcile after profile change ok")
	var snap_saver: Dictionary = ctrl.get_snapshot()
	t.eq(snap_saver.profile, "saver", "snapshot profile saver")
	t.check(snap_saver.active_agents <= 10, "saver caps active agents at 10")
	t.eq(WildlifeSimulator.validate(ctrl._wildlife, repo_ctrl.get_forest(), "saver").ok, true, "saver state valid")
	# profile_provider callable переопределяет профиль.
	var ctrl_high := WildlifeController.new(repo_ctrl, clock, func(): return "high")
	ctrl_high.reconcile(BASE_UTC + 17000)
	t.eq(ctrl_high.get_snapshot().profile, "high", "profile_provider callable respected")
	ctrl.free()
	ctrl_high.free()
	t.remove_dir_recursive(t.unique_dir("wlife_ctrl"))

	t.begin("wildlife/validate detects errors")
	var forest_v: Dictionary = _forest(1, 50)
	var good: Dictionary = WildlifeSimulator.create_initial(forest_v, "balanced", BASE_UTC)
	t.eq(WildlifeSimulator.validate(good, forest_v, "balanced").ok, true, "good state valid")
	var bad1: Dictionary = good.duplicate(true)
	bad1.species.rabbit.agents[0].state = "dead"
	t.check(not WildlifeSimulator.validate(bad1, forest_v, "balanced").ok, "validate rejects dead state")
	var bad2: Dictionary = good.duplicate(true)
	bad2.species.rabbit.agents[0].x = NAN
	t.check(not WildlifeSimulator.validate(bad2, forest_v, "balanced").ok, "validate rejects NaN position")
	var bad3: Dictionary = good.duplicate(true)
	bad3.species.rabbit.population = 5
	t.check(not WildlifeSimulator.validate(bad3, forest_v, "balanced").ok, "validate rejects population mismatch")
	var bad4: Dictionary = good.duplicate(true)
	bad4.species.rabbit.agents[0].x = 9999.0
	t.check(not WildlifeSimulator.validate(bad4, forest_v, "balanced").ok, "validate rejects out-of-bounds/impassable")
	var bad5: Dictionary = good.duplicate(true)
	# Превышение лимита saver: дублируем агентов до >10.
	while WildlifeState.all_agents(bad5).size() <= 10:
		var any_sp := ""
		for sp in bad5.species:
			any_sp = sp
			break
		var clone: Dictionary = bad5.species[any_sp].agents[0].duplicate(true)
		clone.id = int(bad5.next_agent_id)
		bad5.next_agent_id = int(bad5.next_agent_id) + 1
		bad5.species[any_sp].agents.append(clone)
		bad5.species[any_sp].population = bad5.species[any_sp].agents.size()
	t.check(not WildlifeSimulator.validate(bad5, forest_v, "saver").ok, "validate rejects profile over limit")
