extends RefCounted
## Приёмочные тесты этапа 005 (A01-A05): Wildlife — 13 видов, пороги/среда, FSM, chase/flee, препятствия, офлайн, атомарность.

const TestClock = preload("res://tests/harness/test_clock.gd")
const FocusController = preload("res://src/controllers/focus_controller.gd")
const ForestRepository = preload("res://src/data/forest_repository.gd")
const SaveStore = preload("res://src/data/save_store.gd")

const DAY := 86_400_000
const MIN := 60_000
const BASE_UTC := 1_800_000_000_000
const SEED := 12345
const THRESHOLDS := {
	"rabbit": 10, "fox": 35, "deer": 75, "butterfly": 1, "small_bird": 3, "squirrel": 15,
	"hedgehog": 20, "owl": 40, "duck": 50, "boar": 100, "elk": 150, "wolf": 200, "bear": 250,
}


class FailingStore extends SaveStore:
	var fail: bool = false

	func save_state(state: Dictionary) -> bool:
		if fail:
			last_error = "injected_failure"
			return false
		return super.save_state(state)


func run(t) -> void:
	ForestField.clear_cache()
	Undergrowth.clear_cache()
	WildlifeHabitat.clear_cache()
	WildlifePathfinder.clear_cache()
	WildlifeSimulator.clear_cache()
	_config(t)
	_a01(t)
	_a02(t)
	_a03(t)
	_a04(t)
	_a05(t)


func _path(t, case_id: String) -> String:
	return t.store_dir(case_id).path_join("state.json")


func _forest(seed_value: int, tree_count: int) -> Dictionary:
	var forest: Dictionary = ForestState.defaults(seed_value)
	if tree_count > 0:
		TreePlacement.place_trees(forest, tree_count, "pine", BASE_UTC, "acc_wl")
	return forest


func _env_ok(id: String, m: Dictionary, present: Dictionary) -> bool:
	var trees: int = int(m.get("trees_total", 0))
	if trees < int(THRESHOLDS[id]):
		return false
	var land: int = int(m.get("land_cells", 0))
	var forest: int = int(m.get("forest_cells", 0))
	var meadow: int = int(m.get("meadow_cells", 0))
	var water: int = int(m.get("water_cells", 0))
	var shore: int = int(m.get("shore_cells", 0))
	var bushes: int = int(m.get("bushes", 0))
	var flowers: int = int(m.get("flowers", 0))
	match id:
		"rabbit":
			return land > 0 and (meadow + bushes) >= int(THRESHOLDS["rabbit"])
		"fox":
			return land > 0 and (forest + meadow) > 0 and int(present.get("rabbit", 0)) > 0
		"deer":
			return land > 0 and forest > 0
		"butterfly":
			return meadow > 0 and flowers >= 1
		"small_bird":
			return land > 0 and trees >= 3
		"squirrel":
			return land > 0 and trees >= 15
		"hedgehog":
			return land > 0 and (forest + meadow) > 0
		"owl":
			return trees >= 40 and forest > 0
		"duck":
			return water >= 4 and shore >= 2
		"boar", "elk", "bear":
			return land > 0 and forest > 0
		"wolf":
			return land > 0 and forest > 0 and (int(present.get("deer", 0)) > 0 or int(present.get("elk", 0)) > 0 or int(present.get("boar", 0)) > 0)
	return false


func _total(counts: Dictionary) -> int:
	var total := 0
	for k in counts:
		total += int(counts[k])
	return total


func _manual_wildlife(seed_value: int, now_utc: int, agents_list: Array) -> Dictionary:
	var w: Dictionary = WildlifeState.empty(seed_value)
	w["last_sim_utc_ms"] = now_utc
	var next_id := 1
	for agent in agents_list:
		if not w.species.has(agent.species):
			w.species[agent.species] = {"population": 0, "agents": []}
		w.species[agent.species].agents.append(agent)
		next_id = max(next_id, int(agent.id) + 1)
	for sp in w.species:
		w.species[sp]["population"] = w.species[sp].agents.size()
	w.next_agent_id = next_id
	return w


func _make_agent(species: String, id: int, x: float, z: float, sim_ms: int = 0) -> Dictionary:
	var a: Dictionary = WildlifeState.make_agent(id, species, 12345, x, z, sim_ms, ForestHash.rng_for([12345, id]))
	a.next_food_at_ms = sim_ms + 999999
	a.next_water_at_ms = sim_ms + 999999
	a.next_rest_at_ms = sim_ms + 999999
	a.state_until_ms = sim_ms + 2000
	a.cooldown_until_ms = 0
	a.flee_cooldown_until_ms = 0
	return a


func _config(t) -> void:
	t.begin("A00-config", "13 видов, таблица порогов/среды, профили, запрещённые состояния")
	t.eq(WildlifeConfig.SPECIES_ORDER.size(), 13, "13 species in order")
	t.eq(WildlifeConfig.SPECIES.size(), 13, "13 species in table")
	var bad: Array = []
	for sp in WildlifeConfig.SPECIES_ORDER:
		if not THRESHOLDS.has(sp):
			bad.append("unexpected:" + sp)
			continue
		var cfg: Dictionary = WildlifeConfig.get_species(sp)
		if int(cfg.get("threshold", -1)) != int(THRESHOLDS[sp]):
			bad.append("%s:%s" % [sp, str(cfg.get("threshold", -1))])
		for st in cfg.get("states", []):
			if WildlifeConfig.FORBIDDEN_STATES.has(st) or not WildlifeConfig.VALID_STATES.has(st):
				bad.append("state:%s:%s" % [sp, str(st)])
	t.eq(bad, [], "threshold table matches R03 assumptions and states valid")
	t.ok(WildlifeConfig.validate_species_table().get("ok", false), "validate_species_table ok")
	var profiles := {"saver": [10, 500, 2, 40], "balanced": [24, 250, 4, 60], "high": [40, 200, 6, 80]}
	for name in profiles:
		var p: Dictionary = WildlifeConfig.get_profile(name)
		var want: Array = profiles[name]
		t.eq([int(p.max_active_agents), int(p.sim_tick_ms), int(p.path_budget_per_sec), int(p.max_offline_steps)], want, "profile %s values" % name)
	# Видоспецифичные множества состояний.
	t.ok(WildlifeFsm.allowed_states("fox").has("chase"), "fox has chase")
	t.ok(not WildlifeFsm.allowed_states("rabbit").has("chase"), "rabbit has no chase")
	t.ok(WildlifeFsm.allowed_states("rabbit").has("flee"), "rabbit has flee")
	t.ok(WildlifeFsm.allowed_states("deer").has("flee"), "deer has flee")
	t.ok(not WildlifeFsm.allowed_states("duck").has("drink"), "duck has no drink state")
	t.ok(not WildlifeFsm.allowed_states("butterfly").has("drink"), "butterfly has no drink state")
	t.ok(not WildlifeFsm.allowed_states("small_bird").has("seek_water"), "small_bird has no seek_water")
	t.eq(float(WildlifeConfig.get_species("rabbit").run_speed) > float(WildlifeConfig.get_species("fox").run_speed), true, "rabbit run speed > fox run speed")
	t.end()


func _a01(t) -> void:
	t.begin("A01", "Пороги/среда: заселение iff threshold+env, утка без воды, профили, идемпотентность")
	var ns := [0, 1, 3, 10, 15, 20, 35, 40, 50, 75, 100, 150, 200, 250]
	for n in ns:
		var forest: Dictionary = _forest(SEED, n)
		var m: Dictionary = WildlifeHabitat.metrics(forest)
		var counts: Dictionary = WildlifeHabitat.desired_counts(forest, "high")
		t.ok(_total(counts) <= 40, "A01 N=%d high profile cap <= 40" % n)
		if n == 0:
			t.eq(counts, {}, "A01 0 trees -> no species")
		var present := {}
		for sp in WildlifeConfig.SPECIES_ORDER:
			var ok_env: bool = _env_ok(sp, m, present)
			if ok_env:
				if not counts.has(sp):
					t.ok(false, "A01 N=%d: %s missing when threshold+env satisfied" % [n, sp])
				present[sp] = int(counts.get(sp, 1))
			else:
				if counts.has(sp):
					t.ok(false, "A01 N=%d: %s present but env/threshold not satisfied" % [n, sp])
			if counts.has(sp):
				var cfg: Dictionary = WildlifeConfig.get_species(sp)
				t.ok(n >= int(THRESHOLDS[sp]), "A01 N=%d: %s spawned only after threshold" % [n, sp])
				t.ok(int(counts[sp]) >= 1 and int(counts[sp]) <= int(cfg.max_pop), "A01 N=%d: %s population within 1..max_pop" % [n, sp])
		if n >= 10:
			t.ok(counts.has("rabbit"), "A01 N=%d rabbit present" % n)
		if n >= 35:
			t.ok(counts.has("fox"), "A01 N=%d fox present" % n)
		if n >= 75:
			t.ok(counts.has("deer"), "A01 N=%d deer present" % n)
		if n >= 250:
			t.ok(counts.has("bear"), "A01 N=%d bear present" % n)
	# Утка: 50 деревьев без воды (seed 6) vs с водой (seed 1).
	var dry: Dictionary = _forest(6, 50)
	var wet: Dictionary = _forest(1, 50)
	var dry_m: Dictionary = WildlifeHabitat.metrics(dry)
	var wet_m: Dictionary = WildlifeHabitat.metrics(wet)
	t.ok(int(dry_m.water_cells) < 4, "A01 dry fixture has <4 water cells (actual %d)" % int(dry_m.water_cells))
	t.ok(not WildlifeHabitat.desired_counts(dry, "high").has("duck"), "A01 50 trees without water -> no duck")
	t.ok(int(wet_m.water_cells) >= 4 and int(wet_m.shore_cells) >= 2, "A01 wet fixture has water>=4 and shore>=2")
	t.ok(WildlifeHabitat.desired_counts(wet, "high").has("duck"), "A01 50 trees with water/shore -> duck present")
	t.ok(not WildlifeHabitat.desired_counts(_forest(1, 35), "high").has("duck"), "A01 35 trees with water below threshold -> no duck")
	# Приоритет и лимиты профилей на 250 деревьях.
	var f250: Dictionary = _forest(SEED, 250)
	for prof_name in ["saver", "balanced", "high"]:
		var counts_p: Dictionary = WildlifeHabitat.desired_counts(f250, prof_name)
		var cap: int = int(WildlifeConfig.get_profile(prof_name).max_active_agents)
		t.ok(_total(counts_p) <= cap, "A01 %s total <= cap %d" % [prof_name, cap])
		t.ok(counts_p.has("rabbit") and counts_p.has("fox") and counts_p.has("deer"), "A01 %s keeps base species priority" % prof_name)
		if prof_name == "saver":
			t.eq(_total(counts_p), 10, "A01 saver fills budget with base/catalog priority")
			t.ok(not counts_p.has("bear"), "A01 saver drops low-priority bear")
	# Reconcile: заселение, идемпотентность, независимость от таймера фокуса, reload.
	var forest50: Dictionary = _forest(1, 50)
	var w0: Dictionary = WildlifeSimulator.create_initial(forest50, "balanced", BASE_UTC)
	t.eq(WildlifeSimulator.validate(w0, forest50, "balanced").ok, true, "A01 initial wildlife valid")
	var agents0: Array = WildlifeState.all_agents(w0)
	t.ok(agents0.size() > 0, "A01 agents spawned")
	var ids0 := {}
	for a in agents0:
		ids0[int(a.id)] = true
		t.ok(WildlifePathfinder.is_passable(str(a.species), float(a.x), float(a.z), forest50), "A01 spawn passable %s" % str(a.species))
	t.eq(ids0.size(), agents0.size(), "A01 unique agent ids")
	var w1: Dictionary = WildlifeSimulator.reconcile(w0, forest50, "balanced", BASE_UTC)
	t.eq(JSON.stringify(w1), JSON.stringify(w0), "A01 repeat reconcile same now idempotent")
	var w_from_empty: Dictionary = WildlifeSimulator.reconcile({}, forest50, "balanced", BASE_UTC)
	t.eq(WildlifeState.all_agents(w_from_empty).size(), agents0.size(), "A01 reconcile from empty same population")
	t.eq(int(w_from_empty.seed), int(w0.seed), "A01 deterministic wildlife seed")
	var w_saver: Dictionary = WildlifeSimulator.reconcile(w0, forest50, "saver", BASE_UTC)
	t.ok(WildlifeState.all_agents(w_saver).size() <= 10, "A01 saver reconcile <= 10 agents")
	t.eq(WildlifeSimulator.validate(w_saver, forest50, "saver").ok, true, "A01 saver state valid")
	# Таймер фокуса не влияет: тот же лес, активный focusing vs без сессии.
	var path: String = _path(t, "A01_repo")
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	var store := SaveStore.new(path)
	var st: Dictionary = SaveState.empty(1)
	st["forest"] = forest50
	t.ok(store.save_state(st), "A01 forest state saved")
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	var fc := FocusController.new(clock, repo, null)
	var started: Dictionary = fc.start_focus("pine", 25 * MIN)
	t.ok(started.get("ok", false), "A01 focus session started")
	var active_before: Dictionary = repo.get_active_session()
	t.ok(active_before != null, "A01 active focusing session exists")
	var wc := WildlifeController.new(repo, clock)
	var rec_res: Dictionary = wc.reconcile(BASE_UTC)
	t.ok(rec_res.get("ok", false), "A01 wildlife reconcile saved ok")
	var w_after: Dictionary = repo.get_wildlife()
	t.eq(WildlifeState.all_agents(w_after).size(), agents0.size(), "A01 reconcile population independent of focus timer")
	t.eq(WildlifeSimulator.validate(w_after, forest50, "balanced").ok, true, "A01 stored wildlife valid")
	t.eq(str(repo.get_active_session().id), str(active_before.id), "A01 active focus session untouched by wildlife reconcile")
	var repo2 := ForestRepository.new(SaveStore.new(path))
	repo2.load()
	t.eq(WildlifeState.all_agents(repo2.get_wildlife()).size(), agents0.size(), "A01 wildlife persisted after reload")
	t.eq(WildlifeSimulator.validate(repo2.get_wildlife(), forest50, "balanced").ok, true, "A01 reloaded wildlife valid")
	fc.free()
	wc.free()
	t.end()


func _a02(t) -> void:
	t.begin("A02", "rabbit/fox/deer: видоспецифичные состояния, цикл roam/feed/idle-rest, deer пьёт, детерминизм")
	var forest: Dictionary = _forest(SEED, 75)
	var m: Dictionary = WildlifeHabitat.metrics(forest)
	t.ok(int(m.water_cells) > 0, "A02 fixture has water for deer")
	var w: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	t.eq(WildlifeSimulator.validate(w, forest, "balanced").ok, true, "A02 initial valid")
	var pop0: int = WildlifeState.all_agents(w).size()
	var seen := {"rabbit": {}, "fox": {}, "deer": {}}
	var states_used := {}
	var cur: Dictionary = w
	for i in range(2400): # 10 сим-минут при tick 250ms
		cur = WildlifeSimulator.step(cur, forest, "balanced", 250)
		for a in WildlifeState.all_agents(cur):
			var sp: String = str(a.species)
			if seen.has(sp):
				seen[sp][str(a.state)] = true
			states_used[str(a.state)] = true
		if i % 60 == 0:
			var v: Dictionary = WildlifeSimulator.validate(cur, forest, "balanced")
			if not v.ok:
				t.ok(false, "A02 validate failed at step %d: %s" % [i, str(v.errors)])
				break
	t.eq(WildlifeSimulator.validate(cur, forest, "balanced").ok, true, "A02 validate ok after 10 sim minutes")
	for sp in ["rabbit", "fox", "deer"]:
		var allowed: Array = WildlifeFsm.allowed_states(sp)
		t.ok(seen[sp].size() > 0, "A02 %s observed states" % sp)
		var bad_states: Array = []
		for st in seen[sp]:
			if not allowed.has(st):
				bad_states.append(st)
		t.eq(bad_states, [], "A02 %s only allowed states" % sp)
		t.ok(seen[sp].has("roam"), "A02 %s demonstrates roam" % sp)
		t.ok(seen[sp].has("idle") or seen[sp].has("rest"), "A02 %s demonstrates idle/rest" % sp)
		t.ok(seen[sp].has("feed"), "A02 %s demonstrates feed" % sp)
	t.ok(seen["deer"].has("seek_water"), "A02 deer seeks water when available")
	t.ok(seen["deer"].has("drink"), "A02 deer drinks when available")
	for forbidden in ["dead", "hurt", "dying", "injured"]:
		t.ok(not states_used.has(forbidden), "A02 no %s state" % forbidden)
	t.eq(WildlifeState.all_agents(cur).size(), pop0, "A02 population unchanged by simulation")
	t.eq(cur.species.keys().size(), w.species.keys().size(), "A02 species set unchanged")
	# Детерминизм шага.
	var wa: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	var wb: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	for i in range(120):
		wa = WildlifeSimulator.step(wa, forest, "balanced", 250)
		wb = WildlifeSimulator.step(wb, forest, "balanced", 250)
	t.eq(JSON.stringify(wa), JSON.stringify(wb), "A02 step deterministic for identical inputs")
	# FSM next_state возвращает только разрешённые состояния.
	for sp in ["rabbit", "fox", "deer", "duck", "butterfly"]:
		var cfg: Dictionary = WildlifeConfig.get_species(sp)
		var rp: Vector2 = WildlifePathfinder.nearest_passable(sp, 0.25, 0.25, forest, 8)
		var agent: Dictionary = _make_agent(sp, 1, rp.x, rp.y)
		agent.state = "idle"
		agent.state_until_ms = 100
		var rng: RandomNumberGenerator = ForestHash.rng_for([77, 1])
		var nxt: String = WildlifeFsm.next_state(agent, cfg, {"sim_ms": 200, "has_water": true, "has_food": true, "forest": forest}, rng)
		t.ok(WildlifeFsm.allowed_states(sp).has(nxt), "A02 FSM %s returns allowed state (%s)" % [sp, nxt])
	t.end()


func _a03(t) -> void:
	t.begin("A03", "chase/flee fox+rabbit, без гибели, shelter, cooldown; wolf+deer; fox не охотится на оленя")
	var forest: Dictionary = _forest(SEED, 35)
	var rp: Vector2 = WildlifePathfinder.nearest_passable("rabbit", 0.0, 0.0, forest, 8)
	var fp: Vector2 = WildlifePathfinder.nearest_passable("fox", rp.x + 0.8, rp.y, forest, 8)
	t.ok(is_finite(rp.x) and is_finite(fp.x), "A03 spawn points near center found")
	var rabbit: Dictionary = _make_agent("rabbit", 1, rp.x, rp.y)
	var fox: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	var w: Dictionary = _manual_wildlife(111, BASE_UTC, [rabbit, fox])
	var citizens_before: int = WildlifeState.all_agents(w).size()
	var chase_seen := false
	var flee_seen := false
	var shelter_seen := false
	var gave_up_at := -1
	var chase_started_at := -1
	var cooldown_after := false
	var chase_timeout_violation := false
	var dead_seen := false
	for i in range(200): # 50 секунд
		w = WildlifeSimulator.step(w, forest, "balanced", 250)
		var fa: Dictionary = w.species.fox.agents[0]
		var ra: Dictionary = w.species.rabbit.agents[0]
		if fa.state == "chase":
			chase_seen = true
			if chase_started_at < 0:
				chase_started_at = i
		if ra.state == "flee":
			flee_seen = true
		if ra.state == "shelter":
			shelter_seen = true
		if not WildlifeFsm.allowed_states("fox").has(str(fa.state)) or not WildlifeFsm.allowed_states("rabbit").has(str(ra.state)):
			dead_seen = true
		if chase_seen and fa.state != "chase" and gave_up_at < 0:
			gave_up_at = i
			if chase_started_at >= 0 and (i - chase_started_at) * 250 > 8000 + 250:
				chase_timeout_violation = true
			if int(fa.cooldown_until_ms) > int(w.sim_ms):
				cooldown_after = true
		if gave_up_at >= 0 and int(fa.cooldown_until_ms) > int(w.sim_ms) and fa.state == "chase":
			t.ok(false, "A03 fox restarted chase during cooldown at step %d" % i)
			break
		var v: Dictionary = WildlifeSimulator.validate(w, forest, "balanced")
		if not v.ok:
			t.ok(false, "A03 validate failed at step %d: %s" % [i, str(v.errors)])
			break
	t.ok(chase_seen, "A03 fox entered chase")
	t.ok(flee_seen, "A03 rabbit entered flee")
	t.ok(shelter_seen, "A03 rabbit reached shelter (not killed)")
	t.ok(gave_up_at >= 0, "A03 chase ended")
	t.ok(cooldown_after, "A03 chase cooldown set after give-up")
	t.ok(not chase_timeout_violation, "A03 chase duration <= chase_max_ms (+1 tick)")
	t.ok(not dead_seen, "A03 no forbidden/dead states during chase")
	t.eq(WildlifeState.all_agents(w).size(), citizens_before, "A03 no agent removed by chase/flee")
	t.eq(int(w.species.fox.population), 1, "A03 fox population unchanged")
	t.eq(int(w.species.rabbit.population), 1, "A03 rabbit population unchanged")
	t.eq(WildlifeSimulator.validate(w, forest, "balanced").ok, true, "A03 final state valid")
	# Cooldown запрещает новую погоню; после истечения — разрешает.
	var r2: Dictionary = _make_agent("rabbit", 1, rp.x, rp.y)
	r2.flee_cooldown_until_ms = 0
	var f2: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	f2.cooldown_until_ms = 1000000
	var w_cd: Dictionary = _manual_wildlife(111, BASE_UTC, [r2, f2])
	w_cd = WildlifeSimulator.step(w_cd, forest, "balanced", 250)
	t.ok(str(w_cd.species.fox.agents[0].state) != "chase", "A03 no chase while cooldown active")
	f2.cooldown_until_ms = 0
	r2.state = "idle"
	r2.state_until_ms = 2000
	var w_ready: Dictionary = _manual_wildlife(111, BASE_UTC, [r2, f2])
	w_ready = WildlifeSimulator.step(w_ready, forest, "balanced", 250)
	t.eq(str(w_ready.species.fox.agents[0].state), "chase", "A03 chase starts when cooldown expired and prey near")
	# Добыча в shelter недоступна.
	var r3: Dictionary = _make_agent("rabbit", 1, rp.x, rp.y)
	r3.state = "shelter"
	r3.state_until_ms = 5000
	var f3: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	var w_shelter: Dictionary = _manual_wildlife(111, BASE_UTC, [r3, f3])
	w_shelter = WildlifeSimulator.step(w_shelter, forest, "balanced", 250)
	t.ok(str(w_shelter.species.fox.agents[0].state) != "chase", "A03 no chase on prey in shelter")
	# Вне detect_radius погоня не начинается.
	var far: Vector2 = WildlifePathfinder.nearest_passable("fox", 12.0, 12.0, forest, 16)
	var r4: Dictionary = _make_agent("rabbit", 1, rp.x, rp.y)
	var f4: Dictionary = _make_agent("fox", 2, far.x, far.y)
	if Vector2(far.x, far.y).distance_to(Vector2(rp.x, rp.y)) > float(WildlifeConfig.get_species("fox").detect_radius):
		var w_far: Dictionary = _manual_wildlife(111, BASE_UTC, [r4, f4])
		w_far = WildlifeSimulator.step(w_far, forest, "balanced", 250)
		t.ok(str(w_far.species.fox.agents[0].state) != "chase", "A03 no chase outside detect radius")
	else:
		t.note("A03 far point too close on this seed; detect_radius scenario skipped")
	# Fox не охотится на оленя; волк преследует оленя, олень убегает.
	var deer: Dictionary = _make_agent("deer", 1, rp.x, rp.y)
	var fox_d: Dictionary = _make_agent("fox", 2, fp.x, fp.y)
	var w_fd: Dictionary = _manual_wildlife(111, BASE_UTC, [deer, fox_d])
	w_fd = WildlifeSimulator.step(w_fd, forest, "balanced", 250)
	t.ok(str(w_fd.species.fox.agents[0].state) != "chase", "A03 fox does not chase deer")
	var deer_w: Dictionary = _make_agent("deer", 1, rp.x, rp.y)
	var wolf: Dictionary = _make_agent("wolf", 2, fp.x, fp.y)
	var w_wd: Dictionary = _manual_wildlife(111, BASE_UTC, [deer_w, wolf])
	var w_wd_next: Dictionary = WildlifeSimulator.step(w_wd, forest, "balanced", 250)
	t.eq(str(w_wd_next.species.wolf.agents[0].state), "chase", "A03 wolf chases deer")
	t.eq(str(w_wd_next.species.deer.agents[0].state), "flee", "A03 deer flees wolf")
	t.eq(int(forest.trees.size()), 35, "A03 forest trees unchanged by chase/flee")
	t.end()


func _a04(t) -> void:
	t.begin("A04", "Проходимость: вода/скалы/берег, путь вокруг препятствия, утка, санитизация, reload")
	var forest: Dictionary = _forest(1, 50)
	var seed_value: int = int(forest.seed)
	var version := 2
	t.ok(WildlifePathfinder.is_passable("rabbit", 0.25, 0.25, forest), "A04 rabbit passable on central land")
	t.ok(not WildlifePathfinder.is_passable("duck", 0.25, 0.25, forest), "A04 duck not passable on central land")
	var bounds: Dictionary = forest.bounds
	var cs: float = 0.5
	var gx0: int = int(floor(float(bounds.min_x) / cs))
	var gx1: int = int(ceil(float(bounds.max_x) / cs))
	var gz0: int = int(floor(float(bounds.min_z) / cs))
	var gz1: int = int(ceil(float(bounds.max_z) / cs))
	var water_center := Vector2(-INF, -INF)
	var rock_center := Vector2(-INF, -INF)
	for gx in range(gx0, gx1):
		if water_center.x > -INF and rock_center.x > -INF:
			break
		for gz in range(gz0, gz1):
			var p := Vector2((float(gx) + 0.5) * cs, (float(gz) + 0.5) * cs)
			if water_center.x == -INF and ForestField.is_water(p.x, p.y, seed_value, version):
				water_center = p
			if rock_center.x == -INF and ForestField.is_rock(p.x, p.y, seed_value, version):
				rock_center = p
			if water_center.x > -INF and rock_center.x > -INF:
				break
	t.ok(water_center.x > -INF, "A04 found water cell")
	t.ok(rock_center.x > -INF, "A04 found rock cell")
	if water_center.x > -INF:
		t.ok(not WildlifePathfinder.is_passable("rabbit", water_center.x, water_center.y, forest), "A04 rabbit cannot enter water")
		t.ok(not WildlifePathfinder.is_passable("fox", water_center.x, water_center.y, forest), "A04 fox cannot enter water")
		t.ok(not WildlifePathfinder.is_passable("deer", water_center.x, water_center.y, forest), "A04 deer cannot enter water")
		t.ok(WildlifePathfinder.is_passable("duck", water_center.x, water_center.y, forest), "A04 duck passable on water")
	if rock_center.x > -INF:
		t.ok(not WildlifePathfinder.is_passable("rabbit", rock_center.x, rock_center.y, forest), "A04 rabbit cannot enter rock")
		t.ok(not WildlifePathfinder.is_passable("duck", rock_center.x, rock_center.y, forest), "A04 duck cannot enter rock")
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
			t.ok(not path.is_empty(), "A04 path around rock found")
			var path_bad := 0
			for pt in path:
				if not WildlifePathfinder.is_passable("rabbit", float(pt.x), float(pt.z), forest):
					path_bad += 1
			t.eq(path_bad, 0, "A04 all path points passable (not water/rock)")
			var tiny: Array = WildlifePathfinder.find_path("rabbit", left, right, forest, 2)
			if left.distance_to(right) > 1.0:
				t.ok(tiny.is_empty(), "A04 A* returns empty when max_nodes exceeded")
		else:
			t.note("A04 rock surroundings not both passable on this seed; path-around-rock check skipped")
	if water_center.x > -INF:
		var near_r: Vector2 = WildlifePathfinder.nearest_passable("rabbit", water_center.x, water_center.y, forest, 16)
		t.ok(near_r.x > -1.0e20 and WildlifePathfinder.is_passable("rabbit", near_r.x, near_r.y, forest), "A04 nearest_passable rabbit near water valid")
	var far_duck: Vector2 = WildlifePathfinder.nearest_passable("duck", 0.25, 0.25, forest, 0)
	t.eq(far_duck, Vector2(-INF, -INF), "A04 nearest_passable radius 0 at impassable -> -INF")
	var near_duck: Vector2 = WildlifePathfinder.nearest_passable("duck", 0.25, 0.25, forest, 60)
	t.ok(near_duck.x > -1.0e20 and WildlifePathfinder.is_passable("duck", near_duck.x, near_duck.y, forest), "A04 nearest_passable duck found and valid")
	# Движение наземного агента: каждый шаг проходим.
	var start_r: Vector2 = WildlifePathfinder.nearest_passable("rabbit", 0.25, 0.25, forest, 8)
	var goal_r: Vector2 = WildlifePathfinder.nearest_passable("rabbit", 5.0, 5.0, forest, 10)
	var ra: Dictionary = _make_agent("rabbit", 1, start_r.x, start_r.y)
	ra.state = "roam"
	ra.state_until_ms = 10_000_000
	ra.target_x = goal_r.x
	ra.target_z = goal_r.y
	var w_land: Dictionary = _manual_wildlife(321, BASE_UTC, [ra])
	var moved := false
	var land_bad := 0
	for i in range(120):
		w_land = WildlifeSimulator.step(w_land, forest, "balanced", 250)
		var a: Dictionary = w_land.species.rabbit.agents[0]
		if Vector2(float(a.x), float(a.z)).distance_to(start_r) > 0.2:
			moved = true
		if not WildlifePathfinder.is_passable("rabbit", float(a.x), float(a.z), forest):
			land_bad += 1
	t.ok(moved, "A04 rabbit moved toward roam target")
	t.eq(land_bad, 0, "A04 rabbit never in water/rock during 120 steps")
	t.eq(WildlifeSimulator.validate(w_land, forest, "balanced").ok, true, "A04 land agent state valid after movement")
	# Утка: только water/shore, не выходит на land.
	if water_center.x > -INF:
		var duck_goal: Vector2 = WildlifePathfinder.nearest_passable("duck", water_center.x + 2.0, water_center.y, forest, 16)
		var duck: Dictionary = _make_agent("duck", 1, water_center.x, water_center.y)
		duck.state = "roam"
		duck.state_until_ms = 10_000_000
		duck.target_x = duck_goal.x
		duck.target_z = duck_goal.y
		var w_duck: Dictionary = _manual_wildlife(322, BASE_UTC, [duck])
		var duck_bad := 0
		for i in range(120):
			w_duck = WildlifeSimulator.step(w_duck, forest, "balanced", 250)
			var da: Dictionary = w_duck.species.duck.agents[0]
			if not WildlifePathfinder.is_passable("duck", float(da.x), float(da.z), forest):
				duck_bad += 1
			var nat: Dictionary = ForestField.nature_at(float(da.x), float(da.z), seed_value, version)
			if str(nat.kind) != "water" and str(nat.kind) != "shore":
				duck_bad += 1
		t.eq(duck_bad, 0, "A04 duck stays in water/shore for 120 steps")
		t.eq(WildlifeSimulator.validate(w_duck, forest, "balanced").ok, true, "A04 duck state valid")
	# Искусственно невалидные позиции санитизируются шагом.
	var bad_rabbit_pos := water_center if water_center.x > -INF else Vector2(0.25, 0.25)
	var bad_rabbit: Dictionary = _make_agent("rabbit", 1, bad_rabbit_pos.x, bad_rabbit_pos.y)
	var bad_duck: Dictionary = _make_agent("duck", 2, 0.25, 0.25)
	var w_bad: Dictionary = _manual_wildlife(323, BASE_UTC, [bad_rabbit, bad_duck])
	w_bad = WildlifeSimulator.step(w_bad, forest, "balanced", 250)
	t.ok(WildlifePathfinder.is_passable("rabbit", float(w_bad.species.rabbit.agents[0].x), float(w_bad.species.rabbit.agents[0].z), forest), "A04 invalid rabbit relocated to passable cell")
	t.ok(WildlifePathfinder.is_passable("duck", float(w_bad.species.duck.agents[0].x), float(w_bad.species.duck.agents[0].z), forest), "A04 invalid duck relocated to passable cell")
	t.eq(WildlifeSimulator.validate(w_bad, forest, "balanced").ok, true, "A04 sanitized state valid")
	# Reload: пути пустые, позиции проходимы, состояние валидно.
	var path: String = _path(t, "A04_reload")
	var store := SaveStore.new(path)
	var st: Dictionary = SaveState.empty(seed_value)
	st["forest"] = forest
	t.ok(store.save_state(st), "A04 forest state saved")
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	t.ok(repo.set_wildlife(w_land, BASE_UTC).get("ok", false), "A04 wildlife saved")
	var repo2 := ForestRepository.new(SaveStore.new(path))
	repo2.load()
	var loaded_w: Dictionary = repo2.get_wildlife()
	var loaded_bad := 0
	for a in WildlifeState.all_agents(loaded_w):
		if not (a.path as Array).is_empty():
			loaded_bad += 1
		if not WildlifePathfinder.is_passable(str(a.species), float(a.x), float(a.z), forest):
			loaded_bad += 1
	t.eq(loaded_bad, 0, "A04 loaded agents have empty path and passable positions")
	t.eq(WildlifeSimulator.validate(loaded_w, forest, "balanced").ok, true, "A04 reloaded wildlife valid")
	t.end()


func _a05(t) -> void:
	t.begin("A05", "Ограниченный офлайн-пересчёт 24ч/10м/откат, профили, валидность, без влияния на награды")
	var forest: Dictionary = _forest(1, 50)
	var w0: Dictionary = WildlifeSimulator.create_initial(forest, "balanced", BASE_UTC)
	var w0_json: String = JSON.stringify(w0)
	var t_start: int = Time.get_ticks_msec()
	var w_day: Dictionary = WildlifeSimulator.reconcile(w0, forest, "balanced", BASE_UTC + DAY)
	var elapsed_ms: int = Time.get_ticks_msec() - t_start
	t.ok(elapsed_ms < 500, "A05 24h reconcile under 500ms (actual %d ms)" % elapsed_ms)
	var delta_day: int = int(w_day.sim_ms) - int(w0.sim_ms)
	t.ok(delta_day <= 60 * 250, "A05 24h offline steps bounded (sim delta %d <= 15000)" % delta_day)
	t.eq(int(w_day.last_sim_utc_ms), BASE_UTC + DAY, "A05 last_sim_utc_ms updated to now")
	t.eq(WildlifeSimulator.validate(w_day, forest, "balanced").ok, true, "A05 valid after 24h offline")
	var desired: Dictionary = WildlifeHabitat.desired_counts(forest, "balanced")
	for sp in w_day.species:
		t.eq(int(w_day.species[sp].population), int(desired.get(sp, 0)), "A05 population matches desired after 24h (%s)" % sp)
	for sp in desired:
		t.ok(w_day.species.has(sp), "A05 desired species present after 24h (%s)" % sp)
	var agent_bad := 0
	for a in WildlifeState.all_agents(w_day):
		var cfg: Dictionary = WildlifeConfig.get_species(str(a.species))
		if not WildlifeFsm.allowed_states(str(a.species)).has(str(a.state)):
			agent_bad += 1
		if WildlifeConfig.FORBIDDEN_STATES.has(str(a.state)):
			agent_bad += 1
		if int(a.state_until_ms) > int(w_day.sim_ms) + 12000:
			agent_bad += 1
		if int(a.cooldown_until_ms) > int(w_day.sim_ms) + int(cfg.chase_cooldown_ms) + 1000:
			agent_bad += 1
		if int(a.next_food_at_ms) > int(w_day.sim_ms) + 60000:
			agent_bad += 1
		if int(a.next_water_at_ms) > int(w_day.sim_ms) + 70000:
			agent_bad += 1
		if not (a.path as Array).is_empty():
			agent_bad += 1
		if not WildlifePathfinder.is_passable(str(a.species), float(a.x), float(a.z), forest):
			agent_bad += 1
	t.eq(agent_bad, 0, "A05 agents valid, timers/cooldowns clamped, paths cleared, positions passable")
	# Детерминизм: одинаковые входы → одинаковый результат.
	var w_day2: Dictionary = WildlifeSimulator.reconcile(w0.duplicate(true), forest, "balanced", BASE_UTC + DAY)
	t.eq(JSON.stringify(w_day2), JSON.stringify(w_day), "A05 24h offline reconcile deterministic")
	t.eq(JSON.stringify(w0), w0_json, "A05 reconcile does not mutate input wildlife")
	# 10 минут: ограничено и валидно.
	var w_10m: Dictionary = WildlifeSimulator.reconcile(w0, forest, "balanced", BASE_UTC + 10 * MIN)
	var delta_10m: int = int(w_10m.sim_ms) - int(w0.sim_ms)
	t.ok(delta_10m > 0 and delta_10m <= 60 * 250, "A05 10m offline bounded (%d)" % delta_10m)
	t.eq(WildlifeSimulator.validate(w_10m, forest, "balanced").ok, true, "A05 valid after 10m offline")
	# Откат часов: 0 шагов, sim_ms не уменьшается, валидно.
	var w_back: Dictionary = WildlifeSimulator.reconcile(w_day, forest, "balanced", BASE_UTC + DAY - 3600_000)
	t.eq(int(w_back.sim_ms), int(w_day.sim_ms), "A05 clock rollback makes 0 steps (sim_ms unchanged)")
	t.eq(int(w_back.last_sim_utc_ms), BASE_UTC + DAY - 3600_000, "A05 last_sim_utc follows new wall clock")
	t.eq(WildlifeSimulator.validate(w_back, forest, "balanced").ok, true, "A05 valid after clock rollback")
	# Профили: разные лимиты шагов.
	for prof_name in ["saver", "high"]:
		var prof: Dictionary = WildlifeConfig.get_profile(prof_name)
		var w_p: Dictionary = WildlifeSimulator.create_initial(forest, prof_name, BASE_UTC)
		var w_off: Dictionary = WildlifeSimulator.reconcile(w_p, forest, prof_name, BASE_UTC + 10 * DAY)
		var delta_p: int = int(w_off.sim_ms) - int(w_p.sim_ms)
		t.ok(delta_p <= int(prof.max_offline_steps) * int(prof.sim_tick_ms), "A05 %s 10-day offline steps bounded" % prof_name)
		t.eq(WildlifeSimulator.validate(w_off, forest, prof_name).ok, true, "A05 %s offline valid" % prof_name)
	# После reconcile обычная симуляция продолжается.
	var cont: Dictionary = w_day
	for i in range(20):
		cont = WildlifeSimulator.step(cont, forest, "balanced", 250)
	t.eq(WildlifeSimulator.validate(cont, forest, "balanced").ok, true, "A05 simulation continues after offline reconcile")
	# Награды/история/деревья/остаток не меняются.
	var path: String = _path(t, "A05_repo")
	var st: Dictionary = SaveState.empty(1)
	st["forest"] = forest
	SaveStore.new(path).save_state(st)
	var repo := ForestRepository.new(SaveStore.new(path))
	repo.load()
	t.ok(repo.set_wildlife(w0, BASE_UTC).get("ok", false), "A05 wildlife state saved")
	var forest_before_ref: Dictionary = repo.get_forest()
	var forest_before: String = JSON.stringify(forest_before_ref)
	var sessions_before: String = JSON.stringify(repo.get_sessions())
	var remainder_before: int = repo.get_remainder_ms()
	var w_load: Dictionary = repo.get_wildlife()
	var reconciled: Dictionary = WildlifeSimulator.reconcile(w_load, forest_before_ref, "balanced", BASE_UTC + DAY)
	t.ok(repo.set_wildlife(reconciled, BASE_UTC + DAY).get("ok", false), "A05 reconciled wildlife saved")
	t.eq(JSON.stringify(repo.get_forest()), forest_before, "A05 wildlife reconcile leaves forest unchanged")
	t.eq(JSON.stringify(repo.get_sessions()), sessions_before, "A05 wildlife reconcile leaves history unchanged")
	t.eq(repo.get_remainder_ms(), remainder_before, "A05 wildlife reconcile leaves remainder unchanged")
	var repo_reload := ForestRepository.new(SaveStore.new(path))
	repo_reload.load()
	t.eq(WildlifeSimulator.validate(repo_reload.get_wildlife(), forest, "balanced").ok, true, "A05 wildlife valid after reload")
	# Атомарность wildlife: сбой записи не меняет память/диск; legacy без wildlife валиден; невалидный wildlife отвергается.
	var path2: String = _path(t, "A05_atomic")
	var fail_store := FailingStore.new(path2)
	var st10: Dictionary = SaveState.empty(10)
	st10["forest"] = _forest(10, 10)
	t.ok(fail_store.save_state(st10), "A05 atomic base state saved")
	var repo_f := ForestRepository.new(fail_store)
	repo_f.load()
	var forest10: Dictionary = _forest(10, 10)
	var w10: Dictionary = WildlifeSimulator.create_initial(forest10, "balanced", BASE_UTC)
	t.ok(w10.species.has("rabbit"), "A05 10 trees -> rabbit seeded")
	var f_before: String = JSON.stringify(repo_f.get_forest())
	var s_before: String = JSON.stringify(repo_f.get_sessions())
	var r_before: int = repo_f.get_remainder_ms()
	fail_store.fail = true
	var failed: Dictionary = repo_f.set_wildlife(w10, BASE_UTC)
	t.eq(failed.get("ok", true), false, "A05 set_wildlife fails on write error")
	t.eq(failed.get("error", ""), "persist_failed", "A05 set_wildlife error persist_failed")
	t.eq(repo_f.get_wildlife(), {}, "A05 memory wildlife unchanged on failed write")
	fail_store.fail = false
	var saved: Dictionary = repo_f.set_wildlife(w10, BASE_UTC)
	t.ok(saved.get("ok", false), "A05 set_wildlife ok after storage recovers")
	t.eq(JSON.stringify(repo_f.get_forest()), f_before, "A05 set_wildlife keeps forest unchanged")
	t.eq(JSON.stringify(repo_f.get_sessions()), s_before, "A05 set_wildlife keeps history unchanged")
	t.eq(repo_f.get_remainder_ms(), r_before, "A05 set_wildlife keeps remainder unchanged")
	var repo_f2 := ForestRepository.new(SaveStore.new(path2))
	repo_f2.load()
	t.eq(WildlifeSimulator.validate(repo_f2.get_wildlife(), forest10, "balanced").ok, true, "A05 stored wildlife valid after reload")
	# Legacy без wildlife.
	var legacy_path: String = _path(t, "A05_legacy")
	var legacy_state: Dictionary = SaveState.empty(5)
	legacy_state.erase("wildlife")
	t.ok(SaveStore.new(legacy_path).save_state(legacy_state), "A05 legacy state without wildlife valid")
	var legacy_repo := ForestRepository.new(SaveStore.new(legacy_path))
	legacy_repo.load()
	t.eq(legacy_repo.get_wildlife(), {}, "A05 legacy save -> empty wildlife")
	# Невалидный wildlife отвергается.
	var bad_state: Dictionary = SaveState.empty(5)
	var bad_w: Dictionary = WildlifeSimulator.create_initial(forest10, "balanced", BASE_UTC)
	bad_w.species.rabbit.agents[0].state = "dead"
	bad_state["wildlife"] = bad_w
	t.ok(not SaveState.validate(bad_state).ok, "A05 dead state rejected by SaveState.validate")
	bad_w.species.rabbit.agents[0].state = "idle"
	bad_w.species.rabbit.population = 99
	bad_state["wildlife"] = bad_w
	t.ok(not SaveState.validate(bad_state).ok, "A05 population mismatch rejected")
	# Контроллер: reconcile/advance/snapshot/смена профиля.
	var clock = TestClock.new()
	clock.wall_ms = BASE_UTC
	clock.mono_value = 0
	# Сохраним 50-деревьев лес как bulk-состояние (путь вычисляем один раз: store_dir сбрасывает кейс).
	var controller_path: String = _path(t, "A05_controller")
	var st_c: Dictionary = SaveState.empty(1)
	st_c["forest"] = forest
	t.ok(SaveStore.new(controller_path).save_state(st_c), "A05 controller forest saved")
	var repo_c := ForestRepository.new(SaveStore.new(controller_path))
	repo_c.load()
	t.eq(repo_c.get_tree_count(), 50, "A05 controller repo forest has 50 trees")
	var wc := WildlifeController.new(repo_c, clock)
	var r1: Dictionary = wc.reconcile(BASE_UTC)
	t.ok(r1.get("ok", false), "A05 controller reconcile ok")
	var snap: Dictionary = wc.get_snapshot()
	t.ok(int(snap.active_agents) > 0 and int(snap.active_agents) <= 24, "A05 controller balanced active agents within cap", "active=%d profile=%s species=%s" % [int(snap.active_agents), str(snap.profile), str(snap.species.keys())])
	t.eq(str(snap.profile), "balanced", "A05 controller snapshot profile")
	t.ok(wc.get_active_agents().size() == int(snap.active_agents), "A05 controller active agents snapshot consistent")
	for i in range(8):
		wc.advance(250)
	t.eq(WildlifeSimulator.validate(repo_c.get_wildlife(), repo_c.get_forest(), "balanced").ok, true, "A05 persisted wildlife valid after advance/save_if_due")
	wc.save_if_due(BASE_UTC + 20000)
	t.eq(WildlifeSimulator.validate(repo_c.get_wildlife(), repo_c.get_forest(), "balanced").ok, true, "A05 save_if_due stores valid wildlife")
	var wc_saver := WildlifeController.new(repo_c, clock, func(): return "saver")
	wc_saver.reconcile(BASE_UTC + 20000)
	t.ok(int(wc_saver.get_snapshot().active_agents) <= 10, "A05 profile switch to saver limits active agents <= 10")
	wc.free()
	wc_saver.free()
	t.end()
