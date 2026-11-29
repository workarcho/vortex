class_name AimCursor
extends CanvasLayer
## Mouse cursor while a weapon / the teleporter / mind control / hacking is armed (MouseControl::OnRender @004d6e00,
## state set by CombatControl::OnRenderCombat @005657f0; rules/weapon_controls.md "Cursor"). Vanilla hides the OS
## pointer and blits 32×32 images with their top-left corner on the pointer; here the same images become the
## hardware cursor (hotspot (0, 0), scaled with the frame) while something is armed, and the OS arrow otherwise.
## Touch has no cursor. Screenshots (CLI pointer, TooltipService.debug_pointer) get the images drawn in the frame.

var _key := ""  # current hardware cursor ("" = OS default)
var _scale := 0.0
var _canvas: Node2D
var _shown: Array = []  # images drawn for the CLI pointer
var _at := Vector2.ZERO


## Cursor images for an armed state, [icon] or [icon, addition] (img/ paths), [] = no armed cursor.
## state: weapon_slot (armed weapon slot, -1 = none), weapon_auto (autofire XOR Shift), teleport (TeleporterRule
## mode: 1 send, 2 retrieve, 0 none), mind (armed), hack (armed), valid (pointer over a room it can target).
## OnRenderCombat order: an armed weapon first, else the teleporter, mind control, hacking.
static func images(state: Dictionary) -> Array[String]:
	var valid: bool = state.get("valid", false)
	var slot: int = state.get("weapon_slot", -1)
	if slot >= 0:
		# aiming_required = slot + 1 + 4 × (autofire XOR Shift): mouse_crosshairs2_N (red, numbered) or
		# mouse_crosshairs3_N (yellow), plus the pointer triangle: white mouse_crosshairs.png over a target room
		# (potentialAiming valid), else red _valid / yellow _valid2 (sic: the "valid" files are the invalid look).
		var auto: bool = state.get("weapon_auto", false)
		var n := clampi(slot, 0, 3) + 1
		var add := "" if valid else ("_valid2" if auto else "_valid")
		return ["img/mouse/mouse_crosshairs%d_%d.png" % [3 if auto else 2, n],
			"img/mouse/mouse_crosshairs%s.png" % add]
	var tp: int = state.get("teleport", 0)
	if tp == 1:  # send: white over a room (SetSilentValid when selectedRoom != -1), red elsewhere
		return ["img/mouse/mouse_teleport_out%d.png" % (1 if valid else 2)]
	if tp == 2:  # retrieve
		return ["img/mouse/mouse_teleport_in%d.png" % (1 if valid else 2)]
	if state.get("mind", false):  # white mouse_mind over a room it can target, red mouse_mind_valid elsewhere
		return ["img/mouse/mouse_mind.png" if valid else "img/mouse/mouse_mind_valid.png"]
	if state.get("hack", false):  # one image whatever the pointer is over (no valid variant)
		return ["img/mouse/mouse_hacking.png"]
	return []


## The images flattened into one 32×32 cursor (both blitted at the pointer, the addition on top).
static func compose(paths: Array) -> Image:
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for p in paths:
		var tex := FtlData.texture(p)
		if tex == null:
			continue
		var src := tex.get_image()
		if src == null:
			continue
		src.convert(Image.FORMAT_RGBA8)
		img.blend_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i.ZERO)
	return img


func _ready() -> void:
	layer = 128
	_canvas = Node2D.new()
	_canvas.draw.connect(_draw_cli)
	add_child(_canvas)


func _exit_tree() -> void:
	if _key != "":
		Input.set_custom_mouse_cursor(null)
		_key = ""


## Called every frame by main.gd. `touch`: no cursor at all; `cli_pointer`: the CLI pointer (screenshots) or null.
func update(state: Dictionary, touch: bool, cli_pointer: Variant) -> void:
	var paths: Array[String] = []
	if not touch:
		paths = images(state)
	_set_hardware(paths)
	var shown: Array = paths if cli_pointer != null else []
	var at: Vector2 = cli_pointer if cli_pointer != null else Vector2.ZERO
	if shown != _shown or at != _at:
		_shown = shown
		_at = at
		_canvas.queue_redraw()


func _set_hardware(paths: Array[String]) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var k := get_tree().root.get_final_transform().get_scale().x if is_inside_tree() else 1.0
	var key := "|".join(paths)
	if key == _key and is_equal_approx(k, _scale):
		return
	_key = key
	_scale = k
	if paths.is_empty():
		Input.set_custom_mouse_cursor(null)
		return
	var img := compose(paths)
	# The frame is drawn scaled to the window: the cursor follows (nearest at integer scales, like the frame blit).
	var n := clampi(int(round(32.0 * k)), 16, 256)
	if n != 32:
		var integer := is_equal_approx(k, round(k))
		img.resize(n, n, Image.INTERPOLATE_NEAREST if integer else Image.INTERPOLATE_BILINEAR)
	Input.set_custom_mouse_cursor(ImageTexture.create_from_image(img), Input.CURSOR_ARROW, Vector2.ZERO)


func _draw_cli() -> void:
	for p in _shown:
		var tex := FtlData.texture(p)
		if tex != null:
			_canvas.draw_texture(tex, _at)
