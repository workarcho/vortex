extends Node

const Harness := preload("res://tests/harness.gd")
## Touch TARGET window against the Rebel Flagship (main.gd "touch UI: the Rebel Flagship's TARGET window",
## `--flagship-window=fit|large|clip`): on the phone column layout (1600 × 720) and the frozen open-Fold split layout
## (1280 × 1100, HUD ×1.5), for each flagship stage and the "fit" / "large" variants, every room of the flagship is
## drawn inside the enemy view, clear of the status block, the system icons and the corner buttons, and a tap on a room's drawn
## centre with a weapon armed targets that room ("clip", the old look, cuts rooms off: checked as the reason for the
## variants). "large" uses the boss box (EnemyWindow.boss) and keeps the column / drones left of it. Run:
##   godot --headless --path godot res://tests/test_flagship_window.tscn

const MAIN := preload("res://scripts/main.gd")
const BOSSES := ["BOSS_1_NORMAL_DLC", "BOSS_2_NORMAL_DLC", "BOSS_3_NORMAL_DLC"]
const CANVASES := {"phone": Vector2i(1600, 720), "fold": Vector2i(1280, 1100)}

var fails := 0
var main: Node
var _fit_ship := {}  # device -> player ship scale with the normal box ("fit")


func check(name: String, got, want) -> void:
	if got == want:
		print("  ok   ", name, " = ", got)
	else:
		fails += 1
		print("  FAIL ", name, ": got ", got, ", expected ", want)


func _push(e: InputEvent) -> void:
	get_viewport().push_input(e, true)


func _move(p: Vector2, mask := MOUSE_BUTTON_MASK_LEFT) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.button_mask = mask
	_push(e)


func _button(p: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = p
	e.global_position = p
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	if pressed:
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_push(e)


func tap(p: Vector2) -> void:
	_move(p)
	_button(p, true)
	_button(p, false)
	_move(p, 0)


func _ready() -> void:
	Harness.run(self, _run)


func _run() -> void:
	FtlData.muted = true
	MAIN.input_mode = InputProfile.TOUCH
	MAIN._scenario_cli_done = true
	MAIN.player_ship_name = "TEST_SHIP_MAX"
	MAIN.harmless_enemy = true
	MAIN._set_drone_preset("combat+defense")
	MAIN._phone_layout_cli = "column"
	MAIN._fold_layout_cli = "split"
	check("default variant / centring", [MAIN.TOUCH_FLAGSHIP_WINDOW, MAIN.TOUCH_FLAGSHIP_CENTER], ["large", "model"])
	for dev: String in CANVASES:
		for variant: String in ["fit", "large", "large:rooms"]:
			for boss: String in BOSSES:
				await _case(dev, variant, boss)
	await _case("phone", "clip", BOSSES[0])
	await _case("fold", "clip", BOSSES[2])
	# Split layout: Engi B is drawn no bigger than Engi A in the same place (main.TOUCH_SPLIT_SHIP_LIKE; it fitted
	# bigger, its hull behind the hull / shield bars).
	var zooms := {}
	for ship: String in ["PLAYER_SHIP_CIRCLE", "PLAYER_SHIP_CIRCLE_2"]:
		MAIN.player_ship_name = ship
		await _build("fold", "large", BOSSES[0])
		zooms[ship] = main.touch_ship_zoom
	check("split: Engi B at Engi A's scale", zooms.PLAYER_SHIP_CIRCLE_2, zooms.PLAYER_SHIP_CIRCLE)
	MAIN.player_ship_name = "TEST_SHIP_MAX"
	MAIN.flagship_window_override = ""
	MAIN.flagship_center_override = ""
	MAIN.hud_scale_override = 0.0
	MAIN.enemy_ship_name = "REBEL_FAT"
	MAIN._phone_layout_cli = ""
	MAIN._fold_layout_cli = ""
	MAIN.input_mode = InputProfile.PC
	print("\n%s" % ("test_flagship_window: ALL OK" if fails == 0 else "%d FAILURES" % fails))


func _build(dev: String, variant: String, boss: String) -> void:
	if main != null:
		main.queue_free()
		await get_tree().process_frame
	get_tree().root.size = CANVASES[dev]
	MAIN.hud_scale_override = 1.5 if dev == "fold" else 0.0
	MAIN.enemy_ship_name = boss
	MAIN.flagship_window_override = variant.get_slice(":", 0)
	MAIN.flagship_center_override = "rooms" if variant.ends_with(":rooms") else "model"
	main = load("res://main.tscn").instantiate()
	add_child(main)
	for i in 6:
		await get_tree().process_frame
	main.combat.paused = true


func _case(dev: String, variant: String, boss: String) -> void:
	print("%s, %s, %s" % [dev, variant, boss])
	await _build(dev, variant, boss)
	var me: ShipState = main.player_space.ship
	var en: ShipState = main.enemy_space.ship
	check("  layout", main._touch_kind, "band" if dev == "phone" else "split")
	check("  boss box", main.enemy_window.boss, variant.begins_with("large"))
	if variant == "fit":
		_fit_ship[dev] = main.touch_ship_zoom
	elif variant.begins_with("large") and dev == "fold":
		check("  Fold: the player ship keeps its normal-box scale (PAUSE glued to the box)", main.touch_ship_zoom,
			_fit_ship.get(dev, -1.0))
	elif variant.begins_with("large"):
		check("  phone: column at least ×1.25 (beside PAUSE), ship ×1.333", [main.touch_weapon_scale >= 1.25,
			main.touch_ship_zoom], [true, 4.0 / 3.0])
	var view: Rect2 = main.enemy_space.get_global_rect()
	var ew: EnemyWindow = main.enemy_window
	var xf: Transform2D = ew.get_global_transform()
	var status_bottom := (xf * Vector2(0, (HudLayout.ENEMY_STATUS_BOSS if ew.boss else HudLayout.ENEMY_STATUS).y
		+ 70)).y  # status block (+ info lines) bottom
	var icons_top := (xf * Vector2(0, (HudLayout.ENEMY_SYSTEMS_BOSS if ew.boss else HudLayout.ENEMY_SYSTEMS).y)).y
	var buttons: Array = main._touch_station_rects(xf, main._touch_station_size(), main._touch_station_pairs())
	var cut := 0
	for r in en.layout.rooms:
		var rr := en.room_rect(r.id)
		var a: Vector2 = main.world_to_screen(en, rr.position)
		var b: Vector2 = main.world_to_screen(en, rr.end)
		var cr := Rect2(a, b - a)
		var ok := view.encloses(cr) and cr.position.y >= status_bottom - 0.5 and cr.end.y <= icons_top + 0.5
		for q: Rect2 in buttons:
			ok = ok and not q.intersects(cr)
		if not ok:
			cut += 1
	if variant == "clip":
		check("  clip: some rooms cut off (the reported bug)", cut > 0, true)
		return
	check("  every room inside the view, clear of the status block, icons and corner buttons", cut, 0)
	if variant.begins_with("large"):
		var art: Rect2 = main._touch_art_canvas(xf)
		check("  boss art on the canvas", Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).grow(1.0).encloses(art),
			true)
		for p in [main.weapon_panel, main.drone_panel]:
			if p != null and is_instance_valid(p) and p.visible:
				check("  %s left of the TARGET art" % p.name, p.get_global_rect().position.x < art.position.x, true)
		var pr: Rect2 = main._touch_pause_at
		var clear := pr.has_area() and not pr.intersects(art)
		for p in [main.weapon_panel, main.drone_panel]:
			if p != null and is_instance_valid(p) and p.visible and p.vertical:
				for b: Rect2 in p.v_blocks():
					var gx: Transform2D = p.get_global_transform()
					clear = clear and not pr.intersects(Rect2(gx * b.position, b.size * gx.get_scale()))
		check("  PAUSE + CANCEL clear of the TARGET art and the column", clear, true)
	# Taps on drawn room centres target those rooms (first, last and the lowest room).
	var wc: WeaponControl = main.weapon_control
	var wi := -1
	for i in me.weapons.size():
		var w := me.weapons[i]
		if w != null and not w.is_beam() and int(w.bp.get("radius", 0)) == 0:
			wi = i
			break
	var low := 0
	for r in en.layout.rooms:
		if en.room_rect(r.id).end.y > en.room_rect(low).end.y:
			low = r.id
	for room: int in [0, en.layout.rooms.size() - 1, low]:
		if not me.weapons[wi].powered:
			wc.select(wi)
		if wc.armed != wi:
			wc.select(wi)
		var p: Vector2 = main.world_to_screen(en, en.room_rect(room).get_center())
		tap(p)
		await get_tree().process_frame
		check("  tap room %d: targeted" % room, [me.weapons[wi].target_ship == en, me.weapons[wi].target_room],
			[true, room])
		wc.disarm()
