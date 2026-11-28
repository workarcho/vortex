extends Control
## QoL "Weapon compare" panel (logic and state: weapon_compare.gd). A child of its host window — the StoreView or the
## ship screen's EquipmentView, both drawn in 1280×720 frame coordinates — right of the window, in the info box column:
## the two card slots side by side, the comparison table directly below and touching it (`table_loc`). One fixed
## spot on the store's BUY / SELL tabs, the equipment tab, PC and touch, as low as the tallest table allows above the
## PC subsystems block (Y_LIMIT).
## - Touch: the panel (the two drop slots only) moves LEFT of the window, slots stacked (`vertical`), next to the
##   store's ITEMS / REPAIR column (below the SELL tab's sell box / the over-capacity boxes while they show), when that
##   spot lies on the visible canvas at the window's scale (phone). The comparison table stays on the right, in the
##   info box column (`table_loc`, as on PC). The panel is never part of the window's touch group: the window is
##   placed exactly as without the mod. On a tall canvas (the open Fold, GameOptions.HUD_TALL_MIN_H) the slots go side
##   by side BELOW the window instead, left of its ACCEPT / CLOSE plate, top just under the window's bottom edge
##   (`bottom_spot`: the free band under the window); on the store's SELL tab, where the sell box takes that spot
##   (EquipmentView.sell_at_bottom), stacked just left of the sell box. The left spot is the fallback there, the
##   bottom spot the fallback on the phone; if neither is wholly on the canvas, it keeps its PC spot.
## - While the window shows its own info box (hovered / selected / dragged box, the purchase confirmation) the table
##   (and a single card's info box: the same spot) is hidden; so is the panel when it sits in the info box column (PC
##   spot), taking no input. On touch the left / bottom spots never overlap the info box: the slots always stay (user
##   request 2026-11-28). Exception: while a card is dragged (from the store, the equipment, the SELL tab or the panel
##   itself) the slots are shown, drawn on top of that info box (`_draw`) with the dragged card, so the drop targets
##   stay visible and usable.
## - Otherwise the static part (frame, COMPARE title, the two slots) is drawn by the host's draw hook (`draw_base`,
##   under the dragged item) and this node draws on top the comparison table (always, with two cards of one kind) or
##   the hover / hold info box of a single card.
## Input in its rect: "x" / right click = clear, drag a card out = clear (onto the other slot = swap). Hit-tests are
## in this node's local coordinates (host coordinates − position).

const NODE_NAME := "QolCompare"
## Panel rect (host coordinates); its WindowFrame is the rect grown by -7: x 943 (the info box frame's left edge,
## ShipScreen.P.x + 607), y 180..284; its bottom edge is the table's top edge.
const SIZE := Vector2(246, 118)
## Lowest y the stack may reach: just above the PC bottom-right subsystems block (its top is at y ~603). On touch /
## phone layouts nothing is below the column down to the frame's bottom (720), but the spot is kept the same.
const Y_LIMIT := 598.0
## Tallest comparison table (frame px): BEAM_BIO vs MISSILES_HULL, 15 rows = 314; drones peak at 246.
const MAX_TABLE_H := 314.0
const POS := Vector2(936, Y_LIMIT - MAX_TABLE_H - SIZE.y + 7)  # (936, 173)
const CARD := Vector2(109, 76)  # EquipmentView.ITEM_BOX
const SLOT_AT := [Vector2(11, 31), Vector2(126, 31)]  # card slots, relative to the panel
const TITLE_AT := Vector2(123, 11)  # centre of the title line (font 62), relative to the panel
## Touch, left of the window: the slots stacked. Right edge LEFT_GAP px left of the window (StoreView.WPOS =
## ShipScreen.P), top at LEFT_Y (beside the store's ITEMS box, y 155..); below the left drop boxes while they show.
const SIZE_V := Vector2(131, 202)
const SLOT_AT_V := [Vector2(11, 31), Vector2(11, 115)]
const TITLE_AT_V := Vector2(65, 11)
const LEFT_GAP := 4.0
const LEFT_Y := 150.0
const LEFT_MARGIN := 4.0  # canvas px the touch spots keep from the visible canvas edges
## Touch, below the window (open Fold): side by side, the frame's top BOTTOM_GAP px under the window's bottom edge
## (StoreView.WPOS.y + WSIZE.y), its right edge BOTTOM_GAP px left of the ACCEPT plate (ship screen,
## ShipScreen.P + DONE_BASE) / the CLOSE plate (store BUY tab, WPOS + CLOSE_BASE) / the sell box (SELL tab: stacked).
const BOTTOM_GAP := 4.0
const X_BOX := Rect2(91, 4, 14, 14)  # the clear button, relative to a card
const X_GROW_TOUCH := 7.0
const DRAG := 9.0
const OUTSIDE := -2  # drop_slot: not over the panel (-1 = over the panel, not on a card)
const COL_TITLE := Color8(235, 245, 229)  # COLOR_BUTTON_ON
const COL_HOT := Color8(255, 230, 94)
const OVERLAY_ALPHA := 0.5  # EquipmentView drag overlay

var cmp: Object  # weapon_compare.gd
var host: Control
var _press := -1  # pressed slot
var _press_x := false
var _press_at := Vector2.ZERO
var _grab := Vector2.ZERO
var _dragging := false
var _at := Vector2.ZERO
## Tests: what the last _draw showed: "table", "info" or "" and the dragged card ({kind, name} or {}).
var drawn_tip := ""
var drawn_drag := {}
## Touch: the panel is left of the window, slots stacked (see the header).
var vertical := false


func setup(c: Object, h: Control) -> void:
	cmp = c
	host = h
	name = NODE_NAME
	place()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func run() -> RunState:
	return host.get("run")


func _touch() -> bool:
	var p: InputProfile = host.get("profile")
	return p != null and p.is_touch()


func _process(_d: float) -> void:
	var on: bool = cmp.enabled() and host.is_visible_in_tree() and run() != null
	visible = on
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	if not on:
		_reset_press()
		if cmp.store_drag.get("view") == host:
			cmp.store_drag = {}
		return
	if get_index() != host.get_child_count() - 1:
		host.move_child(self, -1)  # above the store's SELL tab view: our rect gets its input first
	place()
	_debug_drag()
	if not shown():
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not _dragging:
			_reset_press()
	queue_redraw()


## Screenshots: `--qol-compare-drag=SLOT` (0 / 1) holds a drag over that slot: the store BUY tab's first weapon /
## drone box, else the first weapon slot (equipment tab, SELL tab), re-applied every frame.
func _debug_drag() -> void:
	var slot := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qol-compare-drag="):
			slot = clampi(a.trim_prefix("--qol-compare-drag=").to_int(), 0, 1)
	if slot < 0:
		return
	var to: Vector2 = position + slot_rect(slot).get_center() + Vector2(6, -4)
	TooltipService.debug_pointer = host.get_global_transform() * to
	var ev: EquipmentView = host as EquipmentView
	if host is StoreView:
		var sv := host as StoreView
		if sv.run.store_tab == 1:
			ev = sv.sell_view as EquipmentView
		else:
			if cmp.store_drag.get("active", false):
				cmp.store_drag.at = to
				return
			var pick := {}
			for e in sv.layout():
				var it: Dictionary = cmp.store_item(sv, (e[0] as Rect2).get_center())
				if not it.is_empty() and (pick.is_empty() or (it.kind == "weapon" and pick.kind != "weapon")):
					pick = it
			if not pick.is_empty():
				var r0: Rect2 = pick.rect
				cmp.store_drag = {"view": sv, "kind": pick.kind, "name": pick.name, "code": pick.code, "start":
					r0.get_center(), "at": to, "grab": r0.size / 2.0, "active": true}
			return
	if ev == null or not ev.is_visible_in_tree():
		return
	if ev.drag_source() == ShipInventory.NONE:
		var c := ev.box_rect(Vector2i(ShipInventory.WEAPON, 0)).get_center()
		ev.press(c)
		ev.motion(c + Vector2(20, 0))
	ev.motion(to)


## A card is being dragged toward this panel: ours, a store box's, or an equipment / SELL tab card.
func drag_active() -> bool:
	if _dragging and _press >= 0:
		return true
	return not cmp.dragged_for(host).is_empty()


## The panel is on screen: not while the window shows its own info box over it (the PC spot, in the info box
## column), except during a drag. The touch spots left of / below the window never overlap it: always shown.
func shown() -> bool:
	return drag_active() or not host_info_shown() or off_column()


## Touch: the panel sits left of or below the window, out of the info box column.
func off_column() -> bool:
	return _touch() and position != POS


## Host draw hook: the static part under the dragged item, when shown and not dragging (`_draw` draws it then).
func draw_from_host(ci: CanvasItem, pointer: Vector2, drag: Dictionary) -> void:
	if shown() and not drag_active():
		draw_base(ci, pointer, drag)



## PC: the fixed spot; touch: left of the window (phone) or below it (tall canvas) when that spot is on the canvas,
## else the other one, else the PC spot (see the header).
func place() -> void:
	vertical = false
	position = POS
	if not _touch():
		size = SIZE
		return
	var tall := host != null and host.is_inside_tree() and \
		host.get_viewport().get_visible_rect().size.y >= GameOptions.HUD_TALL_MIN_H
	var left := left_spot()
	var bottom := bottom_spot()
	if tall and bottom != Vector2.INF:
		vertical = _bottom_stacked()
		position = bottom
	elif left != Vector2.INF:
		vertical = true
		position = left
	elif bottom != Vector2.INF:
		vertical = _bottom_stacked()
		position = bottom
	size = psize()


## The SELL tab's sell box sits below the window (open Fold): the bottom spot is then left of it, slots stacked.
func _sell_box_below() -> EquipmentView:
	if host is StoreView:
		var sv := host as StoreView
		var ev := sv.sell_view as EquipmentView if sv.run != null and sv.run.store_tab == 1 else null
		if ev != null and ev.sell_at_bottom():
			return ev
	return null


func _bottom_stacked() -> bool:
	return _sell_box_below() != null


## Touch: the spot below the window, left of its ACCEPT / CLOSE plate (side by side) or left of the sell box below
## the window (stacked), host coordinates, or Vector2.INF when it is not wholly on the visible canvas at the host's
## current transform.
func bottom_spot() -> Vector2:
	if host == null or not host.is_inside_tree():
		return Vector2.INF
	var pad := float(WindowFrame.PAD)
	var top := StoreView.WPOS.y + StoreView.WSIZE.y + BOTTOM_GAP - pad
	var sell := _sell_box_below()
	if sell != null:
		var at_v := Vector2(sell.sell_rect().position.x - SIZE_V.x, top)  # our input rect ends where it starts
		return at_v if _on_canvas(Rect2(at_v, SIZE_V)) else Vector2.INF
	var ship_screen := host is EquipmentView and not (host as EquipmentView).store_mode
	var plate_x: float = ShipScreen.P.x + ShipScreen.DONE_BASE.x if ship_screen else \
		StoreView.WPOS.x + StoreView.CLOSE_BASE.x
	var at := Vector2(plate_x - BOTTOM_GAP + pad - SIZE.x, top)
	return at if _on_canvas(Rect2(at, SIZE)) else Vector2.INF


## Touch: the left spot (host coordinates) or Vector2.INF when it is not wholly on the visible canvas at the host's
## current transform (the window scale).
func left_spot() -> Vector2:
	if host == null or not host.is_inside_tree():
		return Vector2.INF
	var at := Vector2(StoreView.WPOS.x - LEFT_GAP - SIZE_V.x, LEFT_Y)
	var extra := _left_boxes()
	if extra.size != Vector2.ZERO and Rect2(at, SIZE_V).intersects(extra.grow(LEFT_GAP)):
		at.y = extra.end.y + 2.0 * LEFT_GAP
	return at if _on_canvas(Rect2(at, SIZE_V)) else Vector2.INF


## `r` (host coordinates) lies wholly on the visible canvas at the host's current transform.
func _on_canvas(r: Rect2) -> bool:
	if host == null or not host.is_inside_tree():
		return false
	var c := host.get_global_transform_with_canvas() * r
	return host.get_viewport().get_visible_rect().grow(-LEFT_MARGIN).encloses(c)


## The host's drop boxes left of the window shown now (the SELL tab's sell box, the over-capacity boxes).
func _left_boxes() -> Rect2:
	var ev: EquipmentView = host as EquipmentView
	if host is StoreView:
		var sv := host as StoreView
		ev = sv.sell_view as EquipmentView if sv.run != null and sv.run.store_tab == 1 else null
	return ev.touch_extra() if ev != null and ev.run != null else Rect2()


func psize() -> Vector2:
	return SIZE_V if vertical else SIZE


func slot_pos(i: int) -> Vector2:
	return SLOT_AT_V[i] if vertical else SLOT_AT[i]


## InfoBox location of the comparison table / the one-card info box: its frame (location + (7, 74)) starts at the
## PC panel frame's bottom-left corner (the info box column; also on touch when the panel is left of the window).
func table_loc() -> Vector2:
	return Vector2(POS.x, POS.y + SIZE.y - WindowFrame.PAD - 74)


## The panel rect in host coordinates.
func outer() -> Rect2:
	return Rect2(position, psize())


# ---------------------------------------------------------------- geometry (local)

func slot_rect(i: int) -> Rect2:
	return Rect2(slot_pos(i), CARD)


func x_rect(i: int) -> Rect2:
	var r := Rect2(slot_rect(i).position + X_BOX.position, X_BOX.size)
	return r.grow(X_GROW_TOUCH if _touch() else 1.0)


## Card under the local point `p` (-1 = none).
func slot_at(p: Vector2) -> int:
	for i in 2:
		if slot_rect(i).has_point(p):
			return i
	return -1


## Drop target of a global point: a card index, -1 (the panel's free area), OUTSIDE.
func drop_slot_global(g: Vector2) -> int:
	if not is_visible_in_tree():
		return OUTSIDE
	var p := get_global_transform().affine_inverse() * g
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return OUTSIDE
	return slot_at(p)


# ---------------------------------------------------------------- input

func _reset_press() -> void:
	_press = -1
	_press_x = false
	_dragging = false


func _gui_input(e: InputEvent) -> void:
	accept_event()
	var r := run()
	if r == null:
		return
	var s: Array = cmp.slots_for(r)
	if e is InputEventMouseMotion:
		_at = e.position
		if _press >= 0 and not _press_x and not _dragging and e.position.distance_to(_press_at) > DRAG:
			_dragging = true
		return
	var mb := e as InputEventMouseButton
	if mb == null:
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		var k := slot_at(mb.position)
		if k >= 0:
			cmp.clear(r, k)
		_reset_press()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if mb.pressed:
		_reset_press()
		var i := slot_at(mb.position)
		if i < 0 or (s[i] as Dictionary).is_empty():
			return
		_press = i
		_press_at = mb.position
		_at = mb.position
		_press_x = x_rect(i).has_point(mb.position)
		_grab = mb.position - slot_rect(i).position
		return
	var src := _press
	var was_x := _press_x
	var was_drag := _dragging
	_reset_press()
	if src < 0:
		return
	if was_x:
		if x_rect(src).has_point(mb.position):
			cmp.clear(r, src)
		return
	if not was_drag:
		return
	if not Rect2(Vector2.ZERO, size).has_point(mb.position):
		cmp.clear(r, src)  # dragged out of the panel
	elif slot_at(mb.position) == 1 - src:
		cmp.swap(r)


# ---------------------------------------------------------------- drawing

## The static part, drawn by the host's draw hook on `ci` (= host, host coordinates): frame, title, the two slots
## (EquipmentView box images; while a card is dragged: green overlay on both, glow on the target, red overlay on a
## card of the other kind that the drop would replace), each card's "x".
## `origin`: where the panel's top-left is on `ci` (the host: `position`; this node: zero). `pointer`: host coordinates.
func draw_base(ci: CanvasItem, pointer: Vector2, drag: Dictionary, origin: Variant = null) -> void:
	var org: Vector2 = position if origin == null else origin
	var r := run()
	if r == null:
		return
	var s: Array = cmp.slots_for(r)
	WindowFrame.draw(ci, Rect2(org, psize()).grow(-WindowFrame.PAD))
	FtlData.draw_ftl_text(ci, 62, cmp.qol.qt("qol_compare_title"), org + (TITLE_AT_V if vertical else TITLE_AT),
		COL_TITLE, 1)
	var dk := String(drag.get("kind", ""))
	if _dragging and _press >= 0 and not (s[_press] as Dictionary).is_empty():
		dk = String(s[_press].kind)  # our own card dragged to the other slot
	var target := -1
	if dk != "":
		var lp := pointer - position
		if Rect2(Vector2.ZERO, size).has_point(lp):
			target = slot_at(lp)
			if target < 0:
				target = cmp.auto_slot(r)
	for i in 2:
		var hat: Vector2 = position + slot_pos(i)  # host coordinates (hit tests)
		var at: Vector2 = org + slot_pos(i)  # where it is drawn
		var it: Dictionary = s[i]
		var empty := it.is_empty() or (_dragging and i == _press)
		var kind := String(it.get("kind", "")) if not empty else dk
		if kind == "":
			var o: Dictionary = s[1 - i]
			kind = String(o.get("kind", ""))
		var ty := "weapons" if kind == "weapon" else ("drones" if kind == "drone" else "base")
		var hot := (target == i) if dk != "" else (not empty and Rect2(hat, CARD).has_point(pointer))
		var st := ("off_selected" if hot else "off") if empty else ("selected" if hot else "on")
		if ty == "base" and st == "on":
			st = "off"
		var img := "upgradeUI/Equipment/box_%s_%s.png" % [ty, st]
		var ov := Color(1, 1, 1, 0)
		if dk != "":
			ov = Color(EquipmentView.COL_GREEN, OVERLAY_ALPHA)
			if not empty and String(it.kind) != dk and target == 1 - i:
				ov = Color(EquipmentView.COL_RED, OVERLAY_ALPHA)  # this card would be replaced
		if empty:
			ShipScreen.img(ci, img, at)
			EquipmentView.item_label(ci, cmp.qol.qt("qol_compare_drop"), at, 0.55)
			if ov.a > 0.0:
				ShipScreen.img(ci, EquipmentView.OVERLAY_IMG, at, ov)
			continue
		EquipmentView.draw_card(ci, String(it.kind), String(it.name), at, img, ov)
		if dk == "":
			_draw_x(ci, Rect2(at + X_BOX.position, X_BOX.size), Rect2(hat + X_BOX.position, X_BOX.size).grow(1.0)
				.has_point(pointer) and not _touch())


func _draw_x(ci: CanvasItem, r: Rect2, hot: bool) -> void:
	ci.draw_rect(r, Color8(25, 49, 51, 230))
	ci.draw_rect(r, COL_HOT if hot else COL_TITLE, false, 1.0)
	var c := COL_HOT if hot else COL_TITLE
	var a := r.grow(-4)
	ci.draw_line(a.position, a.end, c, 2.0)
	ci.draw_line(Vector2(a.end.x, a.position.y), Vector2(a.position.x, a.end.y), c, 2.0)


## On top: the dragged card (ours or the store drag), else the tooltip of the hovered / held card.
func _draw() -> void:
	drawn_tip = ""
	drawn_drag = {}
	var r := run()
	if r == null:
		return
	var s: Array = cmp.slots_for(r)
	if drag_active():
		_draw_drag(s)
		return
	if not shown() or host_info_shown():  # the table / a card's info box share the window's info box spot
		return
	var i := slot_at(TooltipService.local_pointer(self))
	var held := i >= 0 and not (s[i] as Dictionary).is_empty()
	var loc: Vector2 = table_loc() - position
	var ae: bool = r.engine.ae if r.engine != null else true
	if cmp.comparable(r):  # two cards of one kind: the table always shows
		draw_table(self, loc, s[0], s[1], ae)
		drawn_tip = "table"
		return
	if not held:
		return
	var it2: Dictionary = s[i]
	var kind := String(it2.kind)
	var has_sys := r.ship != null and r.ship.sys("weapons" if kind == "weapon" else "drones") != null
	var owned := String(it2.get("from", {}).get("where", "")) == "ship"
	var d := ItemInfoBox.content(kind, String(it2.name), has_sys, ae,
		{"context": "store" if host is StoreView else "equipment", "owned": owned})
	if not d.is_empty():
		if _touch():  # kept wholly on the canvas, like the window's own info boxes
			loc = ItemInfoBox.fit_canvas(self, loc, d)
		ItemInfoBox.draw(self, loc, d)
		drawn_tip = "info"


## The host window shows its own info box this frame (store: the hovered / selected box, or the SELL tab's
## equipment box, or the purchase confirmation; equipment tab: the hovered / selected / dragged box).
func host_info_shown() -> bool:
	if host is StoreView:
		var sv := host as StoreView
		var st := sv.run.store()
		if st != null and not st.pending_confirm.is_empty():
			return true  # the purchase confirmation dims the store: keep the table off it too
		if sv.run.store_tab == 1:
			var ev: EquipmentView = sv.sell_view as EquipmentView
			return ev != null and ev.is_visible_in_tree() and ev.drawn_info != ShipInventory.NONE
		return not sv.info_content(sv.info_code()).is_empty()
	if host is EquipmentView:
		return (host as EquipmentView).drawn_info != ShipInventory.NONE
	return false


## During a drag: the slots on top of everything (the window's info box of the dragged item may lie under them), then
## the dragged card at the pointer (ours / a store box's always; an equipment card only over the panel, where the
## equipment's own dragged item is under the slots).
func _draw_drag(s: Array) -> void:
	var sd: Dictionary = cmp.store_drag
	var store_drag: bool = sd.get("active", false) and sd.get("view") == host
	var pointer: Vector2 = sd.at if store_drag else TooltipService.local_pointer(host)
	if _dragging:
		pointer = _at + position
	draw_base(self, pointer, cmp.dragged_for(host), Vector2.ZERO)
	if _dragging and _press >= 0 and not (s[_press] as Dictionary).is_empty():
		var it: Dictionary = s[_press]
		_card_at_pointer(String(it.kind), String(it.name), _at - _grab)
	elif store_drag:
		_card_at_pointer(String(sd.kind), String(sd.name), (sd.at as Vector2) - (sd.grab as Vector2) - position)
	else:
		var d: Dictionary = cmp.dragged_for(host)
		var ev: EquipmentView = cmp.drag_view(host)
		if ev != null and outer().has_point(pointer):
			_card_at_pointer(String(d.kind), String(d.name), pointer - ev.grab_offset() - position)


func _card_at_pointer(kind: String, nm: String, at: Vector2) -> void:
	EquipmentView.draw_card(self, kind, nm, at, "upgradeUI/Equipment/box_%s_selected.png" %
		("weapons" if kind == "weapon" else "drones"))
	drawn_drag = {"kind": kind, "name": nm}


## The comparison table in an info-box frame at `loc` (InfoBox location: frame at loc + (7, 74), 323 wide): title,
## the two short names as column heads, one row per stat (label, then each item's value in its colour).
func draw_table(ci: CanvasItem, loc: Vector2, a: Dictionary, b: Dictionary, ae: bool) -> void:
	var rows: Array = cmp.compare_rows(a, b, ae)
	var lh := FtlData.ftl_line_height(10)
	var hl := FtlData.ftl_line_height(9)
	var col_w := 84
	var na := FtlData.blueprint_short(String(a.name), String(a.kind))
	var nb := FtlData.blueprint_short(String(b.name), String(b.kind))
	var head := maxi(FtlData.ftl_wrap(9, na, col_w).size(), FtlData.ftl_wrap(9, nb, col_w).size())
	var title: String = cmp.qol.qt("qol_compare_weapons" if String(a.kind) == "weapon" else "qol_compare_drones")
	var th := FtlData.ftl_line_height(16)
	var n_lines := 0
	for row in rows:  # long values (a drone's weapon) wrap in their column
		n_lines += _row_lines(row, col_w)
	var h := 6 + th + 4 + head * hl + 6 + n_lines * lh + 8
	var fr := Rect2(loc + Vector2(7, 74), Vector2(ItemInfoBox.W, h))
	WindowFrame.draw(ci, fr)
	var x0 := fr.position.x + 11
	var ca := x0 + 120 + col_w / 2.0
	var cb := ca + col_w + 6
	var y := fr.position.y + 6
	FtlData.draw_ftl_text(ci, 16, title, Vector2(x0, y), Color.WHITE)
	y += th + 4
	FtlData.draw_ftl_text(ci, 9, na, Vector2(ca, y), COL_HOT, 1, col_w)
	FtlData.draw_ftl_text(ci, 9, nb, Vector2(cb, y), COL_HOT, 1, col_w)
	y += head * hl + 2
	ci.draw_line(Vector2(x0, y), Vector2(fr.end.x - 11, y), Color(COL_TITLE, 0.5), 1.0)
	y += 4
	for row in rows:
		FtlData.draw_ftl_text(ci, 10, String(row.label), Vector2(x0, y), COL_TITLE)
		FtlData.draw_ftl_text(ci, 10, String(row.a), Vector2(ca, y), row.ca, 1, col_w)
		FtlData.draw_ftl_text(ci, 10, String(row.b), Vector2(cb, y), row.cb, 1, col_w)
		y += lh * _row_lines(row, col_w)


static func _row_lines(row: Dictionary, col_w: int) -> int:
	return maxi(1, maxi(FtlData.ftl_wrap(10, String(row.a), col_w).size(), FtlData.ftl_wrap(10, String(row.b),
		col_w).size()))
