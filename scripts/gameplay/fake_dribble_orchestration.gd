extends RefCounted
class_name FakeDribbleOrchestration

## Fake + dribble craft sequencing peeled from MatchController (Arch §7 / R2.5 / R4.9).
## Owns try-fake (charge cancel → FakeMotion apply) and dribble start/stop/re-catch
## (ActionPipeline gate → HandballRules begin/end + soft auto-assist). Reuses existing
## FakeMotion / rules dribble helpers — does not rewrite motion math or ActionPipeline
## contracts. Zero feel change. Team control stays.

## Host is MatchController — InputManager routing, HUD, ChargeOrchestration side effects stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Wave 3: trigger a fake; cancels shoot charge so release cannot fire.
func try_fake(kind: int) -> void:
	if _host == null:
		return
	var p: Player = _host.get("controlled_player") as Player
	var ball: Ball = _host.get("ball") as Ball
	var hud: CanvasLayer = _host.get("hud") as CanvasLayer
	var charge: ChargeOrchestration = _host.get("charge") as ChargeOrchestration
	if p == null or not p.has_ball or p.is_goalkeeper:
		return
	if ball == null or ball.carrier != p:
		return
	end_controlled_dribble()
	if bool(_host.get("_charging")) and _host.has_method("_cancel_charge"):
		_host.call("_cancel_charge")
	if charge:
		charge.suppress_until_shoot_up()
	var aim := _aim_direction_for(p)
	if kind == FakeMotion.Kind.PASS:
		var target: Player = null
		if _host.has_method("_best_pass_target"):
			target = _host.call("_best_pass_target", p, aim) as Player
		if target:
			aim = target.global_position - p.global_position
	elif kind == FakeMotion.Kind.JAB:
		var wish := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if wish.length_squared() > 0.04:
			aim = p.camera_relative_wish(wish)
	p.try_fake(kind, aim)
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule("Fake · %s" % FakeMotion.kind_name(kind), "fake")


## Hold `dribble` while possessing to bounce; release gathers (new steps + 3 s).
## Soft auto-start near 3 s / last step when legal. Dribble intent gated through
## host ActionPipeline before rules.try_begin_dribble.
func update_dribble_input() -> void:
	if _host == null:
		return
	var match_state: int = int(_host.get("match_state"))
	if match_state != MatchController.MatchState.LIVE:
		end_controlled_dribble()
		return
	try_soft_auto_dribble()
	var p: Player = _host.get("controlled_player") as Player
	var ball: Ball = _host.get("ball") as Ball
	var rules: HandballRules = _host.get("rules") as HandballRules
	var input_manager: InputManager = _host.get("input_manager") as InputManager
	if p == null or ball == null:
		end_controlled_dribble()
		return
	var want := input_manager.dribble_held() if input_manager else Input.is_action_pressed("dribble")
	if want:
		# Gate start attempts (possession / GK / fake / charge → reject or noop).
		# Edge-trigger feedback when holding without possession so banners don't spam.
		if not p.dribbling:
			var edge := (
				input_manager.dribble_just_pressed()
				if input_manager
				else Input.is_action_just_pressed("dribble")
			)
			var may_start := p.has_ball and not p.is_goalkeeper and ball.carrier == p
			if may_start or edge:
				var drib_gate: ActionResult = null
				if _host.has_method("_gate_action"):
					drib_gate = _host.call("_gate_action", ActionRequest.Kind.DRIBBLE, p) as ActionResult
				if drib_gate == null or not drib_gate.should_execute():
					return
				if rules and rules.try_begin_dribble(p):
					p.dribbling = true
					if p.has_method("clear_pivot_foot"):
						p.clear_pivot_foot()
				# Double-dribble violation is handled by rules → restart.
		elif rules and rules.last_dribble_was_assist:
			# Player takes over the soft-assist stream; release will gather.
			rules.last_dribble_was_assist = false
	elif p.dribbling:
		if rules and rules.last_dribble_was_assist:
			# Soft assist keeps bouncing until pass/shot or player takeover.
			pass
		else:
			end_controlled_dribble()


## Soft assist for any live carrier (human or AI) near hold/step limits.
func try_soft_auto_dribble() -> void:
	if _host == null:
		return
	var auto_assist := bool(_host.get("auto_dribble_assist"))
	var ball: Ball = _host.get("ball") as Ball
	var rules: HandballRules = _host.get("rules") as HandballRules
	var controlled: Player = _host.get("controlled_player") as Player
	if not auto_assist or ball == null or rules == null:
		return
	var carrier: Player = ball.carrier
	if carrier == null or carrier.is_goalkeeper or carrier.dribbling:
		return
	if bool(_host.get("_charging")) and carrier == controlled:
		return
	if carrier.has_method("is_faking") and carrier.is_faking():
		return
	if rules.try_auto_dribble_assist(carrier):
		carrier.dribbling = true
		if carrier.has_method("clear_pivot_foot"):
			carrier.clear_pivot_foot()
		if _host.has_method("_update_rules_hud"):
			_host.call("_update_rules_hud")


## Release controlled dribble → rules re-catch (steps + 3 s reset).
func end_controlled_dribble() -> void:
	if _host == null:
		return
	var p: Player = _host.get("controlled_player") as Player
	var rules: HandballRules = _host.get("rules") as HandballRules
	if p == null or not p.dribbling:
		return
	p.dribbling = false
	if rules:
		rules.end_dribble(p)
	if _host.has_method("_sync_carrier_pivot"):
		_host.call("_sync_carrier_pivot", p)
	if _host.has_method("_update_rules_hud"):
		_host.call("_update_rules_hud")


func _aim_direction_for(p: Player) -> Vector3:
	if p == null:
		return Vector3.FORWARD
	# Reuse shot/pass aim so fakes match face vs mouse mode.
	var controlled: Player = _host.get("controlled_player") as Player if _host else null
	if p == controlled and _host != null and _host.has_method("_compute_aim"):
		var aim: Vector3 = _host.call("_compute_aim", false) as Vector3
		if aim.length_squared() > 0.01:
			return aim
	return p.face_direction()
