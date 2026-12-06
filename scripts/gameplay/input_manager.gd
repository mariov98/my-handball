extends RefCounted
class_name InputManager

## Arch §7 Input Manager — remap-aware keyboard/mouse/gamepad intent collection.
## Feeds ActionPipeline (pass/shoot) and MatchController handlers.
## Does not execute craft, AI, or rules — intention only.

enum Intent {
	NONE = 0,
	TOGGLE_HELP,
	TOGGLE_AIM_MODE,
	TOGGLE_ATTACK_SHAPE,
	TOGGLE_DEFENSE_SHAPE,
	CAMERA_RESET,
	TOGGLE_WING_CINE,
	CYCLE_BENCH,
	CONFIRM_SUB,
	SWITCH_BEST,
	SWITCH_PLAYER,
	FAKE_SHOT,
	FAKE_PASS,
	FAKE_JAB,
	PASS,
	SHOOT_PRESS,
	SHOOT_RELEASE,
	SHOOT_AIM_MOUSE,
}


## One classified input event for MatchController to dispatch.
class Command:
	var intent: int = Intent.NONE
	var mouse_delta: Vector2 = Vector2.ZERO
	## When false, MatchController must not mark the viewport event handled
	## (shoot-cam mouse aim, shoot-release while not charging).
	var mark_handled: bool = true


## Context keys (from MatchController):
## match_live, match_over, has_controlled, has_ball, is_gk, charging
func consume(event: InputEvent, ctx: Dictionary = {}) -> Command:
	var cmd := Command.new()
	if event == null:
		return cmd

	var match_live := bool(ctx.get("match_live", false))
	var match_over := bool(ctx.get("match_over", false))
	var has_controlled := bool(ctx.get("has_controlled", false))
	var has_ball := bool(ctx.get("has_ball", false))
	var is_gk := bool(ctx.get("is_gk", false))
	var charging := bool(ctx.get("charging", false))
	var can_fake := match_live and has_controlled and has_ball and not is_gk

	# Esc / F1 help — works even at MATCH_OVER.
	if event.is_action_pressed("toggle_help") or _is_escape_press(event):
		cmd.intent = Intent.TOGGLE_HELP
		return cmd

	if match_over:
		return cmd

	if event.is_action_pressed("toggle_aim_mode"):
		cmd.intent = Intent.TOGGLE_AIM_MODE
		return cmd
	if event.is_action_pressed("toggle_attack_shape"):
		cmd.intent = Intent.TOGGLE_ATTACK_SHAPE
		return cmd
	if event.is_action_pressed("toggle_defense_shape"):
		cmd.intent = Intent.TOGGLE_DEFENSE_SHAPE
		return cmd
	if event.is_action_pressed("camera_reset"):
		cmd.intent = Intent.CAMERA_RESET
		return cmd
	if event.is_action_pressed("toggle_wing_cine"):
		cmd.intent = Intent.TOGGLE_WING_CINE
		return cmd

	# D-pad Right / , : pass-fake while LIVE with ball; else bench cycle.
	if event.is_action_pressed("cycle_bench"):
		if can_fake:
			cmd.intent = Intent.FAKE_PASS
		else:
			cmd.intent = Intent.CYCLE_BENCH
		return cmd
	if event.is_action_pressed("confirm_sub"):
		cmd.intent = Intent.CONFIRM_SUB
		return cmd
	if event.is_action_pressed("switch_best"):
		cmd.intent = Intent.SWITCH_BEST
		return cmd
	if event.is_action_pressed("switch_player"):
		cmd.intent = Intent.SWITCH_PLAYER
		return cmd

	# Dive (C/B) on outfielder with ball = shot fake (GK still dives in player.gd).
	if event.is_action_pressed("dive") and can_fake:
		cmd.intent = Intent.FAKE_SHOT
		return cmd

	if can_fake:
		if event.is_action_pressed("fake_shot"):
			cmd.intent = Intent.FAKE_SHOT
			return cmd
		if event.is_action_pressed("fake_pass"):
			cmd.intent = Intent.FAKE_PASS
			return cmd
		if event.is_action_pressed("fake_jab"):
			cmd.intent = Intent.FAKE_JAB
			return cmd

	# Pass / shoot — MatchController gates via ActionPipeline before craft.
	if event.is_action_pressed("pass_ball") and match_live:
		cmd.intent = Intent.PASS
		return cmd
	if event.is_action_pressed("shoot") and match_live:
		cmd.intent = Intent.SHOOT_PRESS
		return cmd
	if event.is_action_released("shoot"):
		cmd.intent = Intent.SHOOT_RELEASE
		# Only consume the event when a charge was active (prior feel).
		cmd.mark_handled = charging
		return cmd

	# Relative mouse aim on the goal while charging (does not consume shoot release).
	if event is InputEventMouseMotion and charging and match_live:
		cmd.intent = Intent.SHOOT_AIM_MOUSE
		cmd.mouse_delta = (event as InputEventMouseMotion).relative
		cmd.mark_handled = false
		return cmd

	return cmd


## Remap-aware held/edge helpers used by MatchController poll paths.
func dribble_held() -> bool:
	return Input.is_action_pressed("dribble")


func dribble_just_pressed() -> bool:
	return Input.is_action_just_pressed("dribble")


func lob_held() -> bool:
	return Input.is_action_pressed("lob")


func bounce_pass_held() -> bool:
	return Input.is_action_pressed("bounce_pass")


static func intent_name(intent: int) -> String:
	match intent:
		Intent.NONE:
			return "NONE"
		Intent.TOGGLE_HELP:
			return "TOGGLE_HELP"
		Intent.TOGGLE_AIM_MODE:
			return "TOGGLE_AIM_MODE"
		Intent.TOGGLE_ATTACK_SHAPE:
			return "TOGGLE_ATTACK_SHAPE"
		Intent.TOGGLE_DEFENSE_SHAPE:
			return "TOGGLE_DEFENSE_SHAPE"
		Intent.CAMERA_RESET:
			return "CAMERA_RESET"
		Intent.TOGGLE_WING_CINE:
			return "TOGGLE_WING_CINE"
		Intent.CYCLE_BENCH:
			return "CYCLE_BENCH"
		Intent.CONFIRM_SUB:
			return "CONFIRM_SUB"
		Intent.SWITCH_BEST:
			return "SWITCH_BEST"
		Intent.SWITCH_PLAYER:
			return "SWITCH_PLAYER"
		Intent.FAKE_SHOT:
			return "FAKE_SHOT"
		Intent.FAKE_PASS:
			return "FAKE_PASS"
		Intent.FAKE_JAB:
			return "FAKE_JAB"
		Intent.PASS:
			return "PASS"
		Intent.SHOOT_PRESS:
			return "SHOOT_PRESS"
		Intent.SHOOT_RELEASE:
			return "SHOOT_RELEASE"
		Intent.SHOOT_AIM_MOUSE:
			return "SHOOT_AIM_MOUSE"
		_:
			return "UNKNOWN"


func _is_escape_press(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key := event as InputEventKey
	return key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE
