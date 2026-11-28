class_name WindowScale
extends RefCounted
## Ours (not FTL): touch UI "window scale". Menu windows (event box, Esc menu, store, ship screen, maps, profiles,
## options, confirm windows, game over ...) keep their 1280×720 FTL layout but are drawn enlarged on touch canvases
## (phone ~1600×720, open Fold ~1280×1100: at ×1 the FTL 12 px font is ~7 dp there). PC: never used (×1, at the
## origin, exactly as before).
##
## Per window: its visible group (`group`, frame coordinates: the window art plus the info boxes / buttons it draws
## around it) is scaled by k = min(target, fit) and centred on the visible canvas, as ONE Control scale + position
## (the node's own transform), so every hit test, drag and hover that works in the node's local coordinates keeps
## working. fit = what fits on the canvas with MARGIN canvas px on every side; the target is the HUD calibration's
## "windows" group of this form factor (GameOptions.hud_scales; the calibration panel's live value while calibrating:
## `live`), else AUTO_TARGET. k is never pushed under ×1 by the fit (the old ×1 centring), only by a target < 1.
## An optional anchor x (frame coordinates) is what is centred horizontally instead of the group's centre (the maps:
## their frame is centred, their side JUMP / info column hangs to its right); the fit then uses the group made
## symmetric about it (if that does not fit even at ×1, the group is shifted just back onto the canvas).
##
## Text quality (FTL fonts are bitmaps; nearest filtering at a non-integer total scale draws 1 px strokes alternately
## 1 and 2 px wide): `filter_for` picks NEAREST when the total scale (k × the window's canvas → screen scale in the
## default "sharp" FrameHost mode) is an integer, else LINEAR for that window (even strokes, a little soft). The
## automatic target also prefers such crisp scales: the fitted value is lowered to the next k whose total scale is an
## integer when that costs at most SNAP_TOLERANCE of it (a real 2400×1080 phone: canvas → screen ×1.5, auto ×1.333 =
## exactly ×2 on screen). A value set by the player is used as given. `--window-filter=nearest|linear` forces one
## filter (screenshot comparisons); `--window-scale=N` forces the target.

const AUTO_TARGET := 1.5
const MARGIN := 8.0  # canvas px kept between a scaled window's group and the canvas edges
const SNAP_TOLERANCE := 0.12  # auto: give up at most this share of the fitted scale for a crisp (integer) total scale
const GROUP := "windows"  # GameOptions.HUD_GROUPS key

## Calibration panel's live {group: scale} while calibrating (null = the saved calibration).
static var live: Variant = null


## The player's target for the canvas `vis` (0 = automatic): `--window-scale=N`, the live calibration, the saved one.
static func user_target(vis: Vector2) -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--window-scale=") and a.trim_prefix("--window-scale=").to_float() > 0.0:
			return a.trim_prefix("--window-scale=").to_float()
	var cal: Dictionary = live if live is Dictionary else GameOptions.hud_scales(GameOptions.hud_form_factor(vis))
	return float(cal.get(GROUP, 0.0))


## The group made symmetric about `anchor_x` (NAN = the group itself).
static func centred_group(group: Rect2, anchor_x := NAN) -> Rect2:
	if is_nan(anchor_x):
		return group
	var hw := maxf(anchor_x - group.position.x, group.end.x - anchor_x)
	return Rect2(anchor_x - hw, group.position.y, 2.0 * hw, group.size.y)


## Largest scale at which `group` fits on a canvas `vis` with MARGIN on every side.
static func fit(group: Rect2, vis: Vector2, anchor_x := NAN) -> float:
	var g := centred_group(group, anchor_x).size
	if g.x <= 0.0 or g.y <= 0.0:
		return 1.0
	return minf((vis.x - 2.0 * MARGIN) / g.x, (vis.y - 2.0 * MARGIN) / g.y)


## Scale of a window: min(target, fit), never under ×1 because of the fit. `user` > 0 = the player's target (used as
## given), else `auto` (> 0: a window's own automatic target, e.g. the sector map's fill scale; else AUTO_TARGET),
## lowered to a crisp total scale (`screen` = canvas → screen scale) when that costs ≤ SNAP_TOLERANCE.
static func scale_for(group: Rect2, vis: Vector2, user: float, screen := 1.0, anchor_x := NAN, auto := 0.0) -> float:
	var f := maxf(1.0, fit(group, vis, anchor_x))
	if user > 0.0:
		return minf(user, f)
	var k := minf(auto if auto > 0.0 else AUTO_TARGET, f)
	if screen > 0.0 and not _integral(k * screen):
		var crisp := floorf(k * screen + 0.0001) / screen
		if crisp >= 1.0 and crisp >= k * (1.0 - SNAP_TOLERANCE):
			return crisp
	return k


## Canvas → screen scale of the drawing (sharp FrameHost mode: every item is drawn at the root window's stretch
## scale; smooth mode: into the frame at ×1, which is then blitted).
static func screen_scale(ci: CanvasItem) -> float:
	if ci == null or not ci.is_inside_tree():
		return 1.0
	if is_instance_valid(FrameHost.instance) and FrameHost.instance.frame != null:
		return 1.0
	return ci.get_tree().root.get_final_transform().get_scale().x


static func _integral(v: float) -> bool:
	return absf(v - roundf(v)) < 0.01


## Texture filter of a window drawn at `k` (see the header).
static func filter_for(k: float, screen: float) -> CanvasItem.TextureFilter:
	for a in OS.get_cmdline_user_args():
		if a == "--window-filter=nearest":
			return CanvasItem.TEXTURE_FILTER_NEAREST
		if a == "--window-filter=linear":
			return CanvasItem.TEXTURE_FILTER_LINEAR
	if is_equal_approx(k, 1.0):
		return CanvasItem.TEXTURE_FILTER_PARENT_NODE  # unscaled: as before
	return CanvasItem.TEXTURE_FILTER_NEAREST if _integral(k * screen) else CanvasItem.TEXTURE_FILTER_LINEAR


## Scales `c` by `k` and moves it so `group` (its local / frame coordinates) is centred on the visible canvas
## (horizontally on `anchor_x` when given; then moved `shift_x` canvas px), whatever its parent's transform (a centred
## title frame, a CanvasLayer offset).
static func place(c: Control, group: Rect2, k: float, anchor_x := NAN, shift_x := 0.0) -> void:
	if c == null or not c.is_inside_tree():
		return
	var vis := c.get_viewport().get_visible_rect().size
	var g := centred_group(group, anchor_x)
	var o := ((vis - g.size * k) / 2.0 - g.position * k).floor()  # canvas position of the node's origin
	# Anchored: when even ×1 cannot fit the mirrored group (a 1280-wide canvas), the real group is shifted back
	# onto the canvas (the frame a little off centre, the side column whole).
	if not is_nan(anchor_x):
		var right := o.x + group.end.x * k
		if right > vis.x:
			o.x -= ceilf(right - vis.x)
		o.x = maxf(o.x, -floorf(group.position.x * k))
	o.x += shift_x  # apply_side: moved left so the info column stays on the canvas
	var parent_xf := c.get_global_transform_with_canvas() * c.get_transform().affine_inverse()
	c.scale = Vector2(k, k)
	c.position = (parent_xf.affine_inverse() * o).round()
	c.texture_filter = filter_for(k, screen_scale(c))


## scale_for + place for a window on its canvas. Returns k.
static func apply(c: Control, group: Rect2, anchor_x := NAN, auto := 0.0) -> float:
	if c == null or not c.is_inside_tree():
		return 1.0
	var vis := c.get_viewport().get_visible_rect().size
	var k := scale_for(group, vis, user_target(vis), screen_scale(c), anchor_x, auto)
	place(c, group, k, anchor_x)
	return k


## Back to the plain ×1 frame placement (`at`, parent coordinates).
static func reset(c: Control, at := Vector2.ZERO) -> void:
	if c == null:
		return
	c.scale = Vector2.ONE
	c.position = at
	c.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE


# ---------------------------------------------------------------- side info column (store / ship screen)

## Windows with an info box column right of the window (the store, the ship screen: `col`, frame coordinates, not in
## `group`) are placed like vanilla where it fits: the scale is chosen for the window's group (centred on
## `anchor_x`, the window itself), the window centred, the column drawn at the same scale right of it. If the column
## would pass the canvas' right edge (MARGIN), the window and column are moved left together just enough (the window
## a little off centre, never overlapped by the column), as long as the group stays on the canvas. Where even that
## does not fit (the open Fold: the window alone fills most of the width), the old placement: window + column as one
## group, centred and fitted. Returns k.
static func apply_side(c: Control, group: Rect2, anchor_x: float, col: Rect2) -> float:
	if c == null or not c.is_inside_tree():
		return 1.0
	var vis := c.get_viewport().get_visible_rect().size
	var user := user_target(vis)
	var screen := screen_scale(c)
	var k := scale_for(group, vis, user, screen, anchor_x)
	place(c, group, k, anchor_x)
	var xf := c.get_global_transform_with_canvas()
	var over := ceilf((xf * col.end).x - (vis.x - MARGIN) - 0.001)
	if over <= 0.0:
		return k
	if (xf * group.position).x - over >= MARGIN:
		place(c, group, k, anchor_x, -over)
		return k
	var whole := group.merge(col)
	k = scale_for(whole, vis, user, screen)
	place(c, whole, k)
	return k
