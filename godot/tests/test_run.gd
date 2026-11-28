extends Node
## Tests for the run loop (rules/starmap.md §5, rules/events.md §5.4, rules/ship_destruction.md §6): jumping
## (fuel, arrival, visited/known, event shown), map intents, combat events, victory rewards, dead crew,
## surrender, exit beacon, and the PC / touch input profiles. Uses the user's FTL data. Run:
##   godot --headless --path godot res://tests/test_run.tscn

const Harness := preload("res://tests/harness.gd")

const DT := 1.0 / 60.0
var fails := 0


func check(name: String, got, want) -> void:
	if got == want:
		print("  ok   ", name, " = ", got)
	else:
		fails += 1
		print("  FAIL ", name, ": got ", got, ", expected ", want)


func close_dialogs(r: RunState) -> void:
	for i in 10:
		if r.phase == RunState.Phase.DIALOG:
			var first := r.dialog_choices.find_custom(func(v): return v.enabled)
			r.choose(maxi(first, 0))
		elif r.phase == RunState.Phase.MESSAGE:
			r.apply(RunIntent.make(RunIntent.CONTINUE))


func ship_beacon(r: RunState, adjacent: bool) -> int:
	for b in r.map.beacons:
		var s: Dictionary = b.event.get("ship", {})
		if b.id == r.current_beacon or s.is_empty() or s.get("hostile_only", false) or not s.get("hostile", false):
			continue
		if adjacent and not r.map.connected(r.current_beacon, b.id):
			continue
		return b.id
	return -1


## Explodes `es` (hull 0) and ticks it until DestroyedDone (3 s).
func explode(es: ShipState) -> void:
	es.hull = 0
	var t := 0.0
	while not es.destroyed_done() and t < 10.0:
		es.tick(DT * GameClock.BASE)
		t += DT


func _ready() -> void:
	Harness.run(self, _run)


func _run() -> void:
	var r := RunState.new_run(2024)
	check("start dialog open", r.phase, RunState.Phase.DIALOG)
	check("map refused under the dialog", r.apply(RunIntent.make(RunIntent.OPEN_MAP)), false)
	close_dialogs(r)
	check("idle after the start event", r.phase, RunState.Phase.IDLE)
	check("FTL full at a safe beacon", r.ship.ftl_charge, 1.0)
	check("open map", r.apply(RunIntent.make(RunIntent.OPEN_MAP)), true)
	var start := r.current_beacon
	var far := -1
	for b in r.map.beacons:
		if b.id != start and not r.map.connected(start, b.id):
			far = b.id
			break
	check("non-neighbour cannot be selected", r.apply(RunIntent.make(RunIntent.SELECT_BEACON, far)), false)
	var nb: int = r.map.links_of(start)[0]
	check("neighbour selected", r.apply(RunIntent.make(RunIntent.SELECT_BEACON, nb)), true)
	var fuel0 := r.ship.fuel
	var arr0 := r.arrival_serial
	check("confirm jump", r.apply(RunIntent.make(RunIntent.CONFIRM_JUMP)), true)
	check("jump consumes 1 fuel", r.ship.fuel, fuel0 - 1)
	check("arrived", r.current_beacon, nb)
	check("arrival counted", [r.arrival_serial - arr0, r.map.beacon(nb).visited], [1, 1])
	check("map closed after the jump", r.map_open, false)
	check("neighbours of the new beacon known", r.map.links_of(nb).all(func(n): return r.map.beacon(n).known), true)
	var ev: Dictionary = r.map.beacon(nb).event
	check("beacon event fires on arrival", r.phase == RunState.Phase.DIALOG or not ev.get("content", false), true)
	if r.phase == RunState.Phase.DIALOG:
		check("dialog is the beacon's event", r.dialog.name, ev.name)

	# Out of fuel: no target.
	close_dialogs(r)
	if not r.has_hostile():
		r.ship.fuel = 0
		r.apply(RunIntent.make(RunIntent.OPEN_MAP))
		check("no fuel: neighbour cannot be selected", r.apply(RunIntent.make(RunIntent.SELECT_BEACON,
			r.map.links_of(r.current_beacon)[0])), false)
		r.apply(RunIntent.make(RunIntent.CLOSE_MAP))
		r.ship.fuel = 10

	# --- combat event: a hostile ship appears, FTL drive charges (placeholder), victory gives rewards
	var r2 := RunState.new_run(31337)
	close_dialogs(r2)
	var sb := ship_beacon(r2, false)
	check("a beacon with a hostile ship exists", sb >= 0, true)
	var es0 := r2.enemy_serial
	r2.jump_to(sb)
	check("combat event spawns the event ship", [r2.enemy.is_empty(), r2.enemy_serial - es0, r2.has_hostile()],
		[false, 1, true])
	check("enemy blueprint exists", FtlData.has_ship_blueprint(r2.enemy.blueprint), true)
	check("FTL charge reset by the hostile ship", r2.ship.ftl_charge, 0.0)
	close_dialogs(r2)
	check("still hostile after the dialog", r2.has_hostile(), true)
	check("map refused while charging", r2.apply(RunIntent.make(RunIntent.OPEN_MAP)), false)
	var e2 := r2.ship.sys("engines")
	var expect: float = 85.0 / ((float(e2.effective_power() - 1) * 0.35 + 1.25) * 0.0625 * [1.0, 1.1, 1.17, 1.25][r2.ship.crew_level_in("engines")] * 16.0)
	check("FTL seconds to full = 85 / engine speed (%.1f s)" % expect, absf(FtlDrive.seconds_to_full(r2.ship) - expect) < 0.01, true)
	for i in int(expect / 0.5) - 1:
		r2.tick(0.5)
	check("FTL not full just before", r2.ship.ftl_charge < 1.0, true)
	for i in 3:
		r2.tick(0.5)
	check("FTL charges with engines + pilot", r2.ship.ftl_charge, 1.0)
	r2.ship.ftl_charge = 0.0
	var pilot_room := r2.ship.sys("pilot").room
	for c in r2.ship.crew:
		if c.room == pilot_room:
			c.stun = 100.0  # stunned crew do not man the pilot seat
	r2.tick(5.0)
	check("no charge without a pilot (ShipFlying)", r2.ship.ftl_charge, 0.0)
	for c in r2.ship.crew:
		c.stun = 0.0
	r2.ship.ftl_charge = 0.0
	var es := ShipState.new(r2.enemy.blueprint, false)
	check("no outcome while alive", r2.check_combat(es), "")
	explode(es)
	var scrap0 := r2.ship.scrap
	var fuel0b := r2.ship.fuel
	var missiles0 := r2.ship.missiles
	var parts0 := r2.ship.drone_parts
	check("victory: destroyed outcome", r2.check_combat(es), "destroyed")
	check("reward box open", r2.phase, RunState.Phase.DIALOG)
	var gained_f := func() -> int: return (r2.ship.scrap - scrap0) + (r2.ship.fuel - fuel0b) \
		+ (r2.ship.missiles - missiles0) + (r2.ship.drone_parts - parts0)
	check("victory box lists resources (%s), applied on Continue (PauseLoop)" % str(r2.dialog_rewards),
		[not r2.dialog_rewards.is_empty(), gained_f.call()], [true, 0])
	var rewards2 := r2.dialog_rewards.duplicate(true)
	check("enemy done, not hostile", [r2.enemy.done, r2.has_hostile()], [true, false])
	check("outcome only once", r2.check_combat(es), "")
	close_dialogs(r2)
	check("victory gives resources", gained_f.call() > 0, true)
	check("listed rewards match the ship (scrap)", r2.ship.scrap - scrap0, rewards2.reduce(
		func(a, x): return a + (int(x[1]) if x[0] == "scrap" else 0), 0))
	check("FTL ready after the fight", r2.ship.ftl_charge, 1.0)
	# Same ship seed -> same reward (seeded outcome event).
	var r3 := RunState.new_run(31337)
	close_dialogs(r3)
	r3.jump_to(sb)
	close_dialogs(r3)
	var es3 := ShipState.new(r3.enemy.blueprint, false)
	explode(es3)
	r3.check_combat(es3)
	check("victory reward reproducible from the ship seed", r3.dialog_rewards, rewards2)

	# --- dead crew victory
	var r4 := RunState.new_run(31337)
	close_dialogs(r4)
	r4.jump_to(sb)
	close_dialogs(r4)
	var es4 := ShipState.new(r4.enemy.blueprint, false)
	if not es4.blueprint.crew.is_empty():
		for c in es4.crew:
			c.hp = 0.0
		# CompleteShip::DeadCrew counts the enemy side's crew anywhere: a living enemy boarder on our ship
		# keeps the ship hostile (CrewMemberFactory enemyCrew is by owner, not by ship).
		var boarder := r4.ship.add_crew("human", false)
		check("dead crew aboard, enemy boarder alive on our ship: no outcome yet", r4.check_combat(es4), "")
		boarder.hp = 0.0
		check("dead crew outcome", r4.check_combat(es4), "deadCrew")
		check("dead crew: enemy harmless", r4.has_hostile(), false)
		# Jumping away with own crew still aboard (WorldManager::ClearLocation: lost_crew flag,
		# KillEveryone(noClone = true)): they are lost for good, never cloned.
		close_dialogs(r4)
		var left: CrewMember = r4.ship.crew[0]
		var n0 := r4.ship.crew.size()
		r4.ship.crew.erase(left)
		es4.crew.append(left)
		left.place(es4, es4.layout.rooms[0].id, 0)
		r4.ship.opponent = es4
		r4.jump_to(int(r4.map.links_of(r4.current_beacon)[0]))
		check("jump with crew aboard the enemy: lost (dead, no clone, flag)", [left.is_alive(),
			left.has_meta("no_clone"), r4.lost_crew_flag, es4.crew.has(left), r4.ship.clone_queue.has(left)],
			[false, true, true, false, false])
		check("  one crew fewer aboard our ship", r4.ship.crew.size(), n0 - 1)

	# --- surrender (a template with <surrender>)
	var r5 := RunState.new_run(31337)
	close_dialogs(r5)
	var pirate := {"template": "PIRATE", "node": r5.engine.db.ships["PIRATE"], "hostile": true, "seed": 42}
	for s in range(1, 40):  # a ship seed whose surrender roll is not "none" (chance 0.5)
		pirate.seed = s
		if int(r5.engine.setup_ship(pirate).surrender_threshold) >= 1:
			break
	r5.show_event({"name": "TEST", "text": "x", "choices": [{"text": "c", "req": "", "lvl": 1, "max_lvl": 99,
		"max_group": -1, "blue": false, "hidden": true, "event": {}}], "res": {"fuel": 0, "missiles": 0, "drones": 0,
		"scrap": 0}, "steal": false, "weapon": "", "drone": "", "augment": "", "crew": {}, "remove_crew": {},
		"remove": "", "upgrade": {}, "damage": [], "status": [], "environment": -1, "env_target": 2, "ship": pirate,
		"boarders": {}, "store": false, "distress": false, "reveal_map": false, "repair": false, "modify_pursuit": 0,
		"quest": "", "secret_sector": false, "unlock_ship": -1, "auto_reward": [], "content": true})
	close_dialogs(r5)
	check("PIRATE template has a surrender threshold", r5.enemy.has_surrender, true)
	var es5 := ShipState.new(r5.enemy.blueprint, false)
	es5.hull = maxi(int(r5.enemy.surrender_threshold), 1)
	var sur := r5.check_combat(es5)
	if int(r5.enemy.surrender_threshold) >= 1:
		check("surrender outcome at the threshold", sur, "surrender")
		check("surrender is a choice event", r5.phase == RunState.Phase.DIALOG and r5.dialog_choices.size() >= 2,
			true)
		# Accepting: the choice whose event carries <ship hostile="false"/> makes the ship non-hostile.
		var acc := -1
		for i in r5.dialog_choices.size():
			var cev: Dictionary = r5.dialog_choices[i].event
			if not cev.is_empty() and not cev.ship.is_empty() and cev.ship.get("hostile_only", false) 					and not bool(cev.ship.hostile):
				acc = i
		check("surrender has an accept choice (ship hostile=false)", acc >= 0, true)
		if acc >= 0:
			check("  shows its resources as a ResourceBox", r5.dialog_choices[acc].has("preview_res"), true)
			r5.choose(acc)
			check("accepted surrender: enemy no longer hostile", r5.has_hostile(), false)
			es5.hostile = bool(r5.enemy.hostile)
			var wc5 := WeaponControl.new(r5.ship)
			r5.ship.weapons[0].powered = true
			wc5.select(0)
			check("  ship cannot be aimed at", [wc5.armed, wc5.aim_at(es5, 0)], [0, false])
			es5.hostile = true
			check("  (a hostile one can)", wc5.aim_at(es5, 0), true)
			es5.hostile = false
			check("  interior hidden", es5.shows_interior(), false)
	else:
		check("surrender chance rolled 'none' (threshold 0)", sur, "")

	# --- exit beacon: next sector placeholder
	var r6 := RunState.new_run(5)
	close_dialogs(r6)
	r6.jump_to(r6.map.exit)
	close_dialogs(r6)
	if not r6.has_hostile():
		r6.apply(RunIntent.make(RunIntent.OPEN_MAP))
		check("at exit", r6.at_exit(), true)
		check("next sector opens the sector map", [r6.apply(RunIntent.make(RunIntent.NEXT_SECTOR)), r6.choosing_sector], [true, true])

	# --- ShipGenerator scaling (rules/events.md §5.3)
	var g0 := ShipGenerator.generate("REBEL_FAT", 0, EventEngine.Difficulty.NORMAL, 77)
	var g7 := ShipGenerator.generate("REBEL_FAT", 7, EventEngine.Difficulty.NORMAL, 77)
	check("same seed → same plan", ShipGenerator.generate("REBEL_FAT", 3, 1, 9),
		ShipGenerator.generate("REBEL_FAT", 3, 1, 9))
	check("crew int(min(0.125·S, 1)·(max − amount) + amount): 3 at sector 1, 4 at sector 8", [g0.crew.size(), g7.crew.size()], [3, 4])
	var lv0 := 0
	var lv7 := 0
	for id in g0.levels:
		lv0 += int(g0.levels[id])
	for id in g7.levels:
		lv7 += int(g7.levels[id])
	check("later sectors: more system levels (%d < %d)" % [lv0, lv7], lv0 < lv7, true)
	check("levels within [power, max]", g7.levels.keys().all(func(id): return int(g7.levels[id]) <= int(g7.max[id])),
		true)
	check("weapons fit the weapons level", g7.weapons.map(func(n): return int(FtlData.weapon_blueprint(n).power)).reduce(
		func(acc, x): return acc + x, 0) <= int(g7.levels.weapons) or g7.weapons.size() == 1, true)
	check("enemy scrap 25(S+1)^1.8 + 150", [g0.scrap, g7.scrap], [175, int(25.0 * pow(8, 1.8) + 150)])
	# BlueprintManager::GetBlueprintList: with AE on, OVERRIDE_WEAPONS_REBEL replaces WEAPONS_REBEL (flak, chain,
	# charge lasers added); without AE the base list.
	check("AE weapon pool = OVERRIDE_ list", [FtlData.blueprint_list_ae("WEAPONS_REBEL", true).has("SHOTGUN"),
		FtlData.blueprint_list_ae("WEAPONS_REBEL", false).has("SHOTGUN")], [true, false])
	var ae_only := ["SHOTGUN", "SHOTGUN_2", "LASER_CHAINGUN", "LASER_CHAINGUN_2", "LASER_CHARGEGUN_2"]
	var seen := [false, false]  # [AE plans used an AE-only weapon, non-AE plans did]
	for sd in 60:
		for k in 2:
			var gp := ShipGenerator.generate("REBEL_FAT", 5, EventEngine.Difficulty.NORMAL, sd, null, k == 0)
			if gp.weapons.any(func(n): return n in ae_only):
				seen[k] = true
	check("AE-only weapons appear only in AE plans", seen, [true, false])
	var gs := ShipState.new("REBEL_FAT", false)
	ShipGenerator.apply(gs, g7)
	check("plan applied (crew, weapons)", [gs.own_crew().size(), gs.weapons.size()], [4, g7.weapons.size()])
	check("enemy reactor powers its systems", gs.reactor_used() <= gs.reactor_capacity(), true)
	# AUTO_BASIC starts without shields in its blueprint: the generated shields still show the bubble at full size.
	var au := ShipState.new("AUTO_BASIC", false)
	ShipGenerator.apply(au, ShipGenerator.generate("AUTO_BASIC", 7, EventEngine.Difficulty.NORMAL, 3))
	check("generated shields: bubble shown at full size", [au.shield_layers > 0, au.shield_up_scale()], [true, 1.0])
	# crewCount class="random" (pirate blueprints): GetPossibleCrewList answers GetRandomCrew(1) per crew member, so
	# every crew member is a real, rarity-weighted race (never the literal "random", which has no sprites and was
	# drawn as a placeholder blob) and the races vary.
	var real_races: Dictionary = EventDB.shared().rarity.crew
	var pirate_races := {}
	var all_real := true
	for sd in 40:
		var pp := ShipGenerator.generate("FED_BOMBER_P", 4, EventEngine.Difficulty.NORMAL, sd)
		for race in pp.crew:
			pirate_races[race] = true
			if not real_races.has(race) or int(real_races[race]) <= 0:
				all_real = false
	check("class random: every crew member a rarity-weighted race", [all_real, pirate_races.has("random")],
		[true, false])
	check("class random: races vary (%s)" % str(pirate_races.keys()), pirate_races.size() >= 3, true)
	check("class random honours the crew table (sector rarityList)",
		ShipGenerator.generate("FED_BOMBER_P", 4, 1, 5, null, true, {"rock": 1, "human": 0}).crew.all(
			func(rc): return rc == "rock"), true)
	var ps := ShipState.new("FED_BOMBER_P", false)
	check("scenario ship (no generator): class random resolved", ps.crew.all(
		func(c): return c.race != "random" and real_races.has(c.race)), true)
	check("pirate crew have sprites", ps.crew.all(func(c): return not FtlData.anim(c.race + "_walk_down").is_empty()),
		true)
	_crew_entry_checks()

	# --- escape (rules/combat_ai.md §4): escape event at the threshold, timer while flying → gotaway
	var re := RunState.new_run(31337)
	close_dialogs(re)
	var esc_ev := {"template": "PIRATE", "node": re.engine.db.ships["PIRATE"], "hostile": true, "seed": 3}
	re._spawn_enemy(esc_ev)
	var ees := re.build_enemy_ship()
	re.enemy.has_surrender = false
	re.enemy.escape_threshold = 5
	re.enemy.has_escape = true
	re.enemy.escape_timer = 2.0
	ees.hull = 5
	check("escape event at the threshold", re.check_combat(ees, 0.1), "escape")
	close_dialogs(re)
	check("escaping", re.enemy.escaping, true)
	for i in 30:
		re.check_combat(ees, 0.1)
	check("timer out: jumping, gotaway waits for the 2 s jump animation", [re.enemy.escaped, re.enemy.outcome],
		[true, ""])
	for i in 25:
		re.check_combat(ees, 0.1)
	check("timer runs out → got away", [re.enemy.escaped, re.enemy.outcome, re.has_hostile()], [true, "gotaway", false])

	# --- escape + non-hostile (ShipAI::OnLoop(hostile) stands down: no countdown, no JumpLeave, no gotaway);
	# menu pause freezes the timer. A hostile rebel that gets away applies its gotaway event (modifyPursuit +1).
	var rrun := RunState.new_run(4242)
	close_dialogs(rrun)
	rrun._spawn_enemy({"template": "REBEL_AUTO_WARNING", "node": rrun.engine.db.ships["REBEL_AUTO_WARNING"],
		"hostile": true, "seed": 5})
	var esc_rebel := rrun.build_enemy_ship()
	rrun.enemy.has_surrender = false
	rrun.enemy.escape_threshold = 5
	rrun.enemy.has_escape = true
	rrun.enemy.escape_timer = 1.0
	esc_rebel.hull = 5
	var pd0: int = rrun.fleet.pursuit_delay
	check("rebel: escape event", rrun.check_combat(esc_rebel, 0.1), "escape")
	check("escape event box open: timer frozen (menu pause)", [rrun.modal(), rrun.check_combat(esc_rebel, 0.5),
		rrun.enemy.escape_timer], [true, "", 1.0])
	close_dialogs(rrun)
	for i in 40:
		rrun.check_combat(esc_rebel, 0.1)
	check("hostile rebel got away: gotaway event, pursuit +1", [rrun.enemy.outcome, rrun.fleet.pursuit_delay - pd0],
		["gotaway", 1])

	var rn := RunState.new_run(4242)
	close_dialogs(rn)
	rn._spawn_enemy({"template": "REBEL_AUTO_WARNING", "node": rn.engine.db.ships["REBEL_AUTO_WARNING"],
		"hostile": true, "seed": 5})
	var rnes := rn.build_enemy_ship()
	rn.enemy.has_surrender = false
	rn.enemy.escape_threshold = 5
	rn.enemy.has_escape = true
	rn.enemy.escape_timer = 1.0
	rnes.hull = 5
	var pdn: int = rn.fleet.pursuit_delay
	rn.check_combat(rnes, 0.1)
	close_dialogs(rn)
	rn.check_combat(rnes, 0.5)
	rn.enemy.hostile = false  # what an event's <ship hostile="false"/> does (RunState.show_event)
	for i in 60:
		rn.check_combat(rnes, 0.1)
	check("neutral escaping rebel: no jump, no gotaway, no pursuit change",
		[rn.enemy.escaped, rnes.jumping, rn.enemy.outcome, rn.fleet.pursuit_delay - pdn, rn.enemy.escape_timer],
		[false, false, "", 0, 0.5])

	# Real flow: an escaping pirate surrenders, the player accepts (PIRATE_SURRENDER choice 1: hostile="false").
	var rsur := RunState.new_run(31337)
	close_dialogs(rsur)
	rsur._spawn_enemy({"template": "PIRATE", "node": rsur.engine.db.ships["PIRATE"], "hostile": true, "seed": 3})
	var rses := rsur.build_enemy_ship()
	rsur.enemy.has_surrender = true
	rsur.enemy.surrender_threshold = 3
	rsur.enemy.escape_threshold = 5
	rsur.enemy.has_escape = true
	rsur.enemy.escape_timer = 3.0
	rses.hull = 5
	check("pirate: escape event", rsur.check_combat(rses, 0.1), "escape")
	close_dialogs(rsur)
	rsur.check_combat(rses, 1.0)
	rses.hull = 3
	check("escaping pirate surrenders", rsur.check_combat(rses, 0.1), "surrender")
	for i in 30:
		rsur.check_combat(rses, 0.1)  # the surrender box is open: frozen
	check("surrender box open: escape timer frozen (1.9: the surrender frame still counted)",
		roundi(rsur.enemy.escape_timer * 10.0), 19)
	close_dialogs(rsur)  # accept
	check("accepted surrender: neutral", rsur.enemy.hostile, false)
	for i in 60:
		rsur.check_combat(rses, 0.1)
	check("neutral (surrendered) pirate never jumps away",
		[rsur.enemy.escaped, rses.jumping, rsur.enemy.outcome, roundi(rsur.enemy.escape_timer * 10.0)],
		[false, false, "", 19])

	# --- input profiles
	var rp := RunState.new_run(77)
	close_dialogs(rp)
	var pc := InputProfile.new(InputProfile.PC)
	pc.run = rp
	rp.apply(RunIntent.make(RunIntent.OPEN_MAP))
	var n0: int = rp.map.links_of(rp.current_beacon)[0]
	pc.beacon_hover(n0)
	check("pc: hover selects a reachable beacon", rp.selected, n0)
	pc.beacon_click(n0)
	check("pc: click jumps at once", rp.current_beacon, n0)
	var rt := RunState.new_run(77)
	close_dialogs(rt)
	var touch := InputProfile.new(InputProfile.TOUCH)
	touch.run = rt
	touch.ftl_button()
	check("touch: FTL button opens the map", rt.map_open, true)
	var n1: int = rt.map.links_of(rt.current_beacon)[0]
	touch.beacon_hover(n1)
	check("touch: no hover selection", rt.selected, -1)
	touch.beacon_click(n1)
	check("touch: tap selects, no jump", [rt.selected, rt.current_beacon != n1], [n1, true])
	touch.jump_button()
	check("touch: JUMP confirms", rt.current_beacon, n1)
	# Touch dialog: two taps (after the 0.3 s guard).
	var db := EventDB.new()
	db.add_source("<event name=\"Q\"><text>q</text><choice><text>one</text><event><text>after</text></event>" +
		"</choice><choice><text>two</text><event/></choice></event>")
	var rq := RunState.new()
	rq.engine = EventEngine.new(db)
	rq.ship = ShipState.new("PLAYER_SHIP_HARD", true)
	rq.show_event(rq.engine.base_event("Q"))
	var tq := InputProfile.new(InputProfile.TOUCH)
	tq.run = rq
	tq.dialog_opened()
	tq.choice_click(0)
	check("touch: taps ignored in the first 0.3 s", rq.highlighted, -1)
	tq.dialog_opened_at -= 1.0
	tq.choice_click(0)
	check("touch: first tap highlights", [rq.highlighted, rq.dialog.text], [0, "q"])
	tq.choice_click(0)
	check("touch: second tap applies", rq.dialog.text, "after")
	var pq := InputProfile.new(InputProfile.PC)
	pq.run = rq
	pq.choice_key(0)
	check("keys apply directly", rq.phase, RunState.Phase.IDLE)

	_touch_map_view()
	_jump_gates()
	_left_ship_checks()

	# Event crew (FRIENDLY_SLAVER choice 1): named crew in the pilot room, shown as a ResourceBox crew item.
	var rc := RunState.new_run(7)
	rc.ship.scrap = 100
	var slaver := rc.engine.base_event("FRIENDLY_SLAVER")
	var named := slaver.duplicate(true)  # unique event: keep a copy for the named-crew check
	var texted := slaver.duplicate(true)  # the same outcome with a text, for the reward box checks
	rc.show_event(slaver)
	var crew0 := rc.ship.crew.size()
	rc.choose(0)
	check("slaver event adds a crew member", rc.ship.crew.size(), crew0 + 1)
	check("  the outcome has no text: no box (ChoiceBox::SetChoices)", rc.phase, RunState.Phase.IDLE)
	var newc: CrewMember = rc.ship.crew[-1]
	check("  it has a name, not the race", newc.name_long != "", true)
	check("  placed in the pilot room", newc.room, rc.ship.sys("pilot").room)
	texted.choices[0].event.text = "bought"
	rc.show_event(texted)
	rc.choose(0)
	var crew1 := rc.ship.crew.size()
	var shown_rw: Array = rc.dialog_rewards.duplicate(true)  # built before ModifyResources (the box is open)
	rc.choose(0)  # Continue: the crew member joins now
	check("  with a text: joins on Continue", rc.ship.crew.size(), crew1 + 1)
	newc = rc.ship.crew[-1]
	var crw: Array = shown_rw.filter(func(x): return String(x[0]) == "crew")
	check("  reward entry carries the name", (crw[0][2] as Dictionary).get("name", "") if not crw.is_empty() else "",
		newc.name_long)
	var bx := EventBox.new()
	var rres: Dictionary = bx._reward_resources(shown_rw)
	bx.free()
	check("  ResourceBox gets the crew item and the scrap", [rres.has("crew"), int(rres.get("scrap", 0)) < 0],
		[true, true])
	# <crewMember id=...>: the event's name is kept
	named.choices[0].event.crew.name = "Charlie"
	rc.show_event(named)
	rc.choose(0)
	check("crewMember id=name: the event's name", rc.ship.crew[-1].name_long, "Charlie")



func _motion(v: Control, p: Vector2, held: bool) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	v._gui_input(e)


func _press(v: Control, p: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = p
	e.pressed = pressed
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	v._gui_input(e)


## A finger tap at `p` as TooltipService delivers it: land (held motion), press, release, lift (off-screen motion).
func _tap(v: Control, p: Vector2) -> void:
	_motion(v, p, true)
	_press(v, p, true)
	_press(v, p, false)
	_motion(v, TooltipService.OFF_SCREEN, false)


## Touch beacon map view: JUMP states, the fixed info panel (selected beacon; a held finger previews another one
## until it lifts), PC unchanged (no JUMP, no panel, hover selects).
## Builds the event ship of `r` (as the scene does: SaveGame.take_enemy_ship) and makes it the player's opponent.
func _scene_enemy(r: RunState) -> ShipState:
	var es := SaveGame.take_enemy_ship(r)
	r.ship.opponent = es
	es.opponent = r.ship
	return es


## WorldManager::ClearLocation / CreateLocation: a hostile ship the player jumped away from is saved into the
## beacon's event (SaveToBlueprint) and is there again, hostile, on the next visit; ships that were escaping,
## surrendered, destroyed or not hostile are gone. Overtaken beacons replay their fleet event.
func _left_ship_checks() -> void:
	print("\nA hostile ship left behind (ClearLocation / CreateLocation)")
	var r := RunState.new_run(31337)
	close_dialogs(r)
	var sb := ship_beacon(r, false)
	r.jump_to(sb)
	close_dialogs(r)
	var es := _scene_enemy(r)
	var bp := String(r.enemy.blueprint)
	var hull0 := es.max_hull
	es.hull = hull0 - 3
	var own := es.crew.filter(func(c): return not c.player_owned and not c.is_drone())
	var names := own.map(func(c): return c.name_long)
	own[0].hp = 1.0  # hurt crew come back at full health (CrewBlueprint has no health)
	var killed: CrewMember = own[-1] if own.size() > 1 else null
	if killed != null:
		killed.hp = 0.0
		names.pop_back()
	var sys_id: String = es.systems.keys()[0]
	es.damage_system(sys_id, 1)
	var weapons := es.weapons.map(func(w): return String(w.bp.name))
	var missiles := es.missiles
	check("the fight is on", r.has_hostile(), true)
	var away: int = r.map.links_of(sb)[0]
	r.jump_to(away)
	var b: Dictionary = r.map.beacon(sb)
	check("left alive: kept on the beacon, map shows it (red triangle)", [b.has("kept_ship"), b.ship_left,
		r.map.beacon_icon(sb, false)[1]], [true, true, "map_icon_triangle_red.png"])
	check("saved hostile", bool(b.kept_ship.hostile), true)
	close_dialogs(r)
	# The run save keeps it (beacons are plain run data).
	var rs := SaveGame.restore(SaveGame.build(r))
	if rs.has_hostile():
		rs.enemy.done = true
	rs.jump_to(sb)
	check("  survives a save + load", [String(rs.enemy.get("blueprint", "")), rs.has_hostile(),
		SaveGame.take_enemy_ship(rs).hull], [bp, true, hull0 - 3])
	if r.has_hostile():  # the neighbour had its own fight: settle it without keeping anything
		r.enemy.done = true
	r.ship.opponent = null
	var es0 := r.enemy_serial
	r.jump_to(sb)
	check("revisit: the same ship is back, hostile, no event box", [r.enemy_serial - es0, String(r.enemy.blueprint),
		r.has_hostile(), r.phase], [1, bp, true, RunState.Phase.IDLE])
	check("  no longer stored on the beacon while it is here", r.map.beacon(sb).has("kept_ship"), false)
	var es2 := _scene_enemy(r)
	var own2 := es2.crew.filter(func(c): return not c.player_owned and not c.is_drone())
	check("  hull as it was left (SaveToBlueprint health)", es2.hull, hull0 - 3)
	check("  the surviving crew, by name, at full health", [own2.map(func(c): return c.name_long),
		own2.all(func(c): return c.hp == c.max_hp)], [names, true])
	check("  systems repaired (a blueprint has no damage)", es2.sys(sys_id).damage, 0)
	check("  same weapons and missiles", [es2.weapons.map(func(w): return String(w.bp.name)), es2.missiles],
		[weapons, missiles])
	check("  FTL drive empty again (hostile)", r.ship.ftl_charge, 0.0)
	# Leaving again keeps it again; destroying it then ends it for good.
	es2.hull = 2
	r.jump_to(away)
	close_dialogs(r)
	if r.has_hostile():
		r.enemy.done = true
	r.ship.opponent = null
	r.jump_to(sb)
	var es3 := _scene_enemy(r)
	check("left twice: still there, hull 2", [r.has_hostile(), es3.hull], [true, 2])
	explode(es3)
	check("destroyed", r.check_combat(es3), "destroyed")
	close_dialogs(r)
	r.jump_to(away)
	check("destroyed: nothing kept, plain visited beacon", [r.map.beacon(sb).has("kept_ship"),
		r.map.beacon(sb).ship_left], [false, false])
	close_dialogs(r)
	if r.has_hostile():
		r.enemy.done = true
	r.ship.opponent = null
	r.jump_to(sb)
	check("  revisit: empty beacon", [r.enemy.is_empty(), r.has_hostile()], [true, false])

	# Not kept: escaping, surrendered, not hostile.
	for kind in ["escaping", "surrendered", "neutral"]:
		var rk := RunState.new_run(31337)
		close_dialogs(rk)
		rk.jump_to(sb)
		close_dialogs(rk)
		_scene_enemy(rk)
		match kind:
			"escaping":
				rk.enemy.escaping = true
			"surrendered":
				rk.enemy.surrendered = true
			"neutral":
				rk.enemy.hostile = false
		rk.jump_to(away)
		close_dialogs(rk)
		if rk.has_hostile():
			rk.enemy.done = true
		rk.ship.opponent = null
		rk.jump_to(sb)
		check("%s ship: gone on the next visit" % kind, [rk.map.beacon(sb).get("ship_left", false), rk.enemy.is_empty()],
			[false, true])

	# An overtaken beacon (fleetPosition 1): ClearEvent leaves its event alone, so the fleet event fires again.
	var rf := RunState.new_run(31337)
	close_dialogs(rf)
	var fb: int = rf.map.links_of(rf.current_beacon)[0]
	RebelFleet.overtake(rf.map, fb, rf.engine)
	rf.jump_to(fb)
	var fev := String(rf.dialog.get("name", ""))
	close_dialogs(rf)
	var fes := _scene_enemy(rf)
	var fleet_bp := String(rf.enemy.get("blueprint", ""))
	fes.hull -= 1
	rf.jump_to(rf.map.links_of(fb)[0] if int(rf.map.links_of(fb)[0]) != fb else rf.map.links_of(fb)[1])
	close_dialogs(rf)
	if rf.has_hostile():
		rf.enemy.done = true
	rf.ship.opponent = null
	rf.map.beacon(fb).fleet = true  # in case the fleet sweep re-took it: it stays overtaken either way
	rf.jump_to(fb)
	check("overtaken beacon: its fleet event again, with the ship left there", [String(rf.dialog.get("name", "")),
		String(rf.enemy.get("blueprint", "")), rf.enemy.has("kept")], [fev, fleet_bp, true])


func _touch_map_view() -> void:
	print("touch map view: JUMP + info panel")
	var rv := RunState.new_run(77)
	close_dialogs(rv)
	var tp := InputProfile.new(InputProfile.TOUCH)
	tp.run = rv
	tp.ftl_button()
	var v := StarMapView.new()
	add_child(v)
	v.setup(rv, tp)
	check("touch map: nothing selected: JUMP off, no panel", [v.jump_state(), v.info_beacon(), v.info_rect().size.x],
		["off", -1, 0.0])
	var n1: int = rv.map.links_of(rv.current_beacon)[0]
	_tap(v, v.screen_pos(n1))
	check("tap a beacon: selected, panel shows it, JUMP lit", [rv.selected, v.info_beacon(), v.jump_state()],
		[n1, n1, "on"])
	var want := TooltipText.rule("beacon", func(x: String) -> String: return x, [v._location_text(n1, v._fleet_changing())])
	check("  panel text = the beacon tooltip text", [v.info_text(n1), want != ""], [want, true])
	var ir := v.info_rect()
	var jr := v._jump_rect()
	check("  panel stacked on JUMP (same x, above it), right of the map",
		[ir.position.x == jr.position.x, ir.end.y <= jr.position.y, jr.position.x >= StarMapView.WIN.end.x], [true, true, true])
	var n2 := -1
	for b in rv.map.beacons:
		if b.id != n1 and b.id != rv.current_beacon:
			n2 = b.id
			break
	var empty := StarMapView.WIN.position + Vector2(3, 60)
	check("  test point is empty", v.beacon_at(empty), -1)
	_motion(v, empty, true)
	_press(v, empty, true)
	_motion(v, v.screen_pos(n2), true)
	check("finger held on another beacon: panel shows it, selection kept", [v.info_beacon(), rv.selected], [n2, n1])
	check("  panel text follows", v.info_text(v.info_beacon()), TooltipText.rule("beacon",
		func(x: String) -> String: return x, [v._location_text(n2, v._fleet_changing())]))
	_motion(v, empty, true)
	_press(v, empty, false)
	_motion(v, TooltipService.OFF_SCREEN, false)
	check("finger lifted: panel back on the selected beacon", [v.info_beacon(), rv.selected], [n1, n1])
	var cur := rv.current_beacon
	_tap(v, jr.get_center())
	check("tap JUMP: jumps to the selected beacon", [rv.current_beacon != cur, rv.current_beacon], [true, n1])
	v.free()

	var rpc := RunState.new_run(77)
	close_dialogs(rpc)
	var pp := InputProfile.new(InputProfile.PC)
	pp.run = rpc
	pp.ftl_button()
	var w := StarMapView.new()
	add_child(w)
	w.setup(rpc, pp)
	var m1: int = rpc.map.links_of(rpc.current_beacon)[0]
	_motion(w, w.screen_pos(m1), false)
	check("pc map: hover selects, no JUMP, no info panel", [rpc.selected, w.jump_state(), w.info_beacon(),
		w.info_rect().size.x], [m1, "", -1, 0.0])
	check("pc map: the JUMP slot is no button", w._hit(w._jump_rect().get_center()) == "jump", false)
	w.free()

	# Sector map (touch): JUMP off until a neighbour is selected.
	var rs := RunState.new_run(77)
	close_dialogs(rs)
	var sp := InputProfile.new(InputProfile.TOUCH)
	sp.run = rs
	var sv := SectorMapView.new()
	add_child(sv)
	sv.setup(rs, sp)
	rs.choosing_sector = true
	check("sector map touch: JUMP off, no hit", [sv.jump_state(), sv._hit(sv.jump_rect().get_center())], ["off", ""])
	rs.selected_sector = int(rs.tree.neighbours(rs.sector_id)[0])
	check("  neighbour selected: JUMP lit and hit", [sv.jump_state(), sv._hit(sv.jump_rect().get_center())],
		["on", "jump"])
	check("  JUMP right of the sector box, clear of CLOSE", [sv.jump_rect().position.x >= SectorMapView.BOX.end.x,
		sv.jump_rect().intersects(SectorMapView.CLOSE_RECT)], [true, false])
	rs.choosing_sector = false
	sv.free()


## Moves the pilot-room crew out of the seat (stunned crew do not man it) or back.
func _pilot_away(r: RunState, away: bool) -> void:
	for c in r.ship.crew:
		if c.room == r.ship.sys("pilot").room:
			c.stun = 100.0 if away else 0.0


func _open_map(r: RunState) -> bool:
	var ok := r.apply(RunIntent.make(RunIntent.OPEN_MAP))
	r.apply(RunIntent.make(RunIntent.CLOSE_MAP))
	return ok


## FTL button / jump gates (rules/ftl_drive.md §4): engines and piloting must function (SystemFunctions) to open
## the star map, with or without an enemy; the charge freezes (never drains) while they are down; hazard / intruder
## beacons without an enemy charge ×3 instead of being full. Also the CommandHud FTL button states.
func _jump_gates() -> void:
	print("Jump gates")
	var r := RunState.new_run(31337)
	close_dialogs(r)
	check("safe beacon: charged, map opens", [r.ship.ftl_charge, _open_map(r)], [1.0, true])
	var hud := CommandHud.new()
	hud.ship = r.ship
	hud.run = r
	check("hud: ready", hud.ftl_state(), "ready")
	_pilot_away(r, true)
	check("no pilot, no enemy: map refused (full charge)", [r.ship.ftl_charge, _open_map(r), r.can_open_map()],
		[1.0, false, false])
	check("hud: grey JUMP (inactive), no READY", hud.ftl_state(), "inactive")
	var pc := InputProfile.new(InputProfile.PC)
	pc.run = r
	pc.ftl_button()
	check("pc FTL click refused without a pilot", r.map_open, false)
	var tp := InputProfile.new(InputProfile.TOUCH)
	tp.run = r
	tp.ftl_button()
	check("touch FTL tap refused without a pilot", r.map_open, false)
	_pilot_away(r, false)
	check("pilot back: map opens", _open_map(r), true)
	var e := r.ship.sys("engines")
	var p0 := e.power
	e.power = 0
	check("engines unpowered, no enemy: map refused", [_open_map(r), hud.ftl_state()], [false, "inactive"])
	e.power = p0
	r.ship.damage_system("engines", e.get_level())
	check("engines destroyed, no enemy: map refused", [e.effective_power(), _open_map(r), hud.engines_destroyed()],
		[0, false, true])
	r.ship.repair_system("engines", e.get_level())
	e.power = p0
	check("engines repaired + powered: map opens", _open_map(r), true)
	r.ship.damage_system("pilot", r.ship.sys("pilot").get_level())
	check("piloting destroyed (manned): map refused", [r.ship.is_manned("pilot"), _open_map(r)], [true, false])
	r.ship.repair_system("pilot", r.ship.sys("pilot").get_level())
	# Hack pulse on piloting: the indicator goes off (grey JUMP) but SystemFunctions holds (FTLButton::MouseClick
	# does not test hacking): vanilla still opens the map.
	var ps := r.ship.sys("pilot")
	ps.hack_level = 2
	ps.under_attack = true
	check("hacked piloting: indicator off, click still allowed", [hud.ftl_state(), _open_map(r)], ["inactive", true])
	ps.clear_hack()
	# A jump selected on an open map needs the systems too.
	r.apply(RunIntent.make(RunIntent.OPEN_MAP))
	var n: int = r.map.links_of(r.current_beacon)[0]
	r.apply(RunIntent.make(RunIntent.SELECT_BEACON, n))
	_pilot_away(r, true)
	check("confirm refused without a pilot", [r.apply(RunIntent.make(RunIntent.CONFIRM_JUMP)), r.current_beacon != n],
		[false, true])
	_pilot_away(r, false)
	r.apply(RunIntent.make(RunIntent.CLOSE_MAP))

	# With an enemy.
	var sb := ship_beacon(r, false)
	r.jump_to(sb)
	close_dialogs(r)
	check("enemy: hostile, charge reset", [r.has_hostile(), r.ship.ftl_charge], [true, 0.0])
	check("hud: charging", hud.ftl_state(), "charging")
	r.tick(5.0)
	var c5 := r.ship.ftl_charge
	check("enemy: charges with pilot + engines", c5 > 0.0 and c5 < 1.0, true)
	_pilot_away(r, true)
	check("hud: charging, bars off (no pilot)", hud.ftl_state(), "charging_off")
	r.tick(5.0)
	check("enemy, pilot away mid-charge: charge frozen, not drained", r.ship.ftl_charge, c5)
	_pilot_away(r, false)
	e.power = 0
	r.tick(5.0)
	check("enemy, engines unpowered mid-charge: frozen", r.ship.ftl_charge, c5)
	e.power = p0
	r.ship.ftl_charge = 1.0
	check("enemy, charged: map opens", _open_map(r), true)
	_pilot_away(r, true)
	check("enemy, charged, no pilot: refused", _open_map(r), false)
	_pilot_away(r, false)
	e.power = 0
	check("enemy, charged, engines 0: refused", _open_map(r), false)
	e.power = p0
	r.ship.fuel = 0
	check("enemy, out of fuel: button inactive, red JUMP", [r.ftl_button_active(), _open_map(r), hud.ftl_state()],
		[false, false, "no_fuel"])
	r.ship.fuel = 5
	check("enemy: in danger, SHIP button off, STORE hidden", [r.in_danger(), r.mgmt.can_open(r), hud.store_shown()],
		[true, false, false])

	# Own crew aboard the enemy ship: leaveCrewDialog first (CommandGui::LButtonDown / KeyDown).
	var es := ShipState.new(r.enemy.blueprint, false)
	r.ship.opponent = es
	var away := es.add_crew("human", true, 0)
	check("crew aboard the enemy counted", r.crew_aboard_enemy(), 1)
	check("FTL click asks first (no map yet)", [r.apply(RunIntent.make(RunIntent.OPEN_MAP)), r.leave_crew_open,
		r.map_open, r.modal()], [true, true, false, true])
	check("NO: closed, no map", [r.apply(RunIntent.make(RunIntent.LEAVE_CREW_CONFIRM, 0)), r.leave_crew_open,
		r.map_open], [true, false, false])
	r.apply(RunIntent.make(RunIntent.OPEN_MAP))
	check("YES: star map opens", [r.apply(RunIntent.make(RunIntent.LEAVE_CREW_CONFIRM, 1)), r.leave_crew_open,
		r.map_open], [true, false, true])
	r.apply(RunIntent.make(RunIntent.CLOSE_MAP))
	_pilot_away(r, true)
	check("no pilot: refused before any confirm window", [_open_map(r), r.leave_crew_open], [false, false])
	_pilot_away(r, false)
	away.hp = 0.0
	check("dead crew aboard do not ask", [r.crew_aboard_enemy(), _open_map(r), r.leave_crew_open], [0, true, false])
	r.ship.opponent = null

	# Hostile environment without an enemy: SetBoostFTL ×3, no SetSafe.
	var rh := RunState.new_run(31337)
	close_dialogs(rh)
	rh.hazard = HazardRule.create(HazardRule.Env.SUN, 2, 1, 1)
	check("sun, no enemy: hostile environment, not safe", [rh.hostile_environment(), rh.ftl_safe()], [true, false])
	check("sun, no enemy: dangerLocation -> SHIP button off", [rh.in_danger(), rh.mgmt.can_open(rh)], [true, false])
	rh.ship.ftl_charge = 0.0
	rh.tick(1.0)
	var boosted := FtlDrive.engine_speed(rh.ship, true)
	check("sun, no enemy: charges ×3 (capped at 1.2)", is_equal_approx(boosted, minf(FtlDrive.engine_speed(rh.ship)
		* 3.0, 1.2)), true)
	check("  one second of charge", is_equal_approx(rh.ship.ftl_charge, boosted * 16.0 / 85.0), true)
	_pilot_away(rh, true)
	var ch := rh.ship.ftl_charge
	rh.tick(5.0)
	check("sun, no enemy, no pilot: no charge, map refused", [rh.ship.ftl_charge, _open_map(rh)], [ch, false])
	_pilot_away(rh, false)
	rh.hazard = null
	var boarder := rh.ship.add_crew("human", false, rh.ship.sys("shields").room)
	check("intruder aboard, no enemy: hostile environment", [rh.hostile_environment(), rh.ftl_safe()], [true, false])
	rh.ship.crew.erase(boarder)
	rh.tick(0.1)
	check("safe again: full", rh.ship.ftl_charge, 1.0)
	check("safe: SHIP button usable", [rh.in_danger(), rh.mgmt.can_open(rh)], [false, true])
	hud.free()


## ShipGenerator::CreateShip crew entries (rules/events.md §5.3 "Crew entries" / "Crew per entry"): per entry
## subCount = amount (prop <= 0) or 1 if prop × crewCount <= 1 else int(prop × crewCount), no total cap.
func _crew_entry_checks() -> void:
	print("Crew entries (CreateShip)")
	var tmpl := XmlNode.parse("""<ship name="T"><crew>
		<crewMember type="mantis" prop="0.80"/><crewMember type="engi" prop="0.20"/>
		<other class="ghost" prop="2"/><crewMember type="rock"/><crewMember amount="2" type="slug"/>
		</crew></ship>""").child("ship")
	check("  crew_descs: any child, type default random, class ignored, prop 0 + amount 0 dropped",
		ShipGenerator.crew_descs(tmpl).map(func(d): return [d.type, snappedf(d.prop, 0.01), d.amount]),
		[["mantis", 0.8, 0], ["engi", 0.2, 0], ["random", 2.0, 0], ["slug", 0.0, 2]])
	var me := [{"type": "mantis", "prop": 0.8, "amount": 0}, {"type": "engi", "prop": 0.2, "amount": 0}]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var sizes := []
	for n in [3, 5, 6, 8]:
		sizes.append(ShipGenerator._crew_races("human", n, me, rng).map(func(g): return g.size()))
	check("  mantis 0.80 / engi 0.20 of 3, 5, 6, 8: int per entry, at least 1, no normalisation", sizes,
		[[2, 1], [4, 1], [4, 1], [6, 1]])
	check("  entry races in entry order", ShipGenerator._crew_races("human", 5, me, rng), [["mantis", "mantis",
		"mantis", "mantis"], ["engi"]])
	check("  prop > 0 on crewCount 0 still gives 1; amount entry gives amount", ShipGenerator._crew_races("human", 0,
		[{"type": "rock", "prop": 0.5, "amount": 0}, {"type": "slug", "prop": 0.0, "amount": 2},
		{"type": "engi", "prop": -1.0, "amount": 0}], rng), [["rock"], ["slug", "slug"], []])
	check("  float32 product: 0.7 of 10 -> 7", ShipGenerator._crew_races("human", 10,
		[{"type": "human", "prop": 0.7, "amount": 0}], rng)[0].size(), 7)
	check("  no override: one {class, 1} entry; none at crewCount 0", [ShipGenerator._crew_races("zoltan", 4, [],
		rng), ShipGenerator._crew_races("zoltan", 0, [], rng)], [[["zoltan", "zoltan", "zoltan", "zoltan"]], []])
	var real_races: Dictionary = EventDB.shared().rarity.crew
	var rnd: Array = ShipGenerator._crew_races("human", 4, [{"type": "random", "prop": 2.0, "amount": 0}], rng)[0]
	check("  type random (GHOST_SHIP prop 2): 8 independent real races", [rnd.size(), rnd.all(
		func(rc): return rc != "random" and real_races.has(rc))], [8, true])
	# Full plan: MANTIS_FIGHTER (3..5) at sector 8 -> crewCount 4: mantis int(3.2) = 3, engi 0.8 -> 1.
	var me_tmpl := XmlNode.parse("""<ship name="T"><crew><crewMember type="mantis" prop="0.80"/>
		<crewMember type="engi" prop="0.20"/></crew></ship>""").child("ship")
	var mp := ShipGenerator.generate("MANTIS_FIGHTER", 7, EventEngine.Difficulty.NORMAL, 21, me_tmpl)
	check("  plan: groups [3, 1], races", [mp.crew_groups, mp.crew], [[3, 1], ["mantis", "mantis", "mantis", "engi"]])
	var ms := ShipState.new("MANTIS_FIGHTER", false)
	ShipGenerator.apply(ms, mp)
	check("  applied: one AddInitialCrew per entry, 4 crew", [ms.own_crew().size(),
		ms.own_crew().filter(func(c): return c.race == "engi").size()], [4, 1])
	var ab := ShipGenerator.generate("AUTO_BASIC", 2, EventEngine.Difficulty.NORMAL, 3)
	var human1 := XmlNode.parse("""<ship name="T"><crew><crewMember type="human" prop="1"/></crew></ship>""").child(
		"ship")
	var abc := ShipGenerator.generate("AUTO_BASIC", 2, EventEngine.Difficulty.NORMAL, 3, human1)
	check("  automated = crewCount 0 and no override", [ab.automated, ab.crew, abc.automated, abc.crew],
		[true, [], false, ["human"]])
