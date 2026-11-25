extends RefCounted
## QoL mod "Fleet forecast": on the beacon map, where the rebel fleet's edge will be after each of the next jumps.
## Vanilla already draws the edge after the next jump (map_warningcircle_point.png, jump 1); this adds the edge
## after jump 2, 3, ... as a thin light-grey outline only (no wash, no tile), fading with distance, each with its jump number
## placed on one of the vanilla arrows' positions along that curve (nudged along the curve, or moved to another
## arrow row, when it would cover a beacon, a beacon label, the ship marker or a map button).
##
## Per-jump move (RebelFleet.next_move on a copy of the fleet, so pursuit delays / FLEET_DISTRACTION and the x 60
## cap step exactly like UpdateDangerZone): jump 1 = vanilla's preview from the current beacon; later jumps assume
## leaving a nebula beacon in a nebula sector (51) and a normal beacon elsewhere (64) — the beacons of those jumps
## are not known yet. Out of fuel every "jump" is a WAIT at the current beacon, so its own move is used. The
## forecast starts from the drawn fleet x (fleet_draw_x), so it slides with the WAIT animation. Nothing in the
## Last Stand (no fleet advance there: the flagship moves instead). Drawn through the `star_map_draw` hook (under
## the out-of-fuel dimming and the beacon labels); hit-tests are untouched, PC and touch maps alike.

const MAX_JUMP := 8  # last jump number forecast
## Vanilla arrow centres in map_warningcircle_point.png relative to the fleet centre (image (x, y) − (181 − 767,
## 498)): eight rows along the curve, ~748 px from the centre.
const ARROWS := [Vector2(651, -374), Vector2(696, -277), Vector2(727, -166), Vector2(744, -61), Vector2(744, 60),
	Vector2(727, 164), Vector2(696, 277), Vector2(651, 369)]
const SLOT_ORDER := [3, 4, 2, 5, 1, 6, 0, 7]  # middle rows first
const NUDGE := 12.0  # px along the curve per nudge step
const NUDGES := 8  # steps each way
const EDGE_COL := Color8(225, 225, 225)  # light grey outline (white / grey reads better than red over the map)
const PLATE_BORDER := Color8(200, 200, 200)
const PLATE_FILL := Color8(20, 20, 24)
const TEXT_COL := Color8(245, 245, 245)
const FONT := 52  # HL1 22 px (the map label font, larger)
const PLATE_H := 20.0
const SEGMENT_DEG := 0.5  # arc sampling step


## Fleet centre x (map frame) after jump n, for n = 2 .. MAX_JUMP: [{n, x}]. Stops after the first edge that covers
## every beacon or the whole map window; repeated positions (a jump without a move) are skipped; [] without a fleet
## or in the Last Stand.
static func forecast(run: RunState, view: StarMapView) -> Array:
	var out := []
	if run == null or run.fleet == null or LastStand.active(run) or run.map == null:
		return out
	var neb_sector := view.nebula_sector()
	var cur_neb := bool(run.beacon().get("nebula", false))
	var later_neb := cur_neb if view.out_of_fuel() else neb_sector
	var f := RebelFleet.new()
	f.center = run.fleet.center
	f.pursuit_delay = run.fleet.pursuit_delay
	var x := view.fleet_preview_center().x  # jump 1: vanilla's preview
	f.advance(cur_neb, neb_sector)
	if _covers_all(run, view, x):
		return out
	for n in range(2, MAX_JUMP + 1):
		var stalled := f.pursuit_delay < 0
		var m := f.next_move(later_neb, neb_sector)
		f.advance(later_neb, neb_sector)
		if m <= 0:
			if stalled:
				continue  # pursuit delay: this jump does not move the fleet, the next ones do
			break  # x 60 cap: the fleet stops
		x += m
		out.append({"n": n, "x": x})
		if _covers_all(run, view, x):
			break
	return out


## The zone with its centre at x covers every beacon, or the whole map window.
static func _covers_all(run: RunState, view: StarMapView, x: float) -> bool:
	var c := Vector2(x, run.fleet.center.y)
	var r2 := run.fleet.radius() * run.fleet.radius()
	var all_beacons := true
	for b in run.map.beacons:
		if (b.pos as Vector2).distance_squared_to(c) >= r2:
			all_beacons = false
			break
	if all_beacons:
		return true
	var w := StarMapView.WIN
	var o := view.origin()
	for p in [w.position, Vector2(w.end.x, w.position.y), Vector2(w.position.x, w.end.y), w.end]:
		if (p - o).distance_squared_to(c) >= r2:
			return false
	return true


## Everything a number must not cover (screen rects): beacons (icon + target box), the ship marker's orbit, the
## beacon labels drawn this frame and the map's buttons / tabs.
static func obstacles(view: StarMapView, run: RunState, o: Vector2) -> Array:
	var out := []
	for b in run.map.beacons:
		var half := 34.0 if b.id == run.current_beacon else 20.0
		out.append(Rect2(o + b.pos - Vector2(half, half), Vector2(half, half) * 2.0))
	out.append_array(view.label_rects())
	var w := StarMapView.WIN
	out.append(Rect2(w.position - Vector2(7, 7), Vector2(200, 45)))  # title tab
	out.append(Rect2(w.position + Vector2(-7, 510), Vector2(500, 30)))  # sector tab
	out.append(StarMapView.NEXT_RECT.grow(4))
	if view.out_of_fuel() or run.waiting():
		out.append(StarMapView.WAIT_RECT.grow(4))
		out.append(StarMapView.DISTRESS_RECT.grow(4))
		# NO FUEL / waiting message, centred at (WIN.w / 2, 62) of the frame (StarMapView._draw step 8).
		var t := FtlData.texture("img/map/map_fuel_text_nofuel.png")
		var s := t.get_size() if t else Vector2(300, 60)
		out.append(Rect2(w.position + Vector2(w.size.x / 2.0 + 16.0, 62.0) - s / 2.0, s).grow(16))
	return out


## Number plate rect centred on `p`.
static func plate_rect(n: int, p: Vector2) -> Rect2:
	var s := Vector2(FtlData.ftl_text_width(FONT, str(n)) + 10.0, PLATE_H)
	return Rect2((p - s / 2.0).round(), s)


## Where the number of the edge centred at `c` (screen) goes: the arrow row `prefer` first, then SLOT_ORDER; on each
## row the arrow position, then nudged along the curve. Returns [centre, row] or [] when every spot is taken.
static func place_label(n: int, c: Vector2, r: float, blocked: Array, prefer: int) -> Array:
	var area := StarMapView.WIN.grow(-6)
	var rows := [prefer] if prefer >= 0 else []
	for s in SLOT_ORDER:
		if s != prefer:
			rows.append(s)
	for row in rows:
		var a: Vector2 = ARROWS[row]
		var rad := a.length() * r / 767.0
		var ang := a.angle()
		for k in NUDGES * 2 + 1:
			var step := ceili(k / 2.0) * (1 if k % 2 == 1 else -1)
			var p := c + Vector2.from_angle(ang + step * NUDGE / rad) * rad
			var pr := plate_rect(n, p)
			if not area.encloses(pr):
				continue
			var free := true
			for q in blocked:
				if (q as Rect2).intersects(pr):
					free = false
					break
			if free:
				return [p, row]
	return []


## Hook `star_map_draw`: the future edges and their numbers.
static func draw(ci: StarMapView, run: RunState, o: Vector2, numbers: bool) -> void:
	var list := forecast(run, ci)
	if list.is_empty():
		return
	var r := run.fleet.radius()
	var blocked := obstacles(ci, run, o) if numbers else []
	var prefer := -1
	# Jump 1 is vanilla's own next-jump edge (drawn by the map): only its number, so the row reads 1, 2, 3 …
	var x1 := ci.fleet_preview_center().x
	if numbers and x1 > run.fleet.center.x:
		var c1 := o + Vector2(x1, run.fleet.center.y)
		var at1 := place_label(1, c1, r, blocked, prefer)
		if not at1.is_empty():
			prefer = int(at1[1])
			var pr1 := plate_rect(1, at1[0])
			blocked.append(pr1)
			ci.draw_rect(pr1, Color(PLATE_FILL, 0.85))
			ci.draw_rect(pr1, Color(PLATE_BORDER, 0.7), false, 1.0)
			FtlData.draw_ftl_text(ci, FONT, "1", Vector2(pr1.get_center().x, pr1.position.y - 1), Color(TEXT_COL, 0.85),
				FtlFont.Align.CENTER)
	for i in list.size():
		var e: Dictionary = list[i]
		var alpha := maxf(0.7 - 0.07 * i, 0.3)
		var c := o + Vector2(float(e.x), run.fleet.center.y)
		_arc(ci, c, r, Color(EDGE_COL, alpha))
		if not numbers:
			continue
		var at := place_label(int(e.n), c, r, blocked, prefer)
		if at.is_empty():
			continue
		prefer = int(at[1])
		var pr := plate_rect(int(e.n), at[0])
		blocked.append(pr)
		ci.draw_rect(pr, Color(PLATE_FILL, 0.6 * alpha + 0.25))
		ci.draw_rect(pr, Color(PLATE_BORDER, alpha), false, 1.0)
		FtlData.draw_ftl_text(ci, FONT, str(e.n), Vector2(pr.get_center().x, pr.position.y - 1),
			Color(TEXT_COL, minf(alpha + 0.15, 1.0)), FtlFont.Align.CENTER)


## The right half of the circle, clipped to the map window (polylines of the inside runs).
static func _arc(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	var w := StarMapView.WIN.grow(-1)
	var pts := PackedVector2Array()
	var a := -90.0
	while a <= 90.0:
		var p := c + Vector2.from_angle(deg_to_rad(a)) * r
		if w.has_point(p):
			pts.append(p)
		else:
			if pts.size() > 1:
				ci.draw_polyline(pts, col, 2.0, true)
			pts = PackedVector2Array()
		a += SEGMENT_DEG
	if pts.size() > 1:
		ci.draw_polyline(pts, col, 2.0, true)
