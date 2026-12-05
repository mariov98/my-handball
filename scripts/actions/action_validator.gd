extends RefCounted
class_name ActionValidator

## Shared human/AI action gate (Arch §7.2 / TEC-011 / AI-008).
## Checks possibility, state, possession, and blocking actions — not craft math.

static func validate(req: ActionRequest) -> ActionResult:
	if req == null or req.player == null:
		return ActionResult.rejected(req, "no_player", "No player")

	var ctx := req.context
	if not bool(ctx.get("match_live", false)):
		return ActionResult.rejected(req, "not_live", "Match not live")

	if bool(ctx.get("frozen", false)) or bool(ctx.get("on_bench", false)) or bool(ctx.get("excluded", false)):
		return ActionResult.rejected(req, "player_unavailable", "Player unavailable")

	# Contextual defensive no-op: input acknowledged, nothing to execute.
	if req.resolved_kind == ActionRequest.Kind.NOOP:
		if bool(ctx.get("defensive_noop", false)):
			return ActionResult.accepted(req, "defensive_noop", "No possession")
		return ActionResult.rejected(req, "noop", "No action")

	match req.resolved_kind:
		ActionRequest.Kind.PASS:
			return _validate_pass(req)
		ActionRequest.Kind.SHOOT:
			return _validate_shoot(req)
		ActionRequest.Kind.JUMP:
			return _validate_jump(req)
		ActionRequest.Kind.DRIBBLE:
			return _validate_dribble(req)
	return ActionResult.rejected(req, "unknown_kind", "Unknown action")


static func _validate_pass(req: ActionRequest) -> ActionResult:
	if not bool(req.context.get("has_possession", false)):
		return ActionResult.rejected(req, "no_possession", "Need the ball to pass")
	if not bool(req.context.get("ball_ok", false)):
		return ActionResult.rejected(req, "no_ball", "Ball missing")
	if bool(req.context.get("faking", false)):
		return ActionResult.rejected(req, "faking", "Finish fake first")
	if bool(req.context.get("diving", false)):
		return ActionResult.rejected(req, "diving", "Cannot pass while diving")
	return ActionResult.accepted(req, "ok")


static func _validate_shoot(req: ActionRequest) -> ActionResult:
	if not bool(req.context.get("has_possession", false)):
		return ActionResult.rejected(req, "no_possession", "Need the ball to shoot")
	if not bool(req.context.get("ball_ok", false)):
		return ActionResult.rejected(req, "no_ball", "Ball missing")
	if bool(req.context.get("faking", false)):
		return ActionResult.rejected(req, "faking", "Finish fake first")
	if bool(req.context.get("diving", false)):
		return ActionResult.rejected(req, "diving", "Cannot shoot while diving")
	return ActionResult.accepted(req, "ok")


static func _validate_jump(req: ActionRequest) -> ActionResult:
	if bool(req.context.get("diving", false)):
		return ActionResult.rejected(req, "diving", "Cannot jump while diving")
	if not bool(req.context.get("on_floor", false)):
		return ActionResult.rejected(req, "airborne", "Already airborne")
	# Jump-shot plant already gathering — second jump input is delayed, not a hop.
	var p := req.player
	if (
		p != null
		and p.jump_shot_active
		and (
			p.jump_shot_phase == ShotCraft.JumpPhase.APPROACH
			or p.jump_shot_phase == ShotCraft.JumpPhase.PLANTED
		)
	):
		return ActionResult.delayed(req, "plant_hold", "Jump plant in progress")
	return ActionResult.accepted(req, "ok")


static func _validate_dribble(req: ActionRequest) -> ActionResult:
	if not bool(req.context.get("has_possession", false)):
		return ActionResult.rejected(req, "no_possession", "Need the ball to dribble")
	if bool(req.context.get("is_goalkeeper", false)):
		return ActionResult.rejected(req, "goalkeeper", "GK cannot dribble")
	if not bool(req.context.get("ball_ok", false)):
		return ActionResult.rejected(req, "no_ball", "Ball missing")
	if bool(req.context.get("faking", false)):
		return ActionResult.rejected(req, "faking", "Finish fake first")
	if bool(req.context.get("charging", false)):
		return ActionResult.rejected(req, "charging", "Shoot charge owns hands")
	# Already dribbling — accept as continue (resolver is idempotent).
	if bool(req.context.get("dribbling", false)):
		return ActionResult.accepted(req, "already_dribbling")
	return ActionResult.accepted(req, "ok")
