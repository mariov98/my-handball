extends RefCounted
class_name ActionContextResolver

## Maps raw input intention + match world → ActionRequest (Arch §7.1 / CTRL-002).
## Same keys (pass/shoot/dribble/jump) resolve differently with/without possession.

## Build a request. `world` keys (all optional):
## - match_live: bool
## - ball: Ball
## - charging: bool
## - sim_time_s: float
## - direction: Vector3
## - strength: float
## - target: Player
## - source: ActionRequest.Source
static func resolve(intent: int, player: Player, world: Dictionary = {}) -> ActionRequest:
	var req := ActionRequest.new()
	req.player = player
	req.intent_kind = intent
	req.source = int(world.get("source", ActionRequest.Source.HUMAN))
	req.sim_time_s = float(world.get("sim_time_s", 0.0))
	req.direction = world.get("direction", Vector3.ZERO) as Vector3
	req.strength = float(world.get("strength", 1.0))
	req.target = world.get("target", null) as Player

	var ball: Ball = world.get("ball", null) as Ball
	var match_live := bool(world.get("match_live", true))
	var charging := bool(world.get("charging", false))
	var has_possession := _has_possession(player, ball)
	var on_floor := player != null and player.is_on_floor()
	var frozen := player != null and player.match_frozen
	var faking := player != null and player.has_method("is_faking") and player.is_faking()
	var diving := player != null and player.diving
	var on_bench := player != null and player.on_bench
	var excluded := player != null and player.excluded
	var is_gk := player != null and player.is_goalkeeper
	var dribbling := player != null and player.dribbling

	req.context = {
		"match_live": match_live,
		"has_possession": has_possession,
		"on_floor": on_floor,
		"frozen": frozen,
		"faking": faking,
		"diving": diving,
		"on_bench": on_bench,
		"excluded": excluded,
		"is_goalkeeper": is_gk,
		"dribbling": dribbling,
		"charging": charging,
		"ball_ok": ball != null,
	}

	# Contextual mapping — offense actions without the ball become defensive NOOP.
	match intent:
		ActionRequest.Kind.PASS, ActionRequest.Kind.SHOOT, ActionRequest.Kind.DRIBBLE:
			if has_possession:
				req.resolved_kind = intent
			else:
				req.resolved_kind = ActionRequest.Kind.NOOP
				req.context["defensive_noop"] = true
		ActionRequest.Kind.JUMP:
			# Jump is legal with or without possession (hop vs jump-shot craft).
			req.resolved_kind = ActionRequest.Kind.JUMP
		_:
			req.resolved_kind = ActionRequest.Kind.NOOP

	return req


static func _has_possession(player: Player, ball: Ball) -> bool:
	if player == null or not player.has_ball:
		return false
	if ball == null:
		return player.has_ball
	return ball.carrier == player
