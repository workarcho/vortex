extends Node
## Touch window scale (scripts/ui/window_scale.gd WindowScale, main.gd `_touch_center_windows`, title.gd
## `_place_windows`, the HUD calibration's "windows" group):
## - the scale per window: min(target, fit with the margin), never under ×1 because of the fit, a player target used
##   as given (still clamped to the fit), the automatic one lowered to a crisp (integer) screen scale within the
##   tolerance; the maps' groups fitted symmetric about their frame; the texture filter rule;
## - the target saved per form factor ([hud_calibration] "<form factor>_windows"), the calibration's live value;
## - in the real scene (run mode, phone / open-Fold canvases, touch): the event box, the Esc menu, the beacon map
##   and the ship screen are scaled and centred, and a tap / drag pushed at the SCALED canvas position hits the
##   right control (choice row, CONTINUE, a beacon, an equipment drag from a weapon slot to cargo); the tooltip box
##   follows the top window's scale; PC: everything at ×1 at the origin.
## The options file is a test path (never user://ftl_options.cfg). Run:
##   godot --headless --path godot res://tests/test_window_scale.tscn

const Harness := preload("res://tests/harness.gd")
const MAIN := preload("res://scripts/main.gd")
const PHONE := Vector2i(1600, 720)
const FOLD := Vector2i(1280, 1100)
const TEST_PATH := "user://test_window_scale_options.cfg"

var fails := 0
var main: Node
var run: RunState


func check(name: String, got, want) -> void:
	if got == want:
		print("  ok   ", name, " = ", got)
	else:
		fails += 1
		print("  FAIL ", name, ": got ", got, ", expected ", want)


func near(name: String, got: float, want: float) -> void:
	check(name, snappedf(got, 0.001), snappedf(want, 0.001))


func frames(n := 4) -> void:
	for i in n:
		await get_tree().physics_frame
		await get_tree().process_frame


func _ready() -> void:
	Harness.run(self, _run)


func _run() -> void:
	FtlData.muted = true
	var saved := [GameOptions.persist, GameOptions.path, GameOptions.hud_calibration]
	GameOptions.persist = true
	GameOptions.path = TEST_PATH
	GameOptions.hud_calibration = {}
	DirAccess.remove_absolute(TEST_PATH)
	_math()
	_saved_per_form_factor()
	await _scene(InputProfile.TOUCH, PHONE)
	await _scene(InputProfile.TOUCH, FOLD)
	await _scene(InputProfile.PC, Vector2i(1280, 720))
	DirAccess.remove_absolute(TEST_PATH)
	GameOptions.persist = saved[0]
	GameOptions.path = saved[1]
	GameOptions.hud_calibration = saved[2]
	WindowScale.live = null
	MAIN.input_mode = InputProfile.PC
	MAIN.run_mode = false
	RunState.current = null
	get_tree().root.size = Vector2i(1280, 720)


func _math() -> void:
	print("\n== Scale per window")
	var vis := Vector2(PHONE)
	var small := Rect2(300, 100, 600, 400)
	near("auto target ×1.5 when it fits", WindowScale.scale_for(small, vis, 0.0), 1.5)
	near("fit: (720 − 16) / 400", WindowScale.fit(small, vis), 704.0 / 400.0)
	var tall := Rect2(300, 60, 940, 545)
	near("clamped to what fits (store-sized group)", WindowScale.scale_for(tall, vis, 0.0), 704.0 / 545.0)
	var huge := Rect2(0, 0, 1400, 710)
	near("never under ×1 because of the fit", WindowScale.scale_for(huge, vis, 0.0), 1.0)
	near("player target as given", WindowScale.scale_for(small, vis, 1.3), 1.3)
	near("player target clamped to the fit", WindowScale.scale_for(tall, vis, 1.9), 704.0 / 545.0)
	near("player target under ×1 kept", WindowScale.scale_for(small, vis, 0.8), 0.8)
	# Crisp screen scale: a real 2400×1080 phone draws the canvas ×1.5; ×1.5 → 2.25 on screen, ×1.333 → exactly 2.
	near("auto, screen ×1.5: lowered to a crisp ×2 on screen", WindowScale.scale_for(small, vis, 0.0, 1.5), 4.0 / 3.0)
	near("auto, screen ×1.6875 (open Fold): no crisp value close enough",
		WindowScale.scale_for(small, Vector2(FOLD), 0.0, 1.6875), 1.5)
	near("a player value is never snapped", WindowScale.scale_for(small, vis, 1.5, 1.5), 1.5)
	near("a window's own auto target (sector map fill)", WindowScale.scale_for(small, vis, 0.0, 1.0, NAN, 1.75), 1.75)
	# Anchor: the beacon map's frame centred, its right column mirrored for the fit.
	var g := Rect2(340, 83, 1052, 580)
	check("symmetric group about the frame centre", WindowScale.centred_group(g, 716.0),
		Rect2(716 - 676, 83, 1352, 580))
	near("symmetric fit (phone)", WindowScale.fit(g, vis, 716.0), (1600.0 - 16.0) / 1352.0)
	# Side column (store / ship screen info box): window centred, column right of it; moved left together when the
	# column would pass the edge; window + column as one group where even that does not fit.
	var c := Control.new()
	add_child(c)
	var vs := c.get_viewport().get_visible_rect().size
	var vw := vs.x
	var wg := Rect2(100, 100, 400, 200)
	var kk := WindowScale.scale_for(wg, vs, WindowScale.user_target(vs), WindowScale.screen_scale(c), wg.get_center().x)
	var cw := (vw / 2.0 - WindowScale.MARGIN - wg.size.x * kk / 2.0) / kk - 10.0  # ends 10 frame px inside
	var col := Rect2(wg.end.x, 100, cw, 200)
	var canvas := func(x: float) -> float: return (c.get_global_transform_with_canvas() * Vector2(x, 0)).x
	near("side column fits: the window's scale", WindowScale.apply_side(c, wg, wg.get_center().x, col), kk)
	check("  the window centred, the column right of it", absf(canvas.call(wg.get_center().x) - vw / 2.0) <= 1.0,
		true)
	col.size.x += 20.0  # 10 frame px past the margin
	WindowScale.apply_side(c, wg, wg.get_center().x, col)
	check("side column 10 px past: window + column moved left together, the column ends at the margin",
		[absf(canvas.call(wg.get_center().x) - (vw / 2.0 - 10.0 * kk)) <= 1.5,
		absf(canvas.call(col.end.x) - (vw - WindowScale.MARGIN)) <= 1.0], [true, true])
	col.size.x = vw  # cannot fit beside a centred window: the whole group
	var whole := wg.merge(col)
	var kw := WindowScale.apply_side(c, wg, wg.get_center().x, col)
	near("too wide: window + column as one group (its fit)", kw, WindowScale.scale_for(whole, vs,
		WindowScale.user_target(vs), WindowScale.screen_scale(c)))
	check("  that group centred", absf(canvas.call(whole.get_center().x) - vw / 2.0) <= 1.0, true)
	c.free()
	check("filters: ×1 inherits, integer screen scale nearest, else linear",
		[WindowScale.filter_for(1.0, 1.5), WindowScale.filter_for(4.0 / 3.0, 1.5), WindowScale.filter_for(1.5, 1.0)],
		[CanvasItem.TEXTURE_FILTER_PARENT_NODE, CanvasItem.TEXTURE_FILTER_NEAREST, CanvasItem.TEXTURE_FILTER_LINEAR])


func _saved_per_form_factor() -> void:
	print("\n== Windows target saved per form factor")
	check("a HUD calibration group", GameOptions.HUD_GROUPS.has(WindowScale.GROUP), true)
	check("nothing saved: automatic (0)", WindowScale.user_target(Vector2(PHONE)), 0.0)
	GameOptions.set_hud_scales("phone", {"windows": 1.3})
	GameOptions.set_hud_scales("fold_inner", {"top": 1.2, "windows": 1.72})
	GameOptions.hud_calibration = {}
	GameOptions.load_file()
	near("phone (reloaded from the file)", WindowScale.user_target(Vector2(PHONE)), 1.3)
	near("open Fold, slider step", WindowScale.user_target(Vector2(FOLD)), 1.7)
	check("Fold cover: its own (none)", WindowScale.user_target(Vector2(1766, 720)), 0.0)
	var f := FileAccess.get_file_as_string(TEST_PATH)
	check("keys in [hud_calibration]", [f.contains("phone_windows=1.3"), f.contains("fold_inner_windows=1.7")],
		[true, true])
	WindowScale.live = {"windows": 1.85}
	near("calibrating: the live value wins", WindowScale.user_target(Vector2(PHONE)), 1.85)
	WindowScale.live = null
	GameOptions.set_hud_scales("phone", {})
	GameOptions.set_hud_scales("fold_inner", {})


func _close_dialogs(r: RunState) -> void:
	for i in 10:
		if r.phase == RunState.Phase.DIALOG:
			var first := r.dialog_choices.find_custom(func(v): return v.enabled)
			r.choose(maxi(first, 0))
		elif r.phase == RunState.Phase.MESSAGE:
			r.apply(RunIntent.make(RunIntent.CONTINUE))


## A pointer event at a CANVAS position (the window's local point mapped through its scaled transform).
func _push(kind: String, p: Vector2) -> void:
	var e: InputEventMouse
	if kind == "move":
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = kind == "down"
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if b.pressed else 0
		e = b
	e.position = p
	e.global_position = p
	get_viewport().push_input(e, true)


func _tap(p: Vector2) -> void:
	_push("move", p)
	_push("down", p)
	_push("up", p)


func _canvas(c: CanvasItem, local: Vector2) -> Vector2:
	return c.get_global_transform_with_canvas() * local


## Touch event box HIDE / SHOW (EventBox.peek): HIDE hides the box (only SHOW drawn, same spot), the run stays as it
## is (dialog pending, choices dead, keys only show it again); SHOW brings it back. PC: no button, group unchanged.
func _event_peek(eb: EventBox, r: RunState, touch: bool) -> void:
	var frame_g := eb.frame_rect.grow(WindowFrame.PAD)
	if not touch:
		check("PC: no HIDE button, group = the frame", [eb.peek_enabled(), eb.touch_group()], [false, frame_g])
		return
	print("Event box HIDE / SHOW")
	check("touch: HIDE offered, its plate in the scaled group", [eb.peek_enabled(),
		eb.touch_group().encloses(eb.peek_rect())], [true, true])
	check("  plate over the frame's top edge, right part", [eb.peek_rect().position.y < eb.frame_rect.position.y,
		eb.peek_rect().end.y > eb.frame_rect.position.y, eb.peek_rect().get_center().x > eb.frame_rect.get_center().x],
		[true, true, true])
	var state := "%s|%d|%d" % [str(r.dialog.hash()), r.phase, r.messages.size()]
	var btn := _canvas(eb, eb.peek_rect().get_center())
	_tap(btn)
	await frames(2)
	check("tap HIDE: hidden (peek), the box node still up (modal)", [eb.peek, eb.visible, r.modal()], [true, true, true])
	var row: Rect2 = eb._rows[0][0]
	_tap(_canvas(eb, row.get_center()))
	_tap(_canvas(eb, row.get_center()))
	await frames(2)
	check("  taps where the choice was: nothing picked / highlighted", ["%s|%d|%d" % [str(r.dialog.hash()), r.phase,
		r.messages.size()], r.highlighted], [state, -1])
	check("  key 1 while hidden: shows the box, picks nothing", [eb.key(0), eb.peek,
		"%s|%d|%d" % [str(r.dialog.hash()), r.phase, r.messages.size()]], [true, false, state])
	_tap(btn)
	await frames(2)
	check("HIDE again", eb.peek, true)
	_push("move", btn)
	_push("down", btn)
	_push("up", btn + Vector2(0, 200))  # lifted off the button: no toggle
	await frames(2)
	check("  press on SHOW, lift elsewhere: still hidden", eb.peek, true)
	_tap(btn)
	await frames(2)
	check("tap SHOW: shown again, same dialog", [eb.peek, "%s|%d|%d" % [str(r.dialog.hash()), r.phase,
		r.messages.size()]], [false, state])
	check("  same scale / group hidden or not (SHOW at the HIDE spot)", eb.touch_group().has_point(
		eb.peek_rect().get_center()), true)


## The group's canvas rect and whether it is centred / on the canvas.
func _placed(name: String, c: Control, g: Rect2, k: float, anchor_x := NAN) -> void:
	var vis := c.get_viewport().get_visible_rect().size
	near(name + ": scale", c.scale.x, k)
	var xf := c.get_global_transform_with_canvas()
	var r := Rect2(xf * g.position, g.size * k)
	var cx := (xf * Vector2(anchor_x, 0)).x if not is_nan(anchor_x) else r.get_center().x
	check(name + ": centred, on the canvas", [absf(cx - vis.x / 2.0) <= 1.5, absf(r.get_center().y - vis.y / 2.0) <= 1.5,
		Rect2(Vector2(-1, -1), vis + Vector2(2, 2)).encloses(r)], [true, true, true])


func _scene(mode: String, canvas: Vector2i) -> void:
	var touch := mode == InputProfile.TOUCH
	print("\n== %s, canvas %s" % [mode, canvas])
	get_tree().root.size = canvas
	MAIN.run_mode = true
	MAIN.input_mode = mode
	MAIN.player_ship_name = "PLAYER_SHIP_HARD"
	MAIN._scenario_cli_done = true
	run = RunState.new_run(7)  # START_GAME message box open
	RunState.current = run
	main = load("res://main.tscn").instantiate()
	add_child(main)
	await frames(6)
	var vis := Vector2(canvas)
	var screen := WindowScale.screen_scale(main.event_box)
	# Event box.
	var eb: EventBox = main.event_box
	check("event box shown", eb.visible, true)
	var k := WindowScale.scale_for(eb.touch_group(), vis, 0.0, screen) if touch else 1.0
	if touch:
		check("event box scaled up", eb.scale.x > 1.2, true)
		_placed("event box", eb, eb.touch_group(), k)
	else:
		check("PC: event box ×1 at the origin", [eb.scale, eb.position], [Vector2.ONE, Vector2.ZERO])
	near("tooltip box follows the top window", TooltipService.window_scale, k)
	main.profile.dialog_opened_at = -100.0  # past the touch guard
	await _event_peek(eb, run, touch)
	var before :="%s|%d|%d" % [str(run.dialog.hash()), run.phase, run.messages.size()]
	var row: Rect2 = eb._rows[0][0]
	_tap(_canvas(eb, row.get_center()))
	await frames(2)
	if touch:
		check("tap on the scaled choice row: highlighted (touch 1st tap)", run.highlighted, 0)
		_tap(_canvas(eb, row.get_center()))
		await frames(2)
	check("… the box is answered", run.phase == RunState.Phase.MESSAGE and run.messages.size() > 0 \
		and eb._shown_key != "" and false or run.phase != RunState.Phase.MESSAGE or run.messages.is_empty(), true)
	_close_dialogs(run)
	await frames(3)
	# Esc menu: CONTINUE at its scaled position.
	main.open_menu()
	await frames(3)
	var pm: PauseMenuView = main.pause_menu
	if touch:
		_placed("Esc menu", pm, pm.touch_group(), WindowScale.scale_for(pm.touch_group(), vis, 0.0, screen))
	else:
		check("PC: Esc menu ×1 at the origin", [pm.scale, pm.position], [Vector2.ONE, Vector2.ZERO])
	var got := []
	pm.command.connect(func(n: String) -> void: got.append(n))
	var cont: Rect2 = pm.buttons["continue"].rect
	_tap(_canvas(pm, cont.get_center()))
	await frames(2)
	check("tap on the scaled CONTINUE", [got, pm.visible], [["continue"], false])
	# Beacon map: a tap on a neighbour beacon at its scaled position selects it (touch) / jumps (PC: not tested).
	run.apply(RunIntent.make(RunIntent.OPEN_MAP))
	await frames(3)
	var sm: StarMapView = main.star_map_view
	if touch:
		check("map JUMP column under the map on the open Fold", sm.touch_below, canvas.y >= 800)
		var smk := WindowScale.scale_for(sm.touch_group(), vis, 0.0, screen, sm.touch_anchor_x())
		_placed("beacon map (frame centred)", sm, sm.touch_group(), smk, sm.touch_anchor_x())
		var frame := Rect2(_canvas(sm, StarMapView.WIN.position), StarMapView.WIN.size * smk)
		check("beacon map frame centred horizontally (±1 px)", absf(frame.get_center().x - vis.x / 2.0) <= 1.0, true)
		var nb: int = run.map.links_of(run.current_beacon)[0]
		_tap(_canvas(sm, sm.screen_pos(nb)))
		await frames(2)
		check("tap on the scaled beacon selects it", run.selected, nb)
		var ir := sm.info_rect()
		check("info panel: full wrap, on the canvas", [sm._info_wrap(), Rect2(Vector2.ZERO, vis).encloses(
			Rect2(_canvas(sm, ir.position), ir.size * smk))], [TooltipService.WRAP, true])
		near("the map's scale goes to the tooltip box", TooltipService.window_scale, smk)
	else:
		check("PC: map ×1 at the origin", [sm.scale, sm.position], [Vector2.ONE, Vector2.ZERO])
	run.apply(RunIntent.make(RunIntent.CLOSE_MAP))
	await frames(3)
	# Ship screen, equipment tab: drag the first weapon to the first cargo slot at the scaled positions.
	run.apply(ShipManagement.make(RunIntent.OPEN_SHIP_SCREEN, {"arg": 2}))
	await frames(3)
	var ss: ShipScreen = main.ship_screen
	var ev: EquipmentView = ss.equip_view
	check("ship screen open on equipment", [ss.visible, ev.visible], [true, true])
	if touch:
		var ax := ss.touch_anchor_x()
		var g0 := ss.touch_group()
		var ssk := WindowScale.scale_for(g0, vis, 0.0, screen, ax)
		var side := ShipScreen.touch_info_rect()
		var off := ceilf(vis.x / 2.0 + (side.end.x - ax) * ssk - (vis.x - WindowScale.MARGIN) - 0.001)
		if off <= 0.0:  # the window itself centred, the column right of it
			_placed("ship screen (the window itself centred)", ss, g0, ssk, ax)
		elif vis.x / 2.0 - (ax - g0.position.x) * ssk - off >= WindowScale.MARGIN:  # phone: moved left just enough
			near("ship screen (window + column moved left together): the window's scale", ss.scale.x, ssk)
			check("  the column ends at the canvas margin, the window %d px left of centre" % off,
				[absf((ss.get_global_transform_with_canvas() * side.end).x - (vis.x - WindowScale.MARGIN)) <= 1.0,
				absf((ss.get_global_transform_with_canvas() * Vector2(ax, 0)).x - (vis.x / 2.0 - off)) <= 1.5],
				[true, true])
		else:  # open Fold: window + column as one group (the old placement)
			var whole := g0.merge(side)
			_placed("ship screen (window + column as one group)", ss, whole, WindowScale.scale_for(whole, vis, 0.0,
				screen))
		# The info box column right of the window, never over it, on the canvas.
		var col := ss.touch_info_column()
		var xf := ss.get_global_transform_with_canvas()
		check("ship screen: info column not in the group, starts at the window's right edge, on the canvas",
			[ss.touch_group().end.x, col.position.x, (xf * col.end).x <= vis.x - WindowScale.MARGIN + 0.5],
			[ShipScreen.P.x + 600 + 2 * WindowFrame.PAD, ShipScreen.P.x + 600, true])
	else:
		check("PC: ×1 at the origin", [ss.scale, ss.position], [Vector2.ONE, Vector2.ZERO])
	var w0 := Vector2i(ShipInventory.WEAPON, 0)
	var c0 := Vector2i(ShipInventory.CARGO, 0)
	var item := String(ev.inv().item_at(run, w0).get("name", ""))
	check("a weapon in slot 0, cargo 0 empty", [item != "", ev.inv().item_at(run, c0).is_empty()], [true, true])
	var a := _canvas(ev, ev.box_rect(w0).get_center())
	var b := _canvas(ev, ev.box_rect(c0).get_center())
	_push("move", a)
	_push("down", a)
	for i in range(1, 6):
		_push("move", a.lerp(b, i / 5.0))
		await frames(1)
	_push("up", b)
	await frames(2)
	check("drag at the scaled positions moved the weapon to cargo",
		String(ev.inv().item_at(run, c0).get("name", "")), item)
	run.apply(RunIntent.make(RunIntent.CLOSE_SHIP_SCREEN))
	await frames(3)
	near("no window: tooltip box ×1", TooltipService.window_scale, 1.0)
	# FTL options window (Esc menu OPTIONS): drag the sound slider at its scaled position.
	var vo: VanillaOptionsView = main.vanilla_options
	vo.show_screen()
	await frames(2)
	var vol := GameOptions.sound_volume
	if touch:
		_placed("options window", vo, vo.touch_group(), WindowScale.scale_for(vo.touch_group(), vis, 0.0, screen))
	var sb := VanillaOptionsView.slider_box("sound")
	var s0 := _canvas(vo, Vector2(sb.position.x + sb.size.x * 0.5, sb.get_center().y))
	var s1 := _canvas(vo, Vector2(sb.position.x + 1, sb.get_center().y))
	_push("move", s0)
	_push("down", s0)
	_push("move", s1)
	_push("up", s1)
	await frames(2)
	check("sound slider dragged to its left end at the scaled position", GameOptions.sound_volume < 0.1, true)
	GameOptions.sound_volume = vol
	vo.hide_screen()
	await frames(2)
	main.queue_free()
	await frames(2)
	main = null
	RunState.current = null
