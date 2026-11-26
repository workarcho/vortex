extends RefCounted
## QoL "Out of danger insta heal" (rules/qol_plan.md; hooks: rules/hooks.md). While the player ship is out of danger
## and has a working healing system, every own crew member aboard is healed to full at once, every unpaused frame
## (hook `sim_tick`), so crew that come back aboard or get hurt later in a safe state are healed too.
##
## - Working healer: a medbay or a clonebay (it heals crew on jumps too) with effective power > 0 (powered, not fully
##   damaged or ionized) and not being actively hacked.
## - Out of danger (`danger` returns ""): no hostile ship (RunState.has_hostile: none, destroyed, surrender accepted,
##   escaped; outside a run: no living hostile ship in the combat that is not jumping away), no dangerous environment
##   (HazardRule.is_dangerous: sun, pulsar, ASB aimed at us, asteroids; plus an ion storm), no fire, no breach, no
##   intruders aboard (boarders, a mind-controlled enemy).
## - Healed: alive, player-owned crew aboard the player ship (not intruders elsewhere: a boarding party is healed once
##   it is back), never crew drones, the dead or crew waiting in the clone queue (not alive).

const GROUP := "qol_insta_heal"
const HEAL_ON := "qol.insta_heal.on"

var qol: Object  # the QoL entry (settings)
var _run: WeakRef = null  # the current run (run_started / run_loaded); null outside a run
var healed := 0  # tests: crew healed by the last tick


func _init(q: Object) -> void:
	qol = q


func enabled() -> bool:
	return qol.settings.on(HEAL_ON)


func set_run(r: RunState) -> void:
	_run = weakref(r) if r != null else null


func run() -> RunState:
	return _run.get_ref() as RunState if _run != null else null


## The ship's medbay or clonebay can heal now.
static func healer_ok(me: ShipState) -> bool:
	for id in ["medbay", "clonebay"]:
		var s := me.sys(id)
		if s != null and not s.hacked and s.effective_power() > 0:
			return true
	return false


static func _count(d: Dictionary) -> int:
	var n := 0
	for k in d:
		n += (d[k] as Dictionary).size() if d[k] is Dictionary else 1
	return n


## Why the player ship is in danger ("" = out of danger): "enemy", "hazard", "fire", "breach" or "intruders".
## `r` = the run (null outside one); `others` = the other ships in the combat.
static func danger(me: ShipState, r: RunState, others: Array) -> String:
	if r != null:
		if r.has_hostile():
			return "enemy"
		if r.hazard != null and (r.hazard.is_dangerous() or r.hazard.has_env(HazardRule.Env.STORM)):
			return "hazard"
	else:
		for o: ShipState in others:
			if o != null and o != me and o.hostile and not o.is_destroyed() and not o.jumping:
				return "enemy"
	if _count(me.fires) > 0:
		return "fire"
	if _count(me.breaches) > 0:
		return "breach"
	for c in me.crew:
		if c.is_alive() and (c.is_intruder(me) or not c.player_owned):
			return "intruders"
	return ""


## Heals every eligible crew member of `me` to full; returns how many were hurt.
static func heal_all(me: ShipState) -> int:
	var n := 0
	for c in me.crew:
		if c.is_alive() and c.player_owned and not c.is_intruder(me) and not c.is_drone() and c.hp < c.max_hp:
			c.hp = c.max_hp
			n += 1
	return n


## One check for `me` (every frame; tests call it directly).
func check(me: ShipState, others: Array) -> int:
	healed = 0
	if not enabled() or me == null or me.is_destroyed() or not healer_ok(me):
		return 0
	if danger(me, run(), others) != "":
		return 0
	healed = heal_all(me)
	return healed


## Hook `sim_tick` (every unpaused simulation step).
func sim_tick(combat: Combat, _seconds: float) -> void:
	if not enabled():
		return
	var me: ShipState = null
	var others := []
	for s in combat.spaces:
		if s.ship.is_player:
			me = s.ship
		else:
			others.append(s.ship)
	check(me, others)
