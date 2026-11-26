class_name PauseMenuView
extends Control
## The in-game Esc menu (MenuScreen, rules/main_menu.md §6). `optionsUI/escape_main.png` (162×295) at `layout()`
## (English: (414,213)); seven TextButtons (cornerInset 4) font 62 at position + (17, 18 / 69 / 106 / 143 /
## 180 / 217 / 254): CONTINUE, MAIN MENU, HANGAR, RESTART, OPTIONS, CONTROLS, SAVE+QUIT [exe]. Width: menuWidth − 34,
## menuWidth = max(162, widest label (font 62) + 40) (MenuScreen::OnLanguageChange); the box art is drawn in three
## parts (left 81 px, texel column 81 stretched to menuWidth − 161, right 80 px; MenuScreen::OnRender). The plates
## fill the dark slots of the art (4 px inside them); the art's slots are the buttons' dark rims. Status boxes
## (`info_difficulty.png`, `info_dlc.png` 3 px apart, `info_achievements.png` below): labels font 13 COLOR_BUTTON_ON
## at +16, values font 62 COLOR_BUTTON_TEXT at +40, "Current Ship Achievements" at +90, ship achievements in
## the box (64 px ×3, then the 32 px victory / quest markers) [exe]; positions from MenuScreen::OnLanguageChange
## (`layout`, English: status (614,243), icons from (636,362) 71 px apart). Commands go out through `command(name)`; the owner (main.gd) acts on them.
## Save+Quit quits to the main menu (no save system yet); Controls shows a placeholder line.
## HANGAR / RESTART ask first (MenuScreen::MouseClick / OnTouch: commands 0, 2 and 6 store `tempCommand` and open
## `confirmDialog`, a ConfirmWindow with `confirm_end_game` "Are you sure? All progress will be lost.", min width 300,
## auto-centred, YES / NO; while it is open every click / hover goes to it, YES sends the stored command, NO drops it;
## MenuScreen::Open closes it, and Esc closes the whole menu [exe]).

signal command(name: String)

const CONFIRM_COMMANDS := ["hangar", "reset"]  # MenuScreen commands 6 / 0 (2 has no button in this menu)

const POS := Vector2(414, 213)  # layout().pos with the English texts (matches the 1.6.9 1280×720 shot)
const BUTTON_Y := [18, 69, 106, 143, 180, 217, 254]
const NAMES := ["continue", "mainmenu", "hangar", "reset", "options", "controls", "save"]
const STATUS := Vector2(614, 243)  # layout().status, English
const ACH_AT := Vector2(636, 362)  # first ship achievement icon, English (layout)

var difficulty := 1
var ae := true
var ship_id := 0
var ship_bp := ""  # the run's ship blueprint (its class fills the victory / quest marker tooltips)
var hover := ""
var buttons := {}
var message := ""
var confirm: ConfirmWindow  # confirmDialog (`confirm_end_game`), drawn over the menu in its frame coordinates
var pending := ""  # tempCommand: the command waiting for the confirm's YES ("" = none)


func _ready() -> void:
	position = Vector2.ZERO
	size = HudLayout.FRAME
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	_ensure_confirm()


func _ensure_confirm() -> void:
	if confirm != null:
		return
	confirm = ConfirmWindow.new("confirm_end_game", 300)
	confirm.visible = false
	add_child(confirm)


## Opens / closes the confirm. While it is open MenuScreen::OnRender draws the menu under GL_SetColorTint
## (0.5, 0.5, 0.5, 1) (consts 0x830010..1c) and the confirm untinted (GL_RemoveColorTint first).
func _show_confirm(on: bool) -> void:
	_ensure_confirm()
	confirm.visible = on
	self_modulate = Color(0.5, 0.5, 0.5, 1.0) if on else Color.WHITE
	queue_redraw()


## The end-game confirm is open (HANGAR / RESTART pressed, not answered yet).
func confirming() -> bool:
	return confirm != null and confirm.visible


func open(diff: int, ae_on: bool, ship_blueprint: String) -> void:
	difficulty = diff
	ae = ae_on
	ship_id = maxi(0, TitleState.SHIP_BLUEPRINTS.find(ship_blueprint.trim_suffix("_2").trim_suffix("_3")))
	ship_bp = ship_blueprint
	visible = true
	hover = ""
	message = ""
	_build()
	_show_confirm(false)  # MenuScreen::Open: ConfirmWindow::Close, tempCommand = -1
	pending = ""
	queue_redraw()


## MenuScreen::OnLanguageChange: the menu box width (the art's 162 px, wider for long labels).
## MenuScreen::OnLanguageChange @ 004fc670 [exe]: difficultyWidth = max(value (font 62) + 30, label (font 13) + 34,
## 145 = info_difficulty width), dlcWidth likewise (info_dlc); extra = dlc + 3 + difficulty − 293 (info_achievements
## width), rounded up to a multiple of 10 (the round-up split half / half onto the two widths); achWidth = 293 +
## extra; position = (660 − (achWidth + 38 + menuWidth) / 2, 360 − 295 / 2); statusPosition = (position.x + 38 +
## menuWidth, 390 − 295 / 2). Text widths = easy_measureWidth (FtlData.ftl_text_width).
func layout() -> Dictionary:
	var diff_id: String = ["easy_button", "normal_button", "hard_button"][clampi(difficulty, 0, 2)]
	var dw := maxi(maxi(FtlData.ftl_text_width(62, FtlData.tr_id(diff_id)) + 30,
		FtlData.ftl_text_width(13, FtlData.tr_id("menu_status_difficulty")) + 34), 145)
	var aw := maxi(maxi(FtlData.ftl_text_width(62, FtlData.tr_id("advanced_on_button" if ae else "advanced_off_button"))
		+ 30, FtlData.ftl_text_width(13, FtlData.tr_id("menu_status_ae_content")) + 34), 145)
	var extra := aw + 3 + dw - 293
	if extra % 10 != 0:
		var need := 10 - extra % 10
		extra += need
		dw += need >> 1
		aw += need - (need >> 1)
	var mw := menu_width()
	var half := (293 + extra + 38 + mw) / 2
	var pos := Vector2(660 - half, 360 - 295 / 2)
	var status := Vector2(pos.x + 38 + mw, 390 - 295 / 2)
	return {"pos": pos, "status": status, "dw": dw, "aw": aw, "achw": 293 + extra, "extra": extra}


## Touch window scale (WindowScale): the menu box, the status / achievement boxes and the message line.
func touch_group() -> Rect2:
	var lay := layout()
	var pos: Vector2 = lay.pos
	var st: Vector2 = lay.status
	var r := Rect2(pos, Vector2(menu_width(), 295)).merge(Rect2(st, Vector2(int(lay.achw), 74 + 129)))
	return r.merge(Rect2(r.position.x, 505, r.size.x, 35)) if message != "" else r


static func menu_width() -> int:
	var w := 162
	for nm in NAMES:
		w = maxi(w, roundi(FtlData.ftl_text_width(62, FtlData.tr_id("escape_" + nm))) + 40)
	return w


func _build() -> void:
	buttons.clear()
	var mw := menu_width()
	for i in NAMES.size():
		buttons[NAMES[i]] = {"rect": Rect2(layout().pos + Vector2(17, BUTTON_Y[i]), Vector2(mw - 34, 24)),
			"label": FtlData.tr_id("escape_" + NAMES[i]), "font": 62, "corner": 4}


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var h := "" if confirming() else MenuDraw.button_at(buttons, e.position)  # the confirm takes the hover
		if h != hover and h != "":
			FtlData.play("hoverBeep")
		hover = h
		queue_redraw()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
		click(e.position)
	accept_event()


func _unhandled_key_input(e: InputEvent) -> void:
	if visible and e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_send("continue")


## A press at `p` (frame coordinates). Returns the menu button hit ("" none); with the confirm open, "confirm_yes" /
## "confirm_no" for its buttons ("" elsewhere: it stays open).
func click(p: Vector2) -> String:
	if confirming():
		var r := confirm.click(p)
		if r < 0:
			return ""
		_show_confirm(false)
		var c := pending
		pending = ""
		if r == 1:
			_send(c)
		queue_redraw()
		return "confirm_yes" if r == 1 else "confirm_no"
	var nm := MenuDraw.button_at(buttons, p)
	if nm == "controls":
		message = "Controls screen is not implemented yet."
		queue_redraw()
	elif CONFIRM_COMMANDS.has(nm):
		_ensure_confirm()
		pending = nm
		_show_confirm(true)
		hover = ""
		queue_redraw()
	elif nm != "":
		_send(nm)
	return nm


## MenuScreen::OnLanguageChange icon places [exe]: from statusPosition + (22 + (extra + 3) / 6, 119), the 64 px
## icons (extra + 1) / 3 + 71 apart, then the 32 px victory marker at (statusPosition.x + 245 + extra, + 34) and the
## quest marker 34 px above it; their `dimension` (64 / 32) as hit rects.
func achievement_rects(achs: Array) -> Array:
	var out := []
	var lay := layout()
	var e: int = lay.extra
	var first: Vector2 = lay.status + Vector2(22 + (e + 3) / 6, 119)
	for i in achs.size():
		var p := first + Vector2(((e + 1) / 3 + 71) * i, 0) if i < 3 \
			else Vector2(lay.status.x + 245 + e, first.y + (34 if i == 3 else 0))
		var d := float(achs[i].get("dim", 64))
		out.append(Rect2(p, Vector2(d, d)))
	return out


var ach_hover := -1  # MenuScreen::selectedAch


func _process(_d: float) -> void:
	if is_visible_in_tree():
		hover_tooltips(TooltipService.local_pointer(self))


## MenuScreen::MouseMove (not while the end-game confirm is open): the current ship's achievement icon strictly
## under the pointer gets AchievementTracker::SetTooltip (instant). Touch: while the finger is held
## (TooltipService). Returns the requested tooltip text ("" none).
func hover_tooltips(m: Vector2) -> String:
	var h := -1
	if not confirming():
		var achs := MenuDraw.ship_achievements(ship_id)
		h = MenuDraw.achievement_hover(self, achs, achievement_rects(achs), m,
			ship_bp if ship_bp != "" else String(TitleState.SHIP_BLUEPRINTS[ship_id]))
	if h != ach_hover:
		ach_hover = h
		queue_redraw()
	return TooltipService.text


func _send(nm: String) -> void:
	if nm == "continue":
		visible = false
		if confirm != null:
			_show_confirm(false)  # Esc closes the whole menu, the confirm with it
		pending = ""
	command.emit(nm)


func _draw() -> void:
	draw_rect(HudLayout.cover_rect(self, TooltipService.touch), Color(0, 0, 0, 0.6))
	var mt := FtlData.texture("img/optionsUI/escape_main.png")
	var lay := layout()
	var st: Vector2 = lay.status
	if mt:
		MenuDraw.slices(self, mt, lay.pos, [[0, 81, 81], [81, 1, menu_width() - 161], [82, 80, 80]])
	for nm in buttons:
		MenuDraw.text_button(self, buttons[nm], hover == nm)
	# Status boxes: difficulty | AE content (difficultyWidth / dlcWidth wide, 72 high), then the achievement box
	# (achWidth: 132 px | 10 px column repeated | the last 151 px, at statusPosition + (0, 74)).
	var dw: int = lay.dw
	var aw: int = lay.aw
	var achw: int = lay.achw
	_box(FtlData.texture("img/optionsUI/info_difficulty.png"), Rect2(st, Vector2(dw, 72)))
	_box(FtlData.texture("img/optionsUI/info_dlc.png"), Rect2(st + Vector2(dw + 3, 0), Vector2(aw, 72)))
	var abox := FtlData.texture("img/optionsUI/info_achievements.png")
	if abox:
		var tw := abox.get_width()
		var parts := [[0, 132, 132]]
		for _k in int(lay.extra) / 10 + 1:
			parts.append([132, 10, 10])
		parts.append([142, tw - 142, tw - 142])
		MenuDraw.slices(self, abox, st + Vector2(0, 74), parts)
	var on := MenuDraw.COL_ON
	FtlData.draw_ftl_text(self, 13, FtlData.tr_id("menu_status_difficulty"), st + Vector2((dw + 1) / 2, 16), on,
		FtlFont.Align.CENTER)
	FtlData.draw_ftl_text(self, 13, FtlData.tr_id("menu_status_ae_content"),
		st + Vector2(dw + 3 + (aw + 1) / 2, 16), on, FtlFont.Align.CENTER)
	FtlData.draw_ftl_text(self, 13, FtlData.tr_id("menu_status_achievements"), st + Vector2((achw + 1) / 2, 90),
		on, FtlFont.Align.CENTER)
	var diff_id: String = ["easy_button", "normal_button", "hard_button"][clampi(difficulty, 0, 2)]
	FtlData.draw_ftl_text(self, 62, FtlData.tr_id(diff_id), st + Vector2((dw + 1) / 2, 40), MenuDraw.COL_TEXT,
		FtlFont.Align.CENTER)
	FtlData.draw_ftl_text(self, 62, FtlData.tr_id("advanced_on_button" if ae else "advanced_off_button"),
		st + Vector2(dw + 3 + (aw + 1) / 2, 40), MenuDraw.COL_TEXT, FtlFont.Align.CENTER)
	# MenuScreen::OnRender: CAchievement::OnRender(pos, style, showNew = true); style 1 / 0 for the 64 px icons,
	# 2 / 3 for the markers (hovered / not).
	var achs := MenuDraw.ship_achievements(ship_id)
	var rects := achievement_rects(achs)
	for i in achs.size():
		var style := (1 if ach_hover == i else 0) if i < 3 else (2 if ach_hover == i else 3)
		MenuDraw.draw_achievement(self, achs[i], rects[i].position, false, style, true)
	if message != "":
		FtlData.draw_ftl_text(self, 13, message, Vector2(490, 520), MenuDraw.COL_SELECT, FtlFont.Align.CENTER)


## A status box image drawn at `r` (its natural size for the English texts; wider boxes stretch [inferred]).
func _box(tex: Texture2D, r: Rect2) -> void:
	if tex == null:
		return
	if int(r.size.x) == tex.get_width():
		draw_texture(tex, r.position)
	else:
		draw_texture_rect(tex, r, false)
