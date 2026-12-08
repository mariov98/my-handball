extends RefCounted
class_name ShotPassOrchestration

## try_shoot / try_pass orchestration peeled from MatchController (Arch §7).
## Sequences charged-release handoff (ChargeOrchestration) → CraftRouting build →
## ball launch, plus pass soft-lock / empty-cone toss and lite HUD shot-status clear.
## Preserves pass-cancels-charge, fake-cancels-charge, empty-cone toss, soft-lock
## via existing CraftRouting. Calls through ActionPipeline only via host gates —
## does not rewrite ActionPipeline / CraftRouting / ChargeOrchestration /
## ShootCamPresentation / ControlHandoff contracts. Zero feel change.

## Soft-pass impulse band (kept in sync with PassCraft.IMPULSE_*).
const PASS_IMPULSE_MIN := 8.5
const PASS_IMPULSE_MAX := 13.0

## Host is MatchController — scene ownership + thin presentation helpers stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Instant tap path used by smoke / scripts (full mid charge, flat).
func try_shoot() -> void:
	try_shoot_charged(ShotCraft.CHARGE_TIME_S * 0.55)


## Charged-release handoff from ChargeOrchestration.take_release / begin.
## Pass/fake suppress still runs full cancel (motion + shoot-cam snap) on host.
func release_charged_shot() -> void:
	if _host == null:
		return
	var charge: ChargeOrchestration = _host.get("charge") as ChargeOrchestration
	if charge == null:
		charge = ChargeOrchestration.new()
		_host.set("charge", charge)
	var charging: bool = bool(_host.get("_charging"))
	if not charging:
		return
	# Pass/fake suppress still runs full cancel (motion + shoot-cam snap).
	if bool(_host.get("_pass_suppress_shoot")):
		if _host.has_method("_cancel_charge"):
			_host.call("_cancel_charge")
		return
	var held: float = charge.take_release()
	if held < 0.0:
		return
	try_shoot_charged(held)
	if _host.has_method("_clear_shoot_goal_aim"):
		_host.call("_clear_shoot_goal_aim")


## Craft build via CraftRouting → Player.try_shoot → ball launch + presentation.
func try_shoot_charged(held_s: float) -> void:
	if _host == null:
		return
	var player: Player = _host.get("controlled_player") as Player
	var ball: Ball = _host.get("ball") as Ball
	var hud: CanvasLayer = _host.get("hud") as CanvasLayer
	var camera_rig: CameraRig = _host.get("camera_rig") as CameraRig
	if player == null or not player.has_ball:
		if hud and hud.has_method("set_shot_status"):
			hud.set_shot_status(0.0, false, "", false)
		if _host.has_method("_end_shoot_cam_presentation"):
			_host.call("_end_shoot_cam_presentation", 0.0)
		return
	var lob := Input.is_action_pressed("lob")
	var aim_base: Vector3 = Vector3.FORWARD
	if _host.has_method("_compute_aim"):
		aim_base = _host.call("_compute_aim", lob) as Vector3
	var shoot_goal_aim_active := bool(_host.get("_shoot_goal_aim_active"))
	# Craft math (ShotCraft / ThrowMotion / stamina scatter) lives on CraftRouting.
	# Charge bookkeeping already cleared by ChargeOrchestration.take_release / begin.
	var built := CraftRouting.build_charged_shot(
		player,
		held_s,
		lob,
		aim_base,
		shoot_goal_aim_active
	)
	var aim: Vector3 = built["aim"]
	var impulse: float = built["impulse"]
	var up: float = built["up"]
	var meta: Dictionary = built["meta"]
	var wing: bool = built["wing"]
	var jump_q: int = built["jump_q"]
	var from: Vector3 = built["from"]
	var was_jump_shot := bool(meta.get("jump_shot", false)) or jump_q >= 0
	if player.try_shoot(aim, impulse, ball, up, meta):
		if _host.has_method("_spawn_shot_trace"):
			_host.call("_spawn_shot_trace", from, aim, lob, jump_q)
		# Nearby defending outfield raise hands for the contest window.
		if _host.has_method("_nudge_defenders_to_block"):
			_host.call("_nudge_defenders_to_block", player.team_id, from, aim)
		# Shoot cam: wing finishes hand off to wing cinematic; jump shot gets short slow-mo.
		if wing and camera_rig:
			if _host.has_method("_end_shoot_cam_presentation"):
				_host.call("_end_shoot_cam_presentation", 0.0)
			camera_rig.trigger_wing_cinematic()
		else:
			if _host.has_method("_end_shoot_cam_presentation"):
				_host.call("_end_shoot_cam_presentation", 0.55 if was_jump_shot else 0.42)
			if was_jump_shot and camera_rig and camera_rig.has_method("trigger_jump_shot_slowmo"):
				camera_rig.trigger_jump_shot_slowmo()
	else:
		if _host.has_method("_end_shoot_cam_presentation"):
			_host.call("_end_shoot_cam_presentation", 0.0)
	if hud and hud.has_method("set_shot_status"):
		hud.set_shot_status(0.0, false, "", false)


## Soft pass to best teammate in the aim cone (light lead assist). Never fires a shot.
## Pass types: flat (default) · bounce (hold B / D-pad Left) · lob (hold F / LT).
## Preserves pass-cancels-charge + suppress-until-shoot-up via ChargeOrchestration.
## Pass-cancel also interrupts DelayedActionQueue (existing interrupt surface only).
func try_pass() -> void:
	if _host == null:
		return
	var player: Player = _host.get("controlled_player") as Player
	var ball: Ball = _host.get("ball") as Ball
	if player == null or not player.has_ball:
		return
	var charge: ChargeOrchestration = _host.get("charge") as ChargeOrchestration
	if charge == null:
		charge = ChargeOrchestration.new()
		_host.set("charge", charge)
	# Harden vs shoot-charge: cancel power hold and suppress shoot until release.
	if bool(_host.get("_charging")):
		if _host.has_method("_cancel_charge"):
			_host.call("_cancel_charge")
		_interrupt_delayed("pass_cancel")
	charge.suppress_until_shoot_up()
	# Phase D: pass act can still draw a contact foul near 6–9 m (FT, not 7 m).
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules != null and _host.has_method("_all_players"):
		var roster: Array = _host.call("_all_players") as Array
		if rules.probe_pass_act_contact(ball, roster):
			return
	var input_manager: InputManager = _host.get("input_manager") as InputManager
	var lob_held := (
		input_manager.lob_held() if input_manager else Input.is_action_pressed("lob")
	)
	var bounce_held := (
		input_manager.bounce_pass_held()
		if input_manager
		else Input.is_action_pressed("bounce_pass")
	)
	var pass_type := PassCraft.resolve_pass_type(lob_held, bounce_held)
	var aim_hint: Vector3 = Vector3.FORWARD
	if _host.has_method("_compute_aim"):
		aim_hint = _host.call("_compute_aim", pass_type == PassCraft.PassType.LOB) as Vector3
	aim_hint.y = 0.0
	if aim_hint.length_squared() < 0.01:
		aim_hint = player.face_direction()
		aim_hint.y = 0.0
	var target: Player = null
	if _host.has_method("_best_pass_target"):
		target = _host.call("_best_pass_target", player, aim_hint) as Player
	var craft: CraftRouting = _host.get("craft") as CraftRouting
	if craft == null:
		craft = CraftRouting.new()
		_host.set("craft", craft)
	if target:
		craft.soft_lock = target
		player.try_pass_to(target, ball, -1.0, aim_hint, pass_type)
		return
	craft.soft_lock = null
	# No open mate in cone — soft toss along aim so the action never feels dead.
	var empty := CraftRouting.empty_cone_toss(aim_hint, pass_type)
	var toss: Vector3 = empty["toss"]
	var loft: float = empty["loft"]
	player.try_shoot(
		toss,
		PASS_IMPULSE_MIN + 0.5,
		ball,
		loft,
		{"pass": true, "charge": 0.25, "pass_type": pass_type}
	)


## Clear pending Delayed entries when pass cancels a charge (existing interrupt).
func _interrupt_delayed(reason_code: String) -> void:
	if _host == null:
		return
	var q: DelayedActionQueue = _host.get("delayed_actions") as DelayedActionQueue
	if q != null:
		q.interrupt(reason_code)
