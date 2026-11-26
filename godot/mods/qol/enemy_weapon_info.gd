extends RefCounted
## QoL "Enemy weapon info" (rules/qol_plan.md; hooks: rules/hooks.md). Pointing at a weapon mounted on an enemy
## ship's hull (its art, the one that fires; artillery included) shows a tooltip naming the weapon with its static
## blueprint stats: the title, the type, then the "Better info" stat groups (required power, charge time, shots,
## damage, shield piercing, ion / system / crew damage, stun, fire / breach / stun chances, ...). Nothing about the
## weapon's current state (charge, powered or not). PC: hover; touch: hold a finger on the art (TooltipService's
## long press), like every other combat tooltip. Crew under the pointer still win (their tooltip comes later).
## Hook `ship_tooltip` (main.gd, every frame the pointer is over a ship view) + `ShipView.weapon_at` (hit-test of
## the art as drawn: mount, slide, rotation, mirror).
## Screenshots: `--set=group:qol_enemy_weapons=true --pointer=X,Y` over the art.

const GROUP := "qol_enemy_weapons"
const TIP_ON := "qol.enemy_weapons.tooltip"
const KIND := &"enemy_weapon"  # TooltipService kind (the `tooltip` filter sees it)

var qol: Object  # the QoL entry (settings, texts, weapon_stat_groups)
var last_weapon: WeaponState = null  # tests: the weapon of the last tooltip requested


func _init(q: Object) -> void:
	qol = q


func enabled() -> bool:
	return qol.settings.on(TIP_ON)


## Hook `ship_tooltip`: the pointer is over `ship`'s view at ship point `p`.
func ship_tooltip(ship: ShipState, p: Vector2, view: ShipView) -> void:
	last_weapon = null
	if not enabled() or ship == null or ship.is_player or view == null:
		return
	var w := view.weapon_at(p)
	if w == null or w.bp.is_empty():
		return
	var t := text(w.bp, TooltipText.ae)
	if t == "":
		return
	last_weapon = w
	TooltipService.request(t, {"title": title(w.bp), "kind": KIND, "source": view,
		"ctx": {"weapon": w, "ship": ship}})


static func title(bp: Dictionary) -> String:
	var t := String(bp.get("title", ""))
	return t if t != "" else String(bp.get("name", ""))


## "Type: X" (vanilla wording of the type: Laser / Ion / Beam / Missile / Bomb / Flak / Crystal), then the stat
## groups separated by blank lines.
func text(bp: Dictionary, ae := true) -> String:
	if bp.is_empty():
		return ""
	var parts := PackedStringArray([qol.qt("qol_ewi_type", type_name(bp))])
	for g in qol.weapon_stat_groups(bp, ae):
		parts.append("\n".join(PackedStringArray(g)))
	return "\n\n".join(parts)


func type_name(bp: Dictionary) -> String:
	var ty := String(bp.get("type", "LASER")).strip_edges().to_lower()
	if ty == "laser" and int(bp.get("ion", 0)) > 0:
		ty = "ion"
	elif ty == "missiles" and int(bp.get("missiles", 0)) <= 0:
		ty = "crystal"
	var key := "qol_cmp_type_" + ty
	var t: String = qol.qt(key)
	return t if t != key else ty.capitalize()
