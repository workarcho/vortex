extends RefCounted
## QoL "Beam drag" (rules/qol_plan.md; hooks: rules/hooks.md). A beam weapon's aim line stays drawn on the enemy ship
## after aiming (vanilla). With this group on, pressing on that line (PC: mouse press; touch: a finger) and dragging
## moves the whole line (same length and angle) to a new spot:
##
## - Pick: the player's beam lines on the enemy view within PICK_PC / PICK_TOUCH screen px of the press; the nearest
##   wins when several overlap. Only while nothing is armed (weapon, teleporter, hacking, mind control) and no beam's
##   first point is placed, the enemy is hostile and alive, and the press is not on a HUD control (main
##   `hud_control_at`). Any other press is left alone.
## - While dragging: the line follows the pointer; the rooms it will hit are highlighted and the line drawn exactly as
##   while aiming a beam (Space.beam_preview: the same preview and room highlight), the original mark is hidden, and
##   the weapon's box is highlighted as armed (yellow when it autofires). The line follows the pointer freely, even
##   off the ship; the preview shows whatever rooms it crosses (none off the ship).
## - Release: if the moved line is a valid beam target (vanilla's first-point rule: its start point inside a room), the
##   weapon is re-aimed at it through WeaponControl.aim_beam, the path of a normal aim (same hostility / destroyed
##   checks), keeping its autofire state; otherwise the drag is cancelled and the beam stays where it was. Like a normal re-aim this changes the target of the
##   next volley only: a sweep already firing keeps its points (Beam copies them when it fires). The old target stays
##   in force until the release, so a volley that fires mid-drag hits the old line. A depowered weapon, a dead or
##   non-hostile enemy, a window opening (beacon map, event box) or a right click cancels the drag (nothing changes).
## - A press on a line released without moving (a tap / click) is replayed as the plain press + release, so taps on
##   crew under a line still work.
## - Direction cue (whenever the group is on, no option): every beam aim line on a ship (aimed marks and the line being
##   aimed / dragged) is drawn with a gradient along it, its own art (red, yellow when autofiring) at full alpha at
##   the start point fading to CUE_FAINT at the end, so the start and the sweep direction read at a glance. Vanilla
##   look when the group is off.
## Hooks: `combat_input` (press / motion / release), `aim_preview` (preview, highlight, hidden mark),
## `weapon_box_armed` (the weapon box highlight), `beam_line_draw` (the direction cue).
## Screenshots: `--player-weapons=BEAM_1,... --aim=1:A>B --set=group:qol_beam_drag=true --mouse-drag=aim:1>+DX,DY[!]`.

const GROUP := "qol_beam_drag"
const DRAG_ON := "qol.beam_drag.drag"
const CUE_FAINT := 0.35  # alpha of the faint end
const PICK_PC := 12.0  # screen px from the line (the line art is 18 px wide)
const PICK_TOUCH := 32.0  # a finger: generous
const SLOP_PC := 3.0  # screen px the pointer may move and still be a click
const SLOP_TOUCH := 10.0

var qol: Object  # the QoL entry (settings)
var main: Node = null  # the game scene of the drag in progress
var slot := -1  # player weapon index being dragged (-1 = none)
var ship: ShipState = null  # the player ship of that weapon
var target: ShipState = null  # the enemy ship the line is on
var press_screen := Vector2.ZERO
var grab := Vector2.ZERO  # world point under the pointer at the press (target coordinates)
var start0 := Vector2.ZERO  # the line before the drag
var end0 := Vector2.ZERO
var offset := Vector2.ZERO  # current translation of the line
var moved := false  # the pointer left the click slop
var last_cue: Array = []  # tests: the colours of the last line drawn with the cue
var _press: InputEvent = null  # raw press (replayed when the drag turns out to be a click)
var _replaying := false


func _init(q: Object) -> void:
	qol = q


func enabled() -> bool:
	return qol.settings.on(DRAG_ON)


func dragging() -> bool:
	return slot >= 0


## The moved line [start, end] in the target's coordinates ([] when not dragging).
func line() -> Array:
	return [start0 + offset, end0 + offset] if dragging() else []


static func _touch() -> bool:
	return TooltipService.touch


## The player weapon whose beam line on the enemy view is nearest to screen point `p` within the pick tolerance,
## -1 for none (or when a drag may not start: see the header).
func line_at(m: Node, p: Vector2) -> int:
	if not enabled() or m == null or m.weapon_control == null or not m.has_enemy:
		return -1
	var wc: WeaponControl = m.weapon_control
	if m.weapons_armed() or wc.beam_ship != null:
		return -1
	var es: Space = m.enemy_space
	var e := es.ship
	if e == null or e.is_destroyed() or not e.hostile or not es.is_visible_in_tree() \
			or not es.get_global_rect().has_point(p) or m.hud_control_at(p):
		return -1
	var best := -1
	var best_d := PICK_TOUCH if _touch() else PICK_PC
	for i in wc.ship.weapons.size():
		var w := wc.ship.weapons[i]
		if not w.is_beam() or not w.has_target() or w.target_ship != e:
			continue
		var a: Vector2 = m.world_to_screen(e, w.target_point)
		var b: Vector2 = m.world_to_screen(e, w.target_point2)
		var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
		if d <= best_d:
			best_d = d
			best = i
	return best


## Hook `combat_input` (HUD-coordinate pointer events before touch gestures, crew and targeting).
func combat_input(event: InputEvent, m: Node, raw: InputEvent) -> Variant:
	if _replaying:
		return null
	if not dragging():
		var mb := event as InputEventMouseButton
		if mb == null or mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
			return null
		var i := line_at(m, mb.position)
		if i < 0:
			return null
		_begin(m, i, mb.position, raw)
		return Hooks.CANCEL
	if m != main:
		cancel()
		return null
	if event is InputEventMouseMotion:
		move_to(event.position)
		return Hooks.CANCEL
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_LEFT and not b.pressed:
			release(b.position, raw)
		elif b.pressed and b.button_index == MOUSE_BUTTON_RIGHT:
			cancel()
		return Hooks.CANCEL
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		# The dragging finger (index 0) still reaches the gesture tracker (its hold / lift bookkeeping); other
		# fingers are ignored while dragging.
		return null if event.index == 0 else Hooks.CANCEL
	return null


func _begin(m: Node, i: int, p: Vector2, raw: InputEvent) -> void:
	main = m
	slot = i
	ship = m.weapon_control.ship
	var w := ship.weapons[i]
	target = w.target_ship
	start0 = w.target_point
	end0 = w.target_point2
	offset = Vector2.ZERO
	moved = false
	press_screen = p
	grab = m.screen_to_world(target, p)
	_press = raw.duplicate() if raw != null else null


## Pointer at screen point `p` while dragging: the line follows freely.
func move_to(p: Vector2) -> void:
	if not dragging():
		return
	if p.distance_to(press_screen) > (SLOP_TOUCH if _touch() else SLOP_PC):
		moved = true
	if not moved:
		return
	offset = main.screen_to_world(target, p) - grab


## The moved line is a valid beam target: its start point inside a room (WeaponControl.begin_beam's rule).
func line_valid() -> bool:
	return dragging() and target.room_at(start0 + offset) >= 0


## Pointer released at `p`: aims the weapon at the moved line when it is a valid target (else nothing changes; a
## click without a move is replayed instead). Returns true if the weapon was re-aimed.
func release(p: Vector2, raw: InputEvent = null) -> bool:
	if not dragging():
		return false
	move_to(p)
	var was_moved := moved
	var m := main
	var press := _press
	var ok := false
	if was_moved and _valid() and line_valid():
		var w := ship.weapons[slot]
		var wc: WeaponControl = m.weapon_control
		var l := line()
		wc.armed = slot
		ok = wc.aim_beam(target, l[0], l[1], ship.autofire != w.autofire)
		if not ok:
			wc.armed = -1
	cancel()
	if not was_moved and press != null and raw != null:
		_replay.call_deferred(m, press, raw.duplicate())
	return ok


## The drag still makes sense: the weapon is the same powered beam and the enemy alive and hostile, no window open.
func _valid() -> bool:
	if main == null or not is_instance_valid(main) or ship == null or slot >= ship.weapons.size():
		return false
	var w := ship.weapons[slot]
	if not w.is_beam() or not w.powered or target == null or target.is_destroyed() or not target.hostile:
		return false
	if main.enemy_space == null or main.enemy_space.ship != target:
		return false
	var r: Variant = main.get("run")
	return not (r != null and r.modal())


func cancel() -> void:
	slot = -1
	main = null
	ship = null
	target = null
	_press = null
	moved = false
	offset = Vector2.ZERO


func _replay(m: Node, press: InputEvent, up: InputEvent) -> void:
	if not is_instance_valid(m) or not m.is_inside_tree():
		return
	_replaying = true
	m.get_viewport().push_input(press, true)
	m.get_viewport().push_input(up, true)
	_replaying = false


## Hook `aim_preview`: the dragged line replaces the weapon's mark and is shown like a beam being aimed.
func aim_preview(m: Node, space: Space) -> void:
	if not dragging() or m != main:
		return
	if not enabled() or not _valid():
		cancel()
		return
	var w := ship.weapons[slot]
	space.beam_preview = line()
	space.beam_preview_color = w.bp.get("color", space.beam_preview_color)
	space.beam_preview_auto = w.autofire
	space.aim_marks = space.aim_marks.filter(func(mk: Dictionary) -> bool: return int(mk.get("slot", -1)) != slot)


## Hook `weapon_box_armed`: the dragged weapon's box looks armed.
func weapon_box_armed(_look: Dictionary, box: Control, control: WeaponControl) -> Variant:
	if not dragging() or control.ship != ship or box.get("index") != slot:
		return null
	return {"selected": true, "auto": ship.weapons[slot].autofire}


## The direction cue is drawn: the group is on.
func cue_enabled() -> bool:
	return qol.settings.group_enabled(GROUP)


## Hook `beam_line_draw` (Space.draw_beam_aim, transform already set: x along the line from its drawn first point,
## `reversed` = that point is the beam's end): the line art as one quad whose vertex colours fade along it.
func beam_line_draw(_v: Variant, ci: CanvasItem, tex: Texture2D, length: int, reversed: bool, _auto: bool) -> Variant:
	var cols := cue_colors(reversed)
	if cols.is_empty():
		return null
	var c0: Color = cols[0]
	var c1: Color = cols[1]
	var x1 := float(length - 1)
	ci.draw_polygon(PackedVector2Array([Vector2(-1, -9), Vector2(x1, -9), Vector2(x1, 9), Vector2(-1, 9)]),
		PackedColorArray([c0, c1, c1, c0]),
		PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]), tex)
	last_cue = cols
	return true


## The modulate colours [at the drawn first point, at the drawn last point] of a line (`reversed`: drawn from the
## beam's end), [] when the group is off (vanilla line). The line art keeps its own colour (red / yellow): full at
## the beam's start, CUE_FAINT alpha at its end.
func cue_colors(reversed: bool) -> Array:
	if not cue_enabled():
		return []
	var faint := Color(1, 1, 1, CUE_FAINT)
	return [faint, Color.WHITE] if reversed else [Color.WHITE, faint]
