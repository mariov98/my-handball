extends RefCounted
class_name AimMath

## Face / mouse-on-court / goal-plane aim math peeled from MatchController
## (Arch §7 / CTRL-005 / R5.4 / R9.3). Charge timing, shoot-cam presentation,
## ShotPass, FakeDribble, and input routing stay on their current owners.
## This helper only computes the same aim vectors as prior MatchController:
## goal-plane aim while charging, mouse ∩ court plane in Mouse mode, face
## fallback with the same lob lifts. Zero feel change. Team-based control stays.


## Host is MatchController — aim_mode, controlled_player, camera_rig, viewport,
## and shoot-cam goal-aim flags stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Same aim as prior MatchController._compute_aim.
func compute_aim(lob: bool = false) -> Vector3:
	var controlled_player: Player = null
	var goal_aim_active := false
	var goal_aim := Vector3.ZERO
	var aim_mode: Variant = 0
	if _host != null:
		controlled_player = _host.get("controlled_player") as Player
		goal_aim_active = bool(_host.get("_shoot_goal_aim_active"))
		var goal_aim_v: Variant = _host.get("_shoot_goal_aim")
		if typeof(goal_aim_v) == TYPE_VECTOR3:
			goal_aim = goal_aim_v
		aim_mode = _host.get("aim_mode")
	# While charging with a goal-plane aim point, that is the primary shot aim.
	if goal_aim_active and controlled_player != null:
		var from_g: Vector3 = controlled_player.global_position + Vector3(0, 1.2, 0)
		var target_g := goal_aim
		if lob:
			target_g.y = minf(target_g.y + 0.45, Court.GOAL_HEIGHT - 0.05)
		var dir_g: Vector3 = target_g - from_g
		if dir_g.length_squared() > 0.01:
			return dir_g.normalized()
	if int(aim_mode) == int(MatchController.AimMode.MOUSE_COURT):
		var hit: Variant = mouse_on_court()
		if typeof(hit) == TYPE_VECTOR3:
			var target: Vector3 = hit
			# Lob aims a bit above the court plane hit so mouse mode can float it.
			if lob:
				target.y = 2.4
			var from: Vector3 = controlled_player.global_position + Vector3(0, 1.2, 0)
			var dir: Vector3 = target - from
			if dir.length_squared() > 0.01:
				return dir.normalized()
	# Face-direction fallback / default — keep flat shots under the bar.
	var face := controlled_player.face_direction()
	face.y = 0.36 if lob else 0.06
	return face.normalized()


## Same ray as prior MatchController._mouse_on_court: camera ∩ y = 0 court plane.
func mouse_on_court() -> Variant:
	if _host == null:
		return null
	var camera_rig: CameraRig = _host.get("camera_rig") as CameraRig
	var cam := camera_rig.camera
	if cam == null:
		return null
	var mouse: Vector2 = _host.get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(mouse)
	var ray_dir := cam.project_ray_normal(mouse)
	# Intersect y = 0 court plane
	if absf(ray_dir.y) < 0.0001:
		return null
	var t := -from.y / ray_dir.y
	if t < 0.0:
		return null
	var point: Vector3 = from + ray_dir * t
	return point


## Intersect aim ray with the attacked goal plane; clamp to the 3×2 mouth.
static func aim_point_on_goal_plane(from: Vector3, aim: Vector3, team_id: int) -> Vector3:
	var goal_z := Court.HALF_LENGTH - 0.5 if team_id == 0 else -(Court.HALF_LENGTH - 0.5)
	var dir := aim
	if dir.length_squared() < 0.0001:
		dir = Vector3(0.0, 0.12, signf(goal_z))
	dir = dir.normalized()
	var hit: Vector3
	if absf(dir.z) < 0.001:
		hit = Vector3(from.x, from.y, goal_z)
	else:
		var t := (goal_z - from.z) / dir.z
		if t < 0.05:
			# Aiming away from goal — fall back to mouth center.
			hit = Vector3(0.0, Court.GOAL_HEIGHT * 0.55, goal_z)
		else:
			hit = from + dir * t
	var half_w := Court.GOAL_WIDTH * 0.5
	hit.x = clampf(hit.x, -half_w, half_w)
	hit.y = clampf(hit.y, 0.08, Court.GOAL_HEIGHT - 0.05)
	hit.z = goal_z
	return hit
