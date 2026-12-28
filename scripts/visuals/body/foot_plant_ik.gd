extends SkeletonModifier3D
class_name FootPlantIK

## Foot planting and ground interaction (RIG-003 / ANM-008 / ANM-009).
## - Detects touchdown from the animated foot height (after the locomotion blend).
## - Locks a planted foot in world XZ so it doesn't skate while the body moves or
##   turns; releases when the stance ends, the lock stretches too far, or the
##   leg can no longer reach it (heel-off instead of sliding).
## - Raycasts the court (layer 1) under each foot and keeps soles on the surface.
## - Two-bone leg IK reaches the planted target; the pelvis drops if a leg can't.
## - The handball pivot foot (rules) holds its lock longer while stationary.
## Emits foot_planted for footstep sync (audio / dust hooks).

signal foot_planted(side: int, world_position: Vector3)

const SIDES := ["L", "R"]
## Contact hysteresis on animated foot height above the standing height (skeleton units).
const CONTACT_ENTER := 0.05
const CONTACT_EXIT := 0.09
## World metres a lock may stretch before the foot is released to the animation.
const RELEASE_STRETCH_M := 0.30
const PIVOT_RELEASE_STRETCH_M := 0.55
## World metres the solved foot may fall short of its lock before the lock lets go.
const LOCK_SLIP_M := 0.01
const UNLOCK_BLEND_S := 0.10
const MAX_PELVIS_DROP := 0.10
const GROUND_PROBE_UP := 0.6
const GROUND_PROBE_DOWN := 1.4
const COURT_LAYER := 1
const WEIGHT_RATE := 10.0

var _motion: BodyMotion
## Foot bone height above the mesh sole, and the Idle clip's foot bone height
## (skeleton units) — together they put soles on the court surface.
var _sole_offset: float = 0.04
var _stand_foot_y: float = 0.02
var _upper := [-1, -1]
var _lower := [-1, -1]
var _foot := [-1, -1]
var _pelvis := -1
var _in_contact := [false, false]
var _locked := [false, false]
var _lock_world := [Vector3.ZERO, Vector3.ZERO]
var _unlock_t := [0.0, 0.0]
var _unlock_from := [Vector3.ZERO, Vector3.ZERO]
var _contact_count := [0, 0]
var _weight: float = 0.0
var _pelvis_drop: float = 0.0
var _last_target_world := [Vector3.ZERO, Vector3.ZERO]
var _solved_world := [Vector3.ZERO, Vector3.ZERO]


func configure(motion: BodyMotion, sole_offset: float, stand_foot_y: float) -> void:
	_motion = motion
	_sole_offset = sole_offset
	_stand_foot_y = stand_foot_y


func weight() -> float:
	return _weight


func is_planted(side: int) -> bool:
	return _locked[side]


func contact_count(side: int) -> int:
	return _contact_count[side]


func locked_world_position(side: int) -> Vector3:
	return _lock_world[side]


## Last IK foot target in world space (planted or swinging).
func foot_target_world(side: int) -> Vector3:
	return _last_target_world[side]


## Foot the skeleton actually posed this frame (after IK reach limits), in world space.
## Unlike a BoneAttachment3D it does not trail the rig by a frame.
func solved_foot_world(side: int) -> Vector3:
	return _solved_world[side]


func pelvis_drop() -> float:
	return _pelvis_drop


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _motion == null:
		return
	if not _resolve_bones(sk):
		return
	var dt := get_process_delta_time()
	_weight = move_toward(_weight, 1.0 if _motion.grounded else 0.0, WEIGHT_RATE * dt)
	if _weight <= 0.001:
		_clear_locks()
		return
	var skel_xf := sk.global_transform
	var to_skel := skel_xf.affine_inverse()
	var scale := skel_xf.basis.get_scale().x

	var targets := [Vector3.ZERO, Vector3.ZERO]
	var poles := [Vector3.ZERO, Vector3.ZERO]
	var ends := [Vector3.ZERO, Vector3.ZERO]
	var need_drop := 0.0
	for side in 2:
		var anim_end: Vector3 = sk.get_bone_global_pose(_foot[side]).origin
		ends[side] = anim_end
		poles[side] = _pole(sk, side, anim_end)
		var anim_world: Vector3 = skel_xf * anim_end
		var ground_world := _ground_point(anim_world)
		var ground_skel_y: float = (to_skel * ground_world).y
		var lift := maxf(0.0, anim_end.y - _stand_foot_y)
		_update_contact(side, lift, anim_world, dt)
		# Near-ground lift is squashed to zero so planted soles sit on the court.
		var sole_y := ground_skel_y + _sole_offset + lift * smoothstep(0.0, CONTACT_EXIT, lift)
		var target_world := anim_world
		target_world.y = (skel_xf * Vector3(anim_end.x, sole_y, anim_end.z)).y
		if _locked[side]:
			target_world.x = _lock_world[side].x
			target_world.z = _lock_world[side].z
		elif _unlock_t[side] > 0.0:
			var k: float = _unlock_t[side] / UNLOCK_BLEND_S
			target_world.x = lerpf(target_world.x, _unlock_from[side].x, k)
			target_world.z = lerpf(target_world.z, _unlock_from[side].z, k)
		_last_target_world[side] = target_world
		var target_skel: Vector3 = (to_skel * target_world).lerp(anim_end, 1.0 - _weight)
		targets[side] = target_skel
		var hip: Vector3 = sk.get_bone_global_pose(_upper[side]).origin
		var reach := _chain_length(sk, side, anim_end) * 0.995
		need_drop = maxf(need_drop, hip.distance_to(target_skel) - reach)

	var drop_target := clampf(need_drop, 0.0, MAX_PELVIS_DROP / maxf(scale, 0.001))
	_pelvis_drop = move_toward(_pelvis_drop, drop_target, dt * 0.8 / maxf(scale, 0.001))
	if _pelvis >= 0 and _pelvis_drop > 0.0001:
		sk.set_bone_pose_position(
			_pelvis, sk.get_bone_pose_position(_pelvis) - Vector3(0.0, _pelvis_drop, 0.0)
		)

	for side in 2:
		var foot_basis: Basis = sk.get_bone_global_pose(_foot[side]).basis
		var reached := TwoBoneIK.solve(sk, _upper[side], _lower[side], ends[side], targets[side], poles[side])
		TwoBoneIK.set_global_transform(sk, _foot[side], Transform3D(foot_basis, reached))
		_solved_world[side] = skel_xf * sk.get_bone_global_pose(_foot[side]).origin
		if _locked[side] and reached.distance_to(targets[side]) * scale > LOCK_SLIP_M:
			_release(side)


func _update_contact(side: int, foot_height: float, anim_world: Vector3, dt: float) -> void:
	if _unlock_t[side] > 0.0:
		_unlock_t[side] = maxf(0.0, _unlock_t[side] - dt)
	var was: bool = _in_contact[side]
	var now: bool = foot_height < (CONTACT_EXIT if was else CONTACT_ENTER)
	_in_contact[side] = now
	if now and not was:
		_locked[side] = true
		_lock_world[side] = anim_world
		_contact_count[side] += 1
		foot_planted.emit(side, anim_world)
	elif not now and was:
		_release(side)
	if _locked[side]:
		var stretch := Vector2(anim_world.x - _lock_world[side].x, anim_world.z - _lock_world[side].z).length()
		var limit := RELEASE_STRETCH_M
		if _motion.pivot_foot == side and _motion.speed < 0.5:
			limit = PIVOT_RELEASE_STRETCH_M
		# Over-stretched: blend back to the animation; re-lock on the next touchdown.
		if stretch > limit:
			_release(side)


func _release(side: int) -> void:
	if not _locked[side]:
		return
	_locked[side] = false
	_unlock_from[side] = _lock_world[side]
	_unlock_t[side] = UNLOCK_BLEND_S


func _clear_locks() -> void:
	for side in 2:
		_locked[side] = false
		_in_contact[side] = false
		_unlock_t[side] = 0.0
	_pelvis_drop = 0.0


## Knee bend plane from the animated knee, pushed forward of the hip→foot line.
func _pole(sk: Skeleton3D, side: int, end_pos: Vector3) -> Vector3:
	var hip := sk.get_bone_global_pose(_upper[side]).origin
	var knee := sk.get_bone_global_pose(_lower[side]).origin
	var mid := (hip + end_pos) * 0.5
	var out := knee - mid
	if out.length_squared() < 1e-6:
		out = Vector3(0.0, 0.0, 1.0)
	return knee + out.normalized() * 0.5


func _chain_length(sk: Skeleton3D, side: int, end_pos: Vector3) -> float:
	var hip := sk.get_bone_global_pose(_upper[side]).origin
	var knee := sk.get_bone_global_pose(_lower[side]).origin
	return hip.distance_to(knee) + knee.distance_to(end_pos)


func _ground_point(world: Vector3) -> Vector3:
	var fallback := Vector3(world.x, 0.0, world.z)
	if not is_inside_tree():
		return fallback
	var space := get_world_3d().direct_space_state
	if space == null:
		return fallback
	var query := PhysicsRayQueryParameters3D.create(
		world + Vector3(0.0, GROUND_PROBE_UP, 0.0), world - Vector3(0.0, GROUND_PROBE_DOWN, 0.0)
	)
	query.collision_mask = COURT_LAYER
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return fallback
	return hit.position


func _resolve_bones(sk: Skeleton3D) -> bool:
	if _foot[0] >= 0:
		return true
	for side in 2:
		_upper[side] = sk.find_bone("UpperLeg.%s" % SIDES[side])
		_lower[side] = sk.find_bone("LowerLeg.%s" % SIDES[side])
		_foot[side] = sk.find_bone("Foot.%s" % SIDES[side])
		if _upper[side] < 0 or _lower[side] < 0 or _foot[side] < 0:
			_foot[0] = -1
			return false
	_pelvis = sk.find_bone("Body_2")
	return true
