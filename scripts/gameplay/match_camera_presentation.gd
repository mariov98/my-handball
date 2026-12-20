extends RefCounted
class_name MatchCameraPresentation

## Elevated match-camera ownership peeled from MatchController (Arch / R5.1–R5.3 / R9.3).
## Owns 3/4 attack-side sync, R5.2 nudge tick, camera reset, and R5.3 spectacle
## (wing cinematic) toggle. CameraRig keeps Node3D track / FOV / wing math —
## this helper drives it. ShootCamPresentation stays the shoot-cam owner —
## handoff only (nudge yields while shoot-cam / jump slow-mo owns the frame).
## Zero feel change — extract + delegate only. Team control stays.

## Host is MatchController — ball / attack_team_id / match_state stay there.
var _host: Node
## Reused CameraRig node (geometry + elevated track stay on the rig).
var _camera_rig: CameraRig


func bind(host: Node, camera_rig: CameraRig = null) -> void:
	_host = host
	_camera_rig = camera_rig


func set_camera_rig(camera_rig: CameraRig) -> void:
	_camera_rig = camera_rig


## LIVE tick: sit behind the team that has (or last had) the ball.
func update_attack_side() -> void:
	if _host == null or _camera_rig == null:
		return
	var ball: Variant = _host.get("ball")
	if ball != null and ball.get("carrier") != null:
		_host.set("_attack_team_id", ball.carrier.team_id)
	var attack_team := int(_host.get("_attack_team_id"))
	_camera_rig.set_attack_direction(attack_team == 0)


## Explicit attack facing (kickoff / rule restart / training) — same CameraRig API.
func set_attack_for_team(team_id: int) -> void:
	if _host != null:
		_host.set("_attack_team_id", team_id)
	if _camera_rig:
		_camera_rig.set_attack_direction(team_id == 0)


## Wave 6 R5.2: nudge yaw / zoom / height from keys or right stick.
## Yields while shoot-cam or jump-shot slow-mo owns the frame.
func update_nudge(delta: float, match_over: bool) -> void:
	if _camera_rig == null or match_over:
		return
	# Shoot / spectacle close-up owns the frame — don't fight it with nudge.
	if _camera_rig.is_shoot_cam_active():
		return
	if _camera_rig.has_method("is_jump_shot_slowmo_active") and _camera_rig.is_jump_shot_slowmo_active():
		return
	var yaw := Input.get_axis("camera_yaw_left", "camera_yaw_right")
	var zoom := Input.get_axis("camera_zoom_in", "camera_zoom_out")
	var height := Input.get_axis("camera_height_down", "camera_height_up")
	# Right stick (look_*): X = yaw, Y = zoom (up = closer).
	yaw += Input.get_axis("look_left", "look_right")
	var stick_y := Input.get_axis("look_up", "look_down")
	# Stick up (negative look_down axis in Godot often) → zoom in.
	zoom += -stick_y
	if absf(yaw) < 0.08:
		yaw = 0.0
	if absf(zoom) < 0.08:
		zoom = 0.0
	if absf(height) < 0.08:
		height = 0.0
	if absf(yaw) > 0.001 or absf(zoom) > 0.001 or absf(height) > 0.001:
		_camera_rig.apply_nudge_input(yaw, zoom, height, delta)


func reset_nudge() -> void:
	if _camera_rig:
		_camera_rig.reset_nudge()


## R5.3 spectacle toggle (wing cinematic + jump slow-mo share the pref).
## Returns the new enabled state for HUD flash.
func toggle_wing_cinematic() -> bool:
	if _camera_rig == null:
		return true
	_camera_rig.wing_cinematic_enabled = not _camera_rig.wing_cinematic_enabled
	if not _camera_rig.wing_cinematic_enabled:
		_camera_rig.end_wing_cinematic(true)
		if _camera_rig.has_method("end_jump_shot_slowmo"):
			_camera_rig.end_jump_shot_slowmo(true)
	return _camera_rig.wing_cinematic_enabled


func is_wing_cinematic_enabled() -> bool:
	return _camera_rig.wing_cinematic_enabled if _camera_rig else true


## Thin wing / jump spectacle triggers (ShotPass may still call CameraRig directly).
func trigger_wing_cinematic() -> void:
	if _camera_rig:
		_camera_rig.trigger_wing_cinematic()


func trigger_jump_shot_slowmo() -> void:
	if _camera_rig and _camera_rig.has_method("trigger_jump_shot_slowmo"):
		_camera_rig.trigger_jump_shot_slowmo()
