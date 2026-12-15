extends RefCounted
class_name PassCraft

## Phase A / F pass feel: light lead in an aim cone + flat / bounce / lob types.
## Shares the same throw release path as shots via Ball.release_and_shoot + pass meta.

enum PassType { FLAT = 0, BOUNCE = 1, LOB = 2 }

const IMPULSE_MIN := 8.5
const IMPULSE_MAX := 13.0
const LOB_IMPULSE_MIN := 7.5
const LOB_IMPULSE_MAX := 11.5
const BOUNCE_IMPULSE_MIN := 9.0
const BOUNCE_IMPULSE_MAX := 14.0
## Cosine of half-cone — ~83° each side so teammate soft-lock is easy (handball = many passes).
const CONE_DOT_MIN := 0.12
const MIN_DIST_M := 1.6
const MAX_DIST_M := 18.0
## Lead: fraction of estimated flight time × receiver planar speed.
const LEAD_TIME_SCALE := 0.88
const MAX_LEAD_M := 2.65
const LOFT_MIN := 0.08
const LOFT_MAX := 0.20
const LOB_LOFT_MIN := 0.30
const LOB_LOFT_MAX := 0.50
## Initial bounce toss is aimed at the floor; loft is applied on the redirect hop.
const BOUNCE_FLOOR_FRAC := 0.52
const BOUNCE_HOP_LOFT := 0.30
const BOUNCE_HOP_SPEED_SCALE := 0.94
## Soft-lock: blend toward cone target so aim still matters but lanes feel clear.
const ASSIST_BLEND := 0.72
## Soft in-flight steer toward intended receiver (keeps feel catchable, not magnetized).
const FLIGHT_STEER := 1.05
const FLIGHT_STEER_DIST := 5.6
const LOB_FLIGHT_STEER_DIST := 6.8
## Sticky catch planar radius while a pass is incoming (chest-anchored).
const CATCH_STICKY_RADIUS := 2.05
const CATCH_APPROACH_DOT := -0.22
## Lob sticky catch allows a taller vertical window + slightly wider planar grab.
const LOB_CATCH_Y := 2.55
const LOB_CATCH_STICKY_SCALE := 1.28
const BOUNCE_CATCH_Y := 1.7
## Soft-lock stickiness: prefer recent target when still roughly in aim.
const SOFT_LOCK_BONUS := 1.65
const LANE_OPEN_BONUS := 1.15
## Extra score when a clear mid-lane exists (R4.6a — avoid contested dumps).
const CLEAR_LANE_SCORE := 1.25


static func pass_type_name(pass_type: int) -> String:
	match pass_type:
		PassType.BOUNCE:
			return "BOUNCE"
		PassType.LOB:
			return "LOB"
		_:
			return "FLAT"


## Resolve type from held modifiers. Bounce wins over lob so chords stay unambiguous.
static func resolve_pass_type(lob_held: bool, bounce_held: bool) -> int:
	if bounce_held:
		return PassType.BOUNCE
	if lob_held:
		return PassType.LOB
	return PassType.FLAT


static func impulse_for_distance(dist: float, pass_type: int = PassType.FLAT) -> float:
	match pass_type:
		PassType.LOB:
			return clampf(lerpf(LOB_IMPULSE_MIN, LOB_IMPULSE_MAX, dist / 12.0), LOB_IMPULSE_MIN, LOB_IMPULSE_MAX)
		PassType.BOUNCE:
			return clampf(
				lerpf(BOUNCE_IMPULSE_MIN, BOUNCE_IMPULSE_MAX, dist / 12.0),
				BOUNCE_IMPULSE_MIN,
				BOUNCE_IMPULSE_MAX
			)
		_:
			return clampf(lerpf(IMPULSE_MIN, IMPULSE_MAX, dist / 12.0), IMPULSE_MIN, IMPULSE_MAX)


static func loft_for_distance(dist: float, pass_type: int = PassType.FLAT) -> float:
	match pass_type:
		PassType.LOB:
			return clampf(LOB_LOFT_MIN + dist * 0.012, LOB_LOFT_MIN, LOB_LOFT_MAX)
		PassType.BOUNCE:
			# Floor-aimed first hop — loft applied on bounce redirect.
			return 0.0
		_:
			return clampf(LOFT_MIN + dist * 0.007, LOFT_MIN, LOFT_MAX)


## Planar lead so a moving teammate can catch without a heavy magnet.
static func lead_offset(receiver: CharacterBody3D, from: Vector3, to: Vector3, impulse: float) -> Vector3:
	if receiver == null:
		return Vector3.ZERO
	var dist := from.distance_to(to)
	var speed := maxf(impulse * 0.55, 6.0)
	var flight_t := clampf(dist / speed, 0.08, 0.55) * LEAD_TIME_SCALE
	var planar := Vector3(receiver.velocity.x, 0.0, receiver.velocity.z)
	var lead := planar * flight_t
	if lead.length() > MAX_LEAD_M:
		lead = lead.normalized() * MAX_LEAD_M
	return lead


## Score a teammate inside the aim cone. Higher = better pass target.
static func score_in_cone(
	passer: CharacterBody3D,
	mate: CharacterBody3D,
	aim_dir: Vector3,
	passer_team_id: int,
	soft_lock: CharacterBody3D = null
) -> float:
	if passer == null or mate == null:
		return -INF
	var to_m := mate.global_position - passer.global_position
	to_m.y = 0.0
	var d := to_m.length()
	if d < MIN_DIST_M or d > MAX_DIST_M:
		return -INF
	var dir := to_m / d
	var aim := Vector3(aim_dir.x, 0.0, aim_dir.z)
	if aim.length_squared() < 0.01:
		aim = Vector3(0.0, 0.0, 1.0 if passer_team_id == 0 else -1.0)
	else:
		aim = aim.normalized()
	var forward := dir.dot(aim)
	if forward < CONE_DOT_MIN:
		return -INF
	var toward_goal := dir.z * (1.0 if passer_team_id == 0 else -1.0)
	# Prefer open forward lanes; mild distance preference for readable circulation.
	var score := forward * 3.0 + toward_goal * 1.55 + d * 0.05
	# Mid-range lanes (4–10 m) are the bread-and-butter handball pass.
	if d >= 3.5 and d <= 11.0:
		score += LANE_OPEN_BONUS
	# Slightly ahead + mid-range reads as an obvious clear lane for soft-lock.
	if toward_goal > 0.4 and d >= 3.0 and d <= 12.0:
		score += CLEAR_LANE_SCORE
	if soft_lock != null and mate == soft_lock:
		score += SOFT_LOCK_BONUS
	return score


static func best_in_cone(
	passer: CharacterBody3D,
	roster: Array,
	aim_dir: Vector3,
	passer_team_id: int,
	soft_lock: CharacterBody3D = null
) -> CharacterBody3D:
	var best: CharacterBody3D = null
	var best_score := -INF
	for mate in roster:
		if mate == null or mate == passer:
			continue
		if not (mate is CharacterBody3D):
			continue
		# Skip GK / frozen / bench via duck typing used by Player.
		if mate.get("is_goalkeeper") == true:
			continue
		if mate.get("match_frozen") == true:
			continue
		if mate.get("excluded") == true or mate.get("on_bench") == true:
			continue
		var score := score_in_cone(passer, mate, aim_dir, passer_team_id, soft_lock)
		# Prefer uncontrolled receivers so the human can switch onto the catch.
		if mate.get("controlled") == false:
			score += 0.35
		if score > best_score:
			best_score = score
			best = mate
	return best


## Prefer wing receivers ahead of midfield for GK fast-break outlet.
static func best_outlet_wing(
	gk: CharacterBody3D,
	roster: Array,
	gk_team_id: int
) -> CharacterBody3D:
	if gk == null:
		return null
	var attack_sign := 1.0 if gk_team_id == 0 else -1.0
	var best: CharacterBody3D = null
	var best_score := -INF
	for mate in roster:
		if mate == null or mate == gk:
			continue
		if not (mate is CharacterBody3D):
			continue
		if mate.get("is_goalkeeper") == true:
			continue
		if mate.get("match_frozen") == true or mate.get("excluded") == true:
			continue
		if mate.get("on_bench") == true:
			continue
		var pos: Vector3 = mate.global_position
		var ahead := (pos.z - gk.global_position.z) * attack_sign
		var width := absf(pos.x)
		# Wings (wide + ahead) beat a tucked CB for the outlet — width dominates.
		var score := ahead * 0.85 + width * 1.45 + minf(ahead, 14.0) * 0.15
		if score > best_score:
			best_score = score
			best = mate
	return best


## Build aim + loft + impulse for a soft pass with teammate soft-lock + lead.
static func build_pass(
	passer: CharacterBody3D,
	target: CharacterBody3D,
	aim_hint: Vector3,
	impulse_override: float = -1.0,
	pass_type: int = PassType.FLAT
) -> Dictionary:
	var from := passer.global_position + Vector3(0, 1.2, 0)
	# Keep planar chest target — loft bias (not elevated aim) lifts lobs so we
	# don't double-stack upward aim + LOB loft in Ball.release_and_shoot.
	# Flat uses a touch higher catch lane for clearer receive arcs.
	var catch_y := 1.22 if pass_type == PassType.FLAT else 1.15
	if pass_type == PassType.BOUNCE:
		catch_y = 1.1
	var to := target.global_position + Vector3(0, catch_y, 0)
	var dist := from.distance_to(to)
	var impulse := (
		impulse_override if impulse_override > 0.0 else impulse_for_distance(dist, pass_type)
	)
	var lead := lead_offset(target, from, to, impulse)
	var assisted_to := to + lead
	var floor_point := Vector3.ZERO
	if pass_type == PassType.BOUNCE:
		# Aim first hop at the floor between passer and receiver.
		var mid := from.lerp(assisted_to, BOUNCE_FLOOR_FRAC)
		floor_point = Vector3(mid.x, 0.12, mid.z)
		assisted_to = floor_point
	var to_target := assisted_to - from
	if to_target.length_squared() < 0.01:
		return {}
	to_target = to_target.normalized()
	var hint := aim_hint
	if hint.length_squared() < 0.01:
		hint = to_target
	else:
		hint = hint.normalized()
	# Bounce: commit to floor aim (assist still nudged the floor point via lead).
	var aim: Vector3
	if pass_type == PassType.BOUNCE:
		aim = to_target
	else:
		# Soft-lock blend: face/mouse still matter, but target lane dominates.
		aim = hint.lerp(to_target, ASSIST_BLEND).normalized()
	var loft := loft_for_distance(dist, pass_type)
	return {
		"aim": aim,
		"loft": loft,
		"impulse": impulse,
		"target": target,
		"dist": dist,
		"pass_type": pass_type,
		"floor_point": floor_point,
	}
