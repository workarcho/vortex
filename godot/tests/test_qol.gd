extends Node
## Tests for the internal QoL mod (godot/mods/qol, rules/qol_plan.md): every group / item ON and OFF, through the
## public hooks only. Run:
##   godot --headless --path godot res://tests/test_qol.tscn

const Harness := preload("res://tests/harness.gd")

var fails := 0
var qol: Object


func check(name: String, got, want) -> void:
	if got == want:
		print("  ok   ", name, " = ", got)
	else:
		fails += 1
		print("  FAIL ", name, ": got ", got, ", expected ", want)


func group(g: String, on: bool) -> void:
	Settings.set_group_enabled(g, on)


func _ready() -> void:
	Harness.run(self, _run)


func _run() -> void:
	FtlData.muted = true
	qol = Mods.entry("qol")
	check("qol mod loaded", qol != null, true)
	if qol == null:
		return
	Settings.reset_user()
	_cooldown()
	_health()
	await _pause()
	_drones()
	await _drone_button()
	_scanners()
	await _speed()
	_speed_sim()
	await _cards()
	await _fleet()
	await _compare()
	await _compare_scaled()
	_enemy_weapons()
	_insta_heal()
	_crew_quirks()
	_insta_clone()
	await _beam_drag()
	Settings.reset_user()


func _cooldown() -> void:
	print("Weapon cooldown numbers (A1)")
	var s := ShipState.new("PLAYER_SHIP_HARD", true)
	var w := s.weapons[0]
	s.reactor_max = 20
	s.try_power_weapon(w)
	w.charge = 1.25
	var mx := w.max_charge(0)
	check("group OFF: nothing drawn", qol.cooldown_text(w, 0), "")
	group("qol_cooldown", true)
	check("ON: seconds left, one decimal", qol.cooldown_text(w, 0), "%.1f" % (mx - 1.25))
	Settings.set_value("qol.cooldown.format", "whole seconds")
	check("  whole seconds (ceil)", qol.cooldown_text(w, 0), str(ceili(mx - 1.25)))
	w.charge = mx
	check("  charged: hidden", qol.cooldown_text(w, 0), "")
	w.charge = 0.0
	s.depower_weapon(w)
	check("  unpowered: hidden", qol.cooldown_text(w, 0), "")
	Settings.set_value("qol.cooldown.numbers", false)
	s.try_power_weapon(w)
	check("item OFF inside an ON group", qol.cooldown_text(w, 0), "")
	group("qol_cooldown", false)


func _health() -> void:
	print("Better health bars (A2-A4)")
	var me := ShipState.new("PLAYER_SHIP_HARD", true)
	var big := ShipState.new("REBEL_FAT", false)
	big.max_hull = 40
	big.hull = 20
	me.hull = 15  # half of 30: vanilla yellow (10..19), thirds: yellow too; 21 -> vanilla green, thirds green
	check("OFF: no hull numbers", qol.hull_text(me), "")
	check("OFF: enemy bar hull/22 (vanilla)", Hooks.filter(&"hud_hull_fraction", minf(20 / 22.0, 1.0), big, "enemy"),
		minf(20 / 22.0, 1.0))
	me.hull = 9
	var vanilla_col := HudLayout.HULL_RED
	check("OFF: colour unchanged", Hooks.filter(&"hud_hull_color", vanilla_col, me, "player"), vanilla_col)
	group("qol_health", true)
	check("ON: hull numbers", [qol.hull_text(me), qol.hull_text(big)], ["9/30", "20/40"])
	# Enemy number: right of the HULL tag (ends at status x + w + 8), digits (y − 13 .. y + 2) between the TARGET
	# title (ends at y − 19) and the hull segments (from y + 5); same offset in the boss box.
	var st := HudLayout.ENEMY_STATUS
	var tag_end := st.x + FtlData.ftl_text_width(61, HudDraw.txt("status_hull")) + 8
	var hp: Vector2 = qol.enemy_hull_text_pos(st)
	check("enemy hull number right of the HULL tag, above the bar", [hp.x > tag_end, hp.y + 2 >= st.y - 19,
		hp.y + 17 <= st.y + 5], [true, true, true])
	check("enemy hull number: boss box keeps the offset",
		qol.enemy_hull_text_pos(HudLayout.ENEMY_STATUS_BOSS) - HudLayout.ENEMY_STATUS_BOSS, hp - st)
	check("ON: enemy bar proportional above 22 hull", Hooks.filter(&"hud_hull_fraction", 1.0, big, "enemy"), 0.5)
	big.max_hull = 10
	big.hull = 5
	check("  not above 22: vanilla", Hooks.filter(&"hud_hull_fraction", 5 / 22.0, big, "enemy"), 5 / 22.0)
	me.max_hull = 12
	me.hull = 9  # 75 %: vanilla red (< 10), thirds green
	check("ON: player colour by thirds (9/12 -> green)", Hooks.filter(&"hud_hull_color", HudLayout.HULL_RED, me,
		"player"), HudLayout.HULL_GREEN)
	me.hull = 5
	check("  5/12 -> yellow", Hooks.filter(&"hud_hull_color", HudLayout.HULL_RED, me, "player"), HudLayout.HULL_YELLOW)
	me.hull = 3
	check("  3/12 -> red", Hooks.filter(&"hud_hull_color", HudLayout.HULL_GREEN, me, "player"), HudLayout.HULL_RED)
	Settings.set_value("qol.health.thirds", false)
	Settings.set_value("qol.health.hull_cap", false)
	Settings.set_value("qol.health.hull_numbers", false)
	big.max_hull = 40
	check("items OFF in an ON group", [qol.hull_text(me), Hooks.filter(&"hud_hull_fraction", 1.0, big, "enemy"),
		Hooks.filter(&"hud_hull_color", HudLayout.HULL_GREEN, me, "player")], ["", 1.0, HudLayout.HULL_GREEN])
	group("qol_health", false)


func _pause() -> void:
	print("Pause on combat start")
	var cb := Combat.new()
	var me := ShipState.new("PLAYER_SHIP_HARD", true)
	var e := ShipState.new("REBEL_FAT", false)
	Hooks.emit(&"combat_started", me, e, cb)
	check("OFF: not paused", cb.paused, false)
	group("qol_pause", true)
	Hooks.emit(&"combat_started", me, e, cb)
	check("ON: paused", cb.paused, true)
	cb.free()
	# Through the real scene: the sandbox fight starts on the first frame.
	var main: Node = load("res://main.tscn").instantiate()
	add_child(main)
	for i in 4:
		await get_tree().process_frame
	check("ON, main scene: the game is paused when the fight starts", main.combat.paused, true)
	main.queue_free()
	await get_tree().process_frame
	group("qol_pause", false)
	main = load("res://main.tscn").instantiate()
	add_child(main)
	for i in 4:
		await get_tree().process_frame
	check("OFF, main scene: running", main.combat.paused, false)
	main.queue_free()
	await get_tree().process_frame


func _drone_ship() -> ShipState:
	var s := ShipState.new("TEST_SHIP_ALL", true)
	s.reactor_max = 40
	DroneSystemRule.set_drones(s, ["DEFENSE_1", "COMBAT_1"])
	s.drone_parts = 5
	var e := ShipState.new("REBEL_FAT", false)
	s.opponent = e
	e.opponent = s
	return s


func _drones() -> void:
	print("Drone autodeploy")
	var s := _drone_ship()
	qol.set_auto(s, true)
	var cb := Combat.new()
	var sp := Space.new()
	add_child(sp)
	sp.setup(s)
	cb.spaces.append(sp)
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("group OFF: AUTO does nothing", s.drones.map(func(d): return d.powered), [false, false])
	group("qol_drones", true)
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("ON + AUTO: every drone deployed and powered", s.drones.map(func(d): return d.powered), [true, true])
	check("  one part each", s.drone_parts, 3)
	DroneSystemRule.player_depower(s, s.drones[0])
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("a drone the player switched off stays off", s.drones[0].powered, false)
	DroneSystemRule.player_toggle(s, s.drones[0])
	DroneSystemRule.depower_drone(s, s.drones[0])  # e.g. ion / reactor loss: not the player
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("re-powered when lost by other causes", s.drones[0].powered, true)
	s.drones[1].dead = true
	DroneSystemRule.tick(s, 0.016)  # destroyed: undeployed, rebuild timer
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("destroyed drone waits for its rebuild", s.drones[1].powered, false)
	s.drones[1].destroyed_timer = 0.0
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("  then redeploys (one more part)", [s.drones[1].powered, s.drone_parts], [true, 2])
	DroneSystemRule.player_depower(s, s.drones[1])
	s.drones[1].remove_meta("qol_manual_off")
	s.reactor_max = s.reactor_used()
	s.take_failed_powerup()
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("reactor full: AUTO waits silently (no NOT ENOUGH POWER flag)", [s.drones[1].powered, s.failed_powerup],
		[false, false])
	s.reactor_max = 40
	s.opponent.hostile = false
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("no hostile enemy: nothing deployed", s.drones[1].powered, false)
	s.opponent.hostile = true
	qol.set_auto(s, false)
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("AUTO off: nothing", s.drones[1].powered, false)
	group("qol_drones", false)
	sp.queue_free()
	cb.free()


func _drone_button() -> void:
	print("Drone autodeploy: AUTO button on the drone panel")
	var main: Node = load("res://main.tscn").instantiate()
	add_child(main)
	for i in 3:
		await get_tree().process_frame
	check("drone panel without drones on the Kestrel: no panel", main.drone_panel == null, true)
	main.queue_free()
	await get_tree().process_frame
	var s := _drone_ship()
	var panel := DronePanel.new()
	panel.setup(s)
	add_child(panel)
	await get_tree().process_frame
	var b: Control = panel.get_node_or_null("QolDroneAuto")
	check("button added through hud_ready", b != null, true)
	check("group OFF: hidden", b.visible, false)
	group("qol_drones", true)
	await get_tree().process_frame
	check("group ON: visible", b.visible, true)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	b._gui_input(e)
	check("click toggles AUTO", bool(s.get_meta("qol_drone_auto", false)), true)
	Settings.set_value("qol.drones.auto_button", false)
	await get_tree().process_frame
	check("item OFF: hidden", b.visible, false)
	group("qol_drones", false)
	panel.queue_free()


func _scanners() -> void:
	print("Start with scanners (data patch)")
	FtlData.clear_data_cache()
	check("OFF: Kestrel without ADV_SCANNERS", ShipState.new("PLAYER_SHIP_HARD", true).has_augment("ADV_SCANNERS"), false)
	group("qol_scanners", true)
	var k := ShipState.new("PLAYER_SHIP_HARD", true)
	check("ON: Kestrel starts with ADV_SCANNERS", k.has_augment("ADV_SCANNERS"), true)
	check("  enemy blueprints untouched", ShipState.new("REBEL_FAT", false).has_augment("ADV_SCANNERS"), false)
	var patched: String = qol.add_scanners('<shipBlueprint name="PLAYER_SHIP_X" layout="a"><aug name="A"/><aug name="B"/>' +
		'<aug name="C"/></shipBlueprint><shipBlueprint name="PLAYER_SHIP_Y"><aug name="ADV_SCANNERS"/></shipBlueprint>')
	check("  full augment slots / already present: unchanged", patched.count("ADV_SCANNERS"), 1)
	var run := RunState.new_run(3)
	check("gameplay setting frozen into the run", Settings.is_frozen("qol.scanners.augment"), true)
	check("  run ship has scanners", run.ship.has_augment("ADV_SCANNERS"), true)
	group("qol_scanners", false)
	check("  switched off mid-run: still ON for this run", Settings.on("qol.scanners.augment"), true)
	check("  new ships in this run keep it", ShipState.new("PLAYER_SHIP_HARD", true).has_augment("ADV_SCANNERS"), true)
	RunState.current = null
	Settings.thaw()
	FtlData.clear_data_cache()
	check("after the run: OFF", ShipState.new("PLAYER_SHIP_HARD", true).has_augment("ADV_SCANNERS"), false)


func _speed() -> void:
	print("Game speed")
	var ticks := Engine.physics_ticks_per_second
	check("OFF: 1x", qol.speed(), 1.0)
	check("OFF: + does nothing", qol.speed_step(1), false)
	check("labels", [qol.speed_label(0.5), qol.speed_label(1.0), qol.speed_label(1.25), qol.speed_label(3.0)],
		["0.5x", "1x", "1.25x", "3x"])
	group("qol_speed", true)
	check("ON: starts at 1x", qol.speed(), 1.0)
	check("+ steps to 1.25x", [qol.speed_step(1), qol.speed()], [true, 1.25])
	for i in 10:
		qol.speed_step(1)
	check("+ stops at 3x", [qol.speed(), qol.speed_step(1)], [3.0, false])
	qol.apply_speed(true)
	check("running at 3x: time scale", Engine.time_scale, 3.0)
	check("  physics ticks x3 (each step keeps the 1x delta)", Engine.physics_ticks_per_second, ticks * 3)
	check("  step delta = 1x step delta", Engine.time_scale / Engine.physics_ticks_per_second, 1.0 / ticks)
	qol.apply_speed(false)
	check("paused / box open: 1x", [Engine.time_scale, Engine.physics_ticks_per_second], [1.0, ticks])
	for i in 10:
		qol.speed_step(-1)
	check("- stops at 0.5x", qol.speed(), 0.5)
	qol.apply_speed(true)
	check("0.5x: time scale 0.5, ticks unchanged", [Engine.time_scale, Engine.physics_ticks_per_second], [0.5, ticks])
	group("qol_speed", false)
	check("group OFF: back to 1x at once", [Engine.time_scale, Engine.physics_ticks_per_second, qol.speed()],
		[1.0, ticks, 1.0])
	group("qol_speed", true)
	check("group ON again: 1x (the choice was reset)", qol.speed(), 1.0)

	# Through the real scene: the control on the ship status, clicks through the input_event filter.
	var main: Node = load("res://main.tscn").instantiate()
	add_child(main)
	for i in 3:
		await get_tree().process_frame
	var sc: Control = main.ship_status.get_node_or_null("QolGameSpeed")
	check("control added on the ship status (hud_ready)", sc != null, true)
	if sc == null:
		main.queue_free()
		group("qol_speed", false)
		return
	check("visible with the group ON", sc.visible, true)
	check("under the scrap box", sc.position.y >= 45.0 and sc.position.x > 380.0, true)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = sc.get_global_transform_with_canvas() * sc.plus_rect().get_center()
	check("click on + is consumed", Hooks.is_cancel(Hooks.filter(&"input_event", e, main)), true)
	check("  1.25x", qol.speed(), 1.25)
	var up := e.duplicate()
	up.pressed = false
	check("  its release too", Hooks.is_cancel(Hooks.filter(&"input_event", up, main)), true)
	e.position = sc.get_global_transform_with_canvas() * (sc.size / 2)
	check("click on the label: not consumed", Hooks.is_cancel(Hooks.filter(&"input_event", e, main)), false)
	main.combat.paused = false
	await get_tree().process_frame
	check("world running: time scale 1.25", Engine.time_scale, 1.25)
	main.combat.paused = true
	await get_tree().process_frame
	check("paused: time scale 1", Engine.time_scale, 1.0)
	main.combat.paused = false
	var k := InputEventKey.new()
	k.keycode = KEY_MINUS
	k.pressed = true
	check("- key consumed", Hooks.is_cancel(Hooks.filter(&"input_event", k, main)), true)
	check("  back to 1x", qol.speed(), 1.0)
	qol.speed_step(1)
	await get_tree().process_frame
	# Touch layout: scaled ship status; the hit test runs in the control's local coordinates.
	main.ship_status.scale = Vector2(1.5, 1.5)
	main.ship_status.evade_offset = Vector2(391, -49)
	sc.touch = true
	await get_tree().process_frame
	check("touch: under the moved evade / O2 box", sc.position.y >= 96.0, true)
	e.pressed = true
	e.position = sc.get_global_transform_with_canvas() * sc.minus_rect().get_center()
	check("touch: tap on - (scaled) consumed", Hooks.is_cancel(Hooks.filter(&"input_event", e, main)), true)
	check("  1x", qol.speed(), 1.0)
	qol.speed_step(1)
	main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check("scene left: time scale 1", [Engine.time_scale, Engine.physics_ticks_per_second], [1.0, ticks])
	group("qol_speed", false)


## The frame loop at the speed qol.apply_speed set, in real time: every real 60 fps frame runs the physics steps
## Godot would (physics_ticks_per_second / 60 per frame, delta time_scale / ticks) and one process delta (time_scale /
## 60, the main._run_process clock: FTL drive, hazards, escape timer). `on_frame(process_delta)` runs after the
## physics steps; returns the real seconds until `done()` holds (INF past `limit`).
func _real_seconds_until(cb: Combat, on_frame: Callable, done: Callable, limit := 300.0) -> float:
	var ts := Engine.time_scale
	var ticks := Engine.physics_ticks_per_second
	var acc := 0.0
	var frames := 0
	while frames < int(limit * 60.0):
		acc += ticks / 60.0
		while acc >= 1.0 - 1e-6:
			if cb != null:
				cb._physics_process(ts / ticks)
			acc -= 1.0
		on_frame.call(ts / 60.0)
		frames += 1
		if done.call():
			return frames / 60.0
	return INF


## The player ship alone in a combat stepped by hand (its space in the tree, the combat not): nothing shoots at it.
func _sim_combat() -> Combat:
	var cb := Combat.new()
	var sp := Space.new()
	add_child(sp)
	sp.setup(ShipState.new("PLAYER_SHIP_HARD", true))
	cb.add_space(sp)
	return cb


func _free_combat(cb: Combat) -> void:
	for s in cb.spaces:
		s.queue_free()
	cb.free()


## One measurement per subsystem at speed `m`: real seconds for the FTL drive to fill, a weapon to charge, a shield
## layer to come back, plus the game seconds that 1 real second gives on both clocks (physics sim, process step).
func _sim_at(m: float) -> Dictionary:
	var out := {}
	var cb := _sim_combat()
	var p: ShipState = cb.spaces[0].ship
	_real_seconds_until(cb, func(_d): pass, func(): return false, 5.0)  # at 1x: power-up, crew seated, shields up
	var w := p.weapons[0]
	p.try_power_weapon(w)
	qol.speed_index = qol.SPEED_STEPS.find(m)
	qol.apply_speed(true)
	# FTL drive (RunState.tick in main._run_process: hostile, not safe).
	p.ftl_charge = 0.0
	out.ftl = _real_seconds_until(cb, func(d):
		FtlDrive.tick(p, GameClock.factor(d, cb.speed_level) / GameClock.BASE, false, false),
		func(): return p.ftl_charge >= 1.0)
	# Weapon charge (WeaponState via Combat._physics_process -> ShipState.tick).
	w.charge = 0.0
	out.weapon = _real_seconds_until(cb, func(_d): pass,
		func(): return w.is_charged(p.crew_level_in("weapons")))
	# Shield recharge: one layer knocked down.
	p.shield_layers = maxi(p.max_shield_layers() - 1, 0)
	p.shield_charger = 0.0
	var full := p.max_shield_layers()
	out.shield = _real_seconds_until(cb, func(_d): pass, func(): return p.shield_layers >= full)
	# Clocks over 1 real second.
	var g0 := Combat.game_time
	var proc := [0.0]
	_real_seconds_until(cb, func(d): proc[0] += GameClock.factor(d) / GameClock.BASE, func(): return false, 1.0)
	out.sim = Combat.game_time - g0
	out.process = proc[0]
	out.hud = GameClock.real_delta(Engine.time_scale / 60.0) * 60.0  # HUD timers: real seconds per real second
	_free_combat(cb)
	qol.apply_speed(false)
	return out


func _speed_sim() -> void:
	print("Game speed: every game clock follows the multiplier")
	group("qol_speed", true)
	var base := _sim_at(1.0)
	check("1x: FTL / weapon / shield measured (> 1 s each)", [base.ftl, base.weapon, base.shield].all(
		func(t): return t > 1.0 and t < INF), true)
	print("    1x real seconds: ftl %.3f weapon %.3f shield %.3f" % [base.ftl, base.weapon, base.shield])
	for m in [0.5, 1.25, 2.0, 3.0]:
		var r := _sim_at(m)
		var tol := 2.0 / 60.0  # frame granularity
		for k in ["ftl", "weapon", "shield"]:
			check("%sx: %s fills in 1/%s the real time (%.3f s vs %.3f s)" % [m, k, m, r[k], base[k]],
				absf(r[k] - base[k] / m) <= tol, true)
		check("%sx: 1 real s = %s game s (sim, process step)" % [m, m],
			[absf(r.sim - m) < 1e-3, absf(r.process - m) < 1e-3], [true, true])
		check("%sx: HUD timers stay real time" % m, absf(r.hud - 1.0) < 1e-6, true)
	# The clip still guards a real hitch: a 0.1 s real frame at 2x (process delta 0.2) gives 2 x the 1x clip.
	qol.speed_index = qol.SPEED_STEPS.find(2.0)
	qol.apply_speed(true)
	check("2x hitch: clip on the real frame, then x2", GameClock.factor(0.2), GameClock.MAX_FACTOR * 2.0)
	qol.apply_speed(false)
	check("1x: vanilla clip unchanged", [GameClock.factor(1.0 / 60.0), GameClock.factor(0.1)],
		[1.0 / 60.0 * GameClock.BASE, GameClock.MAX_FACTOR])
	qol.speed_index = qol.SPEED_NORMAL
	group("qol_speed", false)


# ---------------------------------------------------------------- card drag & reorder

## A run with 4 weapons on the open equipment tab: [run, ShipScreen, EquipmentView].
func _card_setup(touch := false) -> Array:
	var r := RunState.new_run(5)
	for i in 10:
		if r.phase == RunState.Phase.DIALOG:
			r.choose(0)
		elif r.phase == RunState.Phase.MESSAGE:
			r.apply(RunIntent.make(RunIntent.CONTINUE))
	r.enemy = {}
	r.give_item("weapon", "LASER_HEAVY_1")
	r.give_item("weapon", "LASER_BURST_1")
	var prof := InputProfile.new(InputProfile.TOUCH if touch else InputProfile.PC)
	prof.run = r
	var scr := ShipScreen.new()
	scr.setup(r, prof)
	add_child(scr)
	r.apply(ShipManagement.make(RunIntent.OPEN_SHIP_SCREEN, {"arg": 2}))
	return [r, scr, scr.equip_view]


func _wnames(r: RunState) -> Array:
	return r.ship.weapons.map(func(w): return String(w.bp.name))


func _wbox(i: int) -> Vector2i:
	return Vector2i(ShipInventory.WEAPON, i)


## Drag slot `a` to slot `b` with real input events (mouse: press, move, release; touch: past the 9 px threshold).
func _card_drag(ev: EquipmentView, a: int, b: int) -> void:
	var p := ev.box_rect(_wbox(a)).get_center()
	var q := ev.box_rect(_wbox(b)).get_center()
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = p
	ev._gui_input(down)
	for t in [p + Vector2(12, 0), q]:
		var m := InputEventMouseMotion.new()
		m.position = t
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		ev._gui_input(m)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = q
	ev._gui_input(up)


func _cards() -> void:
	print("Card drag & reorder")
	# group OFF: vanilla swap
	var k := _card_setup()
	var r: RunState = k[0]
	var w: Array = _wnames(r)
	check("4 weapons", w.size(), 4)
	_card_drag(k[2], 0, 3)
	check("OFF: slot 1 -> 4 swaps (vanilla)", _wnames(r), [w[3], w[1], w[2], w[0]])
	k[1].queue_free()
	group("qol_cards", true)
	var cases := [[2, 1, [0, 2, 1, 3]], [0, 3, [1, 2, 3, 0]], [3, 0, [3, 0, 1, 2]], [1, 2, [0, 2, 1, 3]]]
	for c in cases:
		k = _card_setup()
		r = k[0]
		w = _wnames(r)
		_card_drag(k[2], c[0], c[1])
		check("ON: slot %d -> %d reorders like a list" % [c[0] + 1, c[1] + 1], _wnames(r), c[2].map(func(i): return w[i]))
		k[1].queue_free()
	# Power, targets and mounts follow the weapons as with vanilla swaps.
	k = _card_setup()
	r = k[0]
	var ship := r.ship
	ship.reactor_max = 20
	ship.sys("weapons").level = 8
	for x in ship.weapons:
		if String(x.bp.name) != "LASER_HEAVY_1":
			ship.try_power_weapon(x)
	ship.weapons[1].target_room = 2
	ship.weapons[1].autofire = true
	var before := {}
	for x in ship.weapons:
		before[String(x.bp.name)] = [x.powered, x.target_room, x.autofire]
	var used := ship.weapons_power_used()
	var objs: Array = ship.weapons.duplicate()
	_card_drag(k[2], 0, 3)
	var after := {}
	for x in ship.weapons:
		after[String(x.bp.name)] = [x.powered, x.target_room, x.autofire]
	check("ON: power / target / autofire stay with each weapon", after, before)
	check("  weapon system power unchanged", ship.weapons_power_used(), used)
	check("  same weapon objects, moved", ship.weapons, [objs[1], objs[2], objs[3], objs[0]])
	check("  mount = slot", ship.weapons.map(func(x): return x.mount_index), [0, 1, 2, 3])
	k[1].queue_free()
	# Touch drag.
	k = _card_setup(true)
	r = k[0]
	w = _wnames(r)
	_card_drag(k[2], 2, 1)
	check("ON, touch: slot 3 -> 2", _wnames(r), [w[0], w[2], w[1], w[3]])
	k[1].queue_free()
	# Preview while dragging: whole card at the pointer, the others slide to their preview slots.
	Settings.set_value("qol.cards.slide", false)
	k = _card_setup()
	var ev: EquipmentView = k[2]
	var first: String = _wnames(k[0])[0]
	ev.press(ev.box_rect(_wbox(0)).get_center())
	TooltipService.debug_pointer = ev.get_global_transform() * ev.box_rect(_wbox(2)).get_center()
	for i in 3:
		await get_tree().process_frame
	var at := func(i): return ev.box_rect(_wbox(i)).position
	check("preview 1 -> 3: cards at [3, 1, 2, 4] (no slide)", [qol.card_pos(ev, _wbox(0)), qol.card_pos(ev,
		_wbox(1)), qol.card_pos(ev, _wbox(2)), qol.card_pos(ev, _wbox(3))], [at.call(2), at.call(0), at.call(1),
		at.call(3)])
	check("  whole card follows the pointer, its slot draws no item", [ev.drawn_dragged.get("card", false),
		ev.drawn_items.map(func(e): return e[0]).has(_wbox(0))], [true, false])
	check("  the landing gap glows, shifted cards do not", [qol._equipment_box_draw({"pos": Vector2.ZERO,
		"look": {}}, ev, _wbox(0), _wbox(2), true).look.img, qol._equipment_box_draw({"pos": Vector2.ZERO,
		"look": {}}, ev, _wbox(1), _wbox(2), true).look.img], ["upgradeUI/Equipment/box_weapons_off_selected.png",
		"upgradeUI/Equipment/box_weapons_on.png"])
	TooltipService.debug_pointer = ev.get_global_transform() * ev.box_rect(Vector2i(ShipInventory.CARGO, 1)).get_center()
	for i in 3:
		await get_tree().process_frame
	check("  over cargo: no preview (own slots)", [qol.card_pos(ev, _wbox(1)), qol.card_pos(ev, _wbox(0))],
		[at.call(1), at.call(0)])
	# Slide animation: part of the way on the next frame, there after a short time.
	Settings.set_value("qol.cards.slide", true)
	TooltipService.debug_pointer = ev.get_global_transform() * ev.box_rect(_wbox(3)).get_center()
	await get_tree().create_timer(0.02).timeout
	var mid: Vector2 = qol.card_pos(ev, _wbox(3))
	check("slide: on its way left", mid.x < at.call(3).x and mid.x > at.call(2).x, true)
	await get_tree().create_timer(0.6).timeout
	check("  settled in its preview slot", qol.card_pos(ev, _wbox(3)), at.call(2))
	ev.release(ev.box_rect(Vector2i(ShipInventory.CARGO, 1)).get_center())
	await get_tree().process_frame
	await get_tree().process_frame
	check("drop on cargo: vanilla move, preview cleared", [ev.inv().item_at(k[0], Vector2i(ShipInventory.CARGO,
		1)).get("name", ""), qol.card_pos(ev, _wbox(1))], [first, null])
	TooltipService.debug_pointer = null
	k[1].queue_free()
	group("qol_cards", false)
	k = _card_setup()
	ev = k[2]
	ev.press(ev.box_rect(_wbox(0)).get_center())
	await get_tree().process_frame
	await get_tree().process_frame
	check("OFF: icon only at the pointer, no card positions", [ev.drawn_dragged.get("card", false),
		qol.card_pos(ev, _wbox(1))], [false, null])
	ev.release(Vector2(5, 5))
	k[1].queue_free()
	await get_tree().process_frame


func _fleet_xs(r: RunState, v: StarMapView) -> Array:
	return qol.fleet_forecast(r, v).map(func(e): return [int(e.n), float(e.x)])


func _fleet() -> void:
	print("Fleet forecast")
	var FF: GDScript = qol.FleetForecast
	var r := RunState.new_run(7)
	var v := StarMapView.new()
	add_child(v)
	var pr := InputProfile.new(InputProfile.PC)
	pr.run = r
	v.setup(r, pr)
	r.map_open = true
	r.beacon().nebula = false
	r.fleet.center.x = -3000.0  # far left: no edge covers the map within 8 jumps
	r.fleet.pursuit_delay = 0
	check("group OFF: no forecast", qol.fleet_forecast(r, v), [])
	check("star_map_draw listened", Hooks.has_listeners(&"star_map_draw"), true)
	group("qol_fleet", true)
	var p1 := v.fleet_preview_center().x
	var want := []
	for n in range(2, 9):
		want.append([n, p1 + (n - 1) * 64.0])
	check("ON: jumps 2..8 at preview + (n - 1) x 64", _fleet_xs(r, v), want)
	# Nebula sector (bNebulaMap), nebula beacon: 51 per jump.
	var cls: String = r.tree.sectors[r.sector_id].cls
	r.tree.sectors[r.sector_id].cls = "NEBULA"
	r.beacon().nebula = true
	p1 = v.fleet_preview_center().x
	check("nebula sector: preview move 51", p1, -3000.0 + 51.0)
	want = []
	for n in range(2, 9):
		want.append([n, p1 + (n - 1) * 51.0])
	check("nebula sector: 51 per jump", _fleet_xs(r, v), want)
	r.tree.sectors[r.sector_id].cls = cls
	# Out of fuel at a nebula beacon of a normal sector: every WAIT moves 32.
	r.ship.fuel = 0
	p1 = v.fleet_preview_center().x
	check("out of fuel, nebula beacon: 32 per wait", _fleet_xs(r, v).map(func(e): return e[1] - p1),
		[32.0, 64.0, 96.0, 128.0, 160.0, 192.0, 224.0])
	r.ship.fuel = 3
	r.beacon().nebula = false
	# Pursuit delay -2 (e.g. FLEET_DISTRACTION + an event): jump 1 and 2 do not move the fleet; 3 is the first move.
	r.fleet.pursuit_delay = -2
	var xs := _fleet_xs(r, v)
	check("pursuit delay: jump 2 skipped, jump 3 = preview + 64", xs[0], [3, -3000.0 + 64.0])
	r.fleet.pursuit_delay = 0
	# Stops at the edge that covers the whole map.
	var rad := r.fleet.radius()
	var far := -1e9
	for b in r.map.beacons:
		far = maxf(far, (b.pos as Vector2).x)
	r.fleet.center.x = far - rad - 64.0 * 3.5  # the 4th jump covers the rightmost beacon
	xs = _fleet_xs(r, v)
	check("stops at the map edge: label count < 7", xs.size() < 7 and xs.size() >= 1, true)
	var last: Array = xs[xs.size() - 1]
	var covered := true
	for b in r.map.beacons:
		if (b.pos as Vector2).distance_to(Vector2(last[1], r.fleet.center.y)) >= rad:
			covered = false
	var o := v.origin()
	var wc := true
	for c in [StarMapView.WIN.position, StarMapView.WIN.end, Vector2(StarMapView.WIN.end.x, StarMapView.WIN.position.y),
			Vector2(StarMapView.WIN.position.x, StarMapView.WIN.end.y)]:
		if (c - o).distance_to(Vector2(last[1], r.fleet.center.y)) >= rad:
			wc = false
	check("  the last edge covers every beacon or the window", covered or wc, true)
	check("  every earlier edge does not", xs.size() <= 4, true)
	# Labels: inside the window, clear of beacons, labels, the ship marker, buttons and each other.
	r.fleet.center.x = -900.0
	var blocked: Array = FF.obstacles(v, r, o)
	var fixed := blocked.size()
	var placed := 0
	var clear := true
	for e in qol.fleet_forecast(r, v):
		var at: Array = FF.place_label(int(e.n), o + Vector2(float(e.x), r.fleet.center.y), rad, blocked, -1)
		if at.is_empty():
			continue
		var pr2: Rect2 = FF.plate_rect(int(e.n), at[0])
		if not StarMapView.WIN.encloses(pr2):
			clear = false
		for q in blocked:
			if (q as Rect2).intersects(pr2):
				clear = false
		blocked.append(pr2)
		placed += 1
	check("labels placed clear of beacons / labels / marker / buttons", [placed > 0, clear], [true, true])
	check("  beacons and the ship marker are obstacles", fixed >= r.map.beacons.size(), true)
	# A label on an arrow spot taken by a beacon is nudged along the curve.
	var c0 := o + Vector2(-900.0 + 64.0 * 3, r.fleet.center.y)
	var spot: Vector2 = c0 + FF.ARROWS[3]
	var at2: Array = FF.place_label(4, c0, rad, [Rect2(spot - Vector2(20, 20), Vector2(40, 40))], 3)
	check("  blocked arrow spot: nudged off it", not at2.is_empty() and (at2[0] as Vector2).distance_to(spot) > 10.0,
		true)
	# Last Stand: no fleet advance (the flagship moves instead): nothing.
	r.boss = {"active": true}
	check("last stand: no forecast", qol.fleet_forecast(r, v), [])
	r.boss = {}
	Settings.set_value("qol.fleet.edges", false)
	check("item OFF inside an ON group", qol.fleet_forecast(r, v), [])
	group("qol_fleet", false)
	check("group OFF again: nothing drawn", qol.fleet_forecast(r, v), [])
	# A real map draw with the group ON (the hook runs inside StarMapView._draw without errors).
	group("qol_fleet", true)
	Settings.set_value("qol.fleet.edges", true)
	r.fleet.center.x = -900.0
	v.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	check("map drawn with the forecast on", v.visible, true)
	group("qol_fleet", false)
	v.queue_free()


# ---------------------------------------------------------------- weapon compare

func _mb(at: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = at
	return e


func _mm(at: Vector2) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	return e


## Press at `a`, move past the drag threshold, move to `b`, release there (all on `c._gui_input`, local coords).
func _drag_on(c: Control, a: Vector2, b: Vector2) -> void:
	c._gui_input(_mb(a, true))
	c._gui_input(_mm(a + Vector2(12, 0)))
	c._gui_input(_mm(b))
	c._gui_input(_mb(b, false))


func _click_on(c: Control, a: Vector2) -> void:
	c._gui_input(_mb(a, true))
	c._gui_input(_mb(a, false))


## A run with an open store (BUY tab): weapons LASER_BURST_2, LASER_HEAVY_1, BEAM_1 (codes 0-2), drones COMBAT_1,
## DEFENSE_1 (codes 3-4), 1000 scrap; a StoreView with its compare panel. [run, StoreView, panel]
func _cmp_store(touch := false) -> Array:
	var r := RunState.new_run(5)
	for i in 10:
		if r.phase == RunState.Phase.DIALOG:
			r.choose(0)
		elif r.phase == RunState.Phase.MESSAGE:
			r.apply(RunIntent.make(RunIntent.CONTINUE))
	r.enemy = {}
	var st := RunStore.new()
	st.sections = [{"type": RunStore.WEAPONS, "boxes": [st._offer("weapon", "LASER_BURST_2"),
		st._offer("weapon", "LASER_HEAVY_1"), st._offer("weapon", "BEAM_1")]}, {"type": RunStore.DRONES, "boxes": [
		st._offer("drone", "COMBAT_1"), st._offer("drone", "DEFENSE_1"),
		{"kind": "drone", "name": "", "price": -1, "count": -1, "extra": {}}]}]
	st.resources = {"fuel": {"count": 3, "price": 3}, "missiles": {"count": 2, "price": 6},
		"drones": {"count": 2, "price": 8}}
	r.beacon().shop = st
	r.store_open = true
	r.store_tab = 0
	r.ship.scrap = 1000
	var prof := InputProfile.new(InputProfile.TOUCH if touch else InputProfile.PC)
	prof.run = r
	var sv := StoreView.new()
	sv.setup(r, prof)
	add_child(sv)
	Hooks.emit(&"hud_ready", "store", sv, r.ship)
	return [r, sv, sv.get_node_or_null("QolCompare")]


func _store_box(sv: StoreView, code: int) -> Vector2:
	for e in sv.layout():
		if int(e[1]) == code:
			return (e[0] as Rect2).get_center()
	return Vector2(-1, -1)


## A slot's centre in the host's coordinates.
func _slot_at(pn: Control, i: int) -> Vector2:
	return pn.slot_rect(i).get_center() + pn.position


func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame


func _rows_by_id(rows: Array) -> Dictionary:
	var by := {}
	for row in rows:
		by[row.id] = [row.a, row.b, row.ca, row.cb]
	return by


func _compare() -> void:
	print("Weapon compare")
	var cmp: Object = qol.compare
	# --- group OFF: no panel, a drag from the store records nothing and buys nothing.
	var k := _cmp_store()
	var r: RunState = k[0]
	var sv: StoreView = k[1]
	var pn: Control = k[2]
	check("panel added to the store", pn != null, true)
	await _frames()
	check("OFF: panel hidden", pn.visible, false)
	var scrap := r.ship.scrap
	_drag_on(sv, _store_box(sv, 0), _slot_at(pn, 0))
	check("OFF: store drag records nothing, buys nothing", [cmp.names(r), r.ship.scrap], [["", ""], scrap])
	check("OFF: nothing can be recorded", cmp.put(r, 0, "weapon", "LASER_BURST_2"), false)
	sv.queue_free()
	# --- group ON, PC store.
	group("qol_compare", true)
	k = _cmp_store()
	r = k[0]
	sv = k[1]
	pn = k[2]
	await _frames()
	var pr := Rect2(pn.position, pn.size)
	var frame := pr.grow(-WindowFrame.PAD)
	var info := StoreView._info_rect("weapon")
	check("ON: panel right of the window in the info box column, on screen", [pn.visible, pr.intersects(Rect2(
		StoreView.WPOS, StoreView.WSIZE).grow(-8)), frame.position.x, pr.position.y >= 0.0, pr.end.x <= 1280.0],
		[true, false, info.position.x, true, true])
	check("  as low as the tallest table allows above the PC subsystems block", [pn.table_loc().y + 74 +
		pn.MAX_TABLE_H, frame.end.y > info.position.y], [pn.Y_LIMIT, true])
	check("  the table's frame starts at the panel frame's bottom-left (touching)", pn.table_loc() +
		Vector2(7, 74), Vector2(frame.position.x, frame.end.y))
	var st := r.store()
	scrap = r.ship.scrap
	var nw := r.ship.weapons.size()
	_drag_on(sv, _store_box(sv, 0), _slot_at(pn, 0))
	check("store drag -> slot 1: recorded, nothing bought", [cmp.names(r), r.ship.scrap, st.offer(0, 0).count,
		r.ship.weapons.size()], [["LASER_BURST_2", ""], scrap, 1, nw])
	check("  reference: name + where it came from", cmp.slots_for(r)[0].from, {"where": "store", "code": 0})
	_drag_on(sv, _store_box(sv, 1), _slot_at(pn, 1))
	check("store drag -> slot 2", cmp.names(r), ["LASER_BURST_2", "LASER_HEAVY_1"])
	_drag_on(sv, _store_box(sv, 2), Vector2(600, 600))
	check("store drag dropped elsewhere: nothing", [cmp.names(r), r.ship.scrap, st.offer(0, 2).count],
		[["LASER_BURST_2", "LASER_HEAVY_1"], scrap, 1])
	# Dragged card drawn at the pointer while the drag lasts.
	sv._gui_input(_mb(_store_box(sv, 2), true))
	sv._gui_input(_mm(_store_box(sv, 2) + Vector2(30, 0)))
	await _frames()
	check("  the dragged store card follows the pointer", pn.drawn_drag, {"kind": "weapon", "name": "BEAM_1"})
	sv._gui_input(_mb(_store_box(sv, 2), false))
	check("  released on its own box after a drag: no purchase", [r.ship.scrap, st.offer(0, 2).count], [scrap, 1])
	# A plain click still buys (PC).
	_click_on(sv, _store_box(sv, 2))
	check("click on a store weapon still buys", [r.ship.scrap < scrap, st.offer(0, 2).count], [true, 0])
	# A small jitter (< 9 px) is still a click.
	scrap = r.ship.scrap
	sv._gui_input(_mb(_store_box(sv, 3), true))
	sv._gui_input(_mm(_store_box(sv, 3) + Vector2(4, 0)))
	sv._gui_input(_mb(_store_box(sv, 3) + Vector2(4, 0), false))
	check("click with a 4 px jitter still buys (drone)", [r.ship.scrap < scrap, st.offer(1, 0).count], [true, 0])
	# Kinds: a drone dropped on slot 2 while weapons are compared starts a new comparison.
	_drag_on(sv, _store_box(sv, 4), _slot_at(pn, 1))
	check("drone onto a weapon comparison: replaces both", cmp.names(r), ["", "DEFENSE_1"])
	check("  kind kept", cmp.slots_for(r)[1].kind, "drone")
	check("augment / crew never comparable", [cmp.put(r, 0, "augment", "SCRAP_COLLECTOR"),
		cmp.put(r, 0, "crew", "human")], [false, false])
	cmp.put(r, 0, "drone", "COMBAT_1")
	check("drone + drone kept together", cmp.names(r), ["COMBAT_1", "DEFENSE_1"])
	# Two of a kind: the table always shows (no hover needed), images on its left; the store's own info box wins.
	TooltipService.debug_pointer = Vector2(5, 5)
	await _frames()
	check("two drones, pointer elsewhere: table always shown", [cmp.comparable(r), pn.drawn_tip], [true, "table"])
	var hov := InputEventMouseMotion.new()
	hov.position = _store_box(sv, 0)
	sv._gui_input(hov)
	TooltipService.debug_pointer = hov.position
	await _frames()
	check("  a hovered store box: its info box; panel and table hidden, no input", [pn.host_info_shown(),
		pn.shown(), pn.drawn_tip, pn.mouse_filter], [true, false, "", Control.MOUSE_FILTER_IGNORE])
	sv._gui_input(_mb(_store_box(sv, 0), true))
	sv._gui_input(_mm(_slot_at(pn, 0)))
	TooltipService.debug_pointer = sv.get_global_transform() * _slot_at(pn, 0)
	await _frames()
	check("  store drag while its info box shows: the slots come back on top, the card at the pointer",
		[pn.host_info_shown(), pn.shown(), pn.drawn_drag], [true, true, {"kind": "weapon", "name": "LASER_BURST_2"}])
	sv._gui_input(_mb(_slot_at(pn, 1), false))
	check("  ... and the drop is taken (weapon replaces the drone pair)", cmp.names(r), ["", "LASER_BURST_2"])
	cmp.put(r, 0, "drone", "COMBAT_1")
	cmp.put(r, 1, "drone", "DEFENSE_1")
	hov = InputEventMouseMotion.new()
	hov.position = Vector2(5, 5)
	sv._gui_input(hov)
	TooltipService.debug_pointer = hov.position
	await _frames()
	check("  pointer off the box: the table again", [pn.host_info_shown(), pn.drawn_tip], [false, "table"])
	# Tooltip: two cards = the comparison table, one = the item info box.
	TooltipService.debug_pointer = pn.get_global_transform() * pn.slot_rect(0).get_center()
	await _frames()
	check("hover a card (two filled): comparison table", pn.drawn_tip, "table")
	cmp.clear(r, 1)
	await _frames()
	check("hover the only card: item info box", pn.drawn_tip, "info")
	TooltipService.debug_pointer = pn.get_global_transform() * pn.slot_rect(1).get_center()
	await _frames()
	check("hover the empty slot: nothing", pn.drawn_tip, "")
	TooltipService.debug_pointer = null
	# Clearing: the x, a right click, dragging the card out; dragging onto the other slot swaps.
	cmp.put(r, 1, "drone", "DEFENSE_1")
	_drag_on(pn, pn.slot_rect(0).get_center(), pn.slot_rect(1).get_center())
	check("card dragged onto the other slot: swap", cmp.names(r), ["DEFENSE_1", "COMBAT_1"])
	_click_on(pn, pn.x_rect(0).get_center())
	check("x clears the card", cmp.names(r), ["", "COMBAT_1"])
	_drag_on(pn, pn.slot_rect(1).get_center(), Vector2(-300, 0))
	check("card dragged out of the panel: cleared", cmp.names(r), ["", ""])
	cmp.put(r, 0, "weapon", "LASER_BURST_2")
	pn._gui_input(_mb(pn.slot_rect(0).get_center(), true, MOUSE_BUTTON_RIGHT))
	check("right click clears", cmp.names(r), ["", ""])
	_click_on(pn, pn.slot_rect(0).get_center())
	check("click on an empty slot: nothing", cmp.names(r), ["", ""])
	# SELL tab: the store's equipment view drags onto the store's panel; nothing is sold.
	var sell := EquipmentView.new()
	sell.setup(r, sv.profile)
	sv.embed_sell_view(sell)
	r.store_tab = 1
	await _frames(3)
	scrap = r.ship.scrap
	var ws := _wnames(r)
	_drag_on(sell, sell.box_rect(_wbox(0)).get_center(), _slot_at(pn, 1))
	check("SELL tab drag -> slot 2: recorded, nothing sold or moved", [cmp.names(r)[1], r.ship.scrap, _wnames(r)],
		[ws[0], scrap, ws])
	check("  panel above the SELL view (gets its input first)", pn.get_index() > sell.get_index(), true)
	r.store_tab = 0
	sv.queue_free()
	# --- touch store: a finger drag records, tap + tap still buys.
	k = _cmp_store(true)
	r = k[0]
	sv = k[1]
	pn = k[2]
	await _frames()
	scrap = r.ship.scrap
	_drag_on(sv, _store_box(sv, 1), _slot_at(pn, 0))
	check("touch: finger drag records the store weapon, no purchase", [cmp.names(r), r.ship.scrap,
		r.store().offer(0, 1).count], [["LASER_HEAVY_1", ""], scrap, 1])
	_click_on(sv, _store_box(sv, 1))
	check("touch: first tap selects", [r.store_selected, r.ship.scrap], [1, scrap])
	_click_on(sv, _store_box(sv, 1))
	check("touch: second tap buys", [r.ship.scrap < scrap, r.store().offer(0, 1).count], [true, 0])
	check("touch: x hit area grown for the finger", pn.x_rect(0).size.x >= 28.0, true)
	var store_run := r
	sv.queue_free()
	# --- equipment tab: drags from weapon slots and cargo record without moving anything; persistence.
	k = _card_setup()
	r = k[0]
	var ev: EquipmentView = k[2]
	Hooks.emit(&"hud_ready", "equipment", ev, r.ship)
	pn = ev.get_node_or_null("QolCompare")
	await _frames(3)
	check("equipment: panel shown", [pn != null, pn.visible], [true, true])
	check("  clear of the ACCEPT button", Rect2(pn.position, pn.size).intersects(Rect2(ShipScreen.P +
		ShipScreen.DONE_BASE, Vector2(180, 50))), false)
	check("  same place as in the store", pn.position, pn.POS)
	check("new run: empty comparison", cmp.names(r), ["", ""])
	var w := _wnames(r)
	_drag_on(ev, ev.box_rect(_wbox(1)).get_center(), _slot_at(pn, 0))
	check("equipment drag -> slot 1: recorded, weapons unchanged", [cmp.names(r), _wnames(r)], [[w[1], ""], w])
	check("  reference: the box it came from", cmp.slots_for(r)[0].from, {"where": "ship", "box": _wbox(1)})
	r.give_item("weapon", "ION_1")  # weapon slots full: into cargo
	var cb := Vector2i(-1, -1)
	for i in 4:
		if ev.inv().item_at(r, Vector2i(ShipInventory.CARGO, i)).get("name", "") == "ION_1":
			cb = Vector2i(ShipInventory.CARGO, i)
	_drag_on(ev, ev.box_rect(cb).get_center(), _slot_at(pn, 1))
	check("cargo drag -> slot 2: recorded, still in cargo", [cmp.names(r), ev.inv().item_at(r, cb).get("name", "")],
		[[w[1], "ION_1"], "ION_1"])
	ev.press(ev.box_rect(_wbox(0)).get_center())
	TooltipService.debug_pointer = ev.get_global_transform() * _slot_at(pn, 0)
	await _frames()
	ev.motion(_slot_at(pn, 0))
	await _frames()
	check("  while dragging: no tooltip; slots shown over the dragged item's info box, the card over them",
		[pn.drawn_tip, ev.drawn_info != ShipInventory.NONE, pn.shown(), pn.drawn_drag.get("name", "")],
		["", true, true, w[0]])
	ev.release(_slot_at(pn, 0))
	TooltipService.debug_pointer = null
	check("drop on a filled slot replaces it, the weapon stays", [cmp.names(r), _wnames(r)], [[w[0], "ION_1"], w])
	TooltipService.debug_pointer = ev.get_global_transform() * Vector2(5, 5)
	await _frames()
	check("equipment: two weapons, pointer elsewhere: table always shown", pn.drawn_tip, "table")
	TooltipService.debug_pointer = ev.get_global_transform() * ev.box_rect(_wbox(2)).get_center()
	await _frames()
	check("  a hovered weapon box: its info box; panel and table hidden", [ev.drawn_info, pn.shown(), pn.drawn_tip],
		[_wbox(2), false, ""])
	TooltipService.debug_pointer = ev.get_global_transform() * _slot_at(pn, 0)
	await _frames()
	check("  a hovered compare card: the table", [ev.drawn_info, pn.drawn_tip], [ShipInventory.NONE, "table"])
	cmp.clear(r, 1)
	TooltipService.debug_pointer = ev.get_global_transform() * Vector2(5, 5)
	await _frames()
	check("  one card: nothing until it is hovered", [cmp.comparable(r), pn.drawn_tip], [false, ""])
	cmp.put(r, 1, "weapon", "ION_1")
	TooltipService.debug_pointer = null
	_drag_on(ev, ev.box_rect(_wbox(2)).get_center(), ev.box_rect(_wbox(3)).get_center())
	check("other drops keep the vanilla swap", _wnames(r), [w[0], w[1], w[3], w[2]])
	# Persistence: close and reopen the ship screen, then the store of the same run.
	r.apply(ShipManagement.make(RunIntent.CLOSE_SHIP_SCREEN))
	await _frames()
	r.apply(ShipManagement.make(RunIntent.OPEN_SHIP_SCREEN, {"arg": 2}))
	await _frames()
	check("ship screen closed and reopened: slots kept", cmp.names(r), [w[0], "ION_1"])
	var prof := InputProfile.new(InputProfile.PC)
	prof.run = r
	var st2 := RunStore.new()
	st2.sections = [{"type": RunStore.WEAPONS, "boxes": [st2._offer("weapon", "BEAM_1")]}]
	st2.resources = {"fuel": {"count": 0, "price": 3}, "missiles": {"count": 0, "price": 6},
		"drones": {"count": 0, "price": 8}}
	r.beacon().shop = st2
	r.store_open = true
	r.store_tab = 0
	var sv2 := StoreView.new()
	sv2.setup(r, prof)
	add_child(sv2)
	Hooks.emit(&"hud_ready", "store", sv2, r.ship)
	await _frames()
	var pn2: Control = sv2.get_node_or_null("QolCompare")
	check("store of the same run: the same two cards", [pn2.visible, cmp.names(r)], [true, [w[0], "ION_1"]])
	TooltipService.debug_pointer = pn2.get_global_transform() * pn2.slot_rect(1).get_center()
	await _frames()
	check("  table in the store too", pn2.drawn_tip, "table")
	TooltipService.debug_pointer = null
	check("another run: its own (empty) comparison", cmp.names(store_run), ["", ""])
	check("back to this run: a new comparison (one run at a time)", cmp.names(r), ["", ""])
	cmp.put(r, 0, "weapon", "LASER_BURST_2")
	# Group off: everything reset and inert.
	group("qol_compare", false)
	await _frames()
	check("group OFF: reset, panels hidden", [cmp.names(r), pn.visible, pn2.visible], [["", ""], false, false])
	r.store_open = false
	w = _wnames(r)
	_drag_on(ev, ev.box_rect(_wbox(0)).get_center(), _slot_at(pn, 0))
	check("group OFF: equipment drop on the panel spot does nothing", [cmp.names(r), _wnames(r)], [["", ""], w])
	sv2.queue_free()
	k[1].queue_free()
	# --- comparison colours (LASER_BURST_2 = Dual Lasers vs LASER_HEAVY_1 = Heavy Laser I).
	group("qol_compare", true)
	var G := Color(FtlColors.GREEN)
	var R: Color = cmp.COL_WORSE
	var B := Color(FtlColors.BLUE)
	var W := Color.WHITE
	var by := _rows_by_id(cmp.compare_rows({"kind": "weapon", "name": "LASER_BURST_2"}, {"kind": "weapon",
		"name": "LASER_HEAVY_1"}))
	check("BURST_2 vs HEAVY_1: type equal (white)", by.type, ["Laser", "Laser", W, W])
	check("  power 1 = 1 (white)", by.power, ["1", "1", W, W])
	check("  charge 10s vs 9s: lower better", by.charge, ["10s", "9s", R, G])
	check("  shots 2 vs 1: higher better", by.shots, ["2", "1", G, R])
	check("  damage 1 vs 2", by.damage, ["1", "2", R, G])
	check("  volley 2 = 2", by.volley, ["2", "2", W, W])
	check("  fire 10% vs 30%", by.fire, ["10%", "30%", R, G])
	check("  breach 0% vs 30%", by.breach, ["0%", "30%", R, G])
	check("  price 25 vs 50: lower better", by.price, ["25", "50", G, R])
	check("  no rows for stats neither has (ion, pierce, beam length)", [by.has("ion"), by.has("pierce"),
		by.has("length")], [false, false, false])
	by = _rows_by_id(cmp.compare_rows({"kind": "weapon", "name": "LASER_BURST_2"}, {"kind": "weapon",
		"name": "BEAM_1"}))
	check("laser vs beam: type / shots / beam length blue", [by.type.slice(2), by.shots, by.length.slice(2)],
		[[B, B], ["2", "-", B, B], [B, B]])
	by = _rows_by_id(cmp.compare_rows({"kind": "drone", "name": "COMBAT_1"}, {"kind": "drone", "name": "DEFENSE_2"}))
	check("drones COMBAT_1 vs DEFENSE_2: power 2 vs 3, price 50 vs 70", [by.power, by.price],
		[["2", "3", G, R], ["50", "70", G, R]])
	check("  type and weapon blue, fire delay 1s vs 0.88s", [by.type.slice(2), by.weapon.slice(2),
		by.fire_delay.slice(2)], [[B, B], [B, B], [R, G]])
	check("colour rule: lower-better / higher-better / unordered / missing / equal", [cmp.colors(3, 5, -1),
		cmp.colors(3, 5, 1), cmp.colors("A", "B", 0), cmp.colors(null, 2, 1), cmp.colors(2.0, 2, 1)],
		[[G, R], [R, G], [B, B], [B, B], [W, W]])
	group("qol_compare", false)
	await _frames()


# ---------------------------------------------------------------- enemy weapon info

## The ship point at the centre of `w`'s hull art, as `view` draws it.
func _art_centre(view: ShipView, w: WeaponState) -> Vector2:
	var s := view.ship
	var m: Dictionary = s.mounts[w.mount_index]
	var a := w.anim
	var x := WeaponArt.art_transform(m, a, s.mount_position(w.mount_index), WeaponArt.slide_offset(m, a,
		view.weapon_slide.get(w, 1.0)))
	return x * (Vector2(a.sheet.fw, a.sheet.fh) / 2.0)


## Emits the hook like main.gd's combat tooltips and returns what TooltipService was asked: [title, text, kind].
func _ship_tip(s: ShipState, p: Vector2, view: ShipView) -> Array:
	TooltipService.begin_frame(0.0, Vector2(-100, -100))
	Hooks.emit(&"ship_tooltip", s, p, view)
	return [TooltipService.title, TooltipService.text, TooltipService.kind]

## Touch window scale (WindowScale): the store drawn ×1.4 and moved; a real drag pushed through the viewport at the
## SCALED canvas positions still drops the store card on the compare slot (drop_slot_global, store_item: local /
## global transforms only), and a tap at a scaled box selects it (touch).
func _compare_scaled() -> void:
	print("Weapon compare in a scaled store (touch window scale)")
	var cmp: Object = qol.compare
	var was := get_tree().root.size
	get_tree().root.size = Vector2i(1600, 720)
	group("qol_compare", true)
	var k := _cmp_store(true)
	var r: RunState = k[0]
	var sv: StoreView = k[1]
	var pn: Control = k[2]
	cmp.slots = [{}, {}]
	sv.scale = Vector2(1.4, 1.4)
	sv.position = Vector2(-240, -40)
	await _frames()
	var group0 := sv.touch_group()
	check("scaled store (touch): the slots stacked LEFT of the window, clear of it, on the canvas", [pn.vertical,
		pn.outer().end.x <= StoreView.WPOS.x, pn.outer().intersects(Rect2(StoreView.WPOS, StoreView.WSIZE)),
		get_viewport().get_visible_rect().encloses(sv.get_global_transform_with_canvas() * pn.outer())],
		[true, true, false, true])
	check("  slot 2 under slot 1", [pn.slot_rect(1).position.x, pn.slot_rect(1).position.y > pn.slot_rect(0).end.y],
		[pn.slot_rect(0).position.x, true])
	check("  the table stays right of the window (the PC spot), the window group is unchanged", [pn.table_loc(),
		group0], [Vector2(pn.POS.x, pn.POS.y + pn.SIZE.y - WindowFrame.PAD - 74), ShipScreen.touch_base_group()])
	var to := func(local: Vector2) -> Vector2: return sv.get_global_transform_with_canvas() * local
	var push := func(e: InputEventMouse, at: Vector2) -> void:
		e.position = at
		e.global_position = at
		get_viewport().push_input(e, true)
	var a: Vector2 = to.call(_store_box(sv, 1))
	var b: Vector2 = to.call(_slot_at(pn, 0))
	var scrap := r.ship.scrap
	push.call(_mm(a), a)
	push.call(_mb(a, true), a)
	for i in range(1, 6):
		push.call(_mm(a.lerp(b, i / 5.0)), a.lerp(b, i / 5.0))
	push.call(_mb(b, false), b)
	await _frames()
	check("scaled store: drag onto the compare slot recorded, nothing bought", [cmp.names(r)[0], r.ship.scrap],
		["LASER_HEAVY_1", scrap])
	var c: Vector2 = to.call(_store_box(sv, 3))
	push.call(_mm(c), c)
	push.call(_mb(c, true), c)
	push.call(_mb(c, false), c)
	await _frames()
	check("scaled store: a tap on a box selects it (touch)", r.store_selected, 3)
	sv.position = Vector2(-440, -260)  # no room left of the window: below it, left of CLOSE, side by side
	await _frames()
	var close_x := StoreView.WPOS.x + StoreView.CLOSE_BASE.x
	var win_bottom := StoreView.WPOS.y + StoreView.WSIZE.y
	check("scaled store: no room on the left -> below the window, left of CLOSE, side by side", [pn.vertical,
		pn.position, pn.outer().grow(-WindowFrame.PAD).end.x, pn.outer().grow(-WindowFrame.PAD).position.y],
		[false, pn.bottom_spot(), close_x - pn.BOTTOM_GAP, win_bottom + pn.BOTTOM_GAP])
	var bd: Vector2 = to.call(_slot_at(pn, 1))
	r.store_selected = -1
	cmp.slots = [{}, {}]
	var a2: Vector2 = to.call(_store_box(sv, 1))
	push.call(_mm(a2), a2)
	push.call(_mb(a2, true), a2)
	for i in range(1, 6):
		push.call(_mm(a2.lerp(bd, i / 5.0)), a2.lerp(bd, i / 5.0))
	push.call(_mb(bd, false), bd)
	await _frames()
	check("  a store card dragged onto the bottom spot's slot 2 is recorded", cmp.names(r)[1], "LASER_HEAVY_1")
	sv.position = Vector2(-440, 60)  # no room below either: the PC spot
	await _frames()
	check("  no room below either -> the PC spot", [pn.vertical, pn.position], [false, pn.POS])
	get_tree().root.size = Vector2i(1280, 1100)  # tall canvas (open Fold): below the window first
	sv.scale = Vector2(1.5, 1.5)
	sv.position = Vector2(0, 0)
	await _frames()
	check("tall canvas: below the window although the left spot fits too", [pn.left_spot() != Vector2.INF,
		pn.vertical, pn.position], [true, false, pn.bottom_spot()])
	get_tree().root.size = Vector2i(1600, 720)
	sv.scale = Vector2(1.4, 1.4)
	r.store_tab = 1  # SELL tab: below the sell box (embedded sell view)
	var sell := EquipmentView.new()
	sell.setup(r, sv.profile)
	sv.embed_sell_view(sell)
	sv.position = Vector2(-80, -130)
	await _frames()
	var sb := sell.sell_rect()
	check("scaled SELL tab: the slots stacked left, below the sell box", [pn.vertical, pn.outer().position.y >=
		sb.end.y, pn.outer().end.x <= StoreView.WPOS.x], [true, true, true])
	check("  phone canvas: the sell box stays left of the window (vanilla), full size", [sell.sell_at_bottom(),
		sb.end.x <= StoreView.WPOS.x, sb.size.y], [false, true, float(StoreSellBox.height())])
	# Open Fold: the sell box goes below the window (full size), left of CLOSE; the slots stacked left of it.
	get_tree().root.size = Vector2i(1280, 1100)
	sv.scale = Vector2(1.3, 1.3)
	sv.position = Vector2(-200, 40)
	await _frames()
	sb = sell.sell_rect()
	var win_b := StoreView.WPOS.y + StoreView.WSIZE.y
	check("tall canvas SELL tab: the sell box below the window, left of CLOSE", [sell.sell_at_bottom(),
		sb.position.y, sb.end.x, sb.size.y],
		[true, win_b + EquipmentView.BOTTOM_GAP, StoreView.WPOS.x + StoreView.CLOSE_BASE.x - EquipmentView.BOTTOM_GAP,
		float(StoreSellBox.height())])
	check("  it no longer widens the window's group to the left", sv.touch_group().position.x,
		ShipScreen.touch_base_group().position.x)
	check("  the compare slots stacked left of it (input rect touching, not over it), top aligned", [pn.vertical,
		pn.outer().end.x, pn.outer().grow(-WindowFrame.PAD).position.y, pn.outer().intersects(sb)],
		[true, sb.position.x, sb.position.y, false])
	var w0 := Vector2i(ShipInventory.WEAPON, 0)
	var sold := String(sell.inv().item_at(r, w0).get("name", ""))
	var scrap0 := r.ship.scrap
	var value := sell.inv().sell_value(r, w0)
	var c0 := sell.box_rect(w0).get_center()
	sell.press(c0)
	sell.motion(c0 + Vector2(20, 0))
	sell.motion(sb.get_center())
	sell.release(sb.get_center())
	check("  a card dropped on the bottom sell box is sold (its sell value)", [sold != "",
		String(sell.inv().item_at(r, w0).get("name", "")) != sold, r.ship.scrap - scrap0], [true, true, value])
	get_tree().root.size = Vector2i(1600, 720)
	r.store_tab = 0
	group("qol_compare", false)
	sv.queue_free()
	get_tree().root.size = was



func _enemy_weapons() -> void:
	print("Enemy weapon info")
	var ewi: Object = qol.enemy_weapons
	var e := ShipState.new("REBEL_FAT", false)
	var view := ShipView.new()
	view.setup(e)
	var ws: Array = e.weapons.filter(func(w): return w.mount_index < e.mounts.size() and not w.anim.get("sheet",
		{}).is_empty())
	check("enemy has mounted weapons with art", ws.size() > 0, true)
	if ws.is_empty():
		view.free()
		return
	var w: WeaponState = ws[0]
	var at := _art_centre(view, w)
	check("ShipView.weapon_at: the art under the point", view.weapon_at(at) == w, true)
	check("  nothing far from every mount", view.weapon_at(Vector2(-5000, -5000)), null)
	view.weapon_slide[w] = 1.0 - float(view.weapon_slide.get(w, 1.0))  # slid in / out: the art moved with it
	var moved := _art_centre(view, w)
	if moved != at:
		check("  follows the slide state", view.weapon_at(moved) == w, true)
	at = moved
	TooltipService.manual = true
	check("OFF: no tooltip on enemy weapons", _ship_tip(e, at, view)[1], "")
	group("qol_enemy_weapons", true)
	var got := _ship_tip(e, at, view)
	var bp: Dictionary = w.bp
	check("ON: tooltip titled with the weapon name", [got[0], got[2]], [String(bp.title), &"enemy_weapon"])
	check("  type line first, then the static stat groups", [String(got[1]).begins_with("Type: "),
		String(got[1]).contains(TooltipText.f("required_power", int(bp.power))),
		String(got[1]).contains(TooltipText.f("charge_time", ItemInfoBox.fmt_float(float(bp.cooldown))))],
		[true, true, true])
	check("  the same text whatever the weapon's state (charge, power)", got[1], ewi.text(bp, TooltipText.ae))
	w.powered = not w.powered
	w.charge = float(bp.cooldown) * 0.5
	check("  state changed: same tooltip", _ship_tip(e, at, view)[1], got[1])
	check("  pointer off the art: none", _ship_tip(e, at + Vector2(-5000, 0), view)[1], "")
	var ion: Dictionary = FtlData.weapon_blueprint("ION_1")
	var mb: Dictionary = FtlData.weapon_blueprint("BEAM_1")
	check("type names: ion laser = Ion, beam = Beam", [ewi.type_name(ion), ewi.type_name(mb)], ["Ion", "Beam"])
	check("  chances in % (Fire Chance)", ewi.text(FtlData.weapon_blueprint("BEAM_FIRE")).contains("%"), true)
	# The player's own hull weapons: no tooltip (enemy only).
	var me := ShipState.new("TEST_SHIP_ALL", true)
	var pv := ShipView.new()
	pv.setup(me)
	var mine: Array = me.weapons.filter(func(x): return x.mount_index < me.mounts.size() and not x.anim.get("sheet",
		{}).is_empty())
	if not mine.is_empty():
		check("player ship weapons: no tooltip", _ship_tip(me, _art_centre(pv, mine[0]), pv)[1], "")
	e.hull = 0
	check("destroyed enemy: no art, no tooltip", [view.weapon_at(at), _ship_tip(e, at, view)[1]], [null, ""])
	group("qol_enemy_weapons", false)
	TooltipService.manual = false
	TooltipService.begin_frame(0.0)
	view.free()
	pv.free()


# ---------------------------------------------------------------- out of danger insta heal

## Hurts every crew member of `s` to 10 HP; returns them.
func _hurt(s: ShipState) -> Array:
	for c in s.crew:
		if c.is_alive():
			c.hp = 10.0
	return s.crew.duplicate()


func _all_full(list: Array) -> bool:
	return list.all(func(c): return c.hp >= c.max_hp)


func _insta_heal() -> void:
	print("Out of danger insta heal")
	var ih: Object = qol.insta_heal
	var r := RunState.new_run(5)
	r.enemy = {}
	r.hazard = null
	var me := r.ship
	ih.set_run(r)
	var m := me.sys("medbay")
	m.power = maxi(m.power, 1)
	m.user_power = m.power
	var crew := _hurt(me)
	check("safe ship with a working medbay", [ih.healer_ok(me), ih.danger(me, r, [])], [true, ""])
	check("OFF: nobody healed", [ih.check(me, []), _all_full(crew)], [0, false])
	group("qol_insta_heal", true)
	check("ON: every crew member aboard healed to full at once", [ih.check(me, []) == crew.size(), _all_full(crew)],
		[true, true])
	# Through the hook, every unpaused step: crew hurt later in a safe state heal again.
	_hurt(me)
	var cb := Combat.new()
	var sp := Space.new()
	add_child(sp)
	sp.setup(me)
	cb.spaces.append(sp)
	Hooks.emit(&"sim_tick", cb, 0.016)
	check("  via sim_tick, continuously (hurt again -> healed again)", _all_full(crew), true)
	# Each danger blocks it.
	var blocked := func(why: String) -> Array:
		_hurt(me)
		var reason: String = ih.danger(me, r, [])
		return [reason, ih.check(me, []), _all_full(crew)]
	r.enemy = {"hostile": true, "done": false}
	check("hostile enemy ship: no heal", blocked.call("enemy"), ["enemy", 0, false])
	r.enemy = {"hostile": false, "done": false}
	check("  surrender accepted / non-hostile: heal", ih.danger(me, r, []), "")
	r.enemy = {"hostile": true, "done": true}
	check("  enemy destroyed / gone (done): heal", ih.danger(me, r, []), "")
	r.enemy = {}
	for e in [HazardRule.Env.SUN, HazardRule.Env.PULSAR, HazardRule.Env.ASTEROIDS, HazardRule.Env.STORM]:
		r.hazard = HazardRule.create(e, 2, 7, 0)
		check("hazard %d (sun 2 / pulsar 5 / asteroids 1 / ion storm 4): no heal" % e, blocked.call("hazard"),
			["hazard", 0, false])
	r.hazard = HazardRule.create(HazardRule.Env.PDS, 2, 7, 0)
	check("ASB aimed at us: no heal", ih.danger(me, r, []), "hazard")
	r.hazard = HazardRule.create(HazardRule.Env.PDS, 1, 7, 0)
	check("  ASB aimed only at the enemy: safe", ih.danger(me, r, []), "")
	r.hazard = HazardRule.create(HazardRule.Env.NEBULA, 2, 7, 0)
	check("  plain nebula: safe", ih.danger(me, r, []), "")
	r.hazard = null
	var room: int = me.crew[0].room
	me.ignite(room, 0)
	check("fire aboard: no heal", blocked.call("fire"), ["fire", 0, false])
	me.fires.clear()
	me.add_breach(room, 0)
	check("breach aboard: no heal", blocked.call("breach"), ["breach", 0, false])
	me.breaches.clear()
	var boarder := me.add_crew("human", false, room)
	check("intruders aboard: no heal", blocked.call("intruders"), ["intruders", 0, false])
	me.crew.erase(boarder)
	check("all clear again: healed", [ih.check(me, []) > 0, _all_full(crew)], [true, true])
	# Outside a run: a living hostile ship in the combat blocks; a destroyed / jumping one does not.
	ih.set_run(null)
	var e2 := ShipState.new("REBEL_FAT", false)
	check("no run: hostile ship present -> danger", ih.danger(me, null, [e2]), "enemy")
	e2.jumping = true
	check("  jumping away -> safe", ih.danger(me, null, [e2]), "")
	ih.set_run(r)
	# Medbay states.
	var pw: int = m.power
	m.power = 0
	m.user_power = 0
	check("medbay unpowered: no heal", [ih.healer_ok(me), ih.check(me, [])], [false, 0])
	m.power = pw
	m.user_power = pw
	m.hacked = true
	check("medbay actively hacked: no heal", ih.healer_ok(me), false)
	m.hacked = false
	m.damage = m.max_power() + 5
	m.power = 0  # fully damaged / ionized: no bar left powered
	check("medbay fully damaged: no heal", ih.healer_ok(me), false)
	m.damage = 0
	m.power = pw
	var cl := ShipState.new("TEST_SHIP_ALL_CLONE", true)
	var cbay := cl.sys("clonebay")
	cbay.power = maxi(cbay.power, 1)
	check("a clonebay does not count", [cl.sys("medbay") == null, ih.healer_ok(cl)], [true, false])
	# Who is healed: crew aboard only; not the dead, not crew drones, not own crew on another ship.
	var dead: CrewMember = me.crew[0]
	dead.hp = 0.0
	var drone := me.add_crew("battle", true, room)
	drone.drone_kind = "BATTLE"
	drone.hp = 5.0
	var away := e2.add_crew("human", true)
	away.hp = 10.0
	_hurt(me)
	dead.hp = 0.0
	drone.hp = 5.0
	ih.check(me, [])
	check("dead crew stay dead, crew drones are not healed, boarders away wait", [dead.hp, drone.hp, away.hp],
		[0.0, 5.0, 10.0])
	group("qol_insta_heal", false)
	ih.set_run(null)
	sp.queue_free()
	cb.free()


# ---------------------------------------------------------------- Better info: crew race quirks

func _crew_quirks() -> void:
	print("Better info: crew race quirks")
	var cq: Object = qol.crew_quirks
	check("rock: tough, slow, fire immune, faster fire fighting", Array(cq.quirks("rock")),
		["Tough: 150 max health (+50%)", "Moves 50% slower", "Puts out fires 67% faster", "Immune to fire"])
	check("engi: repairs faster, weaker in fights", Array(cq.quirks("engi")),
		["Repairs 100% faster", "Deals 50% less damage in fights"])
	check("mantis: faster, slower repair, stronger in fights", Array(cq.quirks("mantis")),
		["Moves 20% faster", "Repairs 50% slower", "Deals 50% more damage in fights"])
	check("crystal: health, speed, fire fighting, suffocation, lockdown", Array(cq.quirks("crystal")),
		["Tough: 125 max health (+25%)", "Moves 20% slower", "Puts out fires 17% slower", "Suffocates 50% slower",
		"Lockdown: seals its room (50 s recharge)"])
	check("zoltan: fragile, powers its room, death blast", Array(cq.quirks("energy")),
		["Fragile: 70 max health (-30%)", "Adds 1 power to the system of its room",
		"Explodes on death: 15 damage to enemies in its room"])
	check("lanius: slower, no oxygen, drains oxygen", Array(cq.quirks("anaerobic")),
		["Moves 15% slower", "Needs no oxygen", "Drains the oxygen of its room"])
	check("slug: telepathy, mind control immune", Array(cq.quirks("slug")),
		["Telepathic: sees crew in nearby rooms and enemy life signs", "Immune to mind control"])
	check("human: lower skill caps (314 / 352 points)", Array(cq.quirks("human")),
		["Learns skills faster (11% less experience)"])
	check("crew drones: nothing", [cq.quirks("battle").size(), cq.quirks("repair").size(),
		cq.quirks("boarder_ion").size()], [0, 0, 0])
	var s := ShipState.new("TEST_SHIP_ALL", true)
	var rock := s.add_crew("rock", true, 0)
	var engi := s.add_crew("engi", false, 0)
	var rock2 := s.add_crew("rock", true, 0)
	var dr := s.add_crew("battle", true, 0)
	dr.make_drone("battle")
	var tip := func(kind: StringName, crew: Variant) -> String:
		return String(Hooks.filter(&"tooltip", "BASE", null, kind, {"crew": crew}))
	check("OFF: crew tooltips unchanged", [tip.call(&"crew_box", rock), tip.call(&"crew_room", [rock])],
		["BASE", "BASE"])
	group("qol_info", true)
	var rock_lines := "\n".join(cq.quirks("rock"))
	check("ON: crew list box gets the quirks after a blank line", tip.call(&"crew_box", rock),
		"BASE\n\n" + rock_lines)
	check("  crew on a ship (crew_room) too, enemy crew included", tip.call(&"crew_room", [engi]),
		"BASE\n\n" + "\n".join(cq.quirks("engi")))
	check("  same race twice on a tile: one block, no title", tip.call(&"crew_room", [rock, rock2]),
		"BASE\n\n" + rock_lines)
	check("  several races: one titled block each", tip.call(&"crew_room", [rock, engi]),
		"BASE\n\nRockman:\n" + rock_lines + "\n\nEngi:\n" + "\n".join(cq.quirks("engi")))
	check("  crew drone: unchanged", tip.call(&"crew_room", [dr]), "BASE")
	check("  other tooltips (crew skill, weapons): unchanged", [tip.call(&"crew_skill", rock),
		String(Hooks.filter(&"tooltip", "W", null, &"weapon", {}))], ["BASE", "W"])
	# The real crew box text through TooltipService (instant request -> resolve runs the filter).
	TooltipService.manual = true
	TooltipService.begin_frame(0.0, Vector2(100, 100))
	TooltipService.request(TooltipText.crew_box(rock, 0), {"instant": true, "kind": &"crew_box",
		"ctx": {"crew": rock, "index": 0}})
	var shown: Dictionary = TooltipService.resolve()
	var txt := String(shown.get("text", ""))
	check("  TooltipService: health line, then the quirks", [txt.begins_with(TooltipText.crew_box_vanilla(rock, 0)),
		txt.ends_with(rock_lines)], [true, true])
	Settings.set_value(cq.QUIRKS_ON, false)
	check("item off: unchanged", tip.call(&"crew_box", rock), "BASE")
	Settings.set_value(cq.QUIRKS_ON, true)
	group("qol_info", false)
	TooltipService.manual = false
	TooltipService.begin_frame(0.0)


# ---------------------------------------------------------------- instant cloning

## Kills `c` (death animation over) and moves it into its ship's clone queue.
func _kill_into_queue(s: ShipState, c: CrewMember) -> void:
	c.hp = 0.0
	c.dead_time = ClonebayRule.PICKUP_DELAY
	ClonebayRule.collect_dead(s, [s])


func _own_alive(s: ShipState) -> Array:
	return s.crew.filter(func(x): return x.is_alive() and x.player_owned)


func _insta_clone() -> void:
	print("Instant cloning")
	var ic: Object = qol.insta_clone
	var s := ShipState.new("TEST_SHIP_ALL_CLONE", true)
	var r := RunState.new()
	r.ship = s
	r.enemy = {}
	r.hazard = null
	qol.insta_heal.set_run(r)
	var cb := s.sys("clonebay")
	cb.power = maxi(cb.power, 1)
	cb.user_power = cb.power
	var c: CrewMember = _own_alive(s)[0]
	c.skills["pilot"] = 20
	_kill_into_queue(s, c)
	check("dead crew waits in the clone queue, clonebay works", [s.clone_queue.has(c), ic.cloner_ok(s)], [true, true])
	check("OFF: no hurry, the vanilla timer runs", [ic.check(s, []), ClonebayRule.tick(s, 0.5), cb.timer],
		[false, null, 0.5])
	group("qol_insta_clone", true)
	check("ON: the clone timer is completed", [ic.check(s, []), cb.timer >= cb.timer_goal], [true, true])
	check("  the next clonebay step clones it", ClonebayRule.tick(s, 0.0) == c, true)
	check("  vanilla clone: alive, full health, aboard, in the clonebay room, skill loss", [c.is_alive(),
		c.hp == c.max_hp, s.crew.has(c), c.room == cb.room, int(c.skills.pilot) < 20], [true, true, true, true, true])
	check("  queue empty: nothing to do", ic.check(s, []), false)
	# Through the hook: two dead crew -> both back after a few steps (one per step, as the engine clones).
	var two: Array = _own_alive(s).slice(0, 2)
	for x in two:
		_kill_into_queue(s, x)
	var cmb := Combat.new()
	var sp := Space.new()
	add_child(sp)
	sp.setup(s)
	cmb.spaces.append(sp)
	for i in 3:
		Hooks.emit(&"sim_tick", cmb, 0.016)
		ClonebayRule.tick(s, 0.016)
	check("  via sim_tick: a queue of two cloned within a few steps", [s.clone_queue.size(),
		two.all(func(x): return x.is_alive() and s.crew.has(x))], [0, true])
	# Each danger, and a clonebay that cannot clone, keeps the normal clone time.
	var blocked := func() -> Array:
		cb.timer = 0.0
		return [ic.check(s, []), cb.timer]
	var d: CrewMember = _own_alive(s)[0]
	var room: int = d.room
	_kill_into_queue(s, d)
	r.enemy = {"hostile": true, "done": false}
	check("hostile enemy ship: normal clone time", blocked.call(), [false, 0.0])
	r.enemy = {}
	r.hazard = HazardRule.create(HazardRule.Env.SUN, 2, 7, 0)
	check("dangerous environment: normal clone time", blocked.call(), [false, 0.0])
	r.hazard = null
	s.ignite(room, 0)
	check("fire aboard: normal clone time", blocked.call(), [false, 0.0])
	s.fires.clear()
	s.add_breach(room, 0)
	check("breach aboard: normal clone time", blocked.call(), [false, 0.0])
	s.breaches.clear()
	var boarder := s.add_crew("human", false, room)
	check("intruders aboard: normal clone time", blocked.call(), [false, 0.0])
	s.crew.erase(boarder)
	var pw: int = cb.power
	cb.power = 0
	cb.user_power = 0
	check("clonebay unpowered: normal rules", [ic.cloner_ok(s), blocked.call()], [false, [false, 0.0]])
	cb.power = pw
	cb.user_power = pw
	cb.hacked = true
	check("clonebay actively hacked: normal rules", [ic.cloner_ok(s), blocked.call()], [false, [false, 0.0]])
	cb.hacked = false
	var nob := ShipState.new("TEST_SHIP_ALL", true)
	check("no clonebay: nothing", [ic.cloner_ok(nob), ic.check(nob, [])], [false, false])
	check("all clear again: hurried and cloned", [ic.check(s, []), ClonebayRule.tick(s, 0.0) == d, d.is_alive()],
		[true, true, true])
	group("qol_insta_clone", false)
	qol.insta_heal.set_run(null)
	sp.queue_free()
	cmb.free()


# ---------------------------------------------------------------- Beam drag

func _mouse(m: Node, p: Vector2, pressed: Variant = null, button := MOUSE_BUTTON_LEFT) -> void:
	var e: InputEventMouse
	if pressed == null:
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		var b := InputEventMouseButton.new()
		b.button_index = button
		b.pressed = pressed
		e = b
	e.position = m._view_point(p)
	e.global_position = e.position
	get_viewport().push_input(e, true)


## Screen point of world point `w` of the enemy.
func _scr(m: Node, w: Vector2) -> Vector2:
	return m.world_to_screen(m.enemy_space.ship, w)


func _beam_drag() -> void:
	print("Beam drag")
	var bd: Object = qol.beam_drag
	var main: Node = load("res://main.tscn").instantiate()
	main.get_script()._set_weapon_preset("Beams")
	add_child(main)
	for i in 4:
		await get_tree().process_frame
	main.combat.paused = true
	var me: ShipState = main.player_space.ship
	var e: ShipState = main.enemy_space.ship
	var wc: WeaponControl = main.weapon_control
	me.reactor_max = 30
	for i in 2:
		me.try_power_weapon(me.weapons[i])
	check("two beams powered", [me.weapons[0].is_beam(), me.weapons[0].powered, me.weapons[1].powered],
		[true, true, true])
	# Weapon 1 aimed from the first room's centre toward the ship's middle (the --aim path).
	var rooms: Array = e.layout.rooms.map(func(r): return r.id)
	var r0: int = rooms[0]
	var c := e.room_rect(r0).get_center()
	var length := float(me.weapons[0].bp.get("length", 0))
	var dir := (e.rooms_bounds().get_center() - c).normalized()
	wc.select(0)
	wc.aim_beam(e, c, c + dir * length)
	var w: WeaponState = me.weapons[0]
	var span := w.target_point2 - w.target_point
	var mid := _scr(main, (w.target_point + w.target_point2) / 2.0)
	# The room farthest from the first: the drag moves the start point exactly to its centre.
	var r2: int = rooms[0]
	for r in rooms:
		if e.room_rect(r).get_center().distance_to(c) > e.room_rect(r2).get_center().distance_to(c):
			r2 = r
	var delta := e.room_rect(r2).get_center() - c
	var to := mid + (_scr(main, c + delta) - _scr(main, c))
	# Group OFF: a drag on the line changes nothing (no drag, no aiming).
	_mouse(main, mid, true)
	check("OFF: no drag started", bd.dragging(), false)
	_mouse(main, mid.lerp(to, 0.5))
	_mouse(main, to)
	_mouse(main, to, false)
	await get_tree().process_frame
	check("OFF: the line stays", [w.target_point, w.target_point2], [c, c + dir * length])
	group("qol_beam_drag", true)
	TooltipService.touch = false
	check("ON: the line picked at its middle", bd.line_at(main, mid), 0)
	var away := _scr(main, e.room_rect(r2).get_center()) + Vector2(0, 30)
	check("ON: nothing picked away from the line", bd.line_at(main, away), -1)
	# Press on the line, move: dragging, preview rooms, weapon box highlighted.
	_mouse(main, mid, true)
	check("press on the line: dragging weapon 1", [bd.dragging(), bd.slot], [true, 0])
	_mouse(main, mid.lerp(to, 0.5))
	_mouse(main, to)
	await get_tree().process_frame
	var l: Array = bd.line()
	check("  the whole line moves (same length and angle)", (l[1] - l[0]).is_equal_approx(span), true)
	check("  start point moved to the other room", l[0].distance_to(c + delta) < 0.5, true)
	check("  preview = the moved line", main.enemy_space.beam_preview, l)
	var want_rooms: Array = Array(Space.beam_rooms(e, l[0], l[1]))
	check("  rooms highlighted like beam aiming", [main.enemy_space.highlighted_rooms(), want_rooms.is_empty()],
		[want_rooms, false])
	check("  the weapon's own mark hidden while dragging",
		main.enemy_space.aim_marks.any(func(mk): return mk.get("slot", -1) == 0), false)
	check("  weapon box 1 highlighted as armed, box 2 not",
		[main.weapon_panel.boxes[0].selected, main.weapon_panel.boxes[1].selected], [true, false])
	check("  target unchanged until the release", w.target_point, c)
	_mouse(main, to, false)
	await get_tree().process_frame
	check("release: the beam re-aimed at the moved line", [w.target_point.distance_to(c + delta) < 0.5,
		(w.target_point2 - w.target_point).is_equal_approx(span), w.target_room, w.target_ship == e],
		[true, true, r2, true])
	check("  nothing armed, drag over, preview gone", [wc.armed, bd.dragging(), main.enemy_space.beam_preview],
		[-1, false, []])
	check("  box highlight back to normal", main.weapon_panel.boxes[0].selected, false)
	# Free drag off the ship: the line follows, no rooms previewed; released there = cancelled, target unchanged.
	var before := [w.target_point, w.target_point2, w.target_room]
	mid = _scr(main, (w.target_point + w.target_point2) / 2.0)
	var offp := mid + Vector2(1500, 900)
	_mouse(main, mid, true)
	_mouse(main, offp)
	await get_tree().process_frame
	var want_off: Vector2 = main.screen_to_world(e, offp) - main.screen_to_world(e, mid)
	check("off the ship: the line follows freely (no clamp)", bd.line()[0].distance_to(w.target_point + want_off) < 0.5,
		true)
	check("  start point outside every room, nothing previewed", [e.room_at(bd.line()[0]), bd.line_valid(),
		main.enemy_space.highlighted_rooms()], [-1, false, []])
	_mouse(main, offp, false)
	await get_tree().process_frame
	check("  released off the ship: cancelled, the beam where it was", [[w.target_point, w.target_point2,
		w.target_room], bd.dragging(), wc.armed], [before, false, -1])
	# Back onto the ship from off it: a valid release is applied.
	_mouse(main, mid, true)
	_mouse(main, offp)
	var back := mid + (_scr(main, c) - _scr(main, w.target_point))
	_mouse(main, back)
	_mouse(main, back, false)
	await get_tree().process_frame
	check("  dragged off and back to a room: applied", [w.target_point.distance_to(c) < 0.5, w.target_room,
		(w.target_point2 - w.target_point).is_equal_approx(span)], [true, r0, true])
	# A tap (no move) on the line: no re-aim (the press is replayed for crew / clicks).
	var p0 := w.target_point
	mid = _scr(main, (w.target_point + w.target_point2) / 2.0)
	_mouse(main, mid, true)
	_mouse(main, mid, false)
	await get_tree().process_frame
	check("tap on the line: nothing moves, no drag left", [w.target_point, bd.dragging()], [p0, false])
	# Right click cancels.
	_mouse(main, mid, true)
	_mouse(main, mid + Vector2(30, 0))
	_mouse(main, mid + Vector2(30, 0), true, MOUSE_BUTTON_RIGHT)
	check("right click mid-drag cancels (line unchanged)", [bd.dragging(), w.target_point], [false, p0])
	_mouse(main, mid + Vector2(30, 0), false)
	# Two overlapping lines (4 px apart, from the first room's centre): the nearest wins.
	wc.select(0)
	wc.aim_beam(e, c, c + dir * length)
	p0 = c
	var off := Vector2(0, 4)
	wc.select(1)
	wc.aim_beam(e, c + off, c + off + dir * float(me.weapons[1].bp.get("length", 0)))
	var w2: WeaponState = me.weapons[1]
	var on1 := c + dir * 6.0  # on both lines' common part, inside the first room
	var m1 := _scr(main, on1)
	var m2 := _scr(main, on1 + off)
	check("overlapping lines: the nearest is picked", [bd.line_at(main, m1.lerp(m2, 0.2)),
		bd.line_at(main, m1.lerp(m2, 0.8))], [0, 1])
	# Touch: a generous tolerance.
	var nrm := (_scr(main, w.target_point2) - _scr(main, w.target_point)).orthogonal().normalized()
	var side := nrm * (22.0 if (m1 + nrm).distance_to(m2) > m1.distance_to(m2) else -22.0)
	check("PC: 22 px off the line is not on it", bd.line_at(main, m1 + side), -1)
	TooltipService.touch = true
	check("touch: 22 px off the line still picks it", bd.line_at(main, m1 + side), 0)
	TooltipService.touch = false
	# Another weapon armed: no drag, the press is normal aiming (beam first point).
	wc.select(1)
	check("armed weapon: no line picked", bd.line_at(main, m1), -1)
	_mouse(main, m1, true)
	check("  the press aims the armed beam normally", [bd.dragging(), wc.beam_ship == e], [false, true])
	_mouse(main, m1, false)
	wc.disarm()
	check("  the line under it untouched", w.target_point, p0)
	# Group turned off mid-drag: cancelled.
	_mouse(main, m1, true)
	check("drag started again", bd.dragging(), true)
	group("qol_beam_drag", false)
	check("group OFF mid-drag: cancelled", bd.dragging(), false)
	_mouse(main, m1, false)
	# Direction cue: the line art fades along the line (full at the start, 35 % at the end), whenever the group is on.
	var full := Color.WHITE
	var faint := Color(1, 1, 1, 0.35)
	check("cue: group OFF = vanilla line", [bd.cue_colors(false), Hooks.filter(&"beam_line_draw", false, null, null, 10,
		false, false)], [[], false])
	group("qol_beam_drag", true)
	check("cue: group ON = fade (no option), faint end 35 %", [Settings.items.has("qol.beam_drag.cue"),
		Settings.groups["qol_beam_drag"].items, bd.CUE_FAINT], [false, ["qol.beam_drag.drag"], 0.35])
	check("  start full -> end faint", bd.cue_colors(false), [full, faint])
	check("  reversed line (aimed marks are drawn from their end): same ends", bd.cue_colors(true), [faint, full])
	Settings.set_value("qol.beam_drag.drag", false)
	check("  drag item off, group on: still drawn", bd.cue_colors(false), [full, faint])
	Settings.set_value("qol.beam_drag.drag", true)
	# Drawn through the engine: an aimed mark (reversed) and the dragged line (forward) both get the cue.
	bd.last_cue = []
	main.enemy_space.overlay.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	check("  aimed lines drawn with the cue (reversed mark: end first)", bd.last_cue, [faint, full])
	var lm := _scr(main, c + dir * 6.0)
	_mouse(main, lm, true)
	_mouse(main, lm + Vector2(8, 8))
	bd.last_cue = []
	await get_tree().process_frame
	await get_tree().process_frame
	check("  dragged line drawn with the cue (preview: start first)", [bd.dragging(), bd.last_cue], [true, [full, faint]])
	_mouse(main, lm + Vector2(8, 8), false)
	group("qol_beam_drag", false)
	bd.last_cue = []
	main.enemy_space.overlay.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	check("  group OFF: lines drawn vanilla", bd.last_cue, [])
	main.get_script()._set_weapon_preset("Blueprint")
	main.queue_free()
	await get_tree().process_frame
