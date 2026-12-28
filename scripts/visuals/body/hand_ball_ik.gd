extends SkeletonModifier3D
class_name HandBallIK

## Procedural hand–ball interaction (RIG-003 / BALL-GFX-004 / ANM-008).
## Two-bone arm IK layered on the animated pose:
## - Reach: both hands bracket an incoming free / passed ball as it arrives.
## - Two-hand hold: standing / settling a catch (lighter while walking), both
##   hands bring the ball to a chest-height hold point. The ball stays on
##   Fist.R (HandR) and follows the right wrist there; the left hand supports.
## - Dribble: the right palm meets the top of the bounce; the ball follows a
##   body anchor (Player.dribble_anchor) so hand and ball never chase each other.
## Throw overlays own both arms (no IK while throwing).
## The rig has no finger bones, so grip / open-hand shapes are not possible.

const SIDES := ["L", "R"]
const LEFT := 0
const RIGHT := 1
const BALL_RADIUS_M := 0.12
## Wrist sits this far outside the ball surface (palm thickness + fist bone).
const WRIST_CLEARANCE_M := 0.06
## Seconds before contact when the reach starts blending in.
const REACH_LEAD_S := 0.45
const REACH_MAX_DIST_M := 1.6
## Dribble: ball height band (m above court) where the palm rides the ball.
const DRIBBLE_CONTACT_LOW_M := 0.45
const DRIBBLE_CONTACT_HIGH_M := 0.8
## Two-hand hold point in body space (+Z forward, −X right), metres.
const HOLD_POINT_LOCAL := Vector3(-0.06, 1.15, 0.36)
const HOLD_WEIGHT_STAND := 1.0
const HOLD_WEIGHT_WALK := 0.5
const WEIGHT_RATE := 10.0

var _visual: SkinnedPlayerVisual
var _motion: BodyMotion
var _upper := [-1, -1]
var _lower := [-1, -1]
var _fist := [-1, -1]
var _weights := [0.0, 0.0]
var _targets_world := [Vector3.ZERO, Vector3.ZERO]


func configure(visual: SkinnedPlayerVisual, motion: BodyMotion) -> void:
	_visual = visual
	_motion = motion


func hand_weight(side: int) -> float:
	return _weights[side]


func hand_target_world(side: int) -> Vector3:
	return _targets_world[side]


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _motion == null or _visual == null:
		return
	if not _resolve_bones(sk):
		return
	var dt := get_process_delta_time()
	var skel_xf := sk.global_transform
	var right_dir := (skel_xf.basis * Vector3(-1.0, 0.0, 0.0)).normalized()
	var forward := (skel_xf.basis * Vector3(0.0, 0.0, 1.0)).normalized()
	var goals := _goal_weights()
	var ball := _motion.ball_position
	if _motion.ball_in_own_hand:
		ball = _visual.global_transform * HOLD_POINT_LOCAL
	var wrist_off := BALL_RADIUS_M + WRIST_CLEARANCE_M
	var targets := [
		ball - right_dir * wrist_off - forward * 0.03,
		ball + right_dir * wrist_off - forward * 0.03,
	]
	if _motion.dribbling:
		targets[RIGHT] = ball + Vector3.UP * wrist_off
	elif _motion.ball_in_own_hand and _visual.ball_attach != null:
		# Place the wrist so the palm attach point (where the ball rides) lands on the hold point.
		var fist_xf := skel_xf * sk.get_bone_global_pose(_fist[RIGHT])
		targets[RIGHT] = ball - (fist_xf * _visual.ball_attach.position - fist_xf.origin)
	var to_skel := skel_xf.affine_inverse()
	for side in 2:
		_weights[side] = move_toward(_weights[side], goals[side], WEIGHT_RATE * dt)
		_targets_world[side] = targets[side]
		if _weights[side] <= 0.001:
			continue
		var end_pos := sk.get_bone_global_pose(_fist[side]).origin
		var target_skel: Vector3 = end_pos.lerp(to_skel * targets[side], _weights[side])
		var fist_basis := sk.get_bone_global_pose(_fist[side]).basis
		TwoBoneIK.solve(sk, _upper[side], _lower[side], end_pos, target_skel, _pole(sk, side, end_pos))
		TwoBoneIK.set_global_basis(sk, _fist[side], fist_basis)


func _goal_weights() -> Array:
	if not _motion.ball_known or _visual.throw_overlay_active() or not _motion.grounded:
		return [0.0, 0.0]
	var root := _visual.global_position
	if _motion.dribbling:
		var h := _motion.ball_position.y - root.y
		return [0.0, smoothstep(DRIBBLE_CONTACT_LOW_M, DRIBBLE_CONTACT_HIGH_M, h)]
	if _motion.ball_in_own_hand:
		match _visual.current_gait():
			"Catch", "Idle":
				return [HOLD_WEIGHT_STAND, HOLD_WEIGHT_STAND]
			"Walk":
				return [HOLD_WEIGHT_WALK, HOLD_WEIGHT_WALK]
		return [0.0, 0.0]
	if _motion.has_ball or _motion.ball_time_to_contact == INF:
		return [0.0, 0.0]
	var chest := root + Vector3.UP * 1.2
	var near := 1.0 - smoothstep(REACH_MAX_DIST_M * 0.6, REACH_MAX_DIST_M, chest.distance_to(_motion.ball_position))
	var soon := 1.0 - clampf(_motion.ball_time_to_contact / REACH_LEAD_S, 0.0, 1.0)
	return [near * soon, near * soon]


## Elbow bend plane from the animated elbow, pushed outward / down.
func _pole(sk: Skeleton3D, side: int, end_pos: Vector3) -> Vector3:
	var shoulder := sk.get_bone_global_pose(_upper[side]).origin
	var elbow := sk.get_bone_global_pose(_lower[side]).origin
	var out := elbow - (shoulder + end_pos) * 0.5
	if out.length_squared() < 1e-6:
		out = Vector3(0.6 if side == LEFT else -0.6, -0.8, 0.0)
	return elbow + out.normalized() * 0.5


func _resolve_bones(sk: Skeleton3D) -> bool:
	if _fist[0] >= 0:
		return true
	for side in 2:
		_upper[side] = sk.find_bone("UpperArm.%s" % SIDES[side])
		_lower[side] = sk.find_bone("LowerArm.%s" % SIDES[side])
		_fist[side] = sk.find_bone("Fist.%s" % SIDES[side])
		if _upper[side] < 0 or _lower[side] < 0 or _fist[side] < 0:
			_fist[0] = -1
			return false
	return true
