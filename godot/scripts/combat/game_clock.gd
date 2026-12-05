class_name GameClock
extends RefCounted
## FTL's clock (rules/timing_and_projectiles.md): everything advances by a per-frame "factor".
##
## Engine.time_scale (1 in vanilla; the QoL "Game speed" mod sets 0.5 .. 3) scales every process / physics delta
## Godot hands out. The MAX_FACTOR clip guards one real frame (a hitch), so it is applied to the unscaled frame time
## and the time scale then multiplies the clipped step: at N× the world runs exactly N times as fast, also for the
## clocks stepped from `_process` (FTL drive, hazards, escape timer), where a scaled 60 fps frame at 2× (1/30 s ->
## factor 0.53) used to be clipped to 0.5 (1.875×).

const BASE := 16.0
const MAX_FACTOR := 0.5


static func factor(delta_seconds: float, speed_level := 0) -> float:
	var ts := Engine.time_scale
	if ts <= 0.0:
		return 0.0
	return minf(delta_seconds / ts * (BASE + 7.0 * speed_level), MAX_FACTOR) * ts


## The real (unscaled) length of a `_process` delta: HUD timers (tooltip delay, button flashes, warning blinks,
## popups) keep their pace whatever the game speed, like vanilla's interface.
static func real_delta(delta_seconds: float) -> float:
	var ts := Engine.time_scale
	return delta_seconds / ts if ts > 0.0 else delta_seconds
