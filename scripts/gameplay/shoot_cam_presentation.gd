extends RefCounted
class_name ShootCamPresentation

## Shoot-cam + goal crosshair presentation peeled from MatchController (Arch §7).
## Owns enter/exit over-shoulder cam, crosshair seed/nudge, restore match cam.
## MatchController keeps CameraRig / HUD node ownership; this helper drives them.
## Zero feel change — extract + delegate only. Craft seed assists via CraftRouting.

## Aim point on the attacked goal plane (stick / mouse move the crosshair).
var goal_aim: Vector3 = Vector3.ZERO
var goal_aim_active: bool = false
## Accumulated mouse motion while charging (applied in physics).
var mouse_delta: Vector2 = Vector2.ZERO

## Metres per second on the goal mouth for full stick deflection while charging.
var stick_speed: float = 2.4
## Metres per pixel of mouse motion on the goal mouth while charging.
var mouse_sens: float = 0.012

var _camera_rig: CameraRig
var _hud: CanvasLayer
## Host provides get_viewport() for mouse ∩ goal plane.
var _host: Node


func bind(host: Node, camera_rig: CameraRig, hud: CanvasLayer) -> void:
	_host = host
	_camera_rig = camera_rig
	_hud = hud


func set_speeds(stick: float, mouse: float) -> void:
	stick_speed = stick
	mouse_sens = mouse


func add_mouse_delta(delta: Vector2) -> void:
	mouse_delta += delta


func clear_goal_aim() -> void:
	goal_aim_active = false
	mouse_delta = Vector2.ZERO


## Hide reticle and restore elevated 3/4 cam after settle.
func end(settle_s: float) -> void:
	if _hud and _hud.has_method("set_goal_crosshair"):
		_hud.set_goal_crosshair(Vector2.ZERO, false)
	if _camera_rig:
		_camera_rig.end_shoot_cam(settle_s)


## Shoot cam + goal crosshair while charging (windup / aim).
## Jump-to-shoot: keep close-up + crosshair while airborne with the ball.
## `compute_aim` is MatchController._compute_aim (Callable(lob) -> Vector3).
## `mouse_court_mode` true when AimMode.MOUSE_COURT (absolute mouse ∩ goal).
func update(
	match_live: bool,
	player: Player,
	charging: bool,
	delta: float,
	compute_aim: Callable,
	mouse_court_mode: bool
) -> void:
	if not match_live or player == null:
		if _hud and _hud.has_method("set_goal_crosshair"):
			_hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	var has_ball := player.has_ball
	var faking := player.is_faking()
	var jump_aiming := (
		has_ball
		and not faking
		and player.jump_shot_active
		and (charging or goal_aim_active)
	)
	var aiming := (
		has_ball
		and not faking
		and (charging or jump_aiming)
	)
	if not aiming:
		# Reticle is aim-only; shoot-cam settle may still hold the close-up briefly.
		if _hud and _hud.has_method("set_goal_crosshair"):
			_hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	update_goal_aim(delta, player, compute_aim, mouse_court_mode)
	var look := goal_aim if goal_aim_active else seed_goal_aim(player, compute_aim)
	if _camera_rig:
		if _camera_rig.is_shoot_cam_active():
			_camera_rig.update_shoot_cam_look(look)
		else:
			_camera_rig.begin_shoot_cam(player, look)
	show_crosshair_at(look)


## Seed / nudge the on-goal aim point from face/mouse, then stick + mouse delta.
func update_goal_aim(
	delta: float,
	player: Player,
	compute_aim: Callable,
	mouse_court_mode: bool
) -> void:
	if player == null:
		return
	if not goal_aim_active:
		seed_goal_aim(player, compute_aim)
	# Right stick / look axes move the crosshair on the goal mouth (nudge is blocked).
	var stick_x := Input.get_axis("look_left", "look_right")
	var stick_y := Input.get_axis("look_up", "look_down")
	if absf(stick_x) < 0.08:
		stick_x = 0.0
	if absf(stick_y) < 0.08:
		stick_y = 0.0
	if absf(stick_x) > 0.001 or absf(stick_y) > 0.001:
		goal_aim.x += stick_x * stick_speed * delta
		# Stick up raises the aim on the mouth.
		goal_aim.y -= stick_y * stick_speed * delta
	# Relative mouse motion while charging.
	if mouse_delta.length_squared() > 0.0001:
		goal_aim.x += mouse_delta.x * mouse_sens
		goal_aim.y -= mouse_delta.y * mouse_sens
		mouse_delta = Vector2.ZERO
	# Absolute mouse ∩ goal plane when Mouse aim mode is on (precise).
	if mouse_court_mode:
		var mouse_goal: Variant = mouse_on_goal_plane(player.team_id)
		if typeof(mouse_goal) == TYPE_VECTOR3:
			goal_aim = mouse_goal as Vector3
	clamp_goal_aim(player.team_id)


## Seed goal-aim via CraftRouting assists, then project to goal plane.
func seed_goal_aim(player: Player, compute_aim: Callable) -> Vector3:
	var lob := Input.is_action_pressed("lob")
	# Temporarily ignore goal-aim so seed uses face / mouse-court base.
	var was_active := goal_aim_active
	goal_aim_active = false
	var aim: Vector3 = compute_aim.call(lob)
	goal_aim_active = was_active
	var from := player.head_world_position()
	# Wing + mouth assists before projecting (CraftRouting; same as prior MC path).
	aim = CraftRouting.seed_goal_aim_direction(player, aim, from, lob)
	goal_aim = MatchController.aim_point_on_goal_plane(from, aim, player.team_id)
	goal_aim = CraftRouting.bias_seed_mouth_height(goal_aim, lob)
	goal_aim_active = true
	mouse_delta = Vector2.ZERO
	return goal_aim


func clamp_goal_aim(team_id: int) -> void:
	var goal_z := Court.HALF_LENGTH - 0.5 if team_id == 0 else -(Court.HALF_LENGTH - 0.5)
	var half_w := Court.GOAL_WIDTH * 0.5
	goal_aim.x = clampf(goal_aim.x, -half_w, half_w)
	# Leave a hair under the crossbar so loft / scatter rarely sail out.
	goal_aim.y = clampf(goal_aim.y, 0.08, Court.GOAL_HEIGHT - 0.12)
	goal_aim.z = goal_z


## Mouse ray ∩ attacked goal plane, clamped to the 3×2 mouth. Null if no hit.
func mouse_on_goal_plane(team_id: int) -> Variant:
	if _camera_rig == null or _camera_rig.camera == null or _host == null:
		return null
	var cam := _camera_rig.camera
	var mouse := _host.get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(mouse)
	var ray_dir := cam.project_ray_normal(mouse)
	var goal_z := Court.HALF_LENGTH - 0.5 if team_id == 0 else -(Court.HALF_LENGTH - 0.5)
	if absf(ray_dir.z) < 0.0001:
		return null
	var t := (goal_z - from.z) / ray_dir.z
	if t < 0.05:
		return null
	var hit: Vector3 = from + ray_dir * t
	var half_w := Court.GOAL_WIDTH * 0.5
	# Only snap when the ray is near the mouth (avoid yanking aim off-screen).
	if absf(hit.x) > half_w + 0.85 or hit.y < -0.4 or hit.y > Court.GOAL_HEIGHT + 0.85:
		return null
	hit.x = clampf(hit.x, -half_w, half_w)
	hit.y = clampf(hit.y, 0.08, Court.GOAL_HEIGHT - 0.05)
	hit.z = goal_z
	return hit


func show_crosshair_at(world_point: Vector3) -> void:
	if _hud == null or not _hud.has_method("set_goal_crosshair"):
		return
	if _camera_rig == null or _camera_rig.camera == null:
		_hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	var cam := _camera_rig.camera
	if cam.is_position_behind(world_point):
		_hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	var screen := cam.unproject_position(world_point)
	var vp := _host.get_viewport().get_visible_rect().size if _host else Vector2.ZERO
	if screen.x < -40.0 or screen.y < -40.0 or screen.x > vp.x + 40.0 or screen.y > vp.y + 40.0:
		_hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	_hud.set_goal_crosshair(screen, true)
