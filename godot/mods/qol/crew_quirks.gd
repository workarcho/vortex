extends RefCounted
## QoL "Better info": crew race quirks (rules/qol_plan.md; hooks: rules/hooks.md). Pointing at (touch: holding a
## finger on) a crew member, on either ship (tooltip kind `crew_room`) or in the crew list (`crew_box`), appends what
## its race does differently, one short line per quirk (filter `tooltip`). Only the quirks, never the race
## description. Values come from the race stats the game models (CrewMember constants / methods, rules/races.md), so
## the lines follow the rules: health, move / repair / fire-fighting speed and combat damage relative to a human,
## fire immunity, oxygen, suffocation, lockdown, zoltan power and death blast, slug telepathy, human skill caps.
## Crew drones show nothing (no race). Texts: text_qol.xml `qol_q_*`.

const GROUP := "qol_info"
const QUIRKS_ON := "qol.info.crew_quirks"
const BASE_HP := 100.0  # a human's max health (CrewMember default)
const KINDS := [&"crew_box", &"crew_room"]

var qol: Object  # the QoL entry (settings, texts)


func _init(q: Object) -> void:
	qol = q


func enabled() -> bool:
	return qol.settings.on(QUIRKS_ON)


## "+50%"-style percentage of a multiplier against its base, as a positive whole number.
static func pct(v: float, base: float) -> int:
	return roundi(absf(v / base - 1.0) * 100.0)


## The quirk lines of a race ([] for a race without any, e.g. a crew drone's animation set).
func quirks(race: String) -> PackedStringArray:
	var out := PackedStringArray()
	if race in CrewMember.DRONE_HP or race == "battle":
		return out
	var probe := CrewMember.new(race, true)  # the modelled race behaviour (can_burn, ...), never placed anywhere
	var hp: float = CrewMember.RACE_HP.get(race, BASE_HP)
	if hp != BASE_HP:
		out.append(qol.qt("qol_q_hp_more" if hp > BASE_HP else "qol_q_hp_less", int(hp), pct(hp, BASE_HP)))
	var sp: float = CrewMember.RACE_SPEED.get(race, 1.0)
	if sp != 1.0:
		out.append(qol.qt("qol_q_fast" if sp > 1.0 else "qol_q_slow", pct(sp, 1.0)))
	var rp: float = CrewMember.RACE_REPAIR.get(race, 1.0)
	if rp != 1.0:
		out.append(qol.qt("qol_q_repair_fast" if rp > 1.0 else "qol_q_repair_slow", pct(rp, 1.0)))
	var ff: float = CrewMember.RACE_FIRE.get(race, CrewMember.DEFAULT_FIRE_MULT)
	if ff != CrewMember.DEFAULT_FIRE_MULT:
		out.append(qol.qt("qol_q_fire_fast" if ff > CrewMember.DEFAULT_FIRE_MULT else "qol_q_fire_slow",
			pct(ff, CrewMember.DEFAULT_FIRE_MULT)))
	var dm: float = CrewMember.RACE_DAMAGE.get(race, 1.0)
	if dm != 1.0:
		out.append(qol.qt("qol_q_damage_more" if dm > 1.0 else "qol_q_damage_less", pct(dm, 1.0)))
	if not probe.can_burn():
		out.append(qol.qt("qol_q_fireproof"))
	if not probe.can_suffocate():
		out.append(qol.qt("qol_q_no_oxygen"))
	elif probe.suffocation_mult() != 1.0:
		out.append(qol.qt("qol_q_suffocation_less" if probe.suffocation_mult() < 1.0 else "qol_q_suffocation_more",
			pct(probe.suffocation_mult(), 1.0)))
	if race == "anaerobic":  # ShipEnvironment.lanius_per_room: one breach of air loss per lanius
		out.append(qol.qt("qol_q_drain"))
	if probe.has_power():  # crystal lockdown
		out.append(qol.qt("qol_q_lockdown", int(CrewMember.LOCKDOWN_COOLDOWN)))
	if race == "energy":  # ShipState.update_bonus_power / zoltan_blast
		out.append(qol.qt("qol_q_power"))
		out.append(qol.qt("qol_q_blast", int(CrewMember.ZOLTAN_BLAST)))
	if probe.is_telepathic():
		out.append(qol.qt("qol_q_telepathy"))
		out.append(qol.qt("qol_q_mind_immune"))
	if race == "human":  # lower skill caps: fewer points per level
		var a := 0
		var b := 0
		for s in CrewMember.SKILLS:
			a += int(CrewMember.HUMAN_SKILL_CAPS[s])
			b += int(CrewMember.SKILL_CAPS[s])
		out.append(qol.qt("qol_q_learn", pct(a, b)))
	return out


## The block appended to a tooltip about `list` (crew members): one race -> its lines; several races -> a
## "<Race>:" title before each race's lines. "" when nothing to add.
func block(list: Array) -> String:
	var races := []
	for c in list:
		if c is CrewMember and not c.is_drone() and not c.race in races:
			races.append(c.race)
	var parts := PackedStringArray()
	for r in races:
		var q := quirks(r)
		if q.is_empty():
			continue
		if races.size() > 1:
			var title := FtlData.tr_id("crew_%s_title" % r)
			q.insert(0, qol.qt("qol_q_title", title if title != "crew_%s_title" % r else r.capitalize()))
		parts.append("\n".join(q))
	return "\n\n".join(parts)


## Filter `tooltip` (text, source, kind, ctx): crew tooltips get the quirk block after a blank line.
func tooltip(text: Variant, _source: Variant, kind: StringName, ctx: Dictionary) -> Variant:
	if not kind in KINDS or not enabled():
		return null
	var list: Array = ctx.get("crew", []) if ctx.get("crew") is Array else [ctx.get("crew")]
	var b := block(list)
	if b == "":
		return null
	return String(text) + "\n\n" + b
