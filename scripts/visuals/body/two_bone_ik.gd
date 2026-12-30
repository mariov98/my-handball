extends RefCounted
class_name TwoBoneIK

## Analytic two-bone IK in skeleton space (law of cosines).
## The chain end is passed explicitly because the Quaternius leg chain ends at
## a separate Foot controller bone rather than a child of LowerLeg.
## The bend plane comes from `pole`; passing the animated knee/elbow keeps the
## authored bend style and makes weight 0 reproduce the animated pose.

const REACH_EPS := 0.0005


## Rotates `upper` and `lower` so the chain end reaches `target` (clamped to
## reach). Returns the end position actually reached.
static func solve(
	sk: Skeleton3D, upper: int, lower: int, end_pos: Vector3, target: Vector3, pole: Vector3
) -> Vector3:
	var a_xf := sk.get_bone_global_pose(upper)
	var b_xf := sk.get_bone_global_pose(lower)
	var a := a_xf.origin
	var b := b_xf.origin
	var len_a := a.distance_to(b)
	var len_b := b.distance_to(end_pos)
	if len_a < REACH_EPS or len_b < REACH_EPS:
		return end_pos
	var to_target := target - a
	var dist := clampf(
		to_target.length(), absf(len_a - len_b) + REACH_EPS, len_a + len_b - REACH_EPS
	)
	var dir := to_target.normalized() if to_target.length_squared() > 1e-8 else (end_pos - a).normalized()
	var pole_dir := pole - a
	pole_dir -= dir * pole_dir.dot(dir)
	if pole_dir.length_squared() < 1e-8:
		pole_dir = (b - a) - dir * (b - a).dot(dir)
	if pole_dir.length_squared() < 1e-8:
		return end_pos
	pole_dir = pole_dir.normalized()
	var cos_a := clampf((len_a * len_a + dist * dist - len_b * len_b) / (2.0 * len_a * dist), -1.0, 1.0)
	var knee := a + dir * (len_a * cos_a) + pole_dir * (len_a * sqrt(1.0 - cos_a * cos_a))
	var reached := a + dir * dist

	var q_upper := _arc(b - a, knee - a)
	set_global_basis(sk, upper, Basis(q_upper) * a_xf.basis)
	var end_after := knee + q_upper * (end_pos - b)
	var q_lower := _arc(end_after - knee, reached - knee)
	set_global_basis(sk, lower, Basis(q_lower * q_upper) * b_xf.basis)
	return reached


## Sets a bone's skeleton-space orientation while keeping its local position
## and scale (so animated bone lengths are preserved).
static func set_global_basis(sk: Skeleton3D, bone: int, global_basis: Basis) -> void:
	var parent := sk.get_bone_parent(bone)
	var parent_basis := Basis.IDENTITY
	if parent >= 0:
		parent_basis = sk.get_bone_global_pose(parent).basis
	var local := parent_basis.orthonormalized().inverse() * global_basis.orthonormalized()
	sk.set_bone_pose_rotation(bone, local.get_rotation_quaternion())


## Moves a bone to a skeleton-space origin with a given skeleton-space basis.
static func set_global_transform(sk: Skeleton3D, bone: int, xf: Transform3D) -> void:
	var parent := sk.get_bone_parent(bone)
	var parent_xf := Transform3D.IDENTITY
	if parent >= 0:
		parent_xf = sk.get_bone_global_pose(parent)
	var local := parent_xf.affine_inverse() * xf
	sk.set_bone_pose_position(bone, local.origin)
	sk.set_bone_pose_rotation(bone, local.basis.orthonormalized().get_rotation_quaternion())


static func _arc(from: Vector3, to: Vector3) -> Quaternion:
	if from.length_squared() < 1e-10 or to.length_squared() < 1e-10:
		return Quaternion.IDENTITY
	var f := from.normalized()
	var t := to.normalized()
	if f.dot(t) > 0.999999:
		return Quaternion.IDENTITY
	if f.dot(t) < -0.999999:
		var axis := f.cross(Vector3.UP)
		if axis.length_squared() < 1e-6:
			axis = f.cross(Vector3.RIGHT)
		return Quaternion(axis.normalized(), PI)
	return Quaternion(f, t)
