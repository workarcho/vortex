extends RefCounted
## QoL "Instant cloning" (rules/qol_plan.md; hooks: rules/hooks.md). The clonebay twin of "Out of danger insta heal"
## (insta_heal.gd, whose danger check it reuses): while the player ship is out of danger and its clonebay works, the
## crew waiting in the clone queue are cloned at once instead of after the clone time (hook `sim_tick`).
##
## - Working clonebay: installed, effective power > 0 (powered, not fully damaged or ionized) and not being actively
##   hacked (ClonebayRule.clone_power > 0).
## - Out of danger: InstaHeal.danger (no hostile ship, no dangerous environment, no fire, breach or intruders).
## - Only the waiting time is skipped: the clone timer is completed, so the engine's own ClonebayRule.tick clones on
##   the next step exactly as vanilla does (full health, skill loss, placement in the clonebay room, sound, hook
##   `crew_cloned`, a full room keeps the crew waiting). One crew member per simulation step (the engine clones one
##   at a time), so a whole queue is back within a few frames. Dead crew enter the queue when their death animation
##   ends (ClonebayRule.collect_dead), as always.

const InstaHeal := preload("insta_heal.gd")

const GROUP := "qol_insta_clone"
const CLONE_ON := "qol.insta_clone.on"

var qol: Object  # the QoL entry (settings; insta_heal.run() is the current run)
var hurried := false  # tests: the last check completed the clone timer


func _init(q: Object) -> void:
	qol = q


func enabled() -> bool:
	return qol.settings.on(CLONE_ON)


## The ship's clonebay can clone now.
static func cloner_ok(me: ShipState) -> bool:
	return me.sys("clonebay") != null and ClonebayRule.clone_power(me) > 0


## Completes the clone timer of `me`'s clonebay (the next ClonebayRule.tick clones the first queued crew).
static func hurry(me: ShipState) -> void:
	var cb := me.sys("clonebay")
	var goal := ClonebayRule.clone_time(ClonebayRule.clone_power(me))
	cb.timer_goal = goal
	cb.timer = goal


## One check for `me` (every frame; tests call it directly). True when the timer was completed.
func check(me: ShipState, others: Array) -> bool:
	hurried = false
	if not enabled() or me == null or me.is_destroyed() or me.clone_queue.is_empty() or not cloner_ok(me):
		return false
	if InstaHeal.danger(me, qol.insta_heal.run(), others) != "":
		return false
	hurry(me)
	hurried = true
	return true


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
