extends RefCounted
## QoL "Weapon compare" (rules/qol_plan.md; hooks: rules/hooks.md). A COMPARE panel (compare_panel.gd) right of
## the store window and of the ship screen's equipment tab, in the info box column: two card slots side by side, the
## comparison table directly below them.
## Touch: the slots move left of the window, stacked (compare_panel.gd header); the table stays on the right.
##
## - Filling a slot: drag a weapon / drone card onto the panel from the equipment tab or the store's SELL tab (weapons,
##   drones, cargo; hook `equipment_drop`), or from the store's weapon / drone boxes (hook `store_input`: a press that
##   moves more than DRAG px is a drag; a plain click / tap still buys or selects exactly as before). The drop only
##   records a reference {name, kind, from} here: nothing moves, sells or buys, the original stays in place.
## - Like with like: dropping a drone while a weapon is compared (or the reverse) starts a new comparison (the other
##   slot is emptied; while dragging, that card shows the red overlay, the target slot glows green).
## - Clearing: the card's "x", a right click on it, or dragging the card out of the panel (onto the other slot: swap).
## - The slots live here, per run: they persist across the store and the ship screen and across closing / reopening
##   them, and reset on a new run, a loaded run or when the group is turned off.
## - Two cards of the same kind (two weapons or two drones; the only pairs `put` allows) = a valid comparison: the
##   comparison table (every stat in green when better, red when worse, blue when different but not ordered, white
##   when equal) ALWAYS shows under the panel, except while a card is being dragged. While the window shows its own
##   info box (a hovered / selected / dragged box) the panel and the table are hidden (the slots come back during a
##   drag). With one card, hovering it (touch: holding a finger on it) shows the item's normal info box.
## Screenshots: `--qol-compare=NAME,NAME` pre-fills the slots of the first run (weapon or drone blueprint names).

const ComparePanel := preload("compare_panel.gd")

const GROUP := "qol_compare"
const PANEL_ON := "qol.compare.panel"
const STORE_DRAG := "qol.compare.store_drag"
const KINDS := ["weapon", "drone"]
const DRAG := 9.0  # px a press on a store box moves before it is a drag (EquipmentView.TOUCH_DRAG)
const PREFILL_ARG := "--qol-compare="

const COL_SAME := Color.WHITE
const COL_BETTER := FtlColors.GREEN
const COL_WORSE := ItemInfoBox.COL_WARN  # (255, 120, 120): COLOR_RED is too dark on the info frame
const COL_OTHER := FtlColors.BLUE  # different, but neither is better (type, beam length, lockdown, ...)

## Table rows: [id, order, always]. order 1 = higher is better, -1 = lower is better, 0 = not ordered (blue when
## different). Rows that are not `always` show only when either item has a value (not "-", 0 or "No").
const WEAPON_ROWS := [["type", 0, true], ["power", -1, true], ["charge", -1, true], ["shots", 1, false],
	["levels", 0, false], ["damage", 1, true], ["volley", 1, false], ["pierce", 1, false], ["ion", 1, false],
	["sys", 1, false], ["crew", 1, false], ["stun", 1, false], ["fire", 1, false], ["breach", 1, false],
	["stun_chance", 1, false], ["missiles", -1, false], ["dmg_cap", 1, false], ["speed_cap", -1, false],
	["length", 0, false], ["lockdown", 0, false], ["hull_bust", 0, false], ["price", -1, true]]
const DRONE_ROWS := [["type", 0, true], ["power", -1, true], ["weapon", 0, false], ["damage", 1, false],
	["ion", 1, false], ["pierce", 1, false], ["fire_delay", -1, false], ["speed", 1, false], ["dodge", 1, false],
	["targets", 0, false], ["price", -1, true]]
const SECONDS := ["charge", "speed_cap", "fire_delay"]
const PERCENT := ["fire", "breach", "stun_chance"]

var qol: Object  # the QoL entry (settings, texts)
var slots: Array = [{}, {}]  # {name, kind, from: {where: "store"/"ship", code / box}} or {}
## A drag that started on a store box: {view, kind, name, code, start, at, grab, active} (StoreView coordinates).
var store_drag := {}
var panels: Array = []  # live panel Controls
var _run: WeakRef = null
var _prefilled := false


func _init(q: Object) -> void:
	qol = q


func enabled() -> bool:
	return qol.settings.on(PANEL_ON)


# ---------------------------------------------------------------- slots (per run)

## The two slots of `run` (a different run than last time = a new comparison).
func slots_for(run: RunState) -> Array:
	if run != null and (_run == null or _run.get_ref() != run):
		_run = weakref(run)
		reset()
		_prefill(run)
	return slots


func reset() -> void:
	slots = [{}, {}]
	store_drag = {}


## Records `nm` in slot `i` (-1 = the first empty slot, else the second). A different kind than the other slot's
## starts a new comparison (the other slot is emptied). False when the group is off or the item is not comparable.
func put(run: RunState, i: int, kind: String, nm: String, from := {}) -> bool:
	if not enabled() or not kind in KINDS or nm == "":
		return false
	var s := slots_for(run)
	if i < 0 or i > 1:
		i = 0 if (s[0] as Dictionary).is_empty() else 1
	var other: Dictionary = s[1 - i]
	if not other.is_empty() and String(other.kind) != kind:
		s[1 - i] = {}
	s[i] = {"name": nm, "kind": kind, "from": from}
	return true


func clear(run: RunState, i: int) -> void:
	slots_for(run)[i] = {}


func swap(run: RunState) -> void:
	var s := slots_for(run)
	var t: Dictionary = s[0]
	s[0] = s[1]
	s[1] = t


## Would dropping a `kind` card in slot `i` empty the other slot?
func replaces_other(run: RunState, i: int, kind: String) -> bool:
	var other: Dictionary = slots_for(run)[1 - clampi(i, 0, 1)]
	return not other.is_empty() and String(other.kind) != kind


## The slot a drop in the panel's free area goes to (see `put`).
func auto_slot(run: RunState) -> int:
	return 0 if (slots_for(run)[0] as Dictionary).is_empty() else 1


## Two cards of the same kind (two weapons or two drones): the comparison table can be shown.
func comparable(run: RunState) -> bool:
	var s := slots_for(run)
	var x: Dictionary = s[0]
	var y: Dictionary = s[1]
	return not x.is_empty() and not y.is_empty() and String(x.kind) == String(y.kind)


func names(run: RunState) -> Array:
	return slots_for(run).map(func(d): return String(d.get("name", "")))


func _prefill(run: RunState) -> void:
	if _prefilled:
		return
	_prefilled = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with(PREFILL_ARG):
			var ns := a.trim_prefix(PREFILL_ARG).split(",", false)
			for i in mini(ns.size(), 2):
				var kind := "weapon" if not FtlData.item_info("weapon", ns[i]).is_empty() else "drone"
				slots[i] = {"name": ns[i], "kind": kind, "from": {"where": "debug"}}


# ---------------------------------------------------------------- panels and drops

func add_panel(host: Control) -> void:
	if host == null or host.get_node_or_null(ComparePanel.NODE_NAME) != null:
		return
	var pn: Control = ComparePanel.new()
	pn.setup(self, host)
	host.add_child(pn)
	panels.append(pn)
	pn.tree_exited.connect(func(): panels.erase(pn))


static func panel_of(host: Node) -> Control:
	return host.get_node_or_null(ComparePanel.NODE_NAME) as Control if host != null else null


## A card of `kind` / `nm` released at `p` (local to `ci`): recorded when over a visible panel. True = taken.
func drop_at(run: RunState, ci: CanvasItem, p: Vector2, kind: String, nm: String, from: Dictionary) -> bool:
	var g := ci.get_global_transform() * p
	for pn in panels:
		if not is_instance_valid(pn):
			continue
		var slot: int = pn.drop_slot_global(g)
		if slot != ComparePanel.OUTSIDE:
			return put(run, slot, kind, nm, from)
	return false


## Hook `equipment_drop`: a weapon / drone dragged from the equipment (or the SELL tab) onto a panel is recorded
## there and nothing else happens; anything else (and augments) keeps the vanilla drop.
func equipment_drop(done: Variant, view: EquipmentView, src: Vector2i, p: Vector2) -> Variant:
	if done == true or not enabled():
		return null
	var it := view.inv().item_at(view.run, src)
	if not String(it.get("kind", "")) in KINDS:
		return null
	return true if drop_at(view.run, view, p, String(it.kind), String(it.name), {"where": "ship", "box": src}) \
		else null


## The weapon / drone offer under `p` on the store's BUY tab: {code, kind, name, rect} or {}.
static func store_item(view: StoreView, p: Vector2) -> Dictionary:
	var st := view.run.store() if view.run != null else null
	if st == null or view.run.store_tab != 0 or not st.pending_confirm.is_empty():
		return {}
	for r in view.layout():
		var c := int(r[1])
		if c < 0 or c >= 12 or not (r[0] as Rect2).has_point(p):
			continue
		var o := st.offer(c / 3, c % 3)
		if o.is_empty() or int(o.get("count", 0)) < 1 or String(o.get("name", "")) == "" \
				or not String(o.get("kind", "")) in KINDS:
			return {}
		return {"code": c, "kind": String(o.kind), "name": String(o.name), "rect": r[0]}
	return {}


## Hook `store_input`: a press on a weapon / drone box that moves past DRAG px becomes a compare drag (its motion
## and release are consumed, so the store neither buys nor selects); a click / tap without that movement goes to the
## store untouched.
func store_input(e: InputEvent, view: StoreView) -> Variant:
	if not enabled() or not qol.settings.on(STORE_DRAG):
		store_drag = {}
		return null
	var mb := e as InputEventMouseButton
	if mb != null:
		if mb.button_index != MOUSE_BUTTON_LEFT:
			store_drag = {}
			return null
		if mb.pressed:
			store_drag = {}
			var it := store_item(view, mb.position)
			if not it.is_empty():
				var grab: Vector2 = mb.position - (it.rect as Rect2).position
				store_drag = {"view": view, "kind": it.kind, "name": it.name, "code": it.code, "start": mb.position,
					"at": mb.position, "grab": Vector2(grab.x, minf(grab.y, ComparePanel.CARD.y - 6)), "active": false}
			return null
		if store_drag.is_empty():
			return null
		var d := store_drag
		store_drag = {}
		if not d.active:
			return null  # a click / tap: the store buys or selects as before
		drop_at(view.run, view, mb.position, d.kind, d.name, {"where": "store", "code": d.code})
		return Hooks.CANCEL
	if e is InputEventMouseMotion and not store_drag.is_empty() and store_drag.view == view:
		store_drag.at = e.position
		if not store_drag.active and e.position.distance_to(store_drag.start) > DRAG:
			store_drag.active = true
		return Hooks.CANCEL if store_drag.active else null
	return null


## The card being dragged toward `host`'s panel ({kind, name} or {}): a store drag, or an equipment drag (the ship
## screen's view, or the store's SELL tab view).
func dragged_for(host: Control) -> Dictionary:
	if store_drag.get("active", false) and store_drag.get("view") == host:
		return store_drag
	var ev: EquipmentView = host as EquipmentView
	if host is StoreView and (host as StoreView).sell_view is EquipmentView and (host as StoreView).sell_view.visible:
		ev = (host as StoreView).sell_view
	if ev != null and ev.drag_source() != ShipInventory.NONE:
		var it := ev.inv().item_at(ev.run, ev.drag_source())
		if String(it.get("kind", "")) in KINDS:
			return {"kind": String(it.kind), "name": String(it.name)}
	return {}


## The equipment view whose comparable card is being dragged toward `host`'s panel (null for none).
func drag_view(host: Control) -> EquipmentView:
	var ev: EquipmentView = host as EquipmentView
	if host is StoreView and (host as StoreView).sell_view is EquipmentView and (host as StoreView).sell_view.visible:
		ev = (host as StoreView).sell_view
	if ev == null or ev.drag_source() == ShipInventory.NONE:
		return null
	return ev if String(ev.inv().item_at(ev.run, ev.drag_source()).get("kind", "")) in KINDS else null


## Hook `store_draw` (under the info box).
func store_draw(view: StoreView) -> void:
	var pn := panel_of(view)
	if pn == null or not enabled():
		return
	var at: Vector2 = store_drag.at if store_drag.get("active", false) and store_drag.get("view") == view \
		else TooltipService.local_pointer(view)
	pn.draw_from_host(view, at, dragged_for(view))


## Hook `equipment_draw` (ship screen; the store's SELL tab view draws nothing: the store's panel is there).
func equipment_draw(view: EquipmentView, mouse: Vector2) -> void:
	var pn := panel_of(view)
	if pn == null or view.store_mode or not enabled():
		return
	pn.draw_from_host(view, mouse, dragged_for(view))


# ---------------------------------------------------------------- comparison

## Raw stat values of a weapon blueprint (the fields of `weapon_stat_groups`, "Better info"): null = not applicable.
static func weapon_values(bp: Dictionary, cost: int, ae := true) -> Dictionary:
	var ty := String(bp.get("type", "LASER")).strip_edges()
	var beam := ty == "BEAM"
	var shots := ItemInfoBox.mini_count(bp) if ty == "BURST" else int(bp.get("shots", 1))
	var levels := int(bp.get("charge_levels", 1))
	var v := {"type": ty, "power": int(bp.get("power", 0)), "charge": float(bp.get("cooldown", 0.0)),
		"shots": null if beam else shots, "levels": levels if levels > 1 else null,
		"damage": int(bp.get("damage", 0)), "volley": null if beam else shots * maxi(levels, 1) * int(bp.get("damage", 0)),
		"pierce": int(bp.get("sp", 0)), "ion": int(bp.get("ion", 0)), "sys": int(bp.get("sys_damage", 0)),
		"crew": 15 * int(bp.get("pers_damage", 0)), "stun": int(roundf(float(bp.get("stun", 0.0)))),
		"fire": 10 * int(bp.get("fire_chance", 0)), "breach": 10 * int(bp.get("breach_chance", 0)),
		"stun_chance": 10 * int(bp.get("stun_chance", 0)) if ae else 0, "missiles": int(bp.get("missiles", 0)),
		"dmg_cap": null, "speed_cap": null, "length": int(bp.get("length", 0)) if beam else null,
		"lockdown": bool(bp.get("lockdown", false)), "hull_bust": int(bp.get("hull_bust", 0)) != 0, "price": cost}
	var boost: Dictionary = bp.get("boost", {})
	if int(boost.get("count", 0)) > 1:
		var total := float(boost.count) * float(boost.amount)
		if String(boost.get("type", "")).strip_edges() == "damage":
			var base := int(bp.ion) if int(bp.get("ion", 0)) > 0 else int(bp.damage)
			v.dmg_cap = base + total
		else:
			v.speed_cap = float(bp.cooldown) - total
	return v


## Raw stat values of a drone blueprint (and its weapon's damage).
static func drone_values(nm: String, cost: int) -> Dictionary:
	var d := FtlData.drone_blueprint(nm)
	var wn := String(d.get("weapon", ""))
	var w := FtlData.weapon_blueprint(wn) if wn != "" else {}
	var ty := String(d.get("type", ""))
	var targets: Variant = null
	if ty == "DEFENSE":
		targets = {1: "missiles", 4: "lasers", 3: "drones"}.get(int(d.get("target_type", 1)), "missiles")
	return {"type": ty, "power": int(d.get("power", 0)), "weapon": String(w.title) if not w.is_empty() else null,
		"damage": int(w.damage) if not w.is_empty() else null, "ion": int(w.ion) if not w.is_empty() else null,
		"pierce": int(w.sp) if not w.is_empty() else null,
		"fire_delay": float(d.cooldown) if float(d.get("cooldown", 0.0)) > 0.0 else null,
		"speed": float(d.speed) if float(d.get("speed", 0.0)) > 0.0 else null,
		"dodge": int(d.get("dodge", 0)), "targets": targets, "price": cost}


func item_values(it: Dictionary, ae := true) -> Dictionary:
	var nm := String(it.get("name", ""))
	var kind := String(it.get("kind", ""))
	var cost := int(FtlData.item_info(kind, nm).get("cost", 0))
	if kind == "weapon":
		return weapon_values(FtlData.weapon_blueprint(nm), cost, ae)
	return drone_values(nm, cost)


static func _num(x: Variant) -> bool:
	return typeof(x) == TYPE_INT or typeof(x) == TYPE_FLOAT


static func _same(a: Variant, b: Variant) -> bool:
	if _num(a) and _num(b):
		return is_equal_approx(float(a), float(b))
	return typeof(a) == typeof(b) and a == b


## [colour of a, colour of b] for one row: white equal; green / red by `order` (1 higher better, -1 lower better);
## blue when different but not ordered (order 0, a missing value, a text).
static func colors(a: Variant, b: Variant, order: int) -> Array:
	if _same(a, b):
		return [COL_SAME, COL_SAME]
	if order == 0 or not _num(a) or not _num(b):
		return [COL_OTHER, COL_OTHER]
	var a_better: bool = (a > b) if order > 0 else (a < b)
	return [COL_BETTER, COL_WORSE] if a_better else [COL_WORSE, COL_BETTER]


static func _shown(x: Variant) -> bool:
	return x != null and not (typeof(x) == TYPE_BOOL and x == false) and not (_num(x) and is_zero_approx(float(x)))


func display(id: String, x: Variant) -> String:
	if x == null:
		return "-"
	if typeof(x) == TYPE_BOOL:
		return qol.qt("qol_cmp_yes" if x else "qol_cmp_no")
	if id == "type" or id == "targets":
		var key := "qol_cmp_%s_%s" % [id, String(x).to_lower()]
		var t: String = qol.qt(key)
		return t if t != key else String(x).capitalize()
	if id in PERCENT:
		return "%d%%" % int(x)
	if id in SECONDS:
		return qol.qt("qol_cmp_seconds", ItemInfoBox.fmt_float(float(x)))
	if typeof(x) == TYPE_FLOAT:
		return ItemInfoBox.fmt_float(float(x))
	return str(x)


## The comparison table of two items of the same kind: [{id, label, a, b, ca, cb}] (texts and colours per row).
func compare_rows(a: Dictionary, b: Dictionary, ae := true) -> Array:
	var va := item_values(a, ae)
	var vb := item_values(b, ae)
	var out := []
	for row in (WEAPON_ROWS if String(a.get("kind", "")) == "weapon" else DRONE_ROWS):
		var id: String = row[0]
		var x: Variant = va.get(id)
		var y: Variant = vb.get(id)
		if not row[2] and not _shown(x) and not _shown(y):
			continue
		var c := colors(x, y, int(row[1]))
		out.append({"id": id, "label": qol.qt("qol_cmp_" + id), "a": display(id, x), "b": display(id, y),
			"ca": c[0], "cb": c[1]})
	return out
