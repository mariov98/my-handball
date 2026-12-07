extends RefCounted
class_name CraftRouting

## PassCraft / ShotCraft / ThrowMotion wiring peeled from MatchController (Arch §7 / §14).
## Builds charged-shot release params and pass soft-lock / empty-cone toss routing.
## Charge state / shoot-cam live on ChargeOrchestration + ShootCamPresentation;
## try_shoot / try_pass sequencing lives on ShotPassOrchestration (calls through here).
## Zero feel change — extract + delegate only. Does not rewrite craft math contracts.

## Pass soft-lock: stick to last good teammate while they stay roughly in the aim cone.
var soft_lock: Player = null


## Build charged-shot release params (same math as prior MatchController path).
## `aim_base` is the pre-craft aim from MatchController._compute_aim.
## Returns: aim, impulse, up, meta, wing, jump_q, from.
static func build_charged_shot(
	player: Player,
	held_s: float,
	lob: bool,
	aim_base: Vector3,
	shoot_goal_aim_active: bool
) -> Dictionary:
	var charge := ShotCraft.charge_01(held_s)
	var aim := aim_base
	var wing := ThrowMotion.is_wing_finish_context(player)
	# Goal-plane aim (stick/mouse while charging) already encodes wing seed; don't re-warp.
	if wing and not shoot_goal_aim_active:
		aim = ThrowMotion.wing_aim_assist(player, aim)
	var from := player.global_position + Vector3(0, 1.2, 0)
	# Soft goal-mouth assist — stronger with charge / shoot-cam crosshair.
	if not lob:
		aim = ShotCraft.goal_mouth_assist(
			from,
			aim,
			player.team_id,
			charge,
			shoot_goal_aim_active
		)
	var jump_q := ShotCraft.jump_shot_quality(player)
	var impulse := ShotCraft.impulse_for_charge(charge, lob)
	var timed := ShotCraft.apply_jump_timing(aim, impulse, jump_q)
	aim = timed["aim"]
	impulse = timed["impulse"]
	# Phase F: timed sweet window stacks a small bonus on top of height sweet.
	if player.jump_shot_active:
		impulse = ShotCraft.apply_window_bonus(impulse, jump_q, player.jump_shot_air_s)
	# Phase G: low stamina softens accuracy (lateral scatter) and impulse slightly.
	# PLY-002: definition shooting/composure also nudge scatter (impulse scales in try_shoot).
	var acc := player.stamina_accuracy_mul()
	acc *= player.attr_shooting_accuracy_mul()
	if acc < 0.98:
		var scatter := (1.0 - acc) * 0.12
		aim += Vector3(
			randf_range(-scatter, scatter),
			randf_range(-scatter * 0.18, scatter * 0.12),
			randf_range(-scatter * 0.35, scatter * 0.35)
		)
		aim = aim.normalized()
		impulse *= lerpf(0.88, 1.0, acc)
	# Re-pull mildly after scatter so charged / crosshair shots stay skillful-but-fair.
	if not lob and charge >= 0.35:
		aim = ShotCraft.goal_mouth_assist(
			from,
			aim,
			player.team_id,
			charge * 0.55,
			shoot_goal_aim_active
		)
	var up := ShotCraft.release_up_bias(lob, shoot_goal_aim_active, jump_q)
	var meta := {
		"charge": charge,
		"lob": lob,
		"jump_quality": jump_q,
		"impulse": impulse,
		"jump_shot": player.jump_shot_active,
		"jump_air_s": player.jump_shot_air_s,
		"jump_phase": player.jump_shot_phase,
		"stamina": player.stamina_01(),
		"wing_shot": wing,
		"goal_assist": not lob,
	}
	return {
		"aim": aim,
		"impulse": impulse,
		"up": up,
		"meta": meta,
		"wing": wing,
		"jump_q": jump_q,
		"from": from,
	}


## Soft-lock aware best pass target via PassCraft.best_in_cone.
## Updates `soft_lock` the same way MatchController did.
func best_pass_target(passer: Player, roster: Array, aim_hint: Vector3 = Vector3.ZERO) -> Player:
	if passer == null:
		return null
	var aim := aim_hint
	if aim.length_squared() < 0.01:
		aim = passer.face_direction()
	var lock: Player = soft_lock
	if lock != null:
		if (
			lock.team_id != passer.team_id
			or lock.on_bench
			or lock.excluded
			or lock.match_frozen
			or lock == passer
		):
			lock = null
			soft_lock = null
	var best := PassCraft.best_in_cone(passer, roster, aim, passer.team_id, lock)
	if best != null:
		soft_lock = best as Player
	return best as Player


## Empty-cone soft toss along aim (never feels dead). Returns {toss, loft}.
static func empty_cone_toss(aim_hint: Vector3, pass_type: int) -> Dictionary:
	var toss := aim_hint.normalized()
	var loft := PassCraft.LOFT_MIN + 0.04
	match pass_type:
		PassCraft.PassType.LOB:
			toss.y = 0.35
			loft = PassCraft.LOB_LOFT_MIN
		PassCraft.PassType.BOUNCE:
			toss.y = -0.35
			loft = 0.0
		_:
			toss.y = 0.12
	return {"toss": toss.normalized(), "loft": loft}


## Seed goal-aim craft assists (wing + mouth) before projecting to the goal plane.
static func seed_goal_aim_direction(player: Player, aim: Vector3, from: Vector3, lob: bool) -> Vector3:
	var out := aim
	if ThrowMotion.is_wing_finish_context(player):
		out = ThrowMotion.wing_aim_assist(player, out)
	if not lob:
		out = ShotCraft.goal_mouth_assist(from, out, player.team_id, 0.55, true)
	return out


## Bias seed height toward mid-mouth (same clamp as prior MatchController path).
static func bias_seed_mouth_height(goal_aim: Vector3, lob: bool) -> Vector3:
	var out := goal_aim
	if not lob:
		out.y = clampf(
			lerpf(out.y, ShotCraft.MOUTH_Y_CENTER, 0.55),
			0.18,
			ShotCraft.MOUTH_Y_MAX
		)
	return out
