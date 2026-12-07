extends RefCounted
class_name ChargeOrchestration

## Shot charge begin/tick/cancel/release bookkeeping peeled from MatchController (Arch §7).
## Owns charge active / held time / pass-suppress flags. ShotPassOrchestration sequences
## try_shoot / try_pass after take_release; MatchController still gates ActionPipeline
## and presentation via thin callbacks.
## Zero feel change — extract + delegate only. Does not rewrite ShotCraft math.

## True while the human is holding a shoot-charge windup.
var charging: bool = false
## Seconds the shoot action has been held this charge.
var held_s: float = 0.0
## After a pass (or fake) steals the hold, ignore shoot until shoot is released.
var pass_suppress_shoot: bool = false


## Start a new charge (SHOOT_PRESS after ActionPipeline gate).
func begin() -> void:
	charging = true
	held_s = 0.0


## Clear pass→shoot latch once the shoot button is fully up.
func clear_suppress_if_shoot_up() -> void:
	if pass_suppress_shoot and not Input.is_action_pressed("shoot"):
		pass_suppress_shoot = false


## Tick charge while LIVE. Returns:
## - "idle" — not charging
## - "hold" — still holding; held_s advanced (caller applies charge motion)
## - "cancel" — lost ball / fake / suppress / not live (caller should cancel)
## - "release" — shoot released; caller should release charged shot
func tick(delta: float, match_live: bool, player: Player) -> String:
	clear_suppress_if_shoot_up()
	if not charging:
		return "idle"
	if not match_live or player == null or not player.has_ball:
		return "cancel"
	if pass_suppress_shoot or player.is_faking():
		return "cancel"
	if Input.is_action_pressed("shoot"):
		held_s += delta
		return "hold"
	# Released outside _unhandled_input (e.g. focus loss) — still fire.
	return "release"


## Abort charge bookkeeping. Returns true when a charge was actually active.
func cancel() -> bool:
	var was_charging := charging
	charging = false
	held_s = 0.0
	return was_charging


## Take held time for release. Returns held_s (>= 0) when a shot should fire,
## or -1.0 when there was nothing to release (or suppress forced a cancel).
## Caller must clear shoot-goal aim / call try_shoot; this only owns charge flags.
func take_release() -> float:
	if not charging:
		return -1.0
	if pass_suppress_shoot:
		cancel()
		return -1.0
	var held := held_s
	charging = false
	held_s = 0.0
	return held


## Mark that pass/fake stole the hold so release cannot fire a shot.
func suppress_until_shoot_up() -> void:
	pass_suppress_shoot = true


## SHOOT_RELEASE clears the pass-suppress latch.
func clear_suppress() -> void:
	pass_suppress_shoot = false
