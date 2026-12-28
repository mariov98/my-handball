extends SkeletonModifier3D
class_name BalanceLayer

## Dynamic body balance and momentum (ANM-009 balance corrections).
## - Lean: the trunk tilts toward planar acceleration, tilt ≈ atan(a / g), so
##   push-off leans forward, braking leans back, and turns bank inward.
## - Stagger: body-contact impulses kick a damped spring that tilts the trunk
##   away from the hit and recovers (heavier players stagger less).
## - Head look: neck + head turn toward the ball when this player doesn't hold it.
## Visual only; simulation outcomes never read these angles.

const POSTURE_GRAVITY := 9.81
const MAX_LEAN_RAD := deg_to_rad(13.0)
## Fraction of the lean / stagger tilt carried by each trunk bone (sums to 1).
const TRUNK_SHARE := {"Hips": 0.45, "Abdomen": 0.3, "Torso": 0.25}
## Stagger spring: angular stiffness (1/s²), damping ratio, and trunk spin
## (rad/s) per m/s of contact Δv (impulse / body mass).
const STAGGER_STIFFNESS := 70.0
const STAGGER_DAMPING := 0.55
const STAGGER_PER_DELTA_V := 1.2
const MAX_STAGGER_RAD := deg_to_rad(22.0)
const HEAD_MAX_YAW := deg_to_rad(65.0)
const HEAD_MAX_PITCH := deg_to_rad(30.0)
const HEAD_TRACK_RATE := 9.0
const HEAD_SHARE := {"Neck": 0.4, "Head": 0.6}

var _motion: BodyMotion
var _visual: SkinnedPlayerVisual
var _lean: Vector3 = Vector3.ZERO
var _stagger: Vector3 = Vector3.ZERO
var _stagger_vel: Vector3 = Vector3.ZERO
var _head_yaw: float = 0.0
var _head_pitch: float = 0.0
var _bones: Dictionary = {}


func configure(visual: SkinnedPlayerVisual, motion: BodyMotion) -> void:
	_visual = visual
	_motion = motion


## Current world-space tilt vector (direction × radians) from lean + stagger.
func tilt() -> Vector3:
	return _lean + _stagger


func stagger_angle() -> float:
	return _stagger.length()


func head_yaw() -> float:
	return _head_yaw


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _motion == null:
		return
	if _bones.is_empty():
		for bone_name in TRUNK_SHARE.keys() + HEAD_SHARE.keys():
			_bones[bone_name] = sk.find_bone(bone_name)
	var dt := get_process_delta_time()
	_update_lean(dt)
	_update_stagger(dt)
	var to_skel := sk.global_basis.inverse()
	var tilt_world := _lean + _stagger
	var angle := tilt_world.length()
	if angle > 0.0005:
		var dir_skel := (to_skel * (tilt_world / angle))
		dir_skel.y = 0.0
		if dir_skel.length_squared() > 1e-6:
			var axis := Vector3.UP.cross(dir_skel.normalized())
			for bone_name in TRUNK_SHARE.keys():
				_rotate_global(sk, int(_bones[bone_name]), axis, angle * float(TRUNK_SHARE[bone_name]))
	_update_head(sk, dt)


func _update_lean(dt: float) -> void:
	var target := Vector3.ZERO
	if _motion.grounded and not _visual.locomotion_forced_idle():
		var a := _motion.planar_accel
		var mag := a.length()
		if mag > 0.05:
			target = a / mag * minf(atan(mag / POSTURE_GRAVITY), MAX_LEAN_RAD)
	_lean = _lean.lerp(target, 1.0 - exp(-8.0 * dt))


func _update_stagger(dt: float) -> void:
	var impulse := _motion.take_impulse()
	if impulse.length_squared() > 1e-6:
		_stagger_vel += impulse / maxf(_motion.mass_kg, 40.0) * STAGGER_PER_DELTA_V
	var damping := 2.0 * sqrt(STAGGER_STIFFNESS) * STAGGER_DAMPING
	var accel := -_stagger * STAGGER_STIFFNESS - _stagger_vel * damping
	_stagger_vel += accel * dt
	_stagger += _stagger_vel * dt
	if _stagger.length() > MAX_STAGGER_RAD:
		_stagger = _stagger.normalized() * MAX_STAGGER_RAD


func _update_head(sk: Skeleton3D, dt: float) -> void:
	var yaw_target := 0.0
	var pitch_target := 0.0
	var neck := int(_bones.get("Neck", -1))
	if _motion.ball_known and not _motion.ball_in_own_hand and neck >= 0:
		var eye := sk.get_bone_global_pose(neck).origin
		var to_ball := sk.global_transform.affine_inverse() * _motion.ball_position - eye
		var flat := Vector2(to_ball.x, to_ball.z)
		var raw_yaw := atan2(to_ball.x, to_ball.z)
		# Ball well behind: keep the head forward instead of flipping shoulder to shoulder.
		if flat.length() > 0.3 and absf(raw_yaw) < deg_to_rad(120.0):
			yaw_target = clampf(raw_yaw, -HEAD_MAX_YAW, HEAD_MAX_YAW)
			pitch_target = clampf(-atan2(to_ball.y, flat.length()), -HEAD_MAX_PITCH, HEAD_MAX_PITCH)
	var k := 1.0 - exp(-HEAD_TRACK_RATE * dt)
	_head_yaw = lerpf(_head_yaw, yaw_target, k)
	_head_pitch = lerpf(_head_pitch, pitch_target, k)
	for bone_name in HEAD_SHARE.keys():
		var bone := int(_bones[bone_name])
		var share := float(HEAD_SHARE[bone_name])
		_rotate_global(sk, bone, Vector3.RIGHT, _head_pitch * share)
		_rotate_global(sk, bone, Vector3.UP, _head_yaw * share)


## Pre-multiplies a skeleton-space rotation onto a bone (children follow).
static func _rotate_global(sk: Skeleton3D, bone: int, axis: Vector3, angle: float) -> void:
	if bone < 0 or absf(angle) < 1e-5:
		return
	var g := sk.get_bone_global_pose(bone).basis
	TwoBoneIK.set_global_basis(sk, bone, Basis(axis.normalized(), angle) * g)
