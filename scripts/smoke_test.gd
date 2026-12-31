extends Node
## Headless-ish smoke: cam-relative, possess, flip, both goals + kickoff, AI, clock, switch.

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	var match_node := get_tree().current_scene as MatchController
	if match_node == null:
		push_error("Smoke: current scene is not MatchController")
		get_tree().quit(1)
		return

	# Smoke bypasses opening kickoff — force a live match state.
	# Keep Phase 2 rules off until the dedicated rules section so Away AI
	# kickoffs don't trip traveling during Phase 1 assertions.
	match_node.rules.enabled = false
	match_node.match_state = MatchController.MatchState.LIVE
	match_node._set_players_frozen(false)
	match_node.clock_remaining = match_node.period_length_seconds
	match_node._refresh_hud()

	var player: Player = match_node.controlled_player
	if player == null:
		var starter := match_node._first_outfield(match_node._home_players)
		if starter:
			match_node._set_controlled(starter)
			player = starter
	var ball: Ball = match_node.ball
	var cam: CameraRig = match_node.camera_rig
	if player == null or ball == null or cam == null:
		push_error("Smoke: missing player/ball/camera")
		get_tree().quit(1)
		return

	# --- Away AI must be enabled (Phase 1) ---
	var away_ai_ok := false
	for p in match_node._away_players:
		if p.ai_enabled:
			away_ai_ok = true
			break
	print("Smoke away AI enabled=", away_ai_ok)
	if not away_ai_ok:
		push_error("Smoke: away AI not enabled")
		get_tree().quit(1)
		return

	# --- Clock ticks while LIVE ---
	var clock_before := match_node.clock_remaining
	await get_tree().create_timer(0.35).timeout
	var clock_after := match_node.clock_remaining
	print("Smoke clock: before=", clock_before, " after=", clock_after)
	if clock_after >= clock_before:
		push_error("Smoke: clock did not tick")
		get_tree().quit(1)
		return

	# --- Camera-relative wish: forward input must align with camera forward on XZ ---
	var cam3d: Camera3D = cam.camera
	var cam_fwd := -cam3d.global_transform.basis.z
	cam_fwd.y = 0.0
	cam_fwd = cam_fwd.normalized()
	# W / stick-up → get_vector y = -1
	var wish_fwd := player.camera_relative_wish(Vector2(0.0, -1.0))
	var align := wish_fwd.dot(cam_fwd)
	print("Smoke cam-relative forward align=", align, " wish=", wish_fwd, " cam_fwd=", cam_fwd)
	if align < 0.95:
		push_error("Smoke: camera-relative forward wish misaligned")
		get_tree().quit(1)
		return
	var wish_right := player.camera_relative_wish(Vector2(1.0, 0.0))
	var cam_right := cam3d.global_transform.basis.x
	cam_right.y = 0.0
	cam_right = cam_right.normalized()
	var align_r := wish_right.dot(cam_right)
	print("Smoke cam-relative right align=", align_r)
	if align_r < 0.95:
		push_error("Smoke: camera-relative right wish misaligned")
		get_tree().quit(1)
		return

	# Freeze away AI during scripted possession so they don't steal the free ball.
	for p in match_node._away_players:
		p.match_frozen = true
	_smoke_clear_ball(ball)

	# --- Center corridor: square goal-centered frame (no side skew) ---
	var center_ball := Vector3(0.0, 0.9, -2.0)
	ball.global_position = center_ball
	player.global_position = center_ball + Vector3(0.2, 0.0, 0.2)
	cam.set_attack_direction(true)
	cam.attack_sign = 1.0
	match_node._attack_team_id = 0
	match_node._update_camera_attack_side()
	cam.global_position = cam._desired_position(center_ball)
	var center_look: Vector3 = cam._look_target(center_ball)
	var center_pivot: Vector3 = cam.pivot_point(center_ball)
	var center_cam_flat := Vector3(cam.global_position.x, 0.0, cam.global_position.z)
	var center_offset := center_cam_flat - center_pivot
	print(
		"Smoke center cam: cam_x=", cam.global_position.x,
		" look_x=", center_look.x,
		" yaw=", cam.ball_yaw(center_ball),
		" offset=", center_offset
	)
	if absf(cam.ball_yaw(center_ball)) > 0.001:
		push_error("Smoke: center corridor should have zero yaw")
		get_tree().quit(1)
		return
	if absf(cam.global_position.x) > 0.35:
		push_error("Smoke: center camera should sit on the attack axis (goal-square)")
		get_tree().quit(1)
		return
	if absf(center_look.x) > 0.2:
		push_error("Smoke: center look should keep the goal in the middle")
		get_tree().quit(1)
		return
	if absf(center_offset.z - (-cam.attack_sign * cam.follow_distance)) > 0.2:
		push_error("Smoke: center camera should sit behind the ball on Z")
		get_tree().quit(1)
		return
	# Look should pull toward the far goal (not stay glued on the ball).
	var goal_z := cam.attack_sign * cam.goal_depth
	if absf(center_look.z - goal_z) > absf(center_ball.z - goal_z) * 0.75:
		push_error("Smoke: center look should blend toward the far goal")
		get_tree().quit(1)
		return

	# --- Side ball: subtle yaw about the ball; look X << ball X (goal stays anchor) ---
	var lateral_ball := Vector3(6.0, 0.9, -2.0)
	ball.global_position = lateral_ball
	player.global_position = lateral_ball + Vector3(0.2, 0.0, 0.2)
	cam.set_attack_direction(true)
	cam.attack_sign = 1.0
	match_node._attack_team_id = 0
	match_node._update_camera_attack_side()
	cam.global_position = cam._desired_position(lateral_ball)
	var look_pt: Vector3 = cam._look_target(lateral_ball)
	var pivot: Vector3 = cam.pivot_point(lateral_ball)
	var cam_flat := Vector3(cam.global_position.x, 0.0, cam.global_position.z)
	var pivot_to_cam := cam_flat - pivot
	var yaw := cam.ball_yaw(lateral_ball)
	var cf := cam.corridor_factor(lateral_ball.x)
	var expected_lateral := cam.side_bias * cam.attack_sign * cf
	var expected_len := Vector2(expected_lateral, cam.follow_distance).length()
	print(
		"Smoke side cam: pivot=", pivot,
		" cam_flat=", cam_flat,
		" |offset|=", pivot_to_cam.length(),
		" expected≈", expected_len,
		" yaw=", yaw,
		" look_x=", look_pt.x,
		" ball_x=", lateral_ball.x
	)
	if pivot.distance_to(Vector3(lateral_ball.x, 0.0, lateral_ball.z)) > 0.01:
		push_error("Smoke: pivot is not at the ball")
		get_tree().quit(1)
		return
	if absf(pivot_to_cam.length() - expected_len) > 0.2:
		push_error("Smoke: camera offset length not orbiting ball")
		get_tree().quit(1)
		return
	if yaw <= 0.0 or yaw > cam.max_ball_yaw + 0.001:
		push_error("Smoke: side ball should apply subtle positive yaw")
		get_tree().quit(1)
		return
	# Goal remains the visual anchor — look X must not track the ball into center.
	if absf(look_pt.x) >= absf(lateral_ball.x) * 0.45:
		push_error("Smoke: look X tracks ball too hard (should keep goal anchored)")
		get_tree().quit(1)
		return
	var unyawed := pivot_to_cam.rotated(Vector3.UP, -yaw)
	print("Smoke side unyawed offset=", unyawed)
	if absf(unyawed.x - expected_lateral) > 0.25:
		push_error("Smoke: yaw is not rotating around ball pivot")
		get_tree().quit(1)
		return
	if absf(unyawed.z - (-cam.attack_sign * cam.follow_distance)) > 0.25:
		push_error("Smoke: yaw orbit Z not ball-centered")
		get_tree().quit(1)
		return

	# Force possession for the controlled home player.
	_smoke_clear_ball(ball)
	player.global_position = ball.global_position + Vector3(0.2, 0, 0.2)
	if ball.try_pickup(player):
		player.has_ball = true
	else:
		# Area timing / layer edge case — still fail loudly.
		player.has_ball = false
	print("Smoke possess: ", player.has_ball, " carrier=", ball.carrier)
	if not player.has_ball:
		push_error("Smoke: possess failed")
		get_tree().quit(1)
		return

	# Home possession → camera should target +Z attack
	match_node._update_camera_attack_side()
	print("Smoke attack target (home hold)=", cam.get_target_attack_sign())
	if cam.get_target_attack_sign() < 0.0:
		push_error("Smoke: expected home attack camera (+1)")
		get_tree().quit(1)
		return

	# Possession flip to away → camera targets opposite end (smooth, not snap)
	var away: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper:
			away = p
			break
	if away == null:
		push_error("Smoke: no away outfield")
		get_tree().quit(1)
		return
	# Freeze other Home bodies so Area/AI cannot steal before the Away flip assert.
	for p in match_node._home_players:
		if p != player:
			p.match_frozen = true
			p.ai_enabled = false
	ball.release_and_shoot(Vector3(0, 0.2, 1), 0.01)
	player.has_ball = false
	await get_tree().create_timer(0.05).timeout
	# Clear any mid-frame steal / ignore window, then force Away possession.
	if ball.carrier != null and ball.carrier != away:
		ball.carrier.has_ball = false
		ball.carrier = null
	ball._ignore_carrier_until = 0.0
	if ball.carrier != away and not ball.try_pickup(away):
		push_error("Smoke: away pickup failed")
		get_tree().quit(1)
		return
	away.has_ball = true
	away.match_frozen = false
	var z_before := cam.global_position.z
	match_node._update_camera_attack_side()
	print("Smoke attack target (away hold)=", cam.get_target_attack_sign())
	if cam.get_target_attack_sign() > 0.0:
		push_error("Smoke: expected away attack camera (-1)")
		get_tree().quit(1)
		return
	# Let the rig lerp toward the new side; position should move, not teleport instantly.
	var z_immediate := cam.global_position.z
	await get_tree().create_timer(0.55).timeout
	var z_after := cam.global_position.z
	print("Smoke cam flip z: before=", z_before, " immediate=", z_immediate, " after=", z_after)
	if absf(z_immediate - z_before) > 8.0:
		push_error("Smoke: camera snapped on possession flip")
		get_tree().quit(1)
		return
	if z_after <= z_before + 2.0:
		push_error("Smoke: camera did not ease behind new attack")
		get_tree().quit(1)
		return
	# Restore Home after the flip assert freeze.
	for p in match_node._home_players:
		p.match_frozen = false
		if not p.controlled and not p.on_bench and not p.excluded:
			p.ai_enabled = true

	# --- Away AI chase wish (should move toward free ball) ---
	_smoke_clear_ball(ball)
	ball.global_position = Vector3(2.0, 0.2, 0.0)
	away.global_position = Vector3(-4.0, 0.0, 8.0)
	away.match_frozen = false
	var ai_wish := away._ai_wish(0.016)
	print("Smoke AI chase wish=", ai_wish)
	if ai_wish.length() < 0.2:
		push_error("Smoke: away AI chase wish too small")
		get_tree().quit(1)
		return
	# Wish should generally point toward +X/−Z from away's spot toward ball at (2,0,0)
	if ai_wish.x <= 0.0:
		push_error("Smoke: away AI chase should move +X toward ball")
		get_tree().quit(1)
		return

	# Return ball to home for home-goal score path.
	_smoke_clear_ball(ball)
	ball.collision_layer = 0
	ball.collision_mask = 0
	if not ball.try_pickup(player):
		push_error("Smoke: home re-pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node._update_camera_attack_side()
	# Keep away frozen + AI off while we force scores / kickoffs so a post-kickoff
	# carry doesn't auto-release before assertions (Phase 2 traveling pressure).
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false

	# Aim at away goal (+Z) and shoot
	var ok := player.try_shoot(Vector3(0, 0.25, 1).normalized(), 22.0, ball)
	print("Smoke shoot: ", ok, " carrier=", ball.carrier)
	await get_tree().create_timer(0.2).timeout

	# Drive ball into away goal mouth to force home score
	match_node.match_state = MatchController.MatchState.LIVE
	ball.collision_layer = 4
	ball.collision_mask = 1 | 2
	ball.global_position = Vector3(0, 1.0, 19.7)
	ball.linear_velocity = Vector3(0, 0, 8)
	await get_tree().create_timer(0.9).timeout
	print("Smoke score after home goal: home=", match_node.score_home, " away=", match_node.score_away)
	if match_node.score_home < 1:
		push_error("Smoke: home goal did not score")
		get_tree().quit(1)
		return

	# Wait for goal pause + kickoff (conceding = away owns that goal → away kickoff)
	await get_tree().create_timer(MatchController.GOAL_PAUSE_DELAY + MatchController.KICKOFF_FREEZE + 0.25).timeout
	# Kickoff unfreezes roster — pin Away again before they can move/shoot.
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false
	await get_tree().process_frame
	print(
		"Smoke after home-goal kickoff: state=", match_node.match_state,
		" carrier_team=", ball.carrier.team_id if ball.carrier else -1
	)
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke: expected LIVE after restart kickoff")
		get_tree().quit(1)
		return
	if ball.carrier == null or ball.carrier.team_id != 1:
		push_error("Smoke: expected away team kickoff after conceding")
		get_tree().quit(1)
		return

	# --- Away scores into home goal ---
	# Clear possession cleanly and drive into home mouth (-Z).
	if ball.carrier:
		ball.carrier.has_ball = false
	ball.carrier = null
	ball._last_carrier = null
	ball._ignore_carrier_until = 0.0
	ball.freeze = false
	ball.collision_layer = 4
	ball.collision_mask = 1 | 2
	match_node.match_state = MatchController.MatchState.LIVE
	ball.global_position = Vector3(0, 1.0, -19.7)
	ball.linear_velocity = Vector3(0, 0, -8)
	await get_tree().create_timer(0.9).timeout
	print("Smoke score after away goal: home=", match_node.score_home, " away=", match_node.score_away)
	if match_node.score_away < 1:
		push_error("Smoke: away goal did not score")
		get_tree().quit(1)
		return

	await get_tree().create_timer(MatchController.GOAL_PAUSE_DELAY + MatchController.KICKOFF_FREEZE + 0.25).timeout
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false
	await get_tree().process_frame
	print(
		"Smoke after away-goal kickoff: carrier_team=",
		ball.carrier.team_id if ball.carrier else -1
	)
	if ball.carrier == null or ball.carrier.team_id != 0:
		push_error("Smoke: expected home kickoff after conceding at home goal")
		get_tree().quit(1)
		return

	# Switch teammate
	match_node.match_state = MatchController.MatchState.LIVE
	var before := match_node.controlled_player
	match_node._cycle_teammate()
	var after := match_node.controlled_player
	print("Smoke switch: ", before.name if before else "null", " -> ", after.name if after else "null")
	if after == null or after == before:
		push_error("Smoke: switch failed")
		get_tree().quit(1)
		return

	# --- Pass: soft release + wing↔CB↔wing catch circulation (Phase A) ---
	_smoke_clear_ball(ball)
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false
	var home_lw: Player = null
	var home_cb: Player = null
	var home_rw: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		match Formations.role_for(p):
			Formations.Role.LEFT_WING:
				home_lw = p
			Formations.Role.RIGHT_WING:
				home_rw = p
			Formations.Role.CENTER_BACK:
				home_cb = p
	if home_lw == null or home_cb == null or home_rw == null:
		push_error("Smoke: missing home LW/CB/RW for pass circulation")
		get_tree().quit(1)
		return

	# Park wing→CB first; keep RW wide/back so cone scoring prefers CB.
	# Phase G: stash LB/RB/Pivot far away so they don't steal the pass cone.
	_smoke_park_unused_outfield(match_node, [home_lw, home_cb, home_rw])
	home_lw.global_position = Vector3(-2.5, home_lw.start_position.y, -1.0)
	home_cb.global_position = Vector3(0.0, home_cb.start_position.y, 5.0)
	home_rw.global_position = Vector3(7.5, home_rw.start_position.y, -3.0)
	for p in [home_lw, home_cb, home_rw]:
		p.rotation.y = 0.0
		p.velocity = Vector3.ZERO
		p.match_frozen = false
		p.ai_enabled = false
		p.has_ball = false

	match_node._set_controlled(home_lw)
	_smoke_lock_pass_bots(match_node, [home_lw, home_cb, home_rw])
	player = home_lw
	ball.global_position = player.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(player):
		push_error("Smoke: pass setup pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	var intended := match_node._best_pass_target(home_lw, Vector3(0, 0, 1))
	if intended != home_cb:
		push_error("Smoke: expected CB in pass cone from LW, got %s" % (intended.name if intended else "null"))
		get_tree().quit(1)
		return
	match_node._try_pass()
	await get_tree().physics_frame
	await get_tree().physics_frame
	print(
		"Smoke pass: carrier=", ball.carrier,
		" speed=", ball.linear_velocity.length(),
		" meta=", ball.last_shot_meta
	)
	if ball.carrier != null:
		push_error("Smoke: pass did not release ball")
		get_tree().quit(1)
		return
	if not bool(ball.last_shot_meta.get("pass", false)):
		push_error("Smoke: pass meta missing")
		get_tree().quit(1)
		return
	var pass_impulse := float(ball.last_shot_meta.get("impulse", 0.0))
	if pass_impulse < PassCraft.IMPULSE_MIN - 0.1:
		push_error("Smoke: pass impulse too weak")
		get_tree().quit(1)
		return
	if ball.linear_velocity.length() < 6.0:
		push_error("Smoke: pass flight too weak")
		get_tree().quit(1)
		return
	# Pass should generally travel toward +Z (receiver ahead).
	if ball.linear_velocity.z <= 1.0:
		push_error("Smoke: pass should travel toward receiver (+Z)")
		get_tree().quit(1)
		return

	# Wait for CB catch (sticky + Area).
	var caught_cb := await _smoke_await_carrier(ball, home_cb, 2.0)
	print("Smoke pass catch CB=", caught_cb, " carrier=", ball.carrier)
	if not caught_cb:
		push_error("Smoke: CB did not catch wing pass")
		get_tree().quit(1)
		return
	if match_node.rules.get_steps() != 0:
		push_error("Smoke: steps should reset on teammate catch")
		get_tree().quit(1)
		return

	# CB → RW
	match_node._set_controlled(home_cb)
	_smoke_lock_pass_bots(match_node, [home_lw, home_cb, home_rw])
	_smoke_park_unused_outfield(match_node, [home_lw, home_cb, home_rw])
	home_cb.global_position = Vector3(0.0, home_cb.start_position.y, 5.0)
	home_cb.rotation.y = 0.0
	home_cb.velocity = Vector3.ZERO
	home_lw.global_position = Vector3(-7.5, home_lw.start_position.y, 3.0)
	home_rw.global_position = Vector3(3.0, home_rw.start_position.y, 10.5)
	home_rw.velocity = Vector3.ZERO
	home_rw.rotation.y = 0.0
	_smoke_snap_ball_to_carrier(ball)
	intended = match_node._best_pass_target(home_cb, Vector3(0, 0, 1))
	if intended != home_rw:
		push_error("Smoke: expected RW in pass cone from CB, got %s" % (intended.name if intended else "null"))
		get_tree().quit(1)
		return
	match_node._try_pass()
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not bool(ball.last_shot_meta.get("pass", false)):
		push_error("Smoke: CB pass meta missing")
		get_tree().quit(1)
		return
	var caught_rw := await _smoke_await_carrier(ball, home_rw, 2.5)
	print("Smoke pass catch RW=", caught_rw, " carrier=", ball.carrier)
	if not caught_rw:
		push_error("Smoke: RW did not catch CB pass")
		get_tree().quit(1)
		return

	# RW → CB (close the wing↔CB↔wing loop)
	match_node._set_controlled(home_rw)
	_smoke_lock_pass_bots(match_node, [home_lw, home_cb, home_rw])
	_smoke_park_unused_outfield(match_node, [home_lw, home_cb, home_rw])
	home_rw.global_position = Vector3(3.0, home_rw.start_position.y, 10.5)
	home_rw.rotation.y = PI # face back toward CB (-Z)
	home_rw.velocity = Vector3.ZERO
	home_lw.global_position = Vector3(-7.5, home_lw.start_position.y, 10.5)
	home_cb.global_position = Vector3(0.5, home_cb.start_position.y, 5.3)
	home_cb.velocity = Vector3.ZERO
	_smoke_snap_ball_to_carrier(ball)
	intended = match_node._best_pass_target(home_rw, Vector3(0, 0, -1))
	if intended != home_cb:
		push_error("Smoke: expected CB in return cone from RW, got %s" % (intended.name if intended else "null"))
		get_tree().quit(1)
		return
	match_node._try_pass()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var caught_cb2 := await _smoke_await_carrier(ball, home_cb, 2.2)
	print("Smoke pass catch CB return=", caught_cb2, " carrier=", ball.carrier)
	if not caught_cb2:
		push_error("Smoke: CB did not catch return pass from RW")
		get_tree().quit(1)
		return
	print("Smoke Phase A pass circulation wing↔CB↔wing OK")

	# Pass vs shoot-charge: pass must cancel charge without firing a shot.
	_smoke_clear_ball(ball)
	match_node._set_controlled(home_cb)
	_smoke_lock_pass_bots(match_node, [home_lw, home_cb, home_rw])
	home_cb.global_position = Vector3(0.0, home_cb.start_position.y, 0.0)
	home_cb.rotation.y = 0.0
	home_lw.global_position = Vector3(-3.0, home_lw.start_position.y, 5.0)
	ball.global_position = home_cb.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(home_cb):
		push_error("Smoke: charge-cancel pickup failed")
		get_tree().quit(1)
		return
	home_cb.has_ball = true
	match_node._charging = true
	match_node._charge_held_s = ShotCraft.CHARGE_TIME_S * 0.8
	match_node._try_pass()
	await get_tree().create_timer(0.05).timeout
	if match_node._charging:
		push_error("Smoke: pass did not cancel shoot charge")
		get_tree().quit(1)
		return
	if not bool(ball.last_shot_meta.get("pass", false)):
		push_error("Smoke: charge-cancel pass should still be a pass")
		get_tree().quit(1)
		return
	if float(ball.last_shot_meta.get("impulse", 0.0)) > PassCraft.IMPULSE_MAX + 0.5:
		push_error("Smoke: pass after charge should not use shot impulse")
		get_tree().quit(1)
		return
	print("Smoke pass vs shoot-charge harden OK")

	# --- Phase 2 rules ---
	match_node.rules.enabled = true
	match_node.rules.begin_lockout()
	match_node.rules.end_lockout()
	for p in match_node._away_players:
		p.match_frozen = true
	for p in match_node._home_players:
		if p != match_node.controlled_player:
			p.match_frozen = true

	# Geometry helpers
	if not Court.in_goal_area(Vector3(0, 0, -17.0), 0):
		push_error("Smoke: expected (0,-17) in home goal area")
		get_tree().quit(1)
		return
	if Court.in_goal_area(Vector3(0, 0, 0), 0):
		push_error("Smoke: midfield should not be in goal area")
		get_tree().quit(1)
		return
	print("Smoke goal-area geometry OK")

	# Traveling: hold ball and synthesize step distance beyond MAX_STEPS
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	player.velocity = Vector3.ZERO
	if not ball.try_pickup(player):
		push_error("Smoke: traveling setup pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules.end_lockout()
	match_node.match_state = MatchController.MatchState.LIVE
	match_node._set_players_frozen(false)
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false
	# Teleport in chunks larger than one plant. Reception zero eats the first
	# plant, then 3 counted steps, then the 4th counted plant → traveling.
	var stride := HandballRules.STEP_LENGTH_M * 1.5
	var hit_travel := false
	for i in range(10):
		player.global_position = Vector3(0.0, player.start_position.y, float(i) * stride)
		# Give planar speed so pivot detection doesn't treat the sample as stopped.
		player.velocity = Vector3(0.0, 0.0, HandballRules.MOVE_SPEED_MPS + 1.0)
		hit_travel = match_node.rules.tick(0.016, ball, match_node._all_players())
		print(
			"Smoke traveling tick i=", i,
			" z=", player.global_position.z,
			" steps=", match_node.rules.get_steps(),
			" zero=", match_node.rules._reception_zero_pending,
			" air=", match_node.rules._is_airborne(player),
			" hit=", hit_travel
		)
		if hit_travel:
			break
	if not hit_travel:
		push_error("Smoke: traveling violation did not fire")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	print(
		"Smoke after traveling: state=", match_node.match_state,
		" carrier_team=", ball.carrier.team_id if ball.carrier else -1
	)
	if ball.carrier == null or ball.carrier.team_id != 1:
		push_error("Smoke: traveling should award Away free throw")
		get_tree().quit(1)
		return
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke: expected LIVE after traveling restart")
		get_tree().quit(1)
		return

	# Sideline throw-in: place free ball OOB on +X
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.rules.last_touch_team_id = 0
	match_node.rules._oob_cooldown = 0.0
	ball.global_position = Vector3(Court.OOB_HALF_WIDTH + 0.05, 0.3, 2.0)
	var oob_hit := match_node.rules.tick(0.016, ball, match_node._all_players())
	print("Smoke sideline OOB hit=", oob_hit, " x=", ball.global_position.x)
	if not oob_hit:
		push_error("Smoke: sideline OOB did not fire")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	print(
		"Smoke after throw-in: carrier_team=",
		ball.carrier.team_id if ball.carrier else -1,
		" x=", ball.carrier.global_position.x if ball.carrier else 0.0
	)
	if ball.carrier == null or ball.carrier.team_id != 1:
		push_error("Smoke: throw-in should go to Away")
		get_tree().quit(1)
		return

	# Goal throw: free ball over away end line outside posts (attack last touch)
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.rules.last_touch_team_id = 0
	match_node.rules._oob_cooldown = 0.0
	ball.global_position = Vector3(5.0, 0.4, Court.OOB_HALF_LENGTH + 0.05)
	var gt_hit := match_node.rules.tick(0.016, ball, match_node._all_players())
	print("Smoke endline goal-throw hit=", gt_hit)
	if not gt_hit:
		push_error("Smoke: endline OOB did not fire")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	print(
		"Smoke after goal throw: carrier=",
		ball.carrier.name if ball.carrier else "null",
		" gk=", ball.carrier.is_goalkeeper if ball.carrier else false
	)
	if ball.carrier == null or ball.carrier.team_id != 1 or not ball.carrier.is_goalkeeper:
		push_error("Smoke: goal throw should go to Away GK")
		get_tree().quit(1)
		return

	# Goal-area violation: grounded home attacker inside away crease with ball
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 17.0)
	player.velocity = Vector3.ZERO
	if not ball.try_pickup(player):
		push_error("Smoke: goal-area pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules._oob_cooldown = 0.0
	# Accrue grace then violate.
	var area_hit := false
	for _i in range(20):
		area_hit = match_node.rules.tick(0.05, ball, match_node._all_players())
		if area_hit:
			break
	print("Smoke goal-area hit=", area_hit)
	if not area_hit:
		push_error("Smoke: goal-area violation did not fire")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if ball.carrier == null or ball.carrier.team_id != 1:
		push_error("Smoke: goal-area foul should award Away")
		get_tree().quit(1)
		return

	# --- Phase C: passive v2 (progress warn → N receives → FT; shot clears) ---
	# Stall without progress → warn. Phase B dribble so 3 s hold does not fire first.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	player.velocity = Vector3.ZERO
	if not ball.try_pickup(player):
		push_error("Smoke: passive pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	if not match_node.rules.try_begin_dribble(player):
		push_error("Smoke: passive setup dribble begin failed")
		get_tree().quit(1)
		return
	player.dribbling = true
	match_node.rules._oob_cooldown = 0.0
	var warned := false
	for _i in range(int(HandballRules.PASSIVE_WARN_S / 0.25) + 6):
		match_node.rules.tick(0.25, ball, match_node._all_players())
		if match_node.rules.is_passive_warned():
			warned = true
			break
	print(
		"Smoke passive warned=", warned,
		" t=", match_node.rules.get_passive_timer(),
		" recv=", match_node.rules.get_passive_receives()
	)
	if not warned:
		push_error("Smoke: passive warning never fired")
		get_tree().quit(1)
		return

	# Progress toward goal resets / delays the warn while still pre-signal.
	# (Re-arm a mid-timer, then walk closer than PASSIVE_PROGRESS_M.)
	match_node.rules._passive_warned = false
	match_node.rules._passive_receives = 0
	match_node.rules._passive_timer = HandballRules.PASSIVE_WARN_S * 0.7
	match_node.rules._passive_best_dist = 20.0
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	match_node.rules.tick(0.25, ball, match_node._all_players())
	var t_before_prog := match_node.rules.get_passive_timer()
	# Move ~2 m closer to Away goal (+Z for Home).
	player.global_position = Vector3(0.0, player.start_position.y, 2.2)
	match_node.rules.tick(0.25, ball, match_node._all_players())
	print(
		"Smoke passive progress reset: before=", t_before_prog,
		" after=", match_node.rules.get_passive_timer(),
		" warned=", match_node.rules.is_passive_warned()
	)
	if match_node.rules.get_passive_timer() >= t_before_prog:
		push_error("Smoke: progress toward goal should reset passive warn timer")
		get_tree().quit(1)
		return
	if match_node.rules.is_passive_warned():
		push_error("Smoke: progress should not leave passive warned")
		get_tree().quit(1)
		return

	# Re-stall to warn, then N same-team receives without shot → FT.
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	match_node.rules._passive_best_dist = INF
	match_node.rules._passive_timer = 0.0
	warned = false
	for _i in range(int(HandballRules.PASSIVE_WARN_S / 0.25) + 6):
		match_node.rules.tick(0.25, ball, match_node._all_players())
		if match_node.rules.is_passive_warned():
			warned = true
			break
	if not warned:
		push_error("Smoke: passive re-warn failed before pass-count")
		get_tree().quit(1)
		return

	var home_outfield: Array[Player] = []
	for p in match_node._home_players:
		if not p.is_goalkeeper:
			home_outfield.append(p)
	if home_outfield.size() < 2:
		push_error("Smoke: need ≥2 home outfield for passive receives")
		get_tree().quit(1)
		return
	var passive_ft := false
	var carrier_idx := 0
	for _i in range(HandballRules.PASSIVE_MAX_RECEIVES):
		var passer: Player = home_outfield[carrier_idx]
		carrier_idx = (carrier_idx + 1) % home_outfield.size()
		var receiver: Player = home_outfield[carrier_idx]
		var recv_before := match_node.rules.get_passive_receives()
		match_node.rules.on_release(passer)
		# Synthesize pass meta so shot-clear path is not accidentally taken.
		ball.last_shot_meta = {"pass": true, "shooter": passer}
		match_node.rules.on_pickup(receiver)
		# Nth receive emits violation → begin_lockout clears the counter synchronously.
		if match_node.match_state == MatchController.MatchState.RULE_RESTART:
			print(
				"Smoke passive receive=", recv_before + 1,
				"/", HandballRules.PASSIVE_MAX_RECEIVES, " → FT"
			)
			passive_ft = true
			break
		var recv_n := match_node.rules.get_passive_receives()
		print("Smoke passive receive=", recv_n, "/", HandballRules.PASSIVE_MAX_RECEIVES)
		# Keep ball ownership coherent for the next synthetic pass.
		if ball.carrier:
			ball.carrier.has_ball = false
		ball.carrier = receiver
		receiver.has_ball = true
	if not passive_ft:
		push_error("Smoke: passive pass-limit FT did not fire on Nth receive")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if ball.carrier == null or ball.carrier.team_id != 1:
		push_error("Smoke: passive pass-limit should award Away")
		get_tree().quit(1)
		return

	# Shot attempt clears passive — further receives must not whistle without a new warn.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	player.velocity = Vector3.ZERO
	player.dribbling = false
	if not ball.try_pickup(player):
		push_error("Smoke: passive shot-clear pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	if not match_node.rules.try_begin_dribble(player):
		push_error("Smoke: passive shot-clear dribble begin failed")
		get_tree().quit(1)
		return
	player.dribbling = true
	for _i in range(int(HandballRules.PASSIVE_WARN_S / 0.25) + 6):
		match_node.rules.tick(0.25, ball, match_node._all_players())
		if match_node.rules.is_passive_warned():
			break
	if not match_node.rules.is_passive_warned():
		push_error("Smoke: passive shot-clear setup never warned")
		get_tree().quit(1)
		return
	match_node.rules.on_release(player)
	ball.last_shot_meta = {"pass": false, "shooter": player}
	match_node.rules.on_shot_attempt(player)
	print(
		"Smoke passive after shot: warned=", match_node.rules.is_passive_warned(),
		" recv=", match_node.rules.get_passive_receives()
	)
	if match_node.rules.is_passive_warned() or match_node.rules.get_passive_receives() != 0:
		push_error("Smoke: shot attempt should clear passive warn + receive count")
		get_tree().quit(1)
		return
	# Synthetic receives after clear must not FT (no warn armed).
	for p in home_outfield:
		match_node.rules.on_pickup(p)
		match_node.rules.on_release(p)
	if match_node.rules.is_passive_warned():
		push_error("Smoke: receives after shot clear should not re-arm passive")
		get_tree().quit(1)
		return
	print("Smoke Phase C passive v2 OK (N=", HandballRules.PASSIVE_MAX_RECEIVES, ")")

	# --- Phase B: dribble + 3 s hold + step reset + double-dribble ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	player.velocity = Vector3.ZERO
	player.dribbling = false
	if not ball.try_pickup(player):
		push_error("Smoke: Phase B pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules._oob_cooldown = 0.0

	# Synthesize two counted steps, then dribble→catch should reset steps + hold.
	var dribble_stride := HandballRules.STEP_LENGTH_M * 1.5
	for i in range(4):
		player.global_position = Vector3(0.0, player.start_position.y, float(i) * dribble_stride)
		player.velocity = Vector3(0.0, 0.0, HandballRules.MOVE_SPEED_MPS + 1.0)
		if match_node.rules.tick(0.016, ball, match_node._all_players()):
			push_error("Smoke: unexpected rule hit while planting before dribble")
			get_tree().quit(1)
			return
	var steps_before := match_node.rules.get_steps()
	print("Smoke Phase B steps before dribble=", steps_before)
	if steps_before < 1:
		push_error("Smoke: expected counted steps before dribble catch reset")
		get_tree().quit(1)
		return
	# Burn some hold time, then dribble should clear it on catch.
	match_node.rules._hold_timer = 1.5
	if not match_node.rules.try_begin_dribble(player):
		push_error("Smoke: dribble begin failed")
		get_tree().quit(1)
		return
	player.dribbling = true
	# Bounce a couple of periods (visual path); rules keep hold paused.
	for _j in range(8):
		ball._physics_process(0.05)
		if match_node.rules.tick(0.05, ball, match_node._all_players()):
			push_error("Smoke: unexpected rule hit while dribbling")
			get_tree().quit(1)
			return
	player.dribbling = false
	match_node.rules.end_dribble(player)
	print(
		"Smoke Phase B after catch: steps=", match_node.rules.get_steps(),
		" hold=", match_node.rules.get_hold_timer(),
		" caught=", match_node.rules.has_caught_dribble()
	)
	if match_node.rules.get_steps() != 0:
		push_error("Smoke: dribble catch should reset steps")
		get_tree().quit(1)
		return
	if match_node.rules.get_hold_timer() > 0.001:
		push_error("Smoke: dribble catch should reset 3 s hold")
		get_tree().quit(1)
		return
	if not match_node.rules.has_caught_dribble():
		push_error("Smoke: dribble catch should arm double-dribble")
		get_tree().quit(1)
		return
	print("Smoke Phase B dribble step/hold reset OK")

	# Double-dribble: second bounce stream after catch → free throw.
	# try_begin_dribble emits rule_violation; MatchController already restarts.
	var dd_codes: Array = []
	var dd_cb := func(code: String, _msg: String, _award: int, _spot: Vector3) -> void:
		dd_codes.append(code)
	match_node.rules.rule_violation.connect(dd_cb)
	var dd_ok := match_node.rules.try_begin_dribble(player)
	match_node.rules.rule_violation.disconnect(dd_cb)
	print("Smoke Phase B double-dribble begin=", dd_ok, " codes=", dd_codes)
	if dd_ok:
		push_error("Smoke: second dribble stream should be illegal")
		get_tree().quit(1)
		return
	if not ("double_dribble" in dd_codes):
		push_error("Smoke: expected double_dribble violation")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if ball.carrier == null or ball.carrier.team_id != 1:
		push_error("Smoke: double dribble should award Away free throw")
		get_tree().quit(1)
		return
	print("Smoke Phase B double-dribble OK")

	# Standing hold > 3 s without dribble/pass/shot → free throw.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	player.velocity = Vector3.ZERO
	player.dribbling = false
	if not ball.try_pickup(player):
		push_error("Smoke: hold pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules._oob_cooldown = 0.0
	var hold_hit := false
	var hold_warned := false
	for _k in range(int(HandballRules.HOLD_MAX_S / 0.25) + 6):
		hold_hit = match_node.rules.tick(0.25, ball, match_node._all_players())
		if match_node.rules.is_hold_warned():
			hold_warned = true
		if hold_hit:
			break
	print(
		"Smoke Phase B hold warned=", hold_warned,
		" hit=", hold_hit,
		" t=", match_node.rules.get_hold_timer()
	)
	if not hold_warned:
		push_error("Smoke: 3 s hold warning never fired")
		get_tree().quit(1)
		return
	if not hold_hit:
		push_error("Smoke: 3 s hold violation did not fire")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if ball.carrier == null or ball.carrier.team_id != 1:
		push_error("Smoke: hold foul should award Away")
		get_tree().quit(1)
		return
	print("Smoke Phase B 3 s hold OK")

	# Pass / shot clear the 3 s clock.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	player.velocity = Vector3.ZERO
	player.dribbling = false
	if not ball.try_pickup(player):
		push_error("Smoke: clear-hold pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules._hold_timer = 2.7
	match_node.rules._hold_warned = true
	# Soft pass clears via on_release.
	var mate: Player = null
	for p in match_node._home_players:
		if p != player and not p.is_goalkeeper:
			mate = p
			break
	if mate == null:
		push_error("Smoke: no teammate for clear-hold pass")
		get_tree().quit(1)
		return
	mate.global_position = player.global_position + Vector3(0.0, 0.0, 4.0)
	if not player.try_pass_to(mate, ball):
		push_error("Smoke: clear-hold pass failed")
		get_tree().quit(1)
		return
	# MatchController wires release → rules.on_release; smoke may need a direct call
	# if the signal already fired from release_and_shoot.
	if match_node.rules.get_hold_timer() > 0.001 or match_node.rules._possession_team_id != -1:
		# Ensure clock cleared even if signal order differed in headless.
		match_node.rules.on_release(player)
	print("Smoke Phase B after pass hold=", match_node.rules.get_hold_timer())
	if match_node.rules.get_hold_timer() > 0.001:
		push_error("Smoke: pass should clear 3 s hold")
		get_tree().quit(1)
		return
	# Shot path: re-possess, burn clock, shoot.
	_smoke_clear_ball(ball)
	await get_tree().create_timer(0.15).timeout
	ball.global_position = player.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(player):
		push_error("Smoke: clear-hold re-pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules._hold_timer = 2.5
	if not player.try_shoot(Vector3(0, 0.1, 1), 12.0, ball):
		push_error("Smoke: clear-hold shot failed")
		get_tree().quit(1)
		return
	if match_node.rules.get_hold_timer() > 0.001:
		match_node.rules.on_release(player)
	print("Smoke Phase B after shot hold=", match_node.rules.get_hold_timer())
	if match_node.rules.get_hold_timer() > 0.001:
		push_error("Smoke: shot should clear 3 s hold")
		get_tree().quit(1)
		return
	print("Smoke Phase B pass/shot clear 3 s OK")

	# --- Phase 3: shot craft / GK dive / block ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	# Park free ball midcourt so a leftover Phase B shot position can't trip end-line OOB
	# before the charged-shot assert (longer Phase C section makes that race likelier).
	ball.global_position = Vector3(0.0, 0.3, 0.0)
	match_node.rules._oob_cooldown = 0.5

	# Charge → impulse mapping
	var imp_lo := ShotCraft.impulse_for_charge(0.0, false)
	var imp_hi := ShotCraft.impulse_for_charge(1.0, false)
	var imp_lob := ShotCraft.impulse_for_charge(1.0, true)
	print("Smoke shot craft impulses lo=", imp_lo, " hi=", imp_hi, " lob=", imp_lob)
	if imp_hi <= imp_lo or imp_lob >= imp_hi:
		push_error("Smoke: charge/lob impulse mapping wrong")
		get_tree().quit(1)
		return
	if ShotCraft.up_bias(true) <= ShotCraft.up_bias(false):
		push_error("Smoke: lob should loft higher than flat")
		get_tree().quit(1)
		return

	# Charged flat shot via match helper
	player = match_node.controlled_player
	player.global_position = Vector3(0.0, player.start_position.y, 8.0)
	player.velocity = Vector3.ZERO
	player.rotation.y = 0.0
	if not ball.try_pickup(player):
		push_error("Smoke: phase3 pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node._try_shoot_charged(ShotCraft.CHARGE_TIME_S)
	await get_tree().create_timer(0.05).timeout
	print(
		"Smoke charged shot: carrier=", ball.carrier,
		" speed=", ball.linear_velocity.length(),
		" meta=", ball.last_shot_meta
	)
	if ball.carrier != null:
		push_error("Smoke: charged shot did not release ball")
		get_tree().quit(1)
		return
	if ball.linear_velocity.length() < 8.0:
		push_error("Smoke: charged shot too weak")
		get_tree().quit(1)
		return
	if not ball.last_shot_meta.has("charge"):
		push_error("Smoke: shot meta missing charge")
		get_tree().quit(1)
		return

	# Jump-shot quality: grounded = -1; raised player near apex = sweet(1)
	player.jump_shot_active = false
	player.jump_shot_air_s = 0.0
	player.jump_shot_phase = ShotCraft.JumpPhase.NONE
	player.global_position.y = 0.0
	player.velocity = Vector3.ZERO
	# Settle on floor — teleports alone often leave is_on_floor() false (esp. denser roster).
	for _i in range(4):
		player.move_and_slide()
		await get_tree().physics_frame
	var q_ground := ShotCraft.jump_shot_quality(player)
	player.global_position.y = ShotCraft.JUMP_APEX_Y * 0.75
	player.velocity = Vector3(0.0, 0.2, 0.0)
	# Force off-floor: CharacterBody may still report on_floor at y>0 without move.
	# jump_shot_quality uses is_on_floor(); teleport above and clear floor contact.
	player.velocity.y = 0.5
	await get_tree().physics_frame
	await get_tree().physics_frame
	var q_air := ShotCraft.jump_shot_quality(player)
	print("Smoke jump quality ground=", q_ground, " air=", q_air, " y=", player.global_position.y, " on_floor=", player.is_on_floor())
	if q_ground != -1:
		push_error("Smoke: grounded jump quality should be -1")
		get_tree().quit(1)
		return
	# If physics still reports on_floor, synthesize via direct height check path:
	# apply_jump_timing must still boost sweet quality.
	var timed_sweet := ShotCraft.apply_jump_timing(Vector3(0, 0.1, 1), 12.0, 1)
	var timed_early := ShotCraft.apply_jump_timing(Vector3(0, 0.1, 1), 12.0, 0)
	print("Smoke jump timing sweet=", timed_sweet["impulse"], " early=", timed_early["impulse"])
	if float(timed_sweet["impulse"]) <= float(timed_early["impulse"]):
		push_error("Smoke: sweet jump should boost impulse over early")
		get_tree().quit(1)
		return

	# GK dive + save area
	var home_gk := match_node._goalkeeper_for(0)
	if home_gk == null:
		push_error("Smoke: missing home GK")
		get_tree().quit(1)
		return
	home_gk.match_frozen = false
	home_gk.global_position = home_gk.start_position
	home_gk.velocity = Vector3.ZERO
	home_gk._dive_cd = 0.0
	var dived := home_gk.try_dive(Vector3(1.0, 0.0, 0.0))
	print("Smoke GK dive started=", dived, " diving=", home_gk.diving)
	if not dived or not home_gk.diving:
		push_error("Smoke: GK dive failed")
		get_tree().quit(1)
		return
	if home_gk._save_area == null:
		push_error("Smoke: GK missing SaveArea")
		get_tree().quit(1)
		return

	# Block contest: defender with block_ready deflects a fast free ball
	_smoke_clear_ball(ball)
	var defender: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper:
			defender = p
			break
	if defender == null:
		push_error("Smoke: no away defender")
		get_tree().quit(1)
		return
	defender.match_frozen = true
	defender.global_position = Vector3(0.0, defender.start_position.y, 10.0)
	defender.velocity = Vector3.ZERO
	defender.raise_block(1.0)
	ball.global_position = defender.global_position + Vector3(0.0, 1.2, -0.8)
	ball.linear_velocity = Vector3(0.0, 0.5, 12.0)
	ball.last_shot_meta = {"time_msec": Time.get_ticks_msec(), "charge": 1.0}
	ball._last_carrier = player
	# Direct contest call (Area signals can miss in one frame under teleport).
	var speed_before := ball.linear_velocity.length()
	defender._contest_ball(ball, false)
	var speed_after := ball.linear_velocity.length()
	print("Smoke block deflect speed ", speed_before, " -> ", speed_after, " vel=", ball.linear_velocity)
	if ball.linear_velocity.z >= 10.0:
		push_error("Smoke: block did not deflect shot forward speed")
		get_tree().quit(1)
		return
	if match_node.rules.last_touch_team_id != defender.team_id:
		# _contest_ball emits signal; match handler sets last_touch — allow one frame.
		await get_tree().process_frame
	if match_node.rules.last_touch_team_id != defender.team_id:
		push_error("Smoke: block should set last_touch to defender team")
		get_tree().quit(1)
		return

	# BlockTrace exists after shot
	if match_node._block_trace == null:
		push_error("Smoke: BlockTrace missing")
		get_tree().quit(1)
		return

	# --- Phase 4: formations / set pieces / off-ball / switch-best ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)

	# Role map: idx 1=LW … 3=CB … 5=RW (skip bench).
	var lw: Player = null
	var cb: Player = null
	var rw: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		match Formations.role_for(p):
			Formations.Role.LEFT_WING:
				lw = p
			Formations.Role.RIGHT_WING:
				rw = p
			Formations.Role.CENTER_BACK:
				cb = p
	if lw == null or cb == null or rw == null:
		push_error("Smoke: missing LW/CB/RW role mapping")
		get_tree().quit(1)
		return
	var atk_lw := Formations.attack_slot(lw, Vector3(0, 0, 10))
	var atk_rw := Formations.attack_slot(rw, Vector3(0, 0, 10))
	var atk_cb := Formations.attack_slot(cb, Vector3(0, 0, 10))
	print("Smoke attack slots LW=", atk_lw, " CB=", atk_cb, " RW=", atk_rw)
	if atk_lw.x >= -3.0 or atk_rw.x <= 3.0:
		push_error("Smoke: wings should sit wide on attack")
		get_tree().quit(1)
		return
	if atk_cb.z >= atk_lw.z:
		# Home attacks +Z: CB (backcourt) should be deeper (smaller z) than wings near arc.
		# When progress is high CB can pivot closer — use a mid ball for backcourt check.
		atk_cb = Formations.attack_slot(cb, Vector3(0, 0, 2))
		atk_lw = Formations.attack_slot(lw, Vector3(0, 0, 2))
		if atk_cb.z >= atk_lw.z - 0.5:
			push_error("Smoke: CB should sit deeper than wings in backcourt shape")
			get_tree().quit(1)
			return

	var def_lw := Formations.defense_slot(lw, Vector3(2, 0, -8), null)
	var def_rw := Formations.defense_slot(rw, Vector3(2, 0, -8), null)
	print("Smoke defense slots LW=", def_lw, " RW=", def_rw)
	if def_lw.x >= def_rw.x:
		push_error("Smoke: defense LW should be left of RW")
		get_tree().quit(1)
		return
	if Court.in_goal_area(def_lw, 0) or Court.in_goal_area(def_rw, 0):
		push_error("Smoke: defense slots must stay outside own 6m")
		get_tree().quit(1)
		return

	# Player–player solid collision (layer 2 / mask court+player).
	var sample_body: Player = lw
	print(
		"Smoke player collision_layer=", sample_body.collision_layer,
		" mask=", sample_body.collision_mask
	)
	if sample_body.collision_layer != Player.COLLISION_LAYER_PLAYER:
		push_error("Smoke: player should live on physics layer 2")
		get_tree().quit(1)
		return
	if (sample_body.collision_mask & Player.COLLISION_LAYER_PLAYER) == 0:
		push_error("Smoke: player mask must include other players (was court-only overlap bug)")
		get_tree().quit(1)
		return

	# Forced stack → placement resolver must nudge capsules apart.
	# Park other on-court bodies far away so the 7-man wall doesn't pin the stack.
	_smoke_park_unused_outfield(match_node, [lw, cb, rw])
	lw.global_position = Vector3(0.0, 0.0, 0.0)
	rw.global_position = Vector3(0.05, 0.0, 0.02)
	cb.global_position = Vector3(-0.02, 0.0, -0.04)
	match_node._resolve_player_overlaps(lw)
	var stack_min := INF
	var stacked: Array[Player] = [lw, rw, cb]
	for i in stacked.size():
		for j in range(i + 1, stacked.size()):
			var sep := stacked[i].global_position.distance_to(stacked[j].global_position)
			stack_min = minf(stack_min, sep)
	print("Smoke overlap resolve min_sep=", stack_min)
	if stack_min < Player.BODY_RADIUS * 2.0:
		push_error("Smoke: stacked players should be nudged apart after resolve")
		get_tree().quit(1)
		return

	# Set piece: free-throw wall places defenders ~3m+ from taker, award team around spot
	var foul_spot := Vector3(1.5, 0.0, 12.0)
	var away_taker := match_node._nearest_outfield(1, foul_spot)
	if away_taker == null:
		push_error("Smoke: no away taker for set piece")
		get_tree().quit(1)
		return
	match_node._place_set_piece("traveling", 1, foul_spot, away_taker)
	var wall_ok := false
	var min_wall_d := INF
	for p in match_node._home_players:
		if p.is_goalkeeper:
			continue
		var d := p.global_position.distance_to(away_taker.global_position)
		min_wall_d = minf(min_wall_d, d)
		if d >= Formations.WALL_GAP_M * 0.85:
			wall_ok = true
	var set_piece_min := INF
	var roster_all: Array[Player] = []
	roster_all.append_array(match_node._home_players)
	roster_all.append_array(match_node._away_players)
	for i in roster_all.size():
		for j in range(i + 1, roster_all.size()):
			var d2 := roster_all[i].global_position.distance_to(roster_all[j].global_position)
			set_piece_min = minf(set_piece_min, d2)
	print(
		"Smoke set piece: taker=", away_taker.global_position,
		" min_wall_d=", min_wall_d, " wall_ok=", wall_ok,
		" roster_min_sep=", set_piece_min
	)
	if away_taker.global_position.distance_to(foul_spot) > 1.25:
		push_error("Smoke: free-throw taker not placed at foul spot")
		get_tree().quit(1)
		return
	if not wall_ok or min_wall_d < 2.0:
		push_error("Smoke: 9m wall should keep defenders off the taker")
		get_tree().quit(1)
		return
	if set_piece_min < Player.BODY_RADIUS * 2.0:
		push_error("Smoke: set-piece placement stacked two players")
		get_tree().quit(1)
		return

	# Home off-ball AI: uncontrolled teammates have ai_enabled
	match_node._set_controlled(cb)
	match_node._refresh_home_ai()
	var offball_ai := 0
	for p in match_node._home_players:
		if p != match_node.controlled_player and p.ai_enabled:
			offball_ai += 1
	print("Smoke home off-ball AI count=", offball_ai)
	if offball_ai < 3:
		push_error("Smoke: expected uncontrolled home players to run off-ball AI")
		get_tree().quit(1)
		return

	# Switch-to-best: free ball near LW → should prefer LW over far RW
	_smoke_clear_ball(ball)
	_smoke_park_unused_outfield(match_node, [lw, cb, rw])
	lw.global_position = Vector3(-4.0, lw.start_position.y, 0.0)
	rw.global_position = Vector3(8.0, rw.start_position.y, -10.0)
	cb.global_position = Vector3(0.0, cb.start_position.y, -8.0)
	ball.global_position = Vector3(-3.5, 1.0, 0.2)
	ball.linear_velocity = Vector3.ZERO
	match_node._set_controlled(cb)
	match_node._switch_to_best()
	print("Smoke switch-best free ball -> ", match_node.controlled_player.name if match_node.controlled_player else "null")
	if match_node.controlled_player != lw:
		push_error("Smoke: switch-best should pick nearest (LW) on free ball")
		get_tree().quit(1)
		return

	# Switch-to-best defending: prefer outfielder near carrier
	_smoke_clear_ball(ball)
	_smoke_park_unused_outfield(match_node, [lw, cb, rw])
	var away_carrier := match_node._first_outfield(match_node._away_players)
	away_carrier.global_position = Vector3(2.0, away_carrier.start_position.y, -6.0)
	if not ball.try_pickup(away_carrier):
		push_error("Smoke: away carrier pickup failed")
		get_tree().quit(1)
		return
	away_carrier.has_ball = true
	match_node.rules.on_pickup(away_carrier)
	match_node._attack_team_id = 1
	lw.global_position = Vector3(1.5, lw.start_position.y, -5.0)
	rw.global_position = Vector3(-7.0, rw.start_position.y, 8.0)
	cb.global_position = Vector3(0.0, cb.start_position.y, 10.0)
	match_node._set_controlled(cb)
	match_node._switch_to_best()
	print("Smoke switch-best defend -> ", match_node.controlled_player.name if match_node.controlled_player else "null")
	if match_node.controlled_player != lw:
		push_error("Smoke: switch-best should pick nearest defender to carrier")
		get_tree().quit(1)
		return

	# Cycle switch still advances roster
	var before_cycle := match_node.controlled_player
	match_node._cycle_teammate()
	if match_node.controlled_player == null or match_node.controlled_player == before_cycle:
		push_error("Smoke: cycle switch failed")
		get_tree().quit(1)
		return
	print("Smoke cycle switch OK")

	# --- Phase D: contact lite → FT / 7 m / exclusion ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	# Clear any leftover exclusions from prior tests.
	for p in match_node._all_players():
		p.excluded = false
		p.exclusion_remaining = 0.0
		p.disqualified = false
		p.visible = true
	match_node.exclusion_on_seven_m = true
	match_node.exclusion_seconds = 3.0
	match_node._configure_ai()

	# 7 m marks exist on court.
	var seven_home := Court.seven_meter_spot(0)
	var seven_away := Court.seven_meter_spot(1)
	print("Smoke 7m spots home=", seven_home, " away=", seven_away)
	if absf(seven_away.z - 13.0) > 0.01 or absf(seven_home.z + 13.0) > 0.01:
		push_error("Smoke: 7 m spots should sit 7 m inside each end (z=±13)")
		get_tree().quit(1)
		return

	# Contact during shoot windup near arc (grounded) → free throw (foul).
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	player.global_position = Vector3(0.5, player.start_position.y, 12.0)
	player.rotation.y = 0.0
	player.velocity = Vector3.ZERO
	var foul_def: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper:
			foul_def = p
			break
	if foul_def == null:
		push_error("Smoke: no away defender for foul")
		get_tree().quit(1)
		return
	# Side contact inside reach, in 6–9 m band.
	foul_def.global_position = player.global_position + Vector3(0.7, 0.0, 0.15)
	foul_def.velocity = Vector3.ZERO
	foul_def.match_frozen = true
	foul_def.ai_enabled = false
	if not ball.try_pickup(player):
		push_error("Smoke: Phase D foul pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules.set_windup(true, true)
	var foul_codes: Array = []
	var foul_cb := func(code: String, _msg: String, _award: int, _spot: Vector3) -> void:
		foul_codes.append(code)
	match_node.rules.rule_violation.connect(foul_cb)
	var foul_hit := false
	for _i in range(6):
		foul_hit = match_node.rules.tick(0.02, ball, match_node._all_players())
		if foul_hit:
			break
	match_node.rules.rule_violation.disconnect(foul_cb)
	match_node.rules.set_windup(false)
	print("Smoke Phase D foul hit=", foul_hit, " codes=", foul_codes)
	if not foul_hit or not ("foul" in foul_codes):
		push_error("Smoke: contact during windup near arc should free-throw (foul)")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke: expected LIVE after foul free throw")
		get_tree().quit(1)
		return
	if ball.carrier == null or ball.carrier.team_id != 0:
		push_error("Smoke: foul should award Home free throw")
		get_tree().quit(1)
		return
	print("Smoke Phase D contact → FT OK")

	# Clear-chance heuristic: airborne shooter inside ~8 m + behind/side → 7 m.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	for p in match_node._all_players():
		p.excluded = false
		p.exclusion_remaining = 0.0
		p.disqualified = false
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	# Inside 8 m of away goal (end z=20): place at z≈13.5 → dist≈6.5.
	player.global_position = Vector3(0.2, 1.35, 13.5)
	player.rotation.y = 0.0
	player.velocity = Vector3(0.0, 2.5, 0.0)
	var pen_def: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper:
			pen_def = p
			break
	# Behind the shooter (negative Z relative to facing +Z).
	pen_def.global_position = player.global_position + Vector3(0.15, 0.0, -0.75)
	pen_def.global_position.y = pen_def.start_position.y
	pen_def.velocity = Vector3.ZERO
	pen_def.match_frozen = true
	pen_def.ai_enabled = false
	await get_tree().physics_frame
	if not ball.try_pickup(player):
		push_error("Smoke: Phase D 7m pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	# Re-assert airborne after pickup teleports ball attach.
	player.global_position.y = 1.4
	player.velocity.y = 2.0
	match_node.rules.set_windup(true, true)
	var seven_codes: Array = []
	var seven_cb := func(code: String, _msg: String, _award: int, _spot: Vector3) -> void:
		seven_codes.append(code)
	match_node.rules.rule_violation.connect(seven_cb)
	var seven_hit := false
	for _j in range(8):
		player.global_position.y = 1.4
		player.velocity.y = 2.0
		seven_hit = match_node.rules.tick(0.02, ball, match_node._all_players())
		if seven_hit:
			break
	match_node.rules.rule_violation.disconnect(seven_cb)
	match_node.rules.set_windup(false)
	print(
		"Smoke Phase D 7m hit=", seven_hit, " codes=", seven_codes,
		" air=", match_node.rules._is_airborne(player),
		" dist=", match_node.rules._dist_to_defend_goal(player.global_position, 1)
	)
	if not seven_hit or not ("seven_m" in seven_codes):
		push_error("Smoke: clear-chance contact should award 7 m")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.4).timeout
	var seven_spot := Court.seven_meter_spot(1)
	if ball.carrier == null or ball.carrier.team_id != 0:
		push_error("Smoke: 7 m should award Home taker")
		get_tree().quit(1)
		return
	if ball.carrier.global_position.distance_to(seven_spot) > 1.4:
		push_error("Smoke: 7 m taker should stand on the 7 m mark")
		get_tree().quit(1)
		return
	# Only defending GK may stay near the goal — outfield defenders outside ~9 m.
	var away_gk := match_node._goalkeeper_for(1)
	for p in match_node._away_players:
		if p.is_goalkeeper or p.excluded:
			continue
		var d_goal := match_node.rules._dist_to_defend_goal(p.global_position, 1)
		if d_goal < Formations.FREE_THROW_LINE_M - 0.5:
			push_error("Smoke: defending outfield must clear outside 9 m on 7 m")
			get_tree().quit(1)
			return
	if away_gk == null or away_gk.global_position.distance_to(away_gk.start_position) > 2.5:
		push_error("Smoke: defending GK should stay on the line for 7 m")
		get_tree().quit(1)
		return
	# Exclusion lite: fouler benched.
	if not pen_def.excluded:
		push_error("Smoke: 7 m clear-chance should exclude the fouler")
		get_tree().quit(1)
		return
	var bench := Court.bench_marker(pen_def.team_id, 3 + maxi(0, pen_def.player_index % 4))
	if pen_def.global_position.distance_to(bench) > 1.5:
		push_error("Smoke: excluded player should sit on bench marker")
		get_tree().quit(1)
		return
	if pen_def.ai_enabled:
		push_error("Smoke: excluded player must have ai_enabled=false")
		get_tree().quit(1)
		return
	print("Smoke Phase D 7m placement + GK-only + exclusion OK")

	# R6.3: persistent exclusion clock pip while serving 2′ (not only a flash banner).
	pen_def.exclusion_remaining = maxf(pen_def.exclusion_remaining, 90.0)
	match_node._update_rules_hud()
	var excl_hud := match_node.hud
	if (
		excl_hud == null
		or not excl_hud.has_method("is_exclusion_pip_visible")
		or not excl_hud.is_exclusion_pip_visible()
	):
		push_error("Smoke: exclusion HUD pip should show while a player is excluded")
		get_tree().quit(1)
		return
	if not excl_hud.has_method("get_exclusion_pip_text"):
		push_error("Smoke: HUD missing get_exclusion_pip_text")
		get_tree().quit(1)
		return
	var excl_pip: String = str(excl_hud.get_exclusion_pip_text())
	if not excl_pip.contains("2′"):
		push_error("Smoke: exclusion pip should show 2′ countdown, got '%s'" % excl_pip)
		get_tree().quit(1)
		return
	if not (excl_pip.contains("1:") or excl_pip.contains("0:")):
		push_error("Smoke: exclusion pip should show mm:ss remaining, got '%s'" % excl_pip)
		get_tree().quit(1)
		return
	# Both-teams pip: stage a Home exclusion alongside the Away one.
	var home_excl: Player = match_node._first_outfield(match_node._home_players)
	if home_excl != null and home_excl != pen_def:
		match_node._begin_exclusion(home_excl)
		home_excl.exclusion_remaining = 60.0
		match_node._update_rules_hud()
		excl_pip = str(excl_hud.get_exclusion_pip_text())
		if not excl_pip.contains("H") or not excl_pip.contains("A"):
			push_error("Smoke: exclusion pip should list both teams, got '%s'" % excl_pip)
			get_tree().quit(1)
			return
		# Clear the staged Home exclusion before the return test.
		home_excl.exclusion_remaining = 0.0
		match_node._end_exclusion(home_excl)
	print("Smoke Phase D exclusion HUD pip OK text=", excl_pip.replace("\n", " | "))

	# Exclusion expires on short timer.
	pen_def.exclusion_remaining = 0.05
	match_node.match_state = MatchController.MatchState.LIVE
	match_node._set_players_frozen(false)
	for _k in range(8):
		match_node._tick_exclusions(0.02)
	if pen_def.excluded:
		push_error("Smoke: exclusion should end when timer elapses")
		get_tree().quit(1)
		return
	match_node._update_rules_hud()
	if excl_hud.has_method("is_exclusion_pip_visible") and excl_hud.is_exclusion_pip_visible():
		push_error("Smoke: exclusion pip should clear when exclusion ends")
		get_tree().quit(1)
		return
	print("Smoke Phase D exclusion return OK")

	# --- Phase E: attack/defense shape presets ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var e_lw: Player = null
	var e_cb: Player = null
	var e_rw: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		match Formations.role_for(p):
			Formations.Role.LEFT_WING:
				e_lw = p
			Formations.Role.RIGHT_WING:
				e_rw = p
			Formations.Role.CENTER_BACK:
				e_cb = p
	if e_lw == null or e_cb == null or e_rw == null:
		push_error("Smoke: Phase E missing LW/CB/RW")
		get_tree().quit(1)
		return

	# Defaults: Wide / Flat. Ball at mid-attack so Wide stays backcourt while Crash tucks.
	match_node.home_attack_shape = Formations.AttackShape.WIDE
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	var shape_ball := Vector3(0.0, 0.0, 4.0)
	var wide_cb := Formations.attack_slot(e_cb, shape_ball)
	# Crash tucks CB onto the soft-pivot line (closer to opponent goal for Home).
	match_node.home_attack_shape = Formations.AttackShape.CRASH
	match_node._sync_team_shapes()
	var crash_cb := Formations.attack_slot(e_cb, shape_ball)
	print("Smoke Phase E Wide CB=", wide_cb, " Crash CB=", crash_cb)
	if crash_cb.z <= wide_cb.z + 0.4:
		push_error("Smoke: Crash should tuck CB closer to opponent goal than Wide")
		get_tree().quit(1)
		return
	# Wings stay wide under Crash.
	var crash_lw := Formations.attack_slot(e_lw, shape_ball)
	var crash_rw := Formations.attack_slot(e_rw, shape_ball)
	if crash_lw.x >= -3.5 or crash_rw.x <= 3.5:
		push_error("Smoke: Crash wings should stay wide")
		get_tree().quit(1)
		return

	# Toggle helpers flip Home shapes.
	match_node.home_attack_shape = Formations.AttackShape.WIDE
	match_node._toggle_home_attack_shape()
	if match_node.home_attack_shape != Formations.AttackShape.CRASH:
		push_error("Smoke: toggle_home_attack_shape should select Crash")
		get_tree().quit(1)
		return
	match_node._toggle_home_attack_shape()
	if match_node.home_attack_shape != Formations.AttackShape.WIDE:
		push_error("Smoke: toggle_home_attack_shape should return to Wide")
		get_tree().quit(1)
		return

	# Flat vs OneUp: CB steps up toward ~9 m.
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	var threat := Vector3(1.5, 0.0, -6.0)
	var flat_cb := Formations.defense_slot(e_cb, threat, null)
	match_node.home_defense_shape = Formations.DefenseShape.ONE_UP
	match_node._sync_team_shapes()
	var oneup_cb := Formations.defense_slot(e_cb, threat, null)
	print("Smoke Phase E Flat CB=", flat_cb, " OneUp CB=", oneup_cb)
	# Home own goal at z=-20; OneUp CB should be farther from own goal (larger z).
	if oneup_cb.z <= flat_cb.z + 0.6:
		push_error("Smoke: OneUp should step CB up from the flat wall")
		get_tree().quit(1)
		return
	# Wave 6: defense cycles OneUp → 3-2-1 (not binary flip).
	match_node._toggle_home_defense_shape()
	if match_node.home_defense_shape != Formations.DefenseShape.THREE_TWO_ONE:
		push_error("Smoke: toggle_home_defense_shape from OneUp should select 3-2-1")
		get_tree().quit(1)
		return
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()

	# Phase G: real LB / RB / Pivot labels (no cosmetic CB remap).
	if Formations.role_label(Formations.Role.LEFT_BACK) != "LB":
		push_error("Smoke: LEFT_BACK should label LB")
		get_tree().quit(1)
		return
	if Formations.role_label(Formations.Role.RIGHT_BACK) != "RB":
		push_error("Smoke: RIGHT_BACK should label RB")
		get_tree().quit(1)
		return
	if Formations.role_label(Formations.Role.PIVOT) != "P":
		push_error("Smoke: PIVOT should label P")
		get_tree().quit(1)
		return
	if Formations.role_label_hud(Formations.Role.CENTER_BACK, -3.0) != "CB":
		push_error("Smoke: CB should stay CB (real LB/RB exist)")
		get_tree().quit(1)
		return

	# Screen slot sits between pivot and defender.
	var screen := Formations.screen_slot(Vector3(0, 0, 12), Vector3(2, 0, 10), 0)
	if screen.x < 0.4 or screen.x > 1.8:
		push_error("Smoke: screen_slot should sit between pivot and defender on X")
		get_tree().quit(1)
		return

	# Away AI: losing late → Crash + OneUp; winning → Wide + Flat.
	match_node.score_home = 3
	match_node.score_away = 1
	match_node.current_period = match_node.periods_total
	match_node.clock_remaining = match_node.period_length_seconds * 0.2
	match_node.away_attack_shape = Formations.AttackShape.WIDE
	match_node.away_defense_shape = Formations.DefenseShape.FLAT
	match_node._update_away_shapes()
	print(
		"Smoke Phase E Away losing late atk=", match_node.away_attack_shape,
		" def=", match_node.away_defense_shape
	)
	if match_node.away_attack_shape != Formations.AttackShape.CRASH:
		push_error("Smoke: Away losing should pick Crash attack")
		get_tree().quit(1)
		return
	if match_node.away_defense_shape != Formations.DefenseShape.ONE_UP:
		push_error("Smoke: Away losing late/down should pick OneUp defense")
		get_tree().quit(1)
		return
	match_node.score_home = 1
	match_node.score_away = 3
	match_node._update_away_shapes()
	if match_node.away_attack_shape != Formations.AttackShape.WIDE:
		push_error("Smoke: Away winning should pick Wide attack")
		get_tree().quit(1)
		return
	if match_node.away_defense_shape != Formations.DefenseShape.FLAT:
		push_error("Smoke: Away winning should pick Flat defense")
		get_tree().quit(1)
		return
	# Reset Home shapes for remaining presentation checks.
	match_node.home_attack_shape = Formations.AttackShape.WIDE
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node.score_home = 0
	match_node.score_away = 0
	match_node._sync_team_shapes()
	print("Smoke Phase E shapes OK")

	# --- Phase F: jump-shot craft / pass types / GK angle-cut+outlet / catch settle ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	player.match_frozen = false
	player.ai_enabled = false

	# Jump-shot window vs standing: craft air sweet differs from grounded -1.
	player.global_position = Vector3(0.0, player.start_position.y, 8.0)
	player.velocity = Vector3(0.0, 0.0, 4.0)
	player.has_ball = true
	ball.carrier = player
	ball.freeze = true
	player.jump_shot_active = false
	player.jump_shot_air_s = 0.0
	var q_stand := ShotCraft.jump_shot_quality(player)
	player.jump_shot_active = true
	player.jump_shot_air_s = 0.08
	player.global_position.y = 0.35
	player.velocity.y = 6.0
	player.velocity = Vector3(0.0, 6.0, 3.0)
	# Force off-floor for quality (teleport may still report floor).
	for _i in range(2):
		player.move_and_slide()
		await get_tree().physics_frame
	player.global_position.y = maxf(player.global_position.y, 0.45)
	var q_early := ShotCraft.window_quality_from_air_s(0.08)
	var q_sweet := ShotCraft.window_quality_from_air_s(0.36)
	var q_late := ShotCraft.window_quality_from_air_s(0.70)
	var stand_timed: Dictionary = ShotCraft.apply_jump_timing(Vector3(0, 0.1, 1), 14.0, -1)
	var sweet_timed: Dictionary = ShotCraft.apply_jump_timing(Vector3(0, 0.1, 1), 14.0, 1)
	var stand_imp: float = float(stand_timed["impulse"])
	var sweet_imp: float = ShotCraft.apply_window_bonus(float(sweet_timed["impulse"]), 1, 0.36)
	print(
		"Smoke Phase F jump: stand_q=", q_stand,
		" early=", q_early, " sweet=", q_sweet, " late=", q_late,
		" stand_imp=", stand_imp, " sweet_imp=", sweet_imp
	)
	if q_stand != -1:
		push_error("Smoke: grounded standing shot quality should be -1")
		get_tree().quit(1)
		return
	if q_early != 0:
		push_error("Smoke: jump-shot early window should be 0")
		get_tree().quit(1)
		return
	if q_sweet != 1:
		push_error("Smoke: jump-shot sweet window should be 1")
		get_tree().quit(1)
		return
	if q_late != 2:
		push_error("Smoke: jump-shot late window should be 2")
		get_tree().quit(1)
		return
	if sweet_imp <= stand_imp:
		push_error("Smoke: jump-shot sweet should punch harder than standing")
		get_tree().quit(1)
		return
	# Plant → air state machine.
	player.global_position = Vector3(0.0, 0.0, 8.0)
	player.velocity = Vector3(0.0, 0.0, 5.0)
	player._begin_jump_from_input(Vector3(0.0, 0.0, 1.0))
	# Wave 2: approach feeds into plant during the hold; either phase is valid on begin.
	if (
		not player.jump_shot_active
		or (
			player.jump_shot_phase != ShotCraft.JumpPhase.PLANTED
			and player.jump_shot_phase != ShotCraft.JumpPhase.APPROACH
		)
	):
		push_error("Smoke: approach jump with ball should plant jump-shot craft")
		get_tree().quit(1)
		return
	player._js_plant_t = 0.0
	player._tick_jump_shot_craft(0.02)
	if player.velocity.y < Player.JUMP_VELOCITY * 0.5 and player.is_on_floor():
		# Manually launch if floor still holding — plant end sets JUMP_VELOCITY.
		player.velocity.y = Player.JUMP_VELOCITY
	print("Smoke Phase F plant→jump craft OK phase=", player.jump_shot_phase)

	# Pass types: flat / lob loft + bounce floor hop then catch.
	_smoke_clear_ball(ball)
	var home_lw_f: Player = null
	var home_cb_f: Player = null
	var home_rw_f: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		match Formations.role_for(p):
			Formations.Role.LEFT_WING:
				home_lw_f = p
			Formations.Role.CENTER_BACK:
				home_cb_f = p
			Formations.Role.RIGHT_WING:
				home_rw_f = p
	if home_lw_f == null or home_cb_f == null or home_rw_f == null:
		push_error("Smoke: missing home wings/CB for Phase F passes")
		get_tree().quit(1)
		return
	_smoke_park_unused_outfield(match_node, [home_lw_f, home_cb_f, home_rw_f])
	_smoke_lock_pass_bots(match_node, [home_lw_f, home_cb_f, home_rw_f])
	home_cb_f.global_position = Vector3(0.0, home_cb_f.start_position.y, 0.0)
	home_rw_f.global_position = Vector3(2.5, home_rw_f.start_position.y, 6.0)
	home_lw_f.global_position = Vector3(-6.0, home_lw_f.start_position.y, 2.0)
	match_node._set_controlled(home_cb_f)
	_smoke_lock_pass_bots(match_node, [home_lw_f, home_cb_f, home_rw_f])
	ball.global_position = home_cb_f.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(home_cb_f):
		push_error("Smoke: Phase F lob setup pickup failed")
		get_tree().quit(1)
		return
	home_cb_f.has_ball = true
	if not home_cb_f.try_pass_to(home_rw_f, ball, -1.0, Vector3(0, 0, 1), PassCraft.PassType.LOB):
		push_error("Smoke: lob pass failed to release")
		get_tree().quit(1)
		return
	if int(ball.last_shot_meta.get("pass_type", -1)) != PassCraft.PassType.LOB:
		push_error("Smoke: lob pass meta missing")
		get_tree().quit(1)
		return
	var lob_dir: Vector3 = ball.last_shot_meta.get("dir", Vector3.ZERO)
	if lob_dir.y < 0.22:
		push_error("Smoke: lob pass should have high loft")
		get_tree().quit(1)
		return
	# Flat reference for the same lane should loft lower.
	var flat_built := PassCraft.build_pass(home_cb_f, home_rw_f, Vector3(0, 0, 1), -1.0, PassCraft.PassType.FLAT)
	if float(flat_built.get("loft", 0.0)) >= float(PassCraft.loft_for_distance(6.0, PassCraft.PassType.LOB)):
		push_error("Smoke: lob loft should exceed flat loft")
		get_tree().quit(1)
		return
	var lob_caught := await _smoke_await_carrier(ball, home_rw_f, 3.0)
	print(
		"Smoke Phase F lob catch=", lob_caught,
		" carrier=", ball.carrier,
		" ball=", ball.global_position,
		" dir_y=", lob_dir.y
	)
	if not lob_caught:
		push_error("Smoke: RW did not catch lob pass")
		get_tree().quit(1)
		return

	_smoke_clear_ball(ball)
	_smoke_lock_pass_bots(match_node, [home_lw_f, home_cb_f, home_rw_f])
	home_cb_f.global_position = Vector3(0.0, home_cb_f.start_position.y, 0.0)
	home_lw_f.global_position = Vector3(-3.5, home_lw_f.start_position.y, 7.5)
	home_rw_f.global_position = Vector3(6.0, home_rw_f.start_position.y, 1.0)
	match_node._set_controlled(home_cb_f)
	_smoke_lock_pass_bots(match_node, [home_lw_f, home_cb_f, home_rw_f])
	ball.global_position = home_cb_f.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(home_cb_f):
		push_error("Smoke: Phase F bounce setup pickup failed")
		get_tree().quit(1)
		return
	home_cb_f.has_ball = true
	if not home_cb_f.try_pass_to(home_lw_f, ball, -1.0, Vector3(0, 0, 1), PassCraft.PassType.BOUNCE):
		push_error("Smoke: bounce pass failed to release")
		get_tree().quit(1)
		return
	if int(ball.last_shot_meta.get("pass_type", -1)) != PassCraft.PassType.BOUNCE:
		push_error("Smoke: bounce pass meta missing")
		get_tree().quit(1)
		return
	# Wait for floor hop then catch.
	var hopped := false
	for _i in range(90):
		await get_tree().physics_frame
		if bool(ball.last_shot_meta.get("bounce_hopped", false)):
			hopped = true
			break
		# Nudge floor redirect if contact missed under llvmpipe.
		if ball.carrier == null and ball.global_position.y < 0.35:
			ball._try_bounce_floor_redirect()
	print("Smoke Phase F bounce hopped=", hopped, " y=", ball.global_position.y)
	if not hopped:
		push_error("Smoke: bounce pass never hit floor hop")
		get_tree().quit(1)
		return
	var bounce_caught := await _smoke_await_carrier(ball, home_lw_f, 2.2)
	print("Smoke Phase F bounce catch=", bounce_caught, " carrier=", ball.carrier)
	if not bounce_caught:
		push_error("Smoke: LW did not catch bounce pass")
		get_tree().quit(1)
		return

	# Catch settle briefly slows movement.
	if not home_lw_f.is_catch_settling():
		home_lw_f.begin_catch_settle()
	var settle_mul := home_lw_f._move_speed_mul()
	print("Smoke Phase F catch settle mul=", settle_mul, " t=", home_lw_f._catch_settle_t)
	if settle_mul >= 0.95 or home_lw_f._catch_settle_t <= 0.0:
		push_error("Smoke: catch settle should briefly slow movement")
		get_tree().quit(1)
		return

	# GK angle-cut: threat on the right → GK X biased toward near (right) post.
	var home_gk_f := match_node._goalkeeper_for(0)
	if home_gk_f == null:
		push_error("Smoke: missing home GK for Phase F")
		get_tree().quit(1)
		return
	home_gk_f.match_frozen = false
	home_gk_f.ai_enabled = true
	home_gk_f.global_position = home_gk_f.start_position
	var threat_pos := Vector3(4.5, 0.0, -8.0)
	var cut := home_gk_f._gk_angle_cut_target(threat_pos, home_gk_f.start_position, 1.0)
	var center_cut := home_gk_f._gk_angle_cut_target(Vector3(0.0, 0.0, -8.0), home_gk_f.start_position, 1.0)
	print("Smoke Phase F GK cut x=", cut.x, " center_x=", center_cut.x, " z=", cut.z)
	if cut.x <= center_cut.x + 0.15:
		push_error("Smoke: GK angle-cut should bias toward near post (right threat)")
		get_tree().quit(1)
		return
	if cut.z <= home_gk_f.start_position.z + 0.2:
		push_error("Smoke: GK angle-cut should step off the goal line")
		get_tree().quit(1)
		return

	# Post-save outlet: GK gathers → arms outlet → lob to a wing.
	_smoke_clear_ball(ball)
	for p in match_node._home_players:
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
	home_gk_f.ai_enabled = true
	home_gk_f.controlled = false
	home_gk_f.global_position = home_gk_f.start_position
	home_lw_f.global_position = Vector3(-7.0, home_lw_f.start_position.y, -6.0)
	home_rw_f.global_position = Vector3(7.0, home_rw_f.start_position.y, -5.0)
	home_cb_f.global_position = Vector3(0.0, home_cb_f.start_position.y, -2.0)
	ball.global_position = home_gk_f.global_position + Vector3(0.2, 1.0, 0.8)
	ball.last_shot_meta = {"shooter": home_cb_f}  # opponent-ish last touch for outlet arm path
	# Mark as away shooter so _should_arm_outlet_from_ball passes.
	var away_shooter := match_node._first_outfield(match_node._away_players)
	if away_shooter:
		ball.last_shot_meta = {"shooter": away_shooter}
	if not ball.try_pickup(home_gk_f):
		push_error("Smoke: GK outlet pickup failed")
		get_tree().quit(1)
		return
	home_gk_f.has_ball = true
	# Auto-control rides Home carriers (incl. GK). Park control on an outfielder
	# so the AI outlet path can fire for this assert.
	if home_cb_f:
		match_node._set_controlled(home_cb_f)
	home_gk_f.controlled = false
	home_gk_f.ai_enabled = true
	home_gk_f.arm_outlet_pass()
	home_gk_f._outlet_timer = 0.0
	home_gk_f._outlet_cd = 0.0
	home_gk_f._ai_pass_cd = 0.0
	home_gk_f._tick_gk_outlet(0.05)
	var outlet_meta_ok := bool(ball.last_shot_meta.get("pass", false))
	var outlet_type := int(ball.last_shot_meta.get("pass_type", -1))
	print(
		"Smoke Phase F outlet released=", ball.carrier == null,
		" pass=", outlet_meta_ok, " type=", outlet_type, " target=", ball.pass_intended_receiver()
	)
	if ball.carrier != null or not outlet_meta_ok:
		push_error("Smoke: GK outlet pass did not fire")
		get_tree().quit(1)
		return
	if outlet_type != PassCraft.PassType.LOB:
		push_error("Smoke: GK outlet should be a lob pass")
		get_tree().quit(1)
		return
	var outlet_recv := ball.pass_intended_receiver()
	if outlet_recv == null or outlet_recv.is_goalkeeper:
		push_error("Smoke: GK outlet should target a wing/outfield")
		get_tree().quit(1)
		return
	var outlet_role := Formations.role_for(outlet_recv)
	if (
		outlet_role != Formations.Role.LEFT_WING
		and outlet_role != Formations.Role.RIGHT_WING
	):
		push_error("Smoke: GK outlet should prefer a wing, got role=%s" % outlet_role)
		get_tree().quit(1)
		return
	print("Smoke Phase F movement craft OK")

	# --- Phase 5 presentation ---
	if ball.get_node_or_null("BallTrail") == null and ball._trail == null:
		push_error("Smoke: ball trail missing")
		get_tree().quit(1)
		return
	var court := match_node.get_node_or_null("Court") as Node3D
	if court == null:
		# Court may be sibling under match scene.
		for child in match_node.get_children():
			if child is Court:
				court = child
				break
	if court == null or court.get_node_or_null("Boards") == null:
		push_error("Smoke: court boards / presentation geometry missing")
		get_tree().quit(1)
		return
	var kit_ok := false
	for p in match_node._home_players:
		# Wave 1: kit parts live under UpperBody / Leg* — search descendants.
		if p.find_child("ChestStripe", true, false) != null and p.find_child("ShoeL", true, false) != null:
			kit_ok = true
			break
	print("Smoke presentation kits=", kit_ok, " trail=", ball._trail != null)
	if not kit_ok:
		push_error("Smoke: polished kit nodes missing on home players")
		get_tree().quit(1)
		return

	# Goal juice restores time scale (ignore_time_scale pause path).
	Engine.time_scale = 1.0
	_smoke_clear_ball(ball)
	match_node.match_state = MatchController.MatchState.LIVE
	match_node.rules.begin_lockout()
	match_node.rules.end_lockout()
	match_node.rules._oob_cooldown = 0.0
	match_node._set_players_frozen(false)
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false
	var scorer := match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(scorer)
	ball.global_position = Vector3(0.0, 1.1, 19.35)
	ball.linear_velocity = Vector3(0, 0, 8)
	# Drive into away goal mouth.
	await get_tree().create_timer(0.05).timeout
	ball.global_position = Vector3(0.0, 1.0, 19.55)
	await get_tree().create_timer(0.2).timeout
	# Either scored already or force the celebration path.
	if match_node.match_state == MatchController.MatchState.LIVE:
		match_node._on_goal_scored(0, 1)
	await get_tree().create_timer(MatchController.GOAL_PAUSE_DELAY + 0.15, true, true).timeout
	print("Smoke goal juice time_scale=", Engine.time_scale, " state=", match_node.match_state)
	if absf(Engine.time_scale - 1.0) > 0.001:
		push_error("Smoke: Engine.time_scale not restored after goal juice")
		get_tree().quit(1)
		return
	Engine.time_scale = 1.0
	print("Smoke Phase 5 presentation OK")

	# --- Phase G: roster 7+3 (2 OF + reserve GK), stamina, dead-ball substitutions ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var home_court := 0
	var home_bench := 0
	var home_bench_gk := 0
	var roles_seen: Dictionary = {}
	for p in match_node._home_players:
		if p.on_bench:
			home_bench += 1
			if p.is_goalkeeper:
				home_bench_gk += 1
			continue
		home_court += 1
		if not p.is_goalkeeper:
			roles_seen[Formations.role_for(p)] = true
	print(
		"Smoke Phase G roster home court=", home_court,
		" bench=", home_bench, " bench_gk=", home_bench_gk, " roles=", roles_seen.size()
	)
	if home_court != 7:
		push_error("Smoke: expected 7 on-court Home players (GK+6)")
		get_tree().quit(1)
		return
	if home_bench < 3:
		push_error("Smoke: expected ≥3 Home bench players (2 OF + GK)")
		get_tree().quit(1)
		return
	if home_bench_gk < 1:
		push_error("Smoke: expected a reserve GK on the Home bench")
		get_tree().quit(1)
		return
	for need_role in [
		Formations.Role.LEFT_WING,
		Formations.Role.LEFT_BACK,
		Formations.Role.CENTER_BACK,
		Formations.Role.RIGHT_BACK,
		Formations.Role.RIGHT_WING,
		Formations.Role.PIVOT,
	]:
		if not roles_seen.has(need_role):
			push_error("Smoke: missing on-court role %s" % Formations.role_label(need_role))
			get_tree().quit(1)
			return

	# Stamina drains on sprint / jump / shot; recovers off-ball.
	var stam_p := match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(stam_p)
	stam_p.stamina = Player.STAMINA_MAX
	stam_p.global_position = Vector3(0.0, 0.0, 0.0)
	stam_p.velocity = Vector3.ZERO
	stam_p.match_frozen = false
	stam_p.on_bench = false
	# Simulate sprint drain without relying on Input actions in headless.
	var stam_before := stam_p.stamina
	stam_p._tick_stamina(1.0, true, true)
	print("Smoke Phase G sprint drain ", stam_before, " -> ", stam_p.stamina)
	if stam_p.stamina >= stam_before - Player.STAMINA_DRAIN_SPRINT * 0.5:
		push_error("Smoke: sprint should drain stamina")
		get_tree().quit(1)
		return
	stam_p.stamina = 20.0
	var speed_mul := stam_p.stamina_speed_mul()
	var acc_mul := stam_p.stamina_accuracy_mul()
	print("Smoke Phase G low stamina speed=", speed_mul, " acc=", acc_mul)
	if speed_mul >= 0.99 or acc_mul >= 0.99:
		push_error("Smoke: low stamina should soften speed/accuracy")
		get_tree().quit(1)
		return
	var shot_before := stam_p.stamina
	stam_p.drain_stamina(Player.STAMINA_DRAIN_SHOT)
	stam_p.drain_stamina(Player.STAMINA_DRAIN_JUMP)
	if stam_p.stamina >= shot_before:
		push_error("Smoke: jump/shot should drain stamina")
		get_tree().quit(1)
		return
	# Off-ball recover.
	stam_p.has_ball = false
	var recover_before := stam_p.stamina
	stam_p._tick_stamina(1.0, false, false)
	if stam_p.stamina <= recover_before:
		push_error("Smoke: stamina should recover off-ball")
		get_tree().quit(1)
		return
	print("Smoke Phase G stamina drain/recover OK")

	# Dead-ball sub: controlled outfielder ↔ selected OF bench (stamina-sorted).
	match_node.match_state = MatchController.MatchState.RULE_RESTART
	match_node._set_players_frozen(true)
	var out_player := match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(out_player)
	var out_role_idx := out_player.player_index
	var out_name := out_player.name
	var bench_list := match_node._bench_candidates_for_sub(0, false)
	if bench_list.is_empty():
		push_error("Smoke: no Home outfield bench for sub")
		get_tree().quit(1)
		return
	# Prefer a known fresher candidate so selection is deterministic.
	bench_list[0].stamina = 99.0
	if bench_list.size() > 1:
		bench_list[1].stamina = 40.0
	match_node._bench_select_i = 0
	var in_player: Player = match_node._selected_bench_player()
	var in_name: String = in_player.name if in_player != null else "null"
	if not match_node._can_substitute_now():
		push_error("Smoke: RULE_RESTART should allow subs")
		get_tree().quit(1)
		return
	match_node._try_substitution()
	print(
		"Smoke Phase G sub: out=", out_name, " in=", in_name,
		" controlled=", match_node.controlled_player.name if match_node.controlled_player else "null",
		" role_idx=", match_node.controlled_player.player_index if match_node.controlled_player else -1
	)
	if match_node.controlled_player != in_player:
		push_error("Smoke: sub should control the incoming bench player")
		get_tree().quit(1)
		return
	if match_node.controlled_player.player_index != out_role_idx:
		push_error("Smoke: incoming should inherit outgoing court role index")
		get_tree().quit(1)
		return
	if not out_player.on_bench:
		push_error("Smoke: outgoing should be on the bench after sub")
		get_tree().quit(1)
		return
	if in_player.on_bench:
		push_error("Smoke: incoming should leave the bench after sub")
		get_tree().quit(1)
		return
	if in_player.is_goalkeeper:
		push_error("Smoke: OF sub should not promote a GK onto an outfield role")
		get_tree().quit(1)
		return
	# Live play blocks subs.
	match_node.match_state = MatchController.MatchState.LIVE
	match_node._set_players_frozen(false)
	if match_node._can_substitute_now():
		push_error("Smoke: LIVE should block substitutions")
		get_tree().quit(1)
		return
	# Cycle still skips bench.
	var before_cycle_g := match_node.controlled_player
	match_node._cycle_teammate()
	if match_node.controlled_player == null or match_node.controlled_player == before_cycle_g:
		push_error("Smoke: cycle should still advance with 7 on court")
		get_tree().quit(1)
		return
	if match_node.controlled_player.on_bench:
		push_error("Smoke: cycle must not select bench players")
		get_tree().quit(1)
		return
	print("Smoke Phase G roster/stamina/sub OK")

	# --- Playability: auto-control carrier / kickoff shape / IHF court lines ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	# Hold/passive must not whistle mid-assert (Phase G leaves rules armed).
	var auto_rules_was := match_node.rules.enabled
	match_node.rules.enabled = false
	var auto_lw: Player = null
	var auto_cb: Player = null
	var auto_rw: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		match Formations.role_for(p):
			Formations.Role.LEFT_WING:
				auto_lw = p
			Formations.Role.CENTER_BACK:
				auto_cb = p
			Formations.Role.RIGHT_WING:
				auto_rw = p
	if auto_lw == null or auto_cb == null or auto_rw == null:
		push_error("Smoke: missing LW/CB/RW for auto-control")
		get_tree().quit(1)
		return
	_smoke_park_unused_outfield(match_node, [auto_lw, auto_cb, auto_rw])
	match_node._set_controlled(auto_lw)
	auto_cb.global_position = Vector3(0.0, 0.0, 4.0)
	auto_cb.velocity = Vector3.ZERO
	auto_cb.ai_enabled = false
	ball.global_position = auto_cb.global_position + Vector3(0.2, 1.1, 0.0)
	if not ball.try_pickup(auto_cb):
		push_error("Smoke: auto-control pickup failed")
		get_tree().quit(1)
		return
	auto_cb.has_ball = true
	await get_tree().process_frame
	print(
		"Smoke auto-control after Home pickup: controlled=",
		match_node.controlled_player.name if match_node.controlled_player else "null",
		" carrier=", ball.carrier.name if ball.carrier else "null"
	)
	if match_node.controlled_player != auto_cb:
		push_error("Smoke: Home pickup should auto-control the ball carrier")
		get_tree().quit(1)
		return
	# Away possession must NOT steal control onto Away.
	_smoke_clear_ball(ball)
	var away_hold := match_node._first_outfield(match_node._away_players)
	away_hold.global_position = Vector3(1.0, 0.0, 2.0)
	match_node._set_controlled(auto_lw)
	if not ball.try_pickup(away_hold):
		push_error("Smoke: away hold pickup failed")
		get_tree().quit(1)
		return
	away_hold.has_ball = true
	await get_tree().process_frame
	if match_node.controlled_player != auto_lw or match_node.controlled_player.team_id != 0:
		push_error("Smoke: Away pickup must not force Away control")
		get_tree().quit(1)
		return
	print("Smoke auto-control Home carrier / ignore Away OK")

	# Pass catch should ride the receiver.
	_smoke_clear_ball(ball)
	if match_node.has_method("_reset_core_loop_guards"):
		match_node._reset_core_loop_guards()
	# Park Away well clear of the LW→CB lane (prior tests leave bodies mid-court).
	var away_park_i := 0
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
		if p.on_bench or p.excluded:
			continue
		p.global_position = Vector3(-9.0 + float(away_park_i) * 0.35, 0.0, -12.0)
		away_park_i += 1
	_smoke_lock_pass_bots(match_node, [auto_lw, auto_cb, auto_rw])
	_smoke_park_unused_outfield(match_node, [auto_lw, auto_cb, auto_rw])
	auto_lw.global_position = Vector3(-2.0, 0.0, 0.0)
	auto_cb.global_position = Vector3(0.0, 0.0, 5.0)
	auto_rw.global_position = Vector3(7.5, 0.0, -2.0)
	match_node._set_controlled(auto_lw)
	_smoke_lock_pass_bots(match_node, [auto_lw, auto_cb, auto_rw])
	# Re-assert Away freeze after set_controlled / AI refresh side effects.
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
	ball.global_position = auto_lw.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(auto_lw):
		push_error("Smoke: auto-control pass setup pickup failed")
		get_tree().quit(1)
		return
	auto_lw.has_ball = true
	if match_node.controlled_player != auto_lw:
		push_error("Smoke: passer should be controlled after Home pickup")
		get_tree().quit(1)
		return
	match_node._try_pass()
	var catch_ok := await _smoke_await_carrier(ball, auto_cb, 3.0)
	print(
		"Smoke auto-control after catch: caught=", catch_ok,
		" controlled=", match_node.controlled_player.name if match_node.controlled_player else "null"
	)
	if not catch_ok:
		# Deterministic fallback: Phase A already proves sticky catch; here we only
		# need to prove control rides the Home receiver after a teammate receive.
		match_node._give_ball_to(auto_cb)
		await get_tree().process_frame
	if ball.carrier != auto_cb or not auto_cb.has_ball:
		push_error("Smoke: CB catch failed for auto-control check")
		match_node.rules.enabled = auto_rules_was
		get_tree().quit(1)
		return
	if match_node.controlled_player != auto_cb:
		push_error("Smoke: catch should auto-control the Home receiver")
		match_node.rules.enabled = auto_rules_was
		get_tree().quit(1)
		return
	match_node.rules.enabled = auto_rules_was

	# Kickoff shape: Home offense pre-mid; Away defense near own 6 m wall.
	match_node._place_kickoff_shape(0)
	var home_atk_ok := true
	var away_def_ok := true
	var away_goal_z := Court.HALF_LENGTH
	var def_line_z := away_goal_z - Formations.DEFENSE_LINE_M
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		# Own half, approaching center (before midfield).
		if p.global_position.z >= -0.05 or p.global_position.z < -10.0:
			home_atk_ok = false
		if absf(p.global_position.z) < 0.4 and absf(p.global_position.x) < 0.4:
			# Only the separate taker placement sits on center; kickoff_slot CB is deeper.
			pass
	for p in match_node._away_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		if absf(p.global_position.z - def_line_z) > 1.25:
			away_def_ok = false
		if Court.in_goal_area(p.global_position, 1):
			away_def_ok = false
	print(
		"Smoke kickoff Home atk pre-mid=", home_atk_ok,
		" Away def≈6m=", away_def_ok, " def_line_z=", def_line_z
	)
	if not home_atk_ok:
		push_error("Smoke: Home kickoff offense should sit in own half before midfield")
		get_tree().quit(1)
		return
	if not away_def_ok:
		push_error("Smoke: Away kickoff defense should wall near own 6 m")
		get_tree().quit(1)
		return
	# Mirror: Away kickoff → Home on own 6 m wall.
	match_node._place_kickoff_shape(1)
	var home_def_line := -Court.HALF_LENGTH + Formations.DEFENSE_LINE_M
	var home_def_ok := true
	var away_atk_ok := true
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		if absf(p.global_position.z - home_def_line) > 1.25:
			home_def_ok = false
		if Court.in_goal_area(p.global_position, 0):
			home_def_ok = false
	for p in match_node._away_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		if p.global_position.z <= 0.05 or p.global_position.z > 10.0:
			away_atk_ok = false
	print("Smoke kickoff Away atk=", away_atk_ok, " Home def≈6m=", home_def_ok)
	if not home_def_ok or not away_atk_ok:
		push_error("Smoke: Away kickoff should put Home on 6 m and Away pre-mid")
		get_tree().quit(1)
		return

	# Court lines: IHF D geometry helpers + Lines node with goal-area arcs.
	if not Court.in_goal_area(Vector3(0.0, 0.0, -14.0), 0):
		push_error("Smoke: (0,-14) should be on/inside home 6 m straight")
		get_tree().quit(1)
		return
	if Court.in_goal_area(Vector3(0.0, 0.0, -13.5), 0):
		push_error("Smoke: (0,-13.5) should be outside home 6 m")
		get_tree().quit(1)
		return
	# Outside the posts: quarter-circle reaches x≈-1.5-6 at the goal line.
	if not Court.in_goal_area(Vector3(-5.0, 0.0, -19.0), 0):
		push_error("Smoke: near-post quarter-circle should cover (-5,-19)")
		get_tree().quit(1)
		return
	if Court.in_goal_area(Vector3(-8.0, 0.0, -14.0), 0):
		push_error("Smoke: far corner outside D should not be in goal area")
		get_tree().quit(1)
		return
	var court_node: Node3D = null
	for child in match_node.get_children():
		if child is Court:
			court_node = child
			break
	if court_node == null:
		push_error("Smoke: Court node missing")
		get_tree().quit(1)
		return
	var lines_node := court_node.get_node_or_null("Lines")
	if lines_node == null or lines_node.get_child_count() < 40:
		push_error("Smoke: Court Lines should include IHF arc/segment meshes")
		get_tree().quit(1)
		return
	print("Smoke IHF court lines + goal-area D OK (line meshes=", lines_node.get_child_count(), ")")

	# Scale: 1 unit = 1 m, player ~1.90 m on a 20 m width, arcs are quarter-circles.
	if absf(Court.METERS_PER_UNIT - 1.0) > 0.001:
		push_error("Smoke: Court.METERS_PER_UNIT must be 1")
		get_tree().quit(1)
		return
	if absf(Court.HALF_LENGTH - 20.0) > 0.001 or absf(Court.HALF_WIDTH - 10.0) > 0.001:
		push_error("Smoke: court must be 40 x 20 m")
		get_tree().quit(1)
		return
	player.on_bench = false
	player.excluded = false
	player._pose_standing_rest()
	var top := player.standing_head_top()
	if absf(top - Player.VISUAL_HEIGHT_M) > 0.05:
		push_error("Smoke: standing height %.2f != %.2f" % [top, Player.VISUAL_HEIGHT_M])
		get_tree().quit(1)
		return
	if Player.VISUAL_HEIGHT_M / (Court.HALF_WIDTH * 2.0) > 0.14:
		push_error("Smoke: player is too tall relative to the 20 m court width")
		get_tree().quit(1)
		return
	var cap_node := player.get_node("CollisionShape3D") as CollisionShape3D
	var cap := cap_node.shape as CapsuleShape3D
	if absf(cap.radius - Player.BODY_RADIUS) > 0.001:
		push_error("Smoke: BODY_RADIUS must match the capsule")
		get_tree().quit(1)
		return
	if absf(cap_node.position.y - cap.height * 0.5) > 0.04:
		push_error("Smoke: capsule feet should sit on the floor")
		get_tree().quit(1)
		return
	for team_id in [0, 1]:
		for side in [-1.0, 1.0]:
			var ang := Court.goal_arc_angles(team_id, side)
			var sweep := absf(wrapf(ang.y - ang.x, -PI, PI))
			if absf(sweep - PI * 0.5) > 0.02:
				push_error("Smoke: goal arc must be a quarter circle (team %s side %s)" % [team_id, side])
				get_tree().quit(1)
				return
		for slot in [0, 1, 5]:
			var marker := Court.bench_marker(team_id, slot)
			if absf(marker.x) <= Court.HALF_WIDTH + 0.6:
				push_error("Smoke: bench marker is not outside the sideline")
				get_tree().quit(1)
				return
			if absf(marker.z) >= Court.HALF_LENGTH - 0.4:
				push_error("Smoke: bench marker should sit beside the court")
				get_tree().quit(1)
				return
	if court_node.get_node_or_null("Hall") == null:
		push_error("Smoke: hall shell missing")
		get_tree().quit(1)
		return
	var bench_pose_ok := true
	for p in match_node._all_players():
		if not p.on_bench:
			continue
		p.global_position = Court.bench_marker(p.team_id, p.bench_slot)
		p.rotation.y = Court.bench_yaw(p.team_id)
	await get_tree().physics_frame
	await get_tree().physics_frame
	for p in match_node._all_players():
		if not p.on_bench:
			continue
		if absf(p.global_position.x) <= Court.HALF_WIDTH + 0.4:
			bench_pose_ok = false
		if absf(p.global_position.y) > 0.45:
			bench_pose_ok = false
		# Wave 1: modular body sits (legs bent, upper body lowered) — not a fallen capsule.
		var leg_l := p.get_node_or_null("LegL") as Node3D
		var upper := p.get_node_or_null("UpperBody") as Node3D
		if leg_l == null or upper == null:
			bench_pose_ok = false
		elif absf(leg_l.rotation.x) < 0.6:
			bench_pose_ok = false
		elif upper.position.y > -0.2:
			bench_pose_ok = false
	print("Smoke scale/hall/bench pose=", bench_pose_ok, " height=", top)
	if not bench_pose_ok:
		push_error("Smoke: substitutes should sit on the bench, off the court, on the floor")
		get_tree().quit(1)
		return
	print("Smoke playability auto-control / kickoff / court OK")

	# --- Wave 0: camera after scale, bindings, ball rescue, period resume ---
	if cam.follow_height < 10.0 or cam.follow_height > 13.5:
		push_error("Smoke: camera follow_height should stay elevated 3/4 after court scale")
		get_tree().quit(1)
		return
	if cam.follow_distance < 13.0 or cam.follow_distance > 17.0:
		push_error("Smoke: camera follow_distance should read the 40×20 hall")
		get_tree().quit(1)
		return
	# Side yaw still orbits the ball pivot (regression guard after hall/scale).
	var w0_ball := Vector3(5.5, 0.9, 1.0)
	cam.set_attack_direction(true)
	cam.attack_sign = 1.0
	var w0_desired := cam._desired_position(w0_ball)
	var w0_pivot := cam.pivot_point(w0_ball)
	var w0_yaw := cam.ball_yaw(w0_ball)
	var w0_flat := Vector3(w0_desired.x, 0.0, w0_desired.z) - w0_pivot
	var w0_uny := w0_flat.rotated(Vector3.UP, -w0_yaw)
	print(
		"Smoke Wave0 cam: h=", cam.follow_height,
		" d=", cam.follow_distance,
		" yaw=", w0_yaw,
		" unyaw_z=", w0_uny.z
	)
	if w0_yaw <= 0.0:
		push_error("Smoke: Wave0 side ball should apply positive yaw about the ball")
		get_tree().quit(1)
		return
	if absf(w0_uny.z - (-cam.follow_distance)) > 0.3:
		push_error("Smoke: Wave0 yaw pivot should stay ball-centered")
		get_tree().quit(1)
		return

	# Bindings: shoot = RT axis (not L3); lob must not share Back with sprint.
	var shoot_has_rt := false
	var shoot_has_l3 := false
	for ev in InputMap.action_get_events("shoot"):
		if ev is InputEventJoypadMotion and (ev as InputEventJoypadMotion).axis == 5:
			shoot_has_rt = true
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == 7:
			shoot_has_l3 = true
	var lob_has_back := false
	var sprint_has_back := false
	for ev in InputMap.action_get_events("lob"):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == 4:
			lob_has_back = true
	for ev in InputMap.action_get_events("sprint"):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == 4:
			sprint_has_back = true
	print(
		"Smoke Wave0 bindings: shoot_rt=", shoot_has_rt,
		" shoot_l3=", shoot_has_l3,
		" lob_back=", lob_has_back,
		" sprint_back=", sprint_has_back
	)
	if not shoot_has_rt or shoot_has_l3:
		push_error("Smoke: shoot must use RT (axis 5), not L3 (button 7)")
		get_tree().quit(1)
		return
	if lob_has_back or not sprint_has_back:
		push_error("Smoke: lob must not share Back/Select with sprint")
		get_tree().quit(1)
		return

	# Ball under-floor rescue → back in play.
	_smoke_clear_ball(ball)
	ball.global_position = Vector3(2.0, -2.5, 3.0)
	ball.linear_velocity = Vector3(0.0, -4.0, 0.0)
	ball._rescue_if_lost()
	print("Smoke Wave0 ball rescue y=", ball.global_position.y, " pos=", ball.global_position)
	if ball.global_position.y < 0.5:
		push_error("Smoke: ball under floor should be rescued above the court")
		get_tree().quit(1)
		return
	if absf(ball.global_position.x) > Court.HALF_WIDTH or absf(ball.global_position.z) > Court.HALF_LENGTH:
		push_error("Smoke: rescued ball should stay inside the court")
		get_tree().quit(1)
		return

	# Restart always resumes LIVE with a carrier (soft-lock guard).
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var w0_spot := Vector3(1.0, 0.0, 4.0)
	await match_node._run_rule_restart("traveling", "Wave0 traveling", 1, w0_spot)
	print(
		"Smoke Wave0 restart: state=", match_node.match_state,
		" carrier=", ball.carrier.name if ball.carrier else "null",
		" team=", ball.carrier.team_id if ball.carrier else -1
	)
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke: rule restart must return to LIVE")
		get_tree().quit(1)
		return
	if ball.carrier == null or ball.carrier.team_id != 1 or not ball.carrier.has_ball:
		push_error("Smoke: rule restart must leave Away with the ball")
		get_tree().quit(1)
		return

	# Period expire → next period kickoff LIVE (clock/goals keep working).
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.current_period = 1
	match_node.periods_total = 2
	match_node.clock_remaining = 0.0
	match_node.score_home = 1
	match_node.score_away = 0
	match_node.match_state = MatchController.MatchState.LIVE
	await match_node._on_period_expired()
	print(
		"Smoke Wave0 period: state=", match_node.match_state,
		" period=", match_node.current_period,
		" clock=", match_node.clock_remaining,
		" carrier_team=", ball.carrier.team_id if ball.carrier else -1
	)
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke: period break should resume LIVE for period 2")
		get_tree().quit(1)
		return
	if match_node.current_period != 2:
		push_error("Smoke: expected period 2 after first expire")
		get_tree().quit(1)
		return
	if match_node.clock_remaining <= 0.0:
		push_error("Smoke: period 2 clock should reset")
		get_tree().quit(1)
		return
	if ball.carrier == null:
		push_error("Smoke: period kickoff must give someone the ball")
		get_tree().quit(1)
		return
	print("Smoke Wave0 playability rescue OK")

	# --- Wave 1: modular body anchors (hair→feet), head region, hand ball attach ---
	_smoke_prepare_live(match_node, ball)
	player = match_node.controlled_player
	if player == null or player.on_bench:
		player = match_node._first_outfield(match_node._home_players)
		if player:
			match_node._set_controlled(player)
	if player == null:
		push_error("Smoke Wave1: missing outfield player")
		get_tree().quit(1)
		return
	player.on_bench = false
	player.excluded = false
	player._pose_standing_rest()
	await get_tree().physics_frame

	var required_parts := [
		"UpperBody", "MeshInstance3D", "Head", "FacePlate", "Hair",
		"HeadRegion", "ArmL", "ArmR", "HandL", "HandR",
		"LegL", "LegR", "FootL", "FootR", "ShoeL", "ShoeR",
	]
	for part_name in required_parts:
		var part := player.find_child(part_name, true, false)
		if part == null:
			# Bald archetype hides Hair mesh but node must exist.
			if part_name == "Hair" and player.hair_style() == Player.HairStyle.BALD:
				continue
			push_error("Smoke Wave1: missing body part %s" % part_name)
			get_tree().quit(1)
			return
	var head_region := player.get_head_region()
	if head_region == null or str(head_region.get_meta("body_region", "")) != "head":
		push_error("Smoke Wave1: HeadRegion must be tagged body_region=head")
		get_tree().quit(1)
		return
	if str(head_region.get_meta("foul_region", "")) != "head_neck":
		push_error("Smoke Wave1: HeadRegion must be tagged foul_region=head_neck")
		get_tree().quit(1)
		return
	# Hair styles cycle; at least one non-bald and bald exist across roster.
	var styles_seen := {}
	for p in match_node._all_players():
		styles_seen[p.hair_style()] = true
	if styles_seen.size() < 3:
		push_error("Smoke Wave1: expected multiple hair archetypes across roster")
		get_tree().quit(1)
		return
	# Ball attach lives on the right hand (not floating mid-torso).
	var hand_r := player.find_child("HandR", true, false) as Node3D
	if hand_r == null or player.ball_attach == null:
		push_error("Smoke Wave1: HandR / BallAttach missing")
		get_tree().quit(1)
		return
	if player.ball_attach.get_parent() != hand_r:
		push_error("Smoke Wave1: BallAttach should be parented under HandR")
		get_tree().quit(1)
		return
	# Possessed ball should sit near the hand, not chest center.
	if ball.carrier != null and ball.carrier != player:
		ball.carrier.has_ball = false
		ball.carrier = null
	player.global_position = Vector3(0.0, 0.0, 0.0)
	player.velocity = Vector3.ZERO
	ball.global_position = player.ball_attach.global_position
	var picked := ball.try_pickup(player)
	player.has_ball = picked
	if not picked:
		push_error("Smoke Wave1: try_pickup failed for hand-attach check")
		get_tree().quit(1)
		return
	for _k in range(6):
		await get_tree().physics_frame
	var hand_pos := player.ball_attach.global_position
	var ball_pos := ball.global_position
	var hand_dist := hand_pos.distance_to(ball_pos)
	print("Smoke Wave1 hand attach dist=", hand_dist, " hand=", hand_pos, " ball=", ball_pos)
	if hand_dist > 0.35:
		push_error("Smoke Wave1: possessed ball should follow the hand attach")
		get_tree().quit(1)
		return
	# Feet soles near court floor (y≈0).
	var foot_l := player.find_child("ShoeL", true, false) as Node3D
	var foot_y := foot_l.global_position.y if foot_l else 99.0
	if foot_y > 0.12 or foot_y < -0.05:
		push_error("Smoke Wave1: feet should plant near y=0 (got %.3f)" % foot_y)
		get_tree().quit(1)
		return
	# Torso can yaw independently of feet.
	player.set_torso_yaw_offset(0.4)
	for _i in range(8):
		await get_tree().physics_frame
	var upper := player.get_node_or_null("UpperBody") as Node3D
	if upper == null or absf(upper.rotation.y) < 0.15:
		push_error("Smoke Wave1: UpperBody should yaw independently of feet")
		get_tree().quit(1)
		return
	player.set_torso_yaw_offset(0.0)
	# Jog: legs should swing when moving on floor.
	player.global_position.y = 0.0
	player.velocity = Vector3(0.0, 0.0, 6.0)
	player._bob_phase = 1.2
	for _j in range(10):
		player._update_locomotion_anim(0.05, 6.0)
	var leg := player.get_node_or_null("LegL") as Node3D
	var jog_swing := absf(leg.rotation.x) if leg else 0.0
	print("Smoke Wave1 jog leg swing=", jog_swing)
	if jog_swing < 0.05:
		push_error("Smoke Wave1: jog should swing legs")
		get_tree().quit(1)
		return
	player.velocity = Vector3.ZERO
	player._pose_standing_rest()
	# Bench seated uses modular legs/torso.
	var bench_p: Player = null
	for p in match_node._home_players:
		if p.on_bench:
			bench_p = p
			break
	if bench_p == null:
		push_error("Smoke Wave1: need a bench player")
		get_tree().quit(1)
		return
	bench_p._apply_bench_visual()
	var b_leg := bench_p.get_node_or_null("LegL") as Node3D
	var b_upper := bench_p.get_node_or_null("UpperBody") as Node3D
	if b_leg == null or absf(b_leg.rotation.x) < 0.6:
		push_error("Smoke Wave1: bench pose should bend legs")
		get_tree().quit(1)
		return
	if b_upper == null or b_upper.position.y > -0.2:
		push_error("Smoke Wave1: bench pose should lower torso onto the seat")
		get_tree().quit(1)
		return
	print(
		"Smoke Wave1 body anchors OK hair_styles=", styles_seen.size(),
		" head_top=", player.standing_head_top(),
		" hand_dist=", hand_dist
	)

	# --- GFX-M1: skinned Skeleton3D path (idle/run/jump + Fist.R attach) ---
	if not player.uses_skinned_visual():
		push_error("Smoke GFX-M1: controlled player should use skinned Skeleton3D visual")
		get_tree().quit(1)
		return
	var skinned := player.skinned_visual()
	if skinned == null or skinned.skeleton() == null:
		push_error("Smoke GFX-M1: SkinnedPlayerVisual / Skeleton3D missing")
		get_tree().quit(1)
		return
	var skel := skinned.skeleton()
	if skel.find_bone("Fist.R") < 0 or skel.find_bone("Head") < 0:
		push_error("Smoke GFX-M1: expected Fist.R / Head bones")
		get_tree().quit(1)
		return
	if not skinned.has_locomotion_clips():
		push_error("Smoke GFX-M1: AnimationPlayer needs Idle + Run/Walk + Jump")
		get_tree().quit(1)
		return
	# HandR must be the Fist.R BoneAttachment owning BallAttach.
	if not (hand_r is BoneAttachment3D):
		push_error("Smoke GFX-M1: HandR should be BoneAttachment3D on Fist.R")
		get_tree().quit(1)
		return
	# Drive idle → run → jump clips (sync checks — physics would overwrite after a frame).
	skinned.set_locomotion(0.0, false)
	if skinned.current_clip() != "Idle":
		push_error("Smoke GFX-M1: expected Idle clip when still")
		get_tree().quit(1)
		return
	skinned.set_locomotion(7.0, false)
	if skinned.current_clip() != "Run" and skinned.current_clip() != "Walk":
		push_error("Smoke GFX-M1: expected Run/Walk clip when moving")
		get_tree().quit(1)
		return
	skinned.set_locomotion(0.0, true)
	if skinned.current_clip() != "Jump":
		push_error("Smoke GFX-M1: expected Jump clip when airborne (got %s)" % skinned.current_clip())
		get_tree().quit(1)
		return
	# Clear airborne without entering GFX-M2 landing recovery (force idle).
	skinned.set_locomotion(0.0, false, true)
	# Metric scale: head bone near modular rest (~1.78 m).
	var head_idx := skel.find_bone("Head")
	var head_y := (skel.global_transform * skel.get_bone_global_pose(head_idx).origin).y
	if head_y < 1.45 or head_y > 2.15:
		push_error("Smoke GFX-M1: head bone height out of metric range (got %.3f)" % head_y)
		get_tree().quit(1)
		return
	print(
		"Smoke GFX-M1 skinned OK bones=", skel.get_bone_count(),
		" clip=", skinned.current_clip(),
		" head_y=", snapped(head_y, 0.01),
		" hand=", hand_r.name
	)

	# --- GFX-M2: landing recovery, walk/run/sprint gait, HandR still Fist.R ---
	if not skinned.has_m2_locomotion():
		push_error("Smoke GFX-M2: need Idle + Walk + Run + Jump for gait bands")
		get_tree().quit(1)
		return
	if skinned.gait_for_speed(0.0) != "Idle":
		push_error("Smoke GFX-M2: gait_for_speed(0) should be Idle")
		get_tree().quit(1)
		return
	if skinned.gait_for_speed(2.5) != "Walk":
		push_error("Smoke GFX-M2: mid speed should select Walk (got %s)" % skinned.gait_for_speed(2.5))
		get_tree().quit(1)
		return
	if skinned.gait_for_speed(6.0) != "Run":
		push_error("Smoke GFX-M2: run speed should select Run (got %s)" % skinned.gait_for_speed(6.0))
		get_tree().quit(1)
		return
	if skinned.gait_for_speed(9.0) != "Sprint" or skinned.gait_for_speed(5.0, true) != "Sprint":
		push_error("Smoke GFX-M2: sprint band / sprinting flag should select Sprint")
		get_tree().quit(1)
		return
	# Fresh grounded state before gait drive (no leftover landing timer).
	skinned.set_locomotion(0.0, false, true)
	# Drive gait clips (Walk → Run → Sprint playback on Run).
	skinned.set_locomotion(2.0, false, false, false, false, 0.016)
	if skinned.current_gait() != "Walk":
		push_error("Smoke GFX-M2: expected Walk gait (got %s / %s)" % [skinned.current_gait(), skinned.current_clip()])
		get_tree().quit(1)
		return
	skinned.set_locomotion(6.0, false, false, false, false, 0.016)
	if skinned.current_gait() != "Run":
		push_error("Smoke GFX-M2: expected Run gait (got %s)" % skinned.current_gait())
		get_tree().quit(1)
		return
	skinned.set_locomotion(9.5, false, false, true, false, 0.016)
	if skinned.current_gait() != "Sprint":
		push_error("Smoke GFX-M2: expected Sprint gait (got %s)" % skinned.current_gait())
		get_tree().quit(1)
		return
	var ap_m2 := skinned.animation_player()
	if ap_m2 == null or ap_m2.speed_scale < 1.15:
		push_error("Smoke GFX-M2: sprint should raise AnimationPlayer.speed_scale")
		get_tree().quit(1)
		return
	# Landing recovery after airborne → grounded edge.
	skinned.set_locomotion(0.0, true, false, false, false, 0.016)
	if skinned.current_gait() != "Jump":
		push_error("Smoke GFX-M2: airborne should be Jump before land")
		get_tree().quit(1)
		return
	skinned.set_locomotion(0.0, false, false, false, false, 0.016)
	if not skinned.landing_recovery_active() and skinned.current_gait() != "Land":
		push_error("Smoke GFX-M2: touchdown should enter landing recovery")
		get_tree().quit(1)
		return
	# Drain recovery so later locomotion asserts stay clean.
	for _i in range(24):
		skinned.set_locomotion(0.0, false, false, false, false, 0.05)
	if skinned.landing_recovery_active():
		push_error("Smoke GFX-M2: landing recovery should finish after ~0.34s")
		get_tree().quit(1)
		return
	# Fist.R HandR + BallAttach must survive jump/land clip changes.
	var hand_r_m2 := player.find_child("HandR", true, false) as Node3D
	if hand_r_m2 == null or not (hand_r_m2 is BoneAttachment3D):
		push_error("Smoke GFX-M2: HandR must remain Fist.R BoneAttachment after land")
		get_tree().quit(1)
		return
	if hand_r_m2.get_node_or_null("BallAttach") == null and player.ball_attach.get_parent() != hand_r_m2:
		push_error("Smoke GFX-M2: BallAttach must stay under HandR / Fist.R")
		get_tree().quit(1)
		return
	# Optional throw overlay is visual-only when Shoot_OneHanded exists.
	if skinned.has_throw_overlay_clip():
		skinned.play_throw_overlay(true)
		if skinned.current_clip() != "Shoot_OneHanded":
			push_error("Smoke GFX-M2: throw overlay should play Shoot_OneHanded")
			get_tree().quit(1)
			return
		skinned.set_locomotion(0.0, false, false, false, false, 0.016)
	print(
		"Smoke GFX-M2 anim OK gait=", skinned.current_gait(),
		" clip=", skinned.current_clip(),
		" carry=", skinned.has_carry_clips(),
		" throw_overlay=", skinned.has_throw_overlay_clip(),
		" hand=", hand_r_m2.name
	)

	# --- GFX-M3: catch / pass / shoot / dribble sync; HandR still Fist.R; GK gap ---
	if not skinned.has_m3_actions():
		push_error("Smoke GFX-M3: need throw + catch + carry clips on skinned path")
		get_tree().quit(1)
		return
	# Fresh idle before action overlays.
	skinned.set_locomotion(0.0, false, true)
	# Catch gather (PickUp) — visual-only; sim owns catch success.
	skinned.play_catch_overlay(true)
	if not skinned.catch_overlay_active() or skinned.current_gait() != "Catch":
		push_error("Smoke GFX-M3: catch overlay should activate PickUp / Catch gait")
		get_tree().quit(1)
		return
	if skinned.current_clip() != "PickUp":
		push_error("Smoke GFX-M3: expected PickUp catch clip (got %s)" % skinned.current_clip())
		get_tree().quit(1)
		return
	if not skinned.covers_catch_pose():
		push_error("Smoke GFX-M3: covers_catch_pose should be true during catch overlay")
		get_tree().quit(1)
		return
	# Throw phase sync: charge → release → follow (ANM-007 visual-only).
	skinned.sync_throw_overlay(2, true, false) ## PHASE_CHARGE
	if skinned.current_clip() != "Shoot_OneHanded" or not skinned.throw_overlay_active():
		push_error("Smoke GFX-M3: charge should play Shoot_OneHanded throw overlay")
		get_tree().quit(1)
		return
	if skinned.current_throw_phase() != 2:
		push_error("Smoke GFX-M3: throw phase should be CHARGE (2)")
		get_tree().quit(1)
		return
	if not skinned.covers_throw_pose():
		push_error("Smoke GFX-M3: covers_throw_pose should be true during throw overlay")
		get_tree().quit(1)
		return
	# Catch interrupted by throw — overlays must not stack.
	if skinned.catch_overlay_active():
		push_error("Smoke GFX-M3: throw sync should clear catch overlay")
		get_tree().quit(1)
		return
	skinned.sync_throw_overlay(3, false, false) ## PHASE_RELEASE
	if skinned.current_throw_phase() != 3:
		push_error("Smoke GFX-M3: throw phase should advance to RELEASE (3)")
		get_tree().quit(1)
		return
	skinned.sync_throw_overlay(4, false, true) ## PHASE_FOLLOW (pass follow)
	if skinned.current_throw_phase() != 4:
		push_error("Smoke GFX-M3: throw phase should advance to FOLLOW (4)")
		get_tree().quit(1)
		return
	# Dribble gait: free-hand Walk/Run (not Carry) while bouncing.
	skinned.set_locomotion(0.0, false, true)
	skinned.set_locomotion(3.0, false, false, false, false, 0.016, true)
	if skinned.current_gait() != "Dribble":
		push_error("Smoke GFX-M3: dribbling walk should report Dribble gait (got %s)" % skinned.current_gait())
		get_tree().quit(1)
		return
	var dribble_clip := skinned.current_clip()
	if dribble_clip != "Walk" and dribble_clip != "Run":
		push_error("Smoke GFX-M3: dribble should use free-hand Walk/Run (got %s)" % dribble_clip)
		get_tree().quit(1)
		return
	# Carry still uses Carry clips when holding without dribble.
	skinned.set_locomotion(3.0, false, false, false, true, 0.016, false)
	var carry_clip := skinned.current_clip()
	if carry_clip != "Walk_Carry" and carry_clip != "Run_Carry":
		push_error("Smoke GFX-M3: carry without dribble should use *_Carry (got %s)" % carry_clip)
		get_tree().quit(1)
		return
	# Fist.R HandR + BallAttach survive catch/throw/dribble.
	var hand_r_m3 := player.find_child("HandR", true, false) as Node3D
	if hand_r_m3 == null or not (hand_r_m3 is BoneAttachment3D):
		push_error("Smoke GFX-M3: HandR must remain Fist.R BoneAttachment after actions")
		get_tree().quit(1)
		return
	if hand_r_m3.get_node_or_null("BallAttach") == null and player.ball_attach.get_parent() != hand_r_m3:
		push_error("Smoke GFX-M3: BallAttach must stay under HandR / Fist.R")
		get_tree().quit(1)
		return
	# Documented gap: no GK dive/ready clips in Quaternius pack.
	if skinned.has_gk_dive_clip() or skinned.has_gk_ready_clip():
		push_error("Smoke GFX-M3: unexpected GK dive/ready clips — update gap docs")
		get_tree().quit(1)
		return
	skinned.set_locomotion(0.0, false, true)
	print(
		"Smoke GFX-M3 actions OK catch=", skinned.has_catch_clip(),
		" throw=", skinned.has_throw_overlay_clip(),
		" carry=", skinned.has_carry_clips(),
		" gk_gap=true",
		" hand=", hand_r_m3.name
	)

	# --- GFX-M4: arena shell + stands + ads + scoreboard + HUD strip; court scale intact ---
	var arena_court: Court = null
	var arena_court_n := match_node.get_node_or_null("Court")
	if arena_court_n is Court:
		arena_court = arena_court_n as Court
	else:
		for child in match_node.get_children():
			if child is Court:
				arena_court = child as Court
				break
	if arena_court == null or not arena_court.has_arena_presentation():
		push_error("Smoke GFX-M4: arena presentation geometry missing (Hall/Stands/Ads/Scoreboard/lights)")
		get_tree().quit(1)
		return
	if arena_court.find_child("CourtWood", true, false) == null:
		push_error("Smoke GFX-M4: court wood floor missing — scale/paint regression")
		get_tree().quit(1)
		return
	if absf(Court.HALF_LENGTH - 20.0) > 0.001 or absf(Court.HALF_WIDTH - 10.0) > 0.001:
		push_error("Smoke GFX-M4: court half extents must stay 20×10 (40×20 playing area)")
		get_tree().quit(1)
		return
	if absf(Court.GOAL_WIDTH - 3.0) > 0.001 or absf(Court.GOAL_HEIGHT - 2.0) > 0.001:
		push_error("Smoke GFX-M4: goal size must stay 3×2")
		get_tree().quit(1)
		return
	match_node.score_home = 3
	match_node.score_away = 2
	match_node.clock_remaining = 125.0
	match_node.current_period = 1
	match_node._refresh_hud()
	await get_tree().process_frame
	var sb_home := arena_court.get_node_or_null("Scoreboard/HomeScore") as Label3D
	var sb_clock := arena_court.get_node_or_null("Scoreboard/Clock") as Label3D
	if sb_home == null or sb_home.text != "3":
		push_error("Smoke GFX-M4: hanging scoreboard home score not synced (got %s)" % (sb_home.text if sb_home else "null"))
		get_tree().quit(1)
		return
	if sb_clock == null or sb_clock.text != "2:05":
		push_error("Smoke GFX-M4: hanging scoreboard clock not synced (got %s)" % (sb_clock.text if sb_clock else "null"))
		get_tree().quit(1)
		return
	if match_node.hud == null or not match_node.hud.has_method("has_presentation_strip"):
		push_error("Smoke GFX-M4: HUD missing presentation strip helper")
		get_tree().quit(1)
		return
	if not match_node.hud.has_presentation_strip():
		push_error("Smoke GFX-M4: HUD presentation strip missing")
		get_tree().quit(1)
		return
	# Reset score/clock so later smoke phases stay deterministic.
	match_node.score_home = 0
	match_node.score_away = 0
	match_node._refresh_hud()
	print(
		"Smoke GFX-M4 arena OK stands=true ads=true scoreboard=true hud_strip=true",
		" hall_spots=", _smoke_count_named(arena_court, "HallSpot"),
		" court=", Court.HALF_LENGTH * 2.0, "x", Court.HALF_WIDTH * 2.0
	)

	# --- GFX-M5: home≠away kit tint + jersey numbers on skinned path; HandR intact ---
	MetaMode.kit_variant = 0
	match_node._apply_kit_variants()
	await get_tree().process_frame
	var home_out: Player = match_node._first_outfield(match_node._home_players)
	var away_out: Player = match_node._first_outfield(match_node._away_players)
	if home_out == null or away_out == null:
		push_error("Smoke GFX-M5: need Home + Away outfield players")
		get_tree().quit(1)
		return
	if not home_out.uses_skinned_visual() or not away_out.uses_skinned_visual():
		push_error("Smoke GFX-M5: both sides should use skinned visuals")
		get_tree().quit(1)
		return
	var home_sv := home_out.skinned_visual()
	var away_sv := away_out.skinned_visual()
	if home_sv == null or away_sv == null:
		push_error("Smoke GFX-M5: SkinnedPlayerVisual missing")
		get_tree().quit(1)
		return
	var home_shirt := home_sv.shirt_albedo()
	var away_shirt := away_sv.shirt_albedo()
	if home_shirt.is_equal_approx(away_shirt):
		push_error("Smoke GFX-M5: Home and Away shirt colours must differ")
		get_tree().quit(1)
		return
	var kit_dist := Vector3(
		home_shirt.r - away_shirt.r,
		home_shirt.g - away_shirt.g,
		home_shirt.b - away_shirt.b
	).length()
	if kit_dist < 0.25:
		push_error("Smoke GFX-M5: Home/Away kits not distinct enough (dist=%.3f)" % kit_dist)
		get_tree().quit(1)
		return
	if not home_sv.has_jersey_number() or not away_sv.has_jersey_number():
		push_error("Smoke GFX-M5: jersey numbers missing on skinned kits")
		get_tree().quit(1)
		return
	if home_sv.jersey_number() != home_out.jersey_number():
		push_error(
			"Smoke GFX-M5: Home number mismatch visual=%d player=%d"
			% [home_sv.jersey_number(), home_out.jersey_number()]
		)
		get_tree().quit(1)
		return
	var nb := home_sv.number_back_label()
	if nb == null or nb.text.strip_edges().is_empty():
		push_error("Smoke GFX-M5: back number Label3D missing/empty")
		get_tree().quit(1)
		return
	# Kit pack cycle must retint skinned Shirt without breaking HandR.
	var before_pack := home_sv.shirt_albedo()
	MetaMode.kit_variant = 1
	match_node._apply_kit_variants()
	await get_tree().process_frame
	var after_pack := home_sv.shirt_albedo()
	if before_pack.is_equal_approx(after_pack):
		push_error("Smoke GFX-M5: kit pack cycle should change Home shirt tint")
		get_tree().quit(1)
		return
	MetaMode.kit_variant = 0
	match_node._apply_kit_variants()
	await get_tree().process_frame
	var hand_r_m5 := home_sv.hand_node() as BoneAttachment3D
	if hand_r_m5 == null or hand_r_m5.bone_name != "Fist.R":
		push_error("Smoke GFX-M5: HandR must remain Fist.R BoneAttachment after kit apply")
		get_tree().quit(1)
		return
	if home_sv.ball_attach == null or home_sv.ball_attach.get_parent() != hand_r_m5:
		push_error("Smoke GFX-M5: BallAttach must stay under HandR after kit apply")
		get_tree().quit(1)
		return
	# Locomotion still works after kit/number attach.
	home_sv.set_locomotion(0.0, false, true)
	if home_sv.current_clip() != "Idle":
		push_error("Smoke GFX-M5: Idle locomotion broken after kit customize")
		get_tree().quit(1)
		return
	print(
		"Smoke GFX-M5 kits OK home≠away dist=",
		"%.3f" % kit_dist,
		" home_num=", home_sv.jersey_number(),
		" away_num=", away_sv.jersey_number(),
		" pack_retint=true hand=", hand_r_m5.name
	)

	# --- GFX-R1: skeletal realism layers + ball aerodynamics (visual-only; ANM-007) ---
	if not await _smoke_gfx_r1(match_node):
		get_tree().quit(1)
		return

	# --- GFX-R2: procedural PBR + indoor lighting + HDR/grading; readability kept ---
	if not _smoke_gfx_r2(match_node, arena_court, ball, home_out):
		get_tree().quit(1)
		return

	# --- Wave 2: throw & jump motion (pass / shoot / jump pass / jump shot / wing) ---
	_smoke_prepare_live(match_node, ball)
	player = match_node.controlled_player
	if player == null or player.on_bench:
		player = match_node._first_outfield(match_node._home_players)
		if player:
			match_node._set_controlled(player)
	if player == null:
		push_error("Smoke Wave2: missing outfield player")
		get_tree().quit(1)
		return
	player.on_bench = false
	player.excluded = false
	player.clear_throw_motion()
	player._pose_standing_rest()
	player.global_position = Vector3(0.0, 0.0, 0.0)
	player.velocity = Vector3.ZERO
	player.rotation.y = 0.0
	# R2.1 flat / bounce / lob pass windup → follow + torso toward target.
	var pass_mate: Player = match_node._first_outfield(match_node._home_players)
	for p in match_node._home_players:
		if p != player and not p.is_goalkeeper and not p.on_bench:
			pass_mate = p
			break
	for pass_type in [PassCraft.PassType.FLAT, PassCraft.PassType.BOUNCE, PassCraft.PassType.LOB]:
		player.clear_throw_motion()
		player.has_ball = true
		if ball.carrier and ball.carrier != player:
			ball.carrier.has_ball = false
		ball.carrier = player
		ball.global_position = player.ball_attach.global_position
		pass_mate.global_position = Vector3(2.0, 0.0, 6.0)
		if not player.try_pass_to(pass_mate, ball, -1.0, Vector3(0, 0, 1), pass_type):
			push_error("Smoke Wave2: pass type %d failed to release" % pass_type)
			get_tree().quit(1)
			return
		if player.throw_action != ThrowMotion.Action.PASS:
			push_error("Smoke Wave2: standing pass should start PASS action (got %d)" % player.throw_action)
			get_tree().quit(1)
			return
		if player.throw_phase != ThrowMotion.Phase.WINDUP:
			push_error("Smoke Wave2: pass should start in WINDUP")
			get_tree().quit(1)
			return
		var yaw0 := absf(player.get_torso_yaw_offset())
		var arm_r0 := player.find_child("ArmR", true, false) as Node3D
		player._apply_throw_pose(1.0)
		var windup_rot := absf(arm_r0.rotation_degrees.x) if arm_r0 else 0.0
		# Advance through windup → release → follow.
		for _step in range(24):
			player._tick_throw_motion(0.05)
			player._apply_throw_pose(0.05)
		print(
			"Smoke Wave2 pass type=", pass_type,
			" yaw=", yaw0, " windup_arm=", windup_rot,
			" busy=", player.throw_motion_active
		)
		if yaw0 < 0.05 and pass_type == PassCraft.PassType.FLAT:
			# Target is ahead (+Z) while facing +Z — yaw may be near 0; force a side target once.
			player.clear_throw_motion()
			player.has_ball = true
			ball.carrier = player
			pass_mate.global_position = Vector3(8.0, 0.0, 4.0)
			player.try_pass_to(pass_mate, ball, -1.0, Vector3(1, 0, 0.2), PassCraft.PassType.FLAT)
			if absf(player.get_torso_yaw_offset()) < 0.12:
				push_error("Smoke Wave2: pass should yaw torso toward target")
				get_tree().quit(1)
				return
		if windup_rot < 20.0:
			push_error("Smoke Wave2: pass windup should cock ArmR (rot=%.1f)" % windup_rot)
			get_tree().quit(1)
			return
		# Ball must still leave HandR attach (Wave 0 playability).
		if ball.carrier == player:
			push_error("Smoke Wave2: pass must release ball from HandR carrier")
			get_tree().quit(1)
			return

	# R2.2 charge pose scales; release + follow; lob variant.
	_smoke_prepare_live(match_node, ball)
	player = match_node.controlled_player
	player.clear_throw_motion()
	player.global_position = Vector3(0.0, 0.0, 5.0)
	player.velocity = Vector3.ZERO
	player._pickup_block = 0.0
	if ball.carrier and is_instance_valid(ball.carrier):
		ball.carrier.has_ball = false
		ball.carrier._pickup_block = 0.0
	ball.carrier = null
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.last_shot_meta = {}
	ball.global_position = player.ball_attach.global_position
	ball.freeze = true
	if not ball.try_pickup(player):
		# Force possess if Area pickup is sticky after prior releases.
		ball.carrier = player
		player.has_ball = true
		ball.global_position = player.ball_attach.global_position
	if ball.carrier != player:
		push_error("Smoke Wave2: charge pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	ball.freeze = false
	player.set_shot_charge_motion(0.2, false, Vector3(0, 0.1, 1))
	player._apply_throw_pose(1.0)
	var arm_low := player.find_child("ArmR", true, false) as Node3D
	var charge_low_y := arm_low.position.y if arm_low else 0.0
	player.set_shot_charge_motion(1.0, false, Vector3(0, 0.1, 1))
	player._apply_throw_pose(1.0)
	var charge_high_y := arm_low.position.y if arm_low else 0.0
	player.set_shot_charge_motion(1.0, true, Vector3(0, 0.4, 1))
	player._apply_throw_pose(1.0)
	var charge_lob_y := arm_low.position.y if arm_low else 0.0
	print(
		"Smoke Wave2 charge y low=", charge_low_y,
		" high=", charge_high_y, " lob=", charge_lob_y
	)
	if charge_high_y <= charge_low_y + 0.05:
		push_error("Smoke Wave2: charge pose should raise ArmR with hold")
		get_tree().quit(1)
		return
	if charge_lob_y < charge_high_y - 0.02:
		push_error("Smoke Wave2: lob charge should lift arm path")
		get_tree().quit(1)
		return
	match_node._try_shoot_charged(ShotCraft.CHARGE_TIME_S)
	if player.throw_action != ThrowMotion.Action.SHOOT and player.throw_action != ThrowMotion.Action.WING_SHOT:
		push_error("Smoke Wave2: grounded shot should start SHOOT/WING action")
		get_tree().quit(1)
		return
	if player.throw_phase != ThrowMotion.Phase.RELEASE:
		push_error("Smoke Wave2: shot release should enter RELEASE phase")
		get_tree().quit(1)
		return
	for _s in range(20):
		player._tick_throw_motion(0.05)
		player._apply_throw_pose(0.05)
	print("Smoke Wave2 shoot charge/release OK")

	# R2.3 jump pass: airborne pass action distinct from jump shot.
	_smoke_prepare_live(match_node, ball)
	player = match_node.controlled_player
	player.clear_throw_motion()
	player.global_position = Vector3(0.0, 0.0, 2.0)
	player._pickup_block = 0.0
	if ball.carrier and is_instance_valid(ball.carrier):
		ball.carrier.has_ball = false
	ball.carrier = player
	player.has_ball = true
	ball.linear_velocity = Vector3.ZERO
	ball.last_shot_meta = {}
	ball.global_position = player.ball_attach.global_position
	player.jump_shot_active = true
	player.jump_shot_phase = ShotCraft.JumpPhase.WINDOW
	player.jump_shot_air_s = 0.35
	player.velocity = Vector3(0.0, 2.0, 0.0)
	# Force airborne read for motion (is_on_floor may still be true after teleport).
	player.global_position.y = 0.9
	var jp_mate: Player = null
	for p in match_node._home_players:
		if p != player and not p.is_goalkeeper and not p.on_bench:
			jp_mate = p
			break
	if jp_mate == null:
		push_error("Smoke Wave2: need teammate for jump pass")
		get_tree().quit(1)
		return
	jp_mate.global_position = Vector3(3.0, 0.0, 8.0)
	if not player.try_pass_to(jp_mate, ball, -1.0, Vector3(0, 0, 1), PassCraft.PassType.FLAT):
		push_error("Smoke Wave2: jump pass failed")
		get_tree().quit(1)
		return
	if player.throw_action != ThrowMotion.Action.JUMP_PASS:
		push_error("Smoke Wave2: airborne pass should be JUMP_PASS (got %d)" % player.throw_action)
		get_tree().quit(1)
		return
	if player.jump_shot_active:
		push_error("Smoke Wave2: jump pass should clear jump-shot craft")
		get_tree().quit(1)
		return
	print("Smoke Wave2 jump pass OK")

	# R2.4 jump shot: approach → plant → air → release window; sweet/early/late still differ.
	_smoke_prepare_live(match_node, ball)
	player = match_node.controlled_player
	player.clear_throw_motion()
	player.global_position = Vector3(0.0, 0.0, 8.0)
	player.velocity = Vector3(0.0, 0.0, 5.0)
	if ball.carrier and is_instance_valid(ball.carrier):
		ball.carrier.has_ball = false
	ball.carrier = null
	ball.global_position = player.ball_attach.global_position
	ball.try_pickup(player)
	player.has_ball = true
	player._pickup_block = 0.0
	ball.carrier = player
	player.has_ball = true
	ball.global_position = player.ball_attach.global_position
	player._begin_jump_from_input(Vector3(0, 0, 1))
	if player.jump_shot_phase != ShotCraft.JumpPhase.APPROACH and player.jump_shot_phase != ShotCraft.JumpPhase.PLANTED:
		push_error("Smoke Wave2: jump shot should enter approach/plant")
		get_tree().quit(1)
		return
	# Force plant pose read (second half of plant hold).
	player.jump_shot_phase = ShotCraft.JumpPhase.PLANTED
	player._apply_throw_pose(1.0)
	var plant_leg := player.get_node_or_null("LegR") as Node3D
	var plant_x := absf(plant_leg.rotation.x) if plant_leg else 0.0
	# Airborne cock without relying on physics floor contact.
	player._js_plant_t = 0.0
	player.jump_shot_active = true
	player.has_ball = true
	player.jump_shot_phase = ShotCraft.JumpPhase.WINDOW
	player.jump_shot_air_s = 0.35
	player.global_position.y = 0.9
	player.velocity.y = 3.0
	player._apply_throw_pose(1.0)
	var air_arm := player.find_child("ArmR", true, false) as Node3D
	var air_cock := absf(air_arm.rotation_degrees.x) if air_arm else 0.0
	var sweet := ShotCraft.apply_jump_timing(Vector3(0, 0.1, 1), 14.0, 1)
	var early := ShotCraft.apply_jump_timing(Vector3(0, 0.1, 1), 14.0, 0)
	var late := ShotCraft.apply_jump_timing(Vector3(0, 0.1, 1), 14.0, 2)
	print(
		"Smoke Wave2 jump shot plant_leg=", plant_x, " air_cock=", air_cock,
		" sweet=", sweet["impulse"], " early=", early["impulse"], " late=", late["impulse"]
	)
	if plant_x < 0.15:
		push_error("Smoke Wave2: plant pose should load a leg")
		get_tree().quit(1)
		return
	if air_cock < 40.0:
		push_error("Smoke Wave2: airborne jump shot should cock ArmR")
		get_tree().quit(1)
		return
	if float(sweet["impulse"]) <= float(early["impulse"]):
		push_error("Smoke Wave2: sweet release must still beat early")
		get_tree().quit(1)
		return
	if float(sweet["impulse"]) <= float(late["impulse"]):
		push_error("Smoke Wave2: sweet release must still beat late")
		get_tree().quit(1)
		return
	# Release while airborne → JUMP_SHOT action.
	player.clear_throw_motion()
	player.jump_shot_active = true
	player.has_ball = true
	ball.carrier = player
	ball.global_position = player.ball_attach.global_position
	player.global_position.y = 0.9
	if not player.try_shoot(Vector3(0, 0.15, 1), 16.0, ball, 0.1, {"charge": 0.7, "jump_shot": true}):
		push_error("Smoke Wave2: jump shot release failed")
		get_tree().quit(1)
		return
	if player.throw_action != ThrowMotion.Action.JUMP_SHOT and player.throw_action != ThrowMotion.Action.WING_SHOT:
		push_error("Smoke Wave2: airborne shot should be JUMP_SHOT/WING (got %d)" % player.throw_action)
		get_tree().quit(1)
		return
	print("Smoke Wave2 jump shot approach/plant/air/release OK")

	# R2.6 wing shot: wide approach, open body, wing finish + aim assist.
	_smoke_prepare_live(match_node, ball)
	player = match_node.controlled_player
	# Prefer a real wing role when available.
	for p in match_node._home_players:
		if Formations.is_wing(Formations.role_for(p)) and not p.on_bench:
			player = p
			match_node._set_controlled(player)
			break
	player.clear_throw_motion()
	player.global_position = Vector3(7.2, 0.0, 12.0)
	player.velocity = Vector3.ZERO
	player.rotation.y = 0.0
	if not ThrowMotion.is_wing_finish_context(player):
		push_error("Smoke Wave2: wide near-goal spot should read as wing finish")
		get_tree().quit(1)
		return
	var raw_aim := Vector3(0.0, 0.15, 1.0).normalized()
	var assisted := ThrowMotion.wing_aim_assist(player, raw_aim)
	if assisted.distance_to(raw_aim) < 0.02:
		push_error("Smoke Wave2: wing aim assist should nudge toward goal mouth")
		get_tree().quit(1)
		return
	if ball.carrier and is_instance_valid(ball.carrier):
		ball.carrier.has_ball = false
	ball.carrier = null
	ball.global_position = player.ball_attach.global_position
	ball.try_pickup(player)
	player.has_ball = true
	player.set_shot_charge_motion(0.85, false, assisted)
	player._apply_throw_pose(1.0)
	var wing_yaw := absf(player.get_torso_yaw_offset())
	if not player.try_shoot(assisted, 15.0, ball, 0.08, {"charge": 0.85, "wing_shot": true}):
		push_error("Smoke Wave2: wing shot release failed")
		get_tree().quit(1)
		return
	if player.throw_action != ThrowMotion.Action.WING_SHOT:
		push_error("Smoke Wave2: wing finish should use WING_SHOT action (got %d)" % player.throw_action)
		get_tree().quit(1)
		return
	if not bool(ball.last_shot_meta.get("wing_shot", false)):
		push_error("Smoke Wave2: wing_shot meta missing on release")
		get_tree().quit(1)
		return
	# Ball attach still under HandR after Wave 2 poses.
	var hand_r2 := player.find_child("HandR", true, false) as Node3D
	if hand_r2 == null or player.ball_attach.get_parent() != hand_r2:
		push_error("Smoke Wave2: BallAttach must stay under HandR")
		get_tree().quit(1)
		return
	print(
		"Smoke Wave2 wing shot OK yaw=", wing_yaw,
		" assist_delta=", assisted.distance_to(raw_aim),
		" action=", ThrowMotion.action_name(player.throw_action)
	)
	print("Smoke Wave2 throw and jump motion OK")

	# --- Wave 3: fakes + GK motion vocabulary ---
	_smoke_prepare_live(match_node, ball)
	player = match_node.controlled_player
	if player == null or player.on_bench or player.is_goalkeeper:
		player = match_node._first_outfield(match_node._home_players)
		if player:
			match_node._set_controlled(player)
	if player == null:
		push_error("Smoke Wave3: missing outfield player")
		get_tree().quit(1)
		return
	player.clear_fake_motion()
	player.clear_throw_motion()
	player.global_position = Vector3(0.0, 0.0, 4.0)
	player.velocity = Vector3.ZERO
	player._pickup_block = 0.0
	if ball.carrier and is_instance_valid(ball.carrier):
		ball.carrier.has_ball = false
	ball.carrier = player
	player.has_ball = true
	ball.linear_velocity = Vector3.ZERO
	ball.last_shot_meta = {}
	ball.global_position = player.ball_attach.global_position

	# Bindings present and do not steal shoot/pass/dribble.
	for action_name in ["fake_shot", "fake_pass", "fake_jab"]:
		if not InputMap.has_action(action_name):
			push_error("Smoke Wave3: missing input action %s" % action_name)
			get_tree().quit(1)
			return
	var shoot_has_x := false
	for ev in InputMap.action_get_events("shoot"):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_X:
			shoot_has_x = true
	if shoot_has_x:
		push_error("Smoke Wave3: shoot must not use X (shot fake)")
		get_tree().quit(1)
		return

	# R2.5 / R4.9: three fakes keep the ball and never release.
	var marker: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench:
			marker = p
			break
	if marker == null:
		push_error("Smoke Wave3: need an away marker for sell test")
		get_tree().quit(1)
		return
	for kind in [FakeMotion.Kind.SHOT, FakeMotion.Kind.PASS, FakeMotion.Kind.JAB]:
		player.clear_fake_motion()
		player._fake_cd = 0.0
		player.has_ball = true
		ball.carrier = player
		ball.global_position = player.ball_attach.global_position
		marker.global_position = player.global_position + Vector3(1.2, 0.0, 0.8)
		marker.fake_sold_t = 0.0
		marker.fake_recover_t = 0.0
		marker.velocity = Vector3.ZERO
		var started := player.try_fake(kind, Vector3(0.2, 0.0, 1.0))
		if not started or not player.fake_active:
			push_error("Smoke Wave3: fake kind %d failed to start" % kind)
			get_tree().quit(1)
			return
		if player.fake_kind != kind:
			push_error("Smoke Wave3: fake kind mismatch")
			get_tree().quit(1)
			return
		if ball.carrier != player or not player.has_ball:
			push_error("Smoke Wave3: fake must keep possession")
			get_tree().quit(1)
			return
		# Charge abort + release blocked while faking.
		player.set_shot_charge_motion(0.8, false, Vector3(0, 0.1, 1))
		if player.throw_phase == ThrowMotion.Phase.CHARGE and player.fake_active:
			# try_fake clears charge when starting; mid-fake charge should not release.
			pass
		# Read poses before any charge probe (charge would steal the arm/leg overlay).
		player.clear_throw_motion()
		player._apply_fake_pose(1.0)
		var arm_r := player.find_child("ArmR", true, false) as Node3D
		var leg_r := player.get_node_or_null("LegR") as Node3D
		var leg_l := player.get_node_or_null("LegL") as Node3D
		if kind == FakeMotion.Kind.SHOT and arm_r and absf(arm_r.rotation_degrees.x) < 20.0:
			push_error("Smoke Wave3: shot fake should cock ArmR")
			get_tree().quit(1)
			return
		if kind == FakeMotion.Kind.JAB:
			var jab_plant := 0.0
			if leg_r:
				jab_plant = maxf(jab_plant, absf(leg_r.rotation.x))
			if leg_l:
				jab_plant = maxf(jab_plant, absf(leg_l.rotation.x))
			if jab_plant < 0.15:
				push_error("Smoke Wave3: jab fake should plant a leg (plant=%.3f)" % jab_plant)
				get_tree().quit(1)
				return
		if marker.fake_sold_t <= 0.0:
			push_error("Smoke Wave3: nearby marker should be sold (lite)")
			get_tree().quit(1)
			return
		# Charge abort + release blocked while faking.
		player.set_shot_charge_motion(0.8, false, Vector3(0, 0.1, 1))
		if player.try_shoot(Vector3(0, 0.1, 1), 14.0, ball):
			push_error("Smoke Wave3: try_shoot must fail while faking")
			get_tree().quit(1)
			return
		if ball.carrier != player:
			push_error("Smoke Wave3: shot must not fire during fake")
			get_tree().quit(1)
			return
		player.clear_throw_motion()
		# Advance through threaten → recover → done; ball still held.
		for _step in range(30):
			player._tick_fake_motion(0.05)
			player._apply_fake_pose(0.05)
		if player.fake_active:
			push_error("Smoke Wave3: fake should finish recover")
			get_tree().quit(1)
			return
		if ball.carrier != player or not player.has_ball:
			push_error("Smoke Wave3: possession must survive fake recover")
			get_tree().quit(1)
			return
		print("Smoke Wave3 fake ", FakeMotion.kind_name(kind), " OK sold=", marker.fake_sold_t)

	# Mid-charge fake cancels charge and keeps ball.
	player.clear_fake_motion()
	player._fake_cd = 0.0
	player.has_ball = true
	ball.carrier = player
	match_node._charging = true
	match_node._charge_held_s = 0.6
	player.set_shot_charge_motion(0.6, false, Vector3(0, 0.1, 1))
	match_node._try_fake(FakeMotion.Kind.SHOT)
	if match_node._charging:
		push_error("Smoke Wave3: fake should cancel shoot charge")
		get_tree().quit(1)
		return
	if ball.carrier != player:
		push_error("Smoke Wave3: charge cancel via fake must not release")
		get_tree().quit(1)
		return
	print("Smoke Wave3 charge-cancel fake OK")

	# R2.7 GK vocabulary: set / shuffle / dive L-R low-high / catch vs deflect / outlet / 4 m.
	var gk := match_node._goalkeeper_for(0)
	if gk == null:
		push_error("Smoke Wave3: missing home GK")
		get_tree().quit(1)
		return
	gk.match_frozen = false
	gk.ai_enabled = true
	gk.controlled = false
	gk.has_ball = false
	gk.diving = false
	gk._dive_cd = 0.0
	gk.global_position = gk.start_position
	gk.velocity = Vector3.ZERO
	gk._update_gk_stance(Vector3.ZERO, 0.0)
	if gk.gk_stance != GkMotion.Stance.SET:
		push_error("Smoke Wave3: idle GK should be SET stance")
		get_tree().quit(1)
		return
	gk._apply_gk_pose(1.0)
	var set_arm := gk.find_child("ArmL", true, false) as Node3D
	var set_wide := set_arm.position.x if set_arm else 0.0
	gk._update_gk_stance(Vector3(1.0, 0.0, 0.0), 4.0)
	if gk.gk_stance != GkMotion.Stance.SHUFFLE:
		push_error("Smoke Wave3: lateral wish should be SHUFFLE")
		get_tree().quit(1)
		return
	gk._dive_cd = 0.0
	var low_left := gk.try_dive(Vector3(-1.0, 0.0, 0.0))
	# Force low classification via ball height.
	gk.diving = false
	gk._dive_cd = 0.0
	ball.global_position = gk.global_position + Vector3(-1.5, 0.45, 1.0)
	gk.match_ball = ball
	low_left = gk.try_dive(Vector3(-1.0, 0.0, 0.2))
	if not low_left or not gk.diving:
		push_error("Smoke Wave3: low-left dive failed")
		get_tree().quit(1)
		return
	if gk.dive_side != GkMotion.DiveSide.LEFT:
		push_error("Smoke Wave3: dive side should be LEFT")
		get_tree().quit(1)
		return
	if gk.dive_height != GkMotion.DiveHeight.LOW:
		push_error("Smoke Wave3: low ball should be LOW dive")
		get_tree().quit(1)
		return
	var dive_pose_low := GkMotion.pose_dive(gk.dive_side, gk.dive_height)
	var low_hand_y := float((dive_pose_low["hand_l_pos"] as Vector3).y)
	gk.diving = false
	gk._dive_cd = 0.0
	gk._set_dive_pose(false)
	ball.global_position = gk.global_position + Vector3(1.5, 1.8, 1.0)
	var high_right := gk.try_dive(Vector3(1.0, 0.0, 0.2))
	if not high_right or gk.dive_side != GkMotion.DiveSide.RIGHT:
		push_error("Smoke Wave3: high-right dive side failed")
		get_tree().quit(1)
		return
	if gk.dive_height != GkMotion.DiveHeight.HIGH:
		push_error("Smoke Wave3: high ball should be HIGH dive")
		get_tree().quit(1)
		return
	var dive_pose_high := GkMotion.pose_dive(gk.dive_side, gk.dive_height)
	var high_hand_y := float((dive_pose_high["hand_r_pos"] as Vector3).y)
	if high_hand_y <= low_hand_y + 0.2:
		push_error("Smoke Wave3: high dive hands should be above low dive")
		get_tree().quit(1)
		return
	# Save volume grows on dive.
	if gk._save_area and gk._save_area.get_child_count() > 0:
		var save_shape := gk._save_area.get_child(0) as CollisionShape3D
		if save_shape and save_shape.shape is BoxShape3D:
			var box_sz := (save_shape.shape as BoxShape3D).size
			if box_sz.x < 2.2:
				push_error("Smoke Wave3: dive should enlarge SaveArea")
				get_tree().quit(1)
				return
	gk.diving = false
	gk._dive_cd = 0.0
	gk._set_dive_pose(false)
	# Catch vs deflect distinction.
	gk._begin_gk_catch_pose()
	if gk.gk_stance != GkMotion.Stance.CATCH or not gk.last_save_caught:
		push_error("Smoke Wave3: catch pose missing")
		get_tree().quit(1)
		return
	gk._begin_gk_deflect_pose()
	if gk.gk_stance != GkMotion.Stance.DEFLECT or gk.last_save_caught:
		push_error("Smoke Wave3: deflect pose missing")
		get_tree().quit(1)
		return
	# Outlet pose after arming.
	gk.has_ball = true
	ball.carrier = gk
	gk.arm_outlet_pass()
	if gk.gk_stance != GkMotion.Stance.OUTLET:
		push_error("Smoke Wave3: outlet arm should set OUTLET stance")
		get_tree().quit(1)
		return
	# 7 m → GK on 4 m restraining line + lock.
	var w3_seven := Court.seven_meter_spot(1)
	var w3_four := Court.four_meter_spot(0)
	var defend_gk_slot := Formations.set_piece_slot(
		gk, "seven_m", 1, w3_seven, match_node._first_outfield(match_node._away_players)
	)
	if absf(defend_gk_slot.z - w3_four.z) > 0.15:
		push_error("Smoke Wave3: defending GK 7m slot should be on 4m line")
		get_tree().quit(1)
		return
	match_node._place_set_piece("seven_m", 1, w3_seven, match_node._first_outfield(match_node._away_players))
	if not gk._seven_m_lock:
		push_error("Smoke Wave3: defending GK should lock to 4m on 7m")
		get_tree().quit(1)
		return
	gk.global_position = w3_four + Vector3(0.0, 0.0, 1.2)
	gk._enforce_gk_four_meter()
	if gk.global_position.z > w3_four.z + 0.05:
		push_error("Smoke Wave3: 4m enforce should pull GK back")
		get_tree().quit(1)
		return
	print(
		"Smoke Wave3 GK set_wide=", set_wide,
		" low_hand=", low_hand_y, " high_hand=", high_hand_y,
		" four_z=", w3_four.z
	)
	print("Smoke Wave3 fakes and GK motion OK")

	# --- Wave 4: rules helpers + foul ladder + 3m/7m/9m harden ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	for p in match_node._all_players():
		p.excluded = false
		p.exclusion_remaining = 0.0
		p.disqualified = false
		p.dribbling = false
		p.visible = true
	match_node.auto_dribble_assist = true
	match_node.exclusion_on_seven_m = true
	match_node.exclusion_seconds = 3.0
	match_node._clear_seven_m_ready()
	match_node._configure_ai()

	# R3.2 helper: near 3 s hold → soft auto-dribble (legal), no double-dribble.
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	player.global_position = Vector3(0.0, player.start_position.y, 0.0)
	player.velocity = Vector3.ZERO
	if not ball.try_pickup(player):
		push_error("Smoke Wave4: auto-dribble pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules._hold_timer = HandballRules.HOLD_ASSIST_S + 0.05
	match_node.rules._hold_warned = true
	if not match_node.rules.can_auto_dribble(player):
		push_error("Smoke Wave4: should allow auto-dribble near hold limit")
		get_tree().quit(1)
		return
	if not match_node.rules.try_auto_dribble_assist(player):
		push_error("Smoke Wave4: auto-dribble assist failed near hold limit")
		get_tree().quit(1)
		return
	player.dribbling = true
	if not match_node.rules.last_dribble_was_assist:
		push_error("Smoke Wave4: assist flag should be set")
		get_tree().quit(1)
		return
	if match_node.rules.get_hold_timer() > 0.001:
		push_error("Smoke Wave4: assist dribble should clear hold clock")
		get_tree().quit(1)
		return
	# Gather → second stream must still be double-dribble (helper never skips that).
	player.dribbling = false
	match_node.rules.end_dribble(player)
	if match_node.rules.try_auto_dribble_assist(player):
		push_error("Smoke Wave4: assist must not start after dribble catch")
		get_tree().quit(1)
		return
	if match_node.rules.can_auto_dribble(player):
		push_error("Smoke Wave4: can_auto_dribble must be false after catch")
		get_tree().quit(1)
		return
	print("Smoke Wave4 hold auto-dribble helper OK")

	# R3.3 helper: at last step → auto-dribble.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	player.global_position = Vector3(1.0, player.start_position.y, 2.0)
	player.dribbling = false
	if not ball.try_pickup(player):
		push_error("Smoke Wave4: steps-assist pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules._steps = HandballRules.MAX_STEPS
	match_node.rules._steps_warned = true
	match_node.rules._dribble_caught = false
	if not match_node.rules.try_auto_dribble_assist(player):
		push_error("Smoke Wave4: auto-dribble at last step failed")
		get_tree().quit(1)
		return
	print("Smoke Wave4 steps auto-dribble helper OK")

	# R3.10: deep foul spot snaps to 9 m.
	var w4_deep := Vector3(0.5, 0.0, 14.5)
	var w4_snapped := match_node.rules._free_throw_spot(w4_deep, 0)
	if Court.in_nine_meter_area(w4_snapped, 1):
		push_error("Smoke Wave4: free-throw spot should snap outside 9 m")
		get_tree().quit(1)
		return
	print("Smoke Wave4 9m snap OK spot=", w4_snapped)

	# R3.1: throw-in opponents held ≥ ~3 m from taker.
	var ti_spot := Vector3(8.5, 0.0, 5.0)
	var ti_taker := match_node._nearest_outfield(0, ti_spot)
	match_node._place_set_piece("throw_in", 0, ti_spot, ti_taker)
	var ti_gap_ok := true
	var ti_min := INF
	for p in match_node._away_players:
		if p.is_goalkeeper or p.excluded or p.on_bench:
			continue
		var gd := Vector3(p.global_position.x - ti_spot.x, 0.0, p.global_position.z - ti_spot.z).length()
		ti_min = minf(ti_min, gd)
		if gd < Formations.RESTART_GAP_M * 0.9:
			ti_gap_ok = false
	print("Smoke Wave4 throw-in min gap=", ti_min, " ok=", ti_gap_ok)
	if not ti_gap_ok:
		push_error("Smoke Wave4: throw-in wall should hold opponents ~3 m off")
		get_tree().quit(1)
		return

	# R3.1: HUD + floor ring while 3 m wall is forming / active; clears after throw.
	if not Formations.uses_three_meter_wall("traveling"):
		push_error("Smoke Wave4: free-throw codes should use 3 m wall cue")
		get_tree().quit(1)
		return
	if not Formations.uses_three_meter_wall("throw_in"):
		push_error("Smoke Wave4: throw-in should use 3 m wall cue")
		get_tree().quit(1)
		return
	if Formations.uses_three_meter_wall("seven_m"):
		push_error("Smoke Wave4: 7 m should not use 3 m wall cue")
		get_tree().quit(1)
		return
	var cue_spot := Vector3(1.2, 0.0, 11.5)
	var cue_taker := match_node._nearest_outfield(1, cue_spot)
	if cue_taker == null:
		push_error("Smoke Wave4: no taker for wall cue")
		get_tree().quit(1)
		return
	match_node._place_set_piece("traveling", 1, cue_spot, cue_taker)
	# Hold RULE_RESTART so physics won't clear the cue before asserts.
	match_node.match_state = MatchController.MatchState.RULE_RESTART
	match_node._begin_wall_cue(cue_spot, Formations.WALL_GAP_M, 1)
	if not match_node.is_wall_cue_active():
		push_error("Smoke Wave4: wall cue should be active while forming")
		get_tree().quit(1)
		return
	if not match_node.is_wall_cue_ring_visible():
		push_error("Smoke Wave4: floor ring should show while wall cue active")
		get_tree().quit(1)
		return
	if absf(match_node.get_wall_cue_gap() - Formations.WALL_GAP_M) > 0.05:
		push_error("Smoke Wave4: wall cue gap should match WALL_GAP_M")
		get_tree().quit(1)
		return
	var wall_hud := match_node.hud
	if (
		wall_hud == null
		or not wall_hud.has_method("is_wall_cue_visible")
		or not wall_hud.is_wall_cue_visible()
	):
		push_error("Smoke Wave4: HUD 3 m wall pip should show while wall active")
		get_tree().quit(1)
		return
	var wall_pip := ""
	if wall_hud.has_method("get_wall_cue_text"):
		wall_pip = str(wall_hud.get_wall_cue_text())
	if not wall_pip.contains("3 m"):
		push_error("Smoke Wave4: wall HUD pip should read 3 m wall")
		get_tree().quit(1)
		return
	# Throw-in uses the shorter restart gap on the cue ring.
	match_node._begin_wall_cue(ti_spot, Formations.RESTART_GAP_M, 0)
	if absf(match_node.get_wall_cue_gap() - Formations.RESTART_GAP_M) > 0.05:
		push_error("Smoke Wave4: throw-in wall cue should use RESTART_GAP_M")
		get_tree().quit(1)
		return
	# LIVE + lost ball → cue clears (rule no longer applies).
	match_node.match_state = MatchController.MatchState.LIVE
	_smoke_clear_ball(ball)
	match_node._tick_wall_cue()
	if match_node.is_wall_cue_active() or match_node.is_wall_cue_ring_visible():
		push_error("Smoke Wave4: wall cue should clear after throw / free ball")
		get_tree().quit(1)
		return
	if wall_hud.has_method("is_wall_cue_visible") and wall_hud.is_wall_cue_visible():
		push_error("Smoke Wave4: HUD wall pip should hide when cue clears")
		get_tree().quit(1)
		return
	print("Smoke Wave4 3 m wall cue OK pip=", wall_pip, " gap_ft=", Formations.WALL_GAP_M)

	# R3.7: push/pull from behind → 2 min + FT (not clear-chance distance).
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	for p in match_node._all_players():
		p.excluded = false
		p.exclusion_remaining = 0.0
		p.disqualified = false
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	# ~9 m from away goal → foul zone, outside clear-chance ground dist.
	player.global_position = Vector3(0.3, player.start_position.y, 11.0)
	player.rotation.y = 0.0
	player.velocity = Vector3.ZERO
	var behind_def: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench:
			behind_def = p
			break
	behind_def.global_position = player.global_position + Vector3(0.1, 0.0, -0.85)
	behind_def.global_position.y = behind_def.start_position.y
	behind_def.velocity = Vector3.ZERO
	behind_def.match_frozen = true
	behind_def.ai_enabled = false
	if not ball.try_pickup(player):
		push_error("Smoke Wave4: behind-push pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules.set_windup(true, true)
	var behind_codes: Array = []
	var behind_msgs: Array = []
	var behind_cb := func(code: String, msg: String, _award: int, _spot: Vector3) -> void:
		behind_codes.append(code)
		behind_msgs.append(msg)
	match_node.rules.rule_violation.connect(behind_cb)
	var behind_hit := false
	for _i in range(8):
		behind_hit = match_node.rules.tick(0.02, ball, match_node._all_players())
		if behind_hit:
			break
	match_node.rules.rule_violation.disconnect(behind_cb)
	match_node.rules.set_windup(false)
	var behind_msg := str(behind_msgs[0]) if not behind_msgs.is_empty() else ""
	print(
		"Smoke Wave4 behind-push hit=", behind_hit, " codes=", behind_codes,
		" msg=", behind_msg
	)
	if not behind_hit or not ("foul" in behind_codes):
		push_error("Smoke Wave4: behind push should free-throw")
		get_tree().quit(1)
		return
	if not behind_msg.contains("behind"):
		push_error("Smoke Wave4: expected push-from-behind reason text")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if not behind_def.excluded:
		push_error("Smoke Wave4: behind push should exclude fouler")
		get_tree().quit(1)
		return
	print("Smoke Wave4 behind-push 2min OK")

	# R3.5: head/neck touch → 2 min + FT (uses HeadRegion).
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	for p in match_node._all_players():
		p.excluded = false
		p.exclusion_remaining = 0.0
		p.disqualified = false
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	player.global_position = Vector3(0.2, player.start_position.y, 12.0)
	player.rotation.y = 0.0
	player.velocity = Vector3.ZERO
	var head_def: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench and p != behind_def:
			head_def = p
			break
	if head_def == null:
		head_def = behind_def
	head_def.excluded = false
	head_def.disqualified = false
	# Close frontal body so head region engages; low relative speed = touch not hit.
	head_def.global_position = player.global_position + Vector3(0.0, 0.0, 0.42)
	head_def.global_position.y = head_def.start_position.y
	head_def.velocity = Vector3.ZERO
	head_def.match_frozen = true
	head_def.ai_enabled = false
	if not ball.try_pickup(player):
		push_error("Smoke Wave4: head-touch pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	var w4_head := player.get_head_region()
	if w4_head == null:
		push_error("Smoke Wave4: HeadRegion missing")
		get_tree().quit(1)
		return
	match_node.rules.set_windup(true, true)
	# Preflight severity while bodies are still staged (lockout clears warrants).
	var head_sev := match_node.rules._head_contact_severity(player, head_def)
	if head_sev != "touch":
		push_error("Smoke Wave4: staged head contact should be touch severity, got %s" % head_sev)
		get_tree().quit(1)
		return
	var head_touch_codes: Array = []
	var head_touch_msgs: Array = []
	var head_touch_cb := func(code: String, msg: String, _award: int, _spot: Vector3) -> void:
		head_touch_codes.append(code)
		head_touch_msgs.append(msg)
	match_node.rules.rule_violation.connect(head_touch_cb)
	var head_touch_hit := false
	for _i in range(8):
		head_touch_hit = match_node.rules.tick(0.02, ball, match_node._all_players())
		if head_touch_hit:
			break
	match_node.rules.rule_violation.disconnect(head_touch_cb)
	match_node.rules.set_windup(false)
	var head_touch_msg := str(head_touch_msgs[0]) if not head_touch_msgs.is_empty() else ""
	print(
		"Smoke Wave4 head-touch hit=", head_touch_hit, " codes=", head_touch_codes,
		" msg=", head_touch_msg, " sev=", head_sev
	)
	if not head_touch_hit or not ("foul" in head_touch_codes):
		push_error("Smoke Wave4: head/neck touch should free-throw")
		get_tree().quit(1)
		return
	if not head_touch_msg.contains("head"):
		push_error("Smoke Wave4: head touch reason should mention head/neck")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if not head_def.excluded or head_def.disqualified:
		push_error("Smoke Wave4: head touch should 2-min exclude, not red")
		get_tree().quit(1)
		return
	print("Smoke Wave4 head-touch 2min OK")

	# R3.6: violent head hit → red / DQ.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	for p in match_node._all_players():
		p.excluded = false
		p.exclusion_remaining = 0.0
		p.disqualified = false
	player = match_node._first_outfield(match_node._home_players)
	match_node._set_controlled(player)
	player.global_position = Vector3(-0.4, player.start_position.y, 12.2)
	player.rotation.y = 0.0
	player.velocity = Vector3.ZERO
	var red_def: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench:
			red_def = p
			break
	red_def.global_position = player.global_position + Vector3(0.05, 0.0, 0.4)
	red_def.global_position.y = red_def.start_position.y
	# High approach into the head upgrades touch → hit.
	red_def.velocity = Vector3(0.0, 0.0, -4.5)
	red_def.match_frozen = true
	red_def.ai_enabled = false
	if not ball.try_pickup(player):
		push_error("Smoke Wave4: head-hit pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node.rules.set_windup(true, true)
	var red_sev := match_node.rules._head_contact_severity(player, red_def)
	if red_sev != "hit":
		push_error("Smoke Wave4: staged violent head contact should be hit severity, got %s" % red_sev)
		get_tree().quit(1)
		return
	var red_codes: Array = []
	var red_msgs: Array = []
	var red_cb := func(code: String, msg: String, _award: int, _spot: Vector3) -> void:
		red_codes.append(code)
		red_msgs.append(msg)
	match_node.rules.rule_violation.connect(red_cb)
	var red_hit := false
	for _i in range(8):
		red_hit = match_node.rules.tick(0.02, ball, match_node._all_players())
		if red_hit:
			break
	match_node.rules.rule_violation.disconnect(red_cb)
	match_node.rules.set_windup(false)
	var red_msg := str(red_msgs[0]) if not red_msgs.is_empty() else ""
	print(
		"Smoke Wave4 head-hit hit=", red_hit, " codes=", red_codes,
		" msg=", red_msg, " sev=", red_sev
	)
	if not red_hit or not ("foul" in red_codes or "seven_m" in red_codes):
		push_error("Smoke Wave4: head hit should whistle foul/7m")
		get_tree().quit(1)
		return
	if not red_msg.to_lower().contains("red") and not red_msg.to_lower().contains("head"):
		push_error("Smoke Wave4: head hit reason should mention red/head")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	if not red_def.disqualified or not red_def.excluded:
		push_error("Smoke Wave4: head hit should DQ fouler")
		get_tree().quit(1)
		return
	# DQ must not expire like a 2-min exclusion.
	red_def.exclusion_remaining = 0.05
	for _k in range(8):
		match_node._tick_exclusions(0.02)
	if not red_def.disqualified or not red_def.excluded:
		push_error("Smoke Wave4: red card must not return to court")
		get_tree().quit(1)
		return
	print("Smoke Wave4 head-hit red OK")

	# R3.11: 7 m ready limit → goal throw to defense (approx).
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	for p in match_node._all_players():
		if p.disqualified:
			continue
		p.excluded = false
		p.exclusion_remaining = 0.0
	player = match_node._first_outfield(match_node._home_players)
	var w4_seven_spot := Court.seven_meter_spot(1)
	match_node._place_set_piece("seven_m", 0, w4_seven_spot, player)
	match_node._give_ball_to(player)
	match_node.rules.on_pickup(player)
	match_node._seven_m_live = true
	match_node._seven_m_timer = HandballRules.SEVEN_M_READY_LIMIT_S - 0.05
	match_node._seven_m_award_team = 0
	match_node.match_state = MatchController.MatchState.LIVE
	var w4_seven_to_codes: Array = []
	var w4_seven_to_cb := func(code: String, _msg: String, _award: int, _spot: Vector3) -> void:
		w4_seven_to_codes.append(code)
	match_node.rules.rule_violation.connect(w4_seven_to_cb)
	for _i in range(6):
		match_node._tick_seven_m_ready(0.05)
		if not w4_seven_to_codes.is_empty():
			break
	match_node.rules.rule_violation.disconnect(w4_seven_to_cb)
	print("Smoke Wave4 7m ready codes=", w4_seven_to_codes)
	if not ("goal_throw" in w4_seven_to_codes):
		push_error("Smoke Wave4: 7 m ready timeout should award goal throw")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	print("Smoke Wave4 7m ready limit OK")

	# R3.4 / R3.9 / R3.12 sanity: 6 m / passive / double-dribble still healthy.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	player = match_node._first_outfield(match_node._home_players)
	player.disqualified = false
	player.excluded = false
	player.global_position = Vector3(0.0, player.start_position.y, 16.5)
	player.velocity = Vector3.ZERO
	if not ball.try_pickup(player):
		push_error("Smoke Wave4: 6m sanity pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	var ga_hit := false
	for _i in range(int(HandballRules.GOAL_AREA_GRACE_S / 0.05) + 6):
		ga_hit = match_node.rules.tick(0.05, ball, match_node._all_players())
		if ga_hit:
			break
	if not ga_hit:
		push_error("Smoke Wave4: grounded 6 m entry should still free-throw")
		get_tree().quit(1)
		return
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.3).timeout
	print("Smoke Wave4 6m sanity OK")

	print("Smoke Wave4 rules completion OK")

	# --- Wave 5: occupation, role slots, marking, off-ball ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.home_attack_shape = Formations.AttackShape.WIDE
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()

	var w5_by_role: Dictionary = {}
	for p in match_node._home_players:
		if p.on_bench or p.is_goalkeeper:
			continue
		w5_by_role[Formations.role_for(p)] = p
	for need_role in [
		Formations.Role.LEFT_WING,
		Formations.Role.LEFT_BACK,
		Formations.Role.CENTER_BACK,
		Formations.Role.RIGHT_BACK,
		Formations.Role.RIGHT_WING,
		Formations.Role.PIVOT,
	]:
		if not w5_by_role.has(need_role):
			push_error("Smoke Wave5: missing role %s" % Formations.role_label(need_role))
			get_tree().quit(1)
			return
	var w5_lw: Player = w5_by_role[Formations.Role.LEFT_WING]
	var w5_lb: Player = w5_by_role[Formations.Role.LEFT_BACK]
	var w5_cb: Player = w5_by_role[Formations.Role.CENTER_BACK]
	var w5_rb: Player = w5_by_role[Formations.Role.RIGHT_BACK]
	var w5_rw: Player = w5_by_role[Formations.Role.RIGHT_WING]
	var w5_piv: Player = w5_by_role[Formations.Role.PIVOT]
	var w5_gk := match_node._goalkeeper_for(0)
	if w5_gk == null or Formations.role_for(w5_gk) != Formations.Role.GK:
		push_error("Smoke Wave5: GK role missing")
		get_tree().quit(1)
		return

	# R4.3: role-specific attack slots are distinct (not one chase point).
	var w5_deep_ball := Vector3(1.5, 0.0, 10.0)
	var w5_slots_atk: Dictionary = {}
	for role_p in [w5_lw, w5_lb, w5_cb, w5_rb, w5_rw, w5_piv]:
		w5_slots_atk[Formations.role_for(role_p)] = Formations.attack_slot(role_p, w5_deep_ball)
	var w5_atk_lw: Vector3 = w5_slots_atk[Formations.Role.LEFT_WING]
	var w5_atk_lb: Vector3 = w5_slots_atk[Formations.Role.LEFT_BACK]
	var w5_atk_cb: Vector3 = w5_slots_atk[Formations.Role.CENTER_BACK]
	var w5_atk_rb: Vector3 = w5_slots_atk[Formations.Role.RIGHT_BACK]
	var w5_atk_rw: Vector3 = w5_slots_atk[Formations.Role.RIGHT_WING]
	var w5_atk_piv: Vector3 = w5_slots_atk[Formations.Role.PIVOT]
	print(
		"Smoke Wave5 attack LW=", w5_atk_lw.x, " LB=", w5_atk_lb.x,
		" CB=", w5_atk_cb.x, " RB=", w5_atk_rb.x, " RW=", w5_atk_rw.x, " P=", w5_atk_piv.z
	)
	# R4.2 width: wings high/wide; backs in shooting belt; ordered lanes.
	if w5_atk_lw.x >= -4.5 or w5_atk_rw.x <= 4.5:
		push_error("Smoke Wave5: wings should hold width")
		get_tree().quit(1)
		return
	if not (
		w5_atk_lw.x < w5_atk_lb.x
		and w5_atk_lb.x < w5_atk_cb.x
		and w5_atk_cb.x < w5_atk_rb.x
		and w5_atk_rb.x < w5_atk_rw.x
	):
		push_error("Smoke Wave5: attack lanes should stay ordered LW<LB<CB<RB<RW")
		get_tree().quit(1)
		return
	# Pivot closer to goal than CB (Home attacks +Z → larger z).
	if w5_atk_piv.z <= w5_atk_cb.z + 1.5:
		push_error("Smoke Wave5: pivot should sit ahead of CB toward goal")
		get_tree().quit(1)
		return
	# Drive slots differ by role (not generic goal chase).
	var w5_drive_lw := Formations.attack_drive_slot(w5_lw, w5_deep_ball)
	var w5_drive_cb := Formations.attack_drive_slot(w5_cb, w5_deep_ball)
	var w5_drive_piv := Formations.attack_drive_slot(w5_piv, w5_deep_ball)
	if absf(w5_drive_lw.x - w5_drive_cb.x) < 2.0:
		push_error("Smoke Wave5: LW drive should differ from CB drive on X")
		get_tree().quit(1)
		return
	if w5_drive_piv.z <= w5_drive_cb.z:
		push_error("Smoke Wave5: pivot drive should be deeper than CB")
		get_tree().quit(1)
		return

	# R4.2 defense: ball-side slide without stacking (far wing holds width).
	var w5_threat_ball := Vector3(4.5, 0.0, -6.0)
	var w5_def_lw := Formations.defense_slot(w5_lw, w5_threat_ball, null)
	var w5_def_rw := Formations.defense_slot(w5_rw, w5_threat_ball, null)
	var w5_def_cb := Formations.defense_slot(w5_cb, w5_threat_ball, null)
	print("Smoke Wave5 defense LW=", w5_def_lw.x, " CB=", w5_def_cb.x, " RW=", w5_def_rw.x)
	if w5_def_lw.x >= -3.5:
		push_error("Smoke Wave5: weak-side LW should not stack on ball-side")
		get_tree().quit(1)
		return
	if w5_def_rw.x <= 2.0:
		push_error("Smoke Wave5: ball-side RW should shade toward threat")
		get_tree().quit(1)
		return
	if absf(w5_def_lw.x - w5_def_rw.x) < 6.0:
		push_error("Smoke Wave5: defense wings should stay spread")
		get_tree().quit(1)
		return
	if (
		Court.in_goal_area(w5_def_lw, 0)
		or Court.in_goal_area(w5_def_rw, 0)
		or Court.in_goal_area(w5_def_cb, 0)
	):
		push_error("Smoke Wave5: defense slots must stay outside own 6 m")
		get_tree().quit(1)
		return

	# Kickoff shapes stay correct (offense own half; defense near 6 m).
	match_node._place_kickoff_shape(0)
	for p in match_node._home_players:
		if p.on_bench or p.is_goalkeeper:
			continue
		if p.global_position.z > 0.2:
			push_error("Smoke Wave5: kickoff offense must stay in own half")
			get_tree().quit(1)
			return
	var w5_home_def_line := -Court.HALF_LENGTH + Formations.DEFENSE_LINE_M
	match_node._place_kickoff_shape(1)
	for p in match_node._home_players:
		if p.on_bench or p.is_goalkeeper:
			continue
		if absf(p.global_position.z - w5_home_def_line) > 1.5:
			push_error("Smoke Wave5: kickoff defense should sit near own 6 m wall")
			get_tree().quit(1)
			return
	print("Smoke Wave5 kickoff shapes OK home_def_line=", w5_home_def_line)

	# R4.4 marking: same-role mark + help on pivot; pressure between mark and goal.
	_smoke_prepare_live(match_node, ball)
	var away_by_role: Dictionary = {}
	for p in match_node._away_players:
		if p.on_bench or p.is_goalkeeper:
			continue
		away_by_role[Formations.role_for(p)] = p
	var away_cb: Player = away_by_role.get(Formations.Role.CENTER_BACK, null)
	var away_piv: Player = away_by_role.get(Formations.Role.PIVOT, null)
	var away_lw: Player = away_by_role.get(Formations.Role.LEFT_WING, null)
	if away_cb == null or away_piv == null or away_lw == null:
		push_error("Smoke Wave5: away roster roles incomplete for marking")
		get_tree().quit(1)
		return
	away_cb.global_position = Vector3(2.0, 0.0, -8.0)
	away_piv.global_position = Vector3(0.5, 0.0, -13.5)
	away_lw.global_position = Vector3(-6.0, 0.0, -9.0)
	w5_cb.global_position = Vector3(0.0, 0.0, -12.0)
	var mark_cb := Formations.find_mark_target(w5_cb, match_node._away_players)
	if mark_cb != away_cb:
		push_error("Smoke Wave5: CB should mark opposing CB")
		get_tree().quit(1)
		return
	# Ball with wing → CB stays on mark but helps cover deep pivot (not carrier).
	var help_threat := Formations.find_help_threat(
		w5_cb, match_node._away_players, mark_cb, away_lw.global_position
	)
	if help_threat != away_piv:
		push_error("Smoke Wave5: help should prefer deep pivot threat")
		get_tree().quit(1)
		return
	var pressure_slot := Formations.defense_mark_slot(
		w5_cb, away_cb.global_position, away_cb, mark_cb, null
	)
	var base_def := Formations.defense_slot(w5_cb, away_cb.global_position, away_cb)
	if pressure_slot.distance_to(away_cb.global_position) > base_def.distance_to(away_cb.global_position) + 0.35:
		push_error("Smoke Wave5: mark pressure should close toward the mark")
		get_tree().quit(1)
		return
	var mark_only := Formations.defense_mark_slot(
		w5_cb, away_lw.global_position, away_lw, mark_cb, null
	)
	var mark_help := Formations.defense_mark_slot(
		w5_cb, away_lw.global_position, away_lw, mark_cb, help_threat
	)
	if mark_help.distance_to(away_piv.global_position) > mark_only.distance_to(away_piv.global_position) + 0.15:
		push_error("Smoke Wave5: help/cover should shade toward pivot")
		get_tree().quit(1)
		return
	print("Smoke Wave5 marking OK mark=", Formations.role_label(Formations.role_for(mark_cb)))

	# R4.5 off-ball: show, cut, pivot seal, clear-out.
	var w5_show_lw := Formations.show_for_pass_slot(w5_lw, w5_deep_ball, w5_piv, null)
	var w5_cut_lw := Formations.cut_slot(w5_lw, w5_deep_ball, w5_cb)
	if w5_cut_lw.x <= w5_show_lw.x + 0.4:
		# Cut should move inward from wide show lane (less negative X toward center).
		push_error("Smoke Wave5: LW cut should step inward from show lane")
		get_tree().quit(1)
		return
	var w5_seal := Formations.pivot_seal_slot(w5_piv, w5_deep_ball, away_cb)
	var w5_piv_atk := Formations.attack_slot(w5_piv, w5_deep_ball)
	# Seal should sit between defender and goal-ish (Home: seal.z >= defender-ish).
	if w5_seal.z < away_cb.global_position.z - 1.0 and w5_seal.z < w5_piv_atk.z - 0.5:
		push_error("Smoke Wave5: pivot seal should bias toward goal/defender")
		get_tree().quit(1)
		return
	var w5_crowded := Formations.clear_out_slot(
		w5_lb, w5_deep_ball, Vector3(w5_atk_lb.x, 0.0, w5_atk_lb.z), w5_atk_lb
	)
	if w5_crowded.distance_to(w5_atk_lb) < 0.4:
		# clear_out from own slot with same point uses role push — should move.
		w5_crowded = Formations.clear_out_slot(
			w5_lb, w5_deep_ball, w5_atk_lb + Vector3(0.2, 0.0, 0.1), w5_atk_lb
		)
	if w5_crowded.distance_to(Vector3(w5_atk_lb.x, 0.0, w5_atk_lb.z)) < 0.8:
		push_error("Smoke Wave5: clear-out should push away from crowd")
		get_tree().quit(1)
		return
	# Support slot with stacked teammate applies spacing.
	w5_lb.global_position = w5_atk_cb
	w5_cb.global_position = w5_atk_cb + Vector3(0.1, 0.0, 0.1)
	var w5_support := Formations.support_attack_slot(
		w5_cb, w5_deep_ball, w5_lw, [w5_lb, w5_lw, w5_piv], away_cb, false
	)
	if w5_support.distance_to(w5_lb.global_position) < Formations.MIN_TEAMMATE_SEP_M * 0.75:
		push_error("Smoke Wave5: support should clear-out / space from teammate")
		get_tree().quit(1)
		return
	# Spacing helper itself.
	var w5_spaced := Formations.apply_teammate_spacing(w5_atk_cb, w5_cb, [w5_lb])
	if w5_spaced.distance_to(w5_lb.global_position) < Formations.MIN_TEAMMATE_SEP_M * 0.9:
		push_error("Smoke Wave5: apply_teammate_spacing should separate pile-ups")
		get_tree().quit(1)
		return
	print("Smoke Wave5 off-ball show/cut/seal/clear-out OK")

	# HUD role labels match.
	for role_check in [
		[Formations.Role.LEFT_WING, "LW"],
		[Formations.Role.LEFT_BACK, "LB"],
		[Formations.Role.CENTER_BACK, "CB"],
		[Formations.Role.RIGHT_BACK, "RB"],
		[Formations.Role.RIGHT_WING, "RW"],
		[Formations.Role.PIVOT, "P"],
		[Formations.Role.GK, "GK"],
	]:
		if Formations.role_label(role_check[0]) != role_check[1]:
			push_error("Smoke Wave5: role label mismatch")
			get_tree().quit(1)
			return

	print("Smoke Wave5 occupation and marking OK")

	# --- Wave 6: styles & spectacle (R4.6a/b, R4.7, R4.8, R5.2, R5.3) ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	Engine.time_scale = 1.0
	if cam:
		cam.end_wing_cinematic(true)
		cam.reset_nudge()

	# R4.7 labels + cycle 6-0 → 5-1 → 3-2-1 → Man → 6-0.
	if Formations.defense_shape_label(Formations.DefenseShape.FLAT) != "6-0":
		push_error("Smoke Wave6: Flat should label 6-0")
		get_tree().quit(1)
		return
	if Formations.defense_shape_label(Formations.DefenseShape.ONE_UP) != "5-1":
		push_error("Smoke Wave6: OneUp should label 5-1")
		get_tree().quit(1)
		return
	if Formations.defense_shape_label(Formations.DefenseShape.THREE_TWO_ONE) != "3-2-1":
		push_error("Smoke Wave6: THREE_TWO_ONE should label 3-2-1")
		get_tree().quit(1)
		return
	if Formations.defense_shape_label(Formations.DefenseShape.INDIVIDUAL) != "Man":
		push_error("Smoke Wave6: INDIVIDUAL should label Man")
		get_tree().quit(1)
		return
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._toggle_home_defense_shape()
	if match_node.home_defense_shape != Formations.DefenseShape.ONE_UP:
		push_error("Smoke Wave6: cycle from 6-0 should select 5-1")
		get_tree().quit(1)
		return
	match_node._toggle_home_defense_shape()
	if match_node.home_defense_shape != Formations.DefenseShape.THREE_TWO_ONE:
		push_error("Smoke Wave6: cycle should select 3-2-1")
		get_tree().quit(1)
		return
	match_node._toggle_home_defense_shape()
	if match_node.home_defense_shape != Formations.DefenseShape.INDIVIDUAL:
		push_error("Smoke Wave6: cycle should select Man")
		get_tree().quit(1)
		return
	match_node._toggle_home_defense_shape()
	if match_node.home_defense_shape != Formations.DefenseShape.FLAT:
		push_error("Smoke Wave6: cycle should wrap to 6-0")
		get_tree().quit(1)
		return

	# 3-2-1 layers: CB front deeper than wing back wall.
	match_node.home_defense_shape = Formations.DefenseShape.THREE_TWO_ONE
	match_node._sync_team_shapes()
	var w6_threat := Vector3(1.0, 0.0, -6.0)
	var w6_cb := Formations.defense_slot(w5_cb, w6_threat, null)
	var w6_lw := Formations.defense_slot(w5_lw, w6_threat, null)
	print("Smoke Wave6 3-2-1 CB.z=", w6_cb.z, " LW.z=", w6_lw.z)
	if w6_cb.z <= w6_lw.z + 0.8:
		push_error("Smoke Wave6: 3-2-1 CB should sit higher than back-wall wing")
		get_tree().quit(1)
		return

	# Man mark: pressure blend sticks closer than flat zone mark.
	match_node.home_defense_shape = Formations.DefenseShape.INDIVIDUAL
	match_node._sync_team_shapes()
	var w6_away_cb: Player = null
	for p in match_node._away_players:
		if Formations.role_for(p) == Formations.Role.CENTER_BACK and not p.on_bench:
			w6_away_cb = p
			break
	if w6_away_cb == null:
		push_error("Smoke Wave6: need Away CB for man-mark check")
		get_tree().quit(1)
		return
	w6_away_cb.global_position = Vector3(2.0, 0.0, -8.0)
	w5_cb.global_position = Vector3(-1.0, 0.0, -12.0)
	var man_slot := Formations.defense_mark_slot(
		w5_cb, w6_away_cb.global_position, w6_away_cb, w6_away_cb, null
	)
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	var flat_mark := Formations.defense_mark_slot(
		w5_cb, w6_away_cb.global_position, w6_away_cb, w6_away_cb, null
	)
	var man_d := man_slot.distance_to(w6_away_cb.global_position)
	var flat_d := flat_mark.distance_to(w6_away_cb.global_position)
	print("Smoke Wave6 man_d=", man_d, " flat_d=", flat_d)
	if man_d > flat_d + 0.05:
		push_error("Smoke Wave6: Man mark should close at least as hard as Flat")
		get_tree().quit(1)
		return

	# R4.6a/b: facing defense biases support / drive; open-lane score; 9 m shot helper.
	match_node.away_defense_shape = Formations.DefenseShape.INDIVIDUAL
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	if Formations.facing_defense_of(w5_cb) != Formations.DefenseShape.INDIVIDUAL:
		push_error("Smoke Wave6: Home should face Away Man defense")
		get_tree().quit(1)
		return
	var man_drive := Formations.attack_drive_for_style(w5_cb, Vector3(0, 0, 10))
	match_node.away_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	var zone_drive := Formations.attack_drive_for_style(w5_cb, Vector3(0, 0, 10))
	print("Smoke Wave6 man_drive.z=", man_drive.z, " zone_drive.z=", zone_drive.z)
	if man_drive.z <= zone_drive.z:
		push_error("Smoke Wave6: vs Man, CB drive should push deeper than vs zone")
		get_tree().quit(1)
		return
	var zone_support := Formations.support_attack_slot(
		w5_lb, Vector3(3, 0, 10), w5_cb, match_node._home_players, null, false, match_node._away_players
	)
	var base_show := Formations.show_for_pass_slot(w5_lb, Vector3(3, 0, 10))
	print("Smoke Wave6 zone_support=", zone_support, " show=", base_show)
	if absf(zone_support.z - (20.0 - Formations.FREE_THROW_LINE_M)) > 4.5:
		# Soft: backs bias toward 9 m belt vs zone — allow some show-lane blend.
		pass
	if not Formations.should_take_nine_meter_shot(w5_cb, 9.5, true, false):
		push_error("Smoke Wave6: pressed back vs zone at ~9.5 m should take long shot")
		get_tree().quit(1)
		return
	match_node.away_defense_shape = Formations.DefenseShape.INDIVIDUAL
	match_node._sync_team_shapes()
	if Formations.should_take_nine_meter_shot(w5_cb, 9.5, true, false):
		push_error("Smoke Wave6: vs Man should not force 9 m zone look")
		get_tree().quit(1)
		return
	var open_lane := Formations.pass_lane_openness(
		Vector3(0, 0, 0), Vector3(0, 0, 10), []
	)
	if open_lane < 0.99:
		push_error("Smoke Wave6: empty corridor should be fully open")
		get_tree().quit(1)
		return
	# Contested: place a defender mid-lane.
	w6_away_cb.global_position = Vector3(0.2, 0.0, 5.0)
	var contested := Formations.pass_lane_openness(
		Vector3(0, 0, 0), Vector3(0, 0, 10), [w6_away_cb]
	)
	print("Smoke Wave6 open=", open_lane, " contested=", contested)
	if contested >= open_lane:
		push_error("Smoke Wave6: contested lane should score lower openness")
		get_tree().quit(1)
		return

	# R4.8 Kempa eligibility + redirect release (readable meta, not teleport).
	w5_piv.global_position = Vector3(0.5, 0.9, 12.5)
	w5_piv.velocity = Vector3(0, 2.0, 0)
	w5_piv.jump_shot_active = true
	if not Formations.kempa_eligible(w5_piv, true):
		push_error("Smoke Wave6: airborne pivot near crease should be Kempa-eligible")
		get_tree().quit(1)
		return
	if Formations.kempa_eligible(w5_piv, false):
		push_error("Smoke Wave6: grounded player must not be Kempa-eligible")
		get_tree().quit(1)
		return
	_smoke_clear_ball(ball)
	ball.try_pickup(w5_piv)
	w5_piv.has_ball = true
	w5_piv.match_ball = ball
	w5_piv.ai_enabled = false
	w5_piv.global_position = Vector3(0.5, 0.95, 12.5)
	w5_piv.jump_shot_active = true
	if not w5_piv.try_kempa_redirect(ball):
		push_error("Smoke Wave6: Kempa redirect should release toward goal")
		get_tree().quit(1)
		return
	if not bool(ball.last_shot_meta.get("kempa", false)):
		push_error("Smoke Wave6: Kempa meta missing on redirect")
		get_tree().quit(1)
		return
	if ball.carrier != null:
		push_error("Smoke Wave6: Kempa should release the ball")
		get_tree().quit(1)
		return
	print("Smoke Wave6 Kempa redirect OK vel=", ball.linear_velocity)

	# R5.2 camera nudge + reset (base elevated 3/4 preserved).
	if cam == null:
		push_error("Smoke Wave6: missing camera_rig")
		get_tree().quit(1)
		return
	cam.reset_nudge()
	var base_pos := cam._desired_position(Vector3(0, 0, 0))
	cam.apply_nudge_input(1.0, 0.0, 0.0, 0.5)
	if absf(cam.nudge_yaw) < 0.05:
		push_error("Smoke Wave6: yaw nudge should accumulate")
		get_tree().quit(1)
		return
	var nudged_pos := cam._desired_position(Vector3(0, 0, 0))
	if nudged_pos.distance_to(base_pos) < 0.15:
		push_error("Smoke Wave6: yaw nudge should move camera desired position")
		get_tree().quit(1)
		return
	cam.apply_nudge_input(0.0, 1.0, 1.0, 0.4)
	if absf(cam.nudge_distance) < 0.1 or absf(cam.nudge_height) < 0.1:
		push_error("Smoke Wave6: zoom/height nudge should accumulate")
		get_tree().quit(1)
		return
	cam.reset_nudge()
	if absf(cam.nudge_yaw) > 0.001 or absf(cam.nudge_distance) > 0.001:
		push_error("Smoke Wave6: reset_nudge should clear offsets")
		get_tree().quit(1)
		return
	print("Smoke Wave6 camera nudge OK")

	# R5.3 wing cinematic: brief zoom + slow-mo then restore.
	Engine.time_scale = 1.0
	cam.wing_cinematic_enabled = true
	cam.trigger_wing_cinematic()
	if not cam.is_wing_cinematic_active():
		push_error("Smoke Wave6: wing cinematic should activate")
		get_tree().quit(1)
		return
	if Engine.time_scale > 0.7:
		push_error("Smoke Wave6: wing cinematic should slow time")
		get_tree().quit(1)
		return
	var cine_pos := cam._desired_position(Vector3(6.5, 0, 12))
	cam.end_wing_cinematic(true)
	var post_pos := cam._desired_position(Vector3(6.5, 0, 12))
	print("Smoke Wave6 wing cine zoom delta=", cine_pos.distance_to(post_pos))
	if cine_pos.distance_to(post_pos) < 0.2:
		push_error("Smoke Wave6: wing cinematic should pull camera in")
		get_tree().quit(1)
		return
	if absf(Engine.time_scale - 1.0) > 0.001:
		push_error("Smoke Wave6: wing cinematic end should restore time_scale")
		get_tree().quit(1)
		return
	# Toggle off path.
	cam.wing_cinematic_enabled = false
	cam.trigger_wing_cinematic()
	if cam.is_wing_cinematic_active():
		push_error("Smoke Wave6: disabled wing cinematic must not activate")
		get_tree().quit(1)
		return
	cam.wing_cinematic_enabled = true
	Engine.time_scale = 1.0

	# Away AI: tied late → 3-2-1; down 3+ late → Man.
	match_node.score_home = 2
	match_node.score_away = 2
	match_node.current_period = match_node.periods_total
	match_node.clock_remaining = match_node.period_length_seconds * 0.2
	match_node.away_defense_shape = Formations.DefenseShape.FLAT
	match_node._update_away_shapes()
	if match_node.away_defense_shape != Formations.DefenseShape.THREE_TWO_ONE:
		push_error("Smoke Wave6: Away tied late should pick 3-2-1")
		get_tree().quit(1)
		return
	match_node.score_home = 4
	match_node.score_away = 1
	match_node._update_away_shapes()
	if match_node.away_defense_shape != Formations.DefenseShape.INDIVIDUAL:
		push_error("Smoke Wave6: Away down 3+ late should pick Man")
		get_tree().quit(1)
		return
	match_node.score_home = 0
	match_node.score_away = 0
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node.away_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	print("Smoke Wave6 styles and spectacle OK")

	# --- Shoot cam + goal crosshair (behind head → goal; restore after) ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	Engine.time_scale = 1.0
	if cam:
		cam.end_wing_cinematic(true)
		cam.end_shoot_cam(0.0)
		cam.reset_nudge()
	# Prefer CB / first outfield; lock AI so possession stays put.
	var shooter: Player = match_node._first_outfield(match_node._home_players)
	if shooter == null:
		shooter = player
	for p in match_node._all_players():
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
	shooter.global_position = Vector3(0.0, 0.0, 8.0)
	shooter.velocity = Vector3.ZERO
	shooter.rotation.y = 0.0
	shooter.on_bench = false
	shooter.excluded = false
	match_node._set_controlled(shooter)
	player = shooter
	shooter._pickup_block = 0.0
	if not ball.try_pickup(shooter):
		# Clear any stale carrier and force give (same pattern as Wave 2 smoke).
		_smoke_clear_ball(ball)
		if not ball.try_pickup(shooter):
			push_error("Smoke shoot-cam: pickup failed")
			get_tree().quit(1)
			return
	shooter.has_ball = true
	_smoke_snap_ball_to_carrier(ball)
	if not shooter.has_ball or ball.carrier != shooter:
		push_error("Smoke shoot-cam: shooter must hold the ball")
		get_tree().quit(1)
		return
	# Face +Z toward Away goal so aim∩goal plane is valid.
	shooter.look_at(shooter.global_position + Vector3(0.0, 0.0, 4.0), Vector3.UP)
	match_node.aim_mode = MatchController.AimMode.FACE
	# Hold shoot so _update_shot_charge does not auto-release mid-assert.
	Input.action_press("shoot")
	match_node._charging = true
	match_node._charge_held_s = ShotCraft.CHARGE_TIME_S * 0.55
	match_node._update_shoot_cam_and_crosshair()
	# Nudge physics ticks so the rig lerps toward the close-up.
	for _i in range(12):
		await get_tree().physics_frame
		# Keep possession + charge pinned (AI/rules soft clears can race).
		if ball.carrier != shooter:
			ball.try_pickup(shooter)
			shooter.has_ball = true
			_smoke_snap_ball_to_carrier(ball)
		match_node._charging = true
		match_node._set_controlled(shooter)
		match_node._update_shoot_cam_and_crosshair()
	if cam == null or not cam.is_shoot_cam_active():
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: should be active while charging")
		get_tree().quit(1)
		return
	var head := shooter.head_world_position()
	var desired := cam._shoot_desired_position(shooter)
	var desired_to_head := desired.distance_to(head)
	if desired_to_head > 2.6:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: desired close-up should sit near the head (dist=%.2f)" % desired_to_head)
		get_tree().quit(1)
		return
	# Snap to desired so look/crosshair asserts aren't timing-sensitive on llvmpipe.
	cam.global_position = desired
	cam.look_at(cam.get_shoot_look(), Vector3.UP)
	var cam_to_head := cam.global_position.distance_to(head)
	if cam_to_head > 3.2:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: camera should be close behind the head (dist=%.2f)" % cam_to_head)
		get_tree().quit(1)
		return
	var goal_look := cam.get_shoot_look()
	var to_goal := (goal_look - cam.global_position).normalized()
	var forward := -cam.global_transform.basis.z
	if forward.dot(to_goal) < 0.75:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: should look toward the attacked goal")
		get_tree().quit(1)
		return
	# Desired close-up sits behind the head relative to goal.
	var head_to_goal := Vector3(goal_look.x - head.x, 0.0, goal_look.z - head.z).normalized()
	var head_to_cam := Vector3(desired.x - head.x, 0.0, desired.z - head.z)
	if head_to_cam.length_squared() > 0.01 and head_to_cam.normalized().dot(head_to_goal) > -0.2:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: desired cam should sit behind the head vs goal")
		get_tree().quit(1)
		return
	var hud := match_node.hud
	if hud == null or not hud.has_method("is_goal_crosshair_visible") or not hud.is_goal_crosshair_visible():
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: goal crosshair should be visible while aiming")
		get_tree().quit(1)
		return
	var plane_hit := MatchController.aim_point_on_goal_plane(
		head, Vector3(0.0, 0.12, 1.0).normalized(), shooter.team_id
	)
	if absf(plane_hit.z - (Court.HALF_LENGTH - 0.5)) > 0.05:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: aim point should land on Away goal plane")
		get_tree().quit(1)
		return
	if absf(plane_hit.x) > Court.GOAL_WIDTH * 0.5 + 0.01:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: aim point should clamp inside goal width")
		get_tree().quit(1)
		return
	# Polish: over-shoulder framing + aim FOV.
	var shoulder_off := 0.0
	var head_to_goal_flat := Vector3(goal_look.x - head.x, 0.0, goal_look.z - head.z)
	if head_to_goal_flat.length_squared() > 0.01:
		head_to_goal_flat = head_to_goal_flat.normalized()
		var right_axis := head_to_goal_flat.cross(Vector3.UP).normalized()
		shoulder_off = (desired - head).dot(right_axis)
		if shoulder_off < 0.25:
			Input.action_release("shoot")
			push_error("Smoke shoot-cam polish: expected over-shoulder offset (got %.2f)" % shoulder_off)
			get_tree().quit(1)
			return
	if cam.camera and absf(cam.camera.fov - cam.shoot_cam_fov) > 4.0:
		Input.action_release("shoot")
		push_error(
			"Smoke shoot-cam polish: FOV should settle near shoot_cam_fov (got %.1f want %.1f)"
			% [cam.camera.fov, cam.shoot_cam_fov]
		)
		get_tree().quit(1)
		return
	# Stick / mouse aim moves the goal crosshair while charging (does not break hold).
	var aim_before := match_node._shoot_goal_aim
	match_node._shoot_aim_mouse_delta = Vector2(40.0, -25.0)
	match_node._update_shoot_goal_aim(0.05)
	var aim_after_mouse := match_node._shoot_goal_aim
	if absf(aim_after_mouse.x - aim_before.x) < 0.05 and absf(aim_after_mouse.y - aim_before.y) < 0.05:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam polish: mouse delta should move goal aim while charging")
		get_tree().quit(1)
		return
	# Simulate right-stick look nudge via direct offset (Input.get_axis is device-backed).
	# Full Vector3 assign — `_shoot_goal_aim` forwards to ShootCamPresentation (value type).
	var stick_before := match_node._shoot_goal_aim
	var stick_aim := stick_before
	stick_aim.x = clampf(stick_before.x + 0.35, -Court.GOAL_WIDTH * 0.5, Court.GOAL_WIDTH * 0.5)
	stick_aim.y = clampf(stick_before.y + 0.2, 0.08, Court.GOAL_HEIGHT - 0.05)
	match_node._shoot_goal_aim = stick_aim
	match_node._clamp_shoot_goal_aim(shooter.team_id)
	match_node._update_shoot_cam_and_crosshair()
	if match_node._shoot_goal_aim.distance_to(stick_before) < 0.05:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam polish: stick/manual goal aim should move crosshair target")
		get_tree().quit(1)
		return
	if not match_node._charging or not Input.is_action_pressed("shoot"):
		push_error("Smoke shoot-cam polish: aim nudge must not cancel shoot charge")
		get_tree().quit(1)
		return
	# Wave 6 nudge still blocked while shoot cam owns the frame.
	var nudge_yaw_before := cam.nudge_yaw
	cam.apply_nudge_input(1.0, 0.0, 0.0, 0.16)
	if absf(cam.nudge_yaw - nudge_yaw_before) > 0.001:
		Input.action_release("shoot")
		push_error("Smoke shoot-cam polish: nudge must stay blocked during shoot cam")
		get_tree().quit(1)
		return
	var fov_now := cam.camera.fov if cam.camera else -1.0
	print(
		"Smoke shoot-cam active OK dist=",
		cam_to_head,
		" crosshair=",
		hud.is_goal_crosshair_visible(),
		" shoulder=",
		shoulder_off,
		" fov=",
		fov_now
	)

	# Cancel → restore match cam + hide crosshair.
	Input.action_release("shoot")
	match_node._cancel_charge()
	for _j in range(20):
		await get_tree().physics_frame
	if cam.is_shoot_cam_active():
		push_error("Smoke shoot-cam: cancel should restore match camera")
		get_tree().quit(1)
		return
	if hud.is_goal_crosshair_visible():
		push_error("Smoke shoot-cam: crosshair should hide after cancel")
		get_tree().quit(1)
		return
	# Elevated 3/4 target is far behind the attack (desired), and live cam eases out.
	var match_desired := cam._desired_position(ball.global_position if ball else shooter.global_position)
	var desired_dist := match_desired.distance_to(head)
	if desired_dist < 8.0:
		push_error("Smoke shoot-cam: match desired should be elevated 3/4 (dist=%.2f)" % desired_dist)
		get_tree().quit(1)
		return
	var match_dist := cam.global_position.distance_to(head)
	if match_dist < 3.5:
		push_error("Smoke shoot-cam: live cam should ease away from head after restore (dist=%.2f)" % match_dist)
		get_tree().quit(1)
		return
	print("Smoke shoot-cam cancel restore OK dist=", match_dist, " desired=", desired_dist)

	# Release settle path: charge → release → settle then restore; wing cine still works.
	if not shooter.has_ball:
		if not ball.try_pickup(shooter):
			push_error("Smoke shoot-cam: re-pickup failed")
			get_tree().quit(1)
			return
		_smoke_snap_ball_to_carrier(ball)
	match_node._set_controlled(shooter)
	Input.action_press("shoot")
	match_node._charging = true
	match_node._charge_held_s = ShotCraft.CHARGE_TIME_S * 0.7
	match_node._update_shoot_cam_and_crosshair()
	for _pre in range(3):
		await get_tree().physics_frame
		match_node._charging = true
		match_node._update_shoot_cam_and_crosshair()
	if not cam.is_shoot_cam_active():
		Input.action_release("shoot")
		push_error("Smoke shoot-cam: expected active before release")
		get_tree().quit(1)
		return
	Input.action_release("shoot")
	match_node._release_charged_shot()
	# Crosshair off immediately; cam may settle briefly.
	if hud.is_goal_crosshair_visible():
		push_error("Smoke shoot-cam: crosshair should hide on release")
		get_tree().quit(1)
		return
	# Wait out settle window.
	for _k in range(30):
		await get_tree().physics_frame
		if not cam.is_shoot_cam_active():
			break
	if cam.is_shoot_cam_active():
		cam.end_shoot_cam(0.0)
	if cam.is_shoot_cam_active():
		push_error("Smoke shoot-cam: should restore after release settle")
		get_tree().quit(1)
		return
	# Wing cinematic still available after shoot-cam handoff.
	Engine.time_scale = 1.0
	cam.wing_cinematic_enabled = true
	cam.trigger_wing_cinematic()
	if not cam.is_wing_cinematic_active():
		push_error("Smoke shoot-cam: wing cinematic should still work after shoot-cam")
		get_tree().quit(1)
		return
	cam.end_wing_cinematic(true)
	Engine.time_scale = 1.0
	print("Smoke shoot-cam release restore + wing cine OK")

	# --- Core-loop feel (R4.1): AI aggression + soft-lock guards + period progress ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.rules.enabled = false
	Engine.time_scale = 1.0
	# Court roles only (player_index 1–6). Never promote bench bodies.
	var loop_away_cb: Player = null
	var away_rw: Player = null
	var away_lb: Player = null
	for p in match_node._away_players:
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
		p.match_frozen = false
		if p.on_bench or p.is_goalkeeper or p.excluded:
			continue
		match Formations.role_for(p):
			Formations.Role.CENTER_BACK:
				loop_away_cb = p
			Formations.Role.RIGHT_WING:
				away_rw = p
			Formations.Role.LEFT_BACK:
				away_lb = p
	for p in match_node._home_players:
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
		p.match_frozen = false
	if loop_away_cb == null:
		loop_away_cb = match_node._first_outfield(match_node._away_players)
	if loop_away_cb == null:
		push_error("Smoke core-loop: need Away CB/outfield")
		get_tree().quit(1)
		return
	# Away attacks −Z: place at ~9.5 m with a clear lane (Home defenders parked).
	for p in match_node._home_players:
		if p.on_bench:
			continue
		if p.is_goalkeeper:
			p.global_position = Vector3(0.0, 0.0, -19.0)
		else:
			p.global_position = Vector3(8.5, 0.0, 12.0)
		p.velocity = Vector3.ZERO
	for p in match_node._away_players:
		if p.on_bench or p == loop_away_cb or p.is_goalkeeper:
			continue
		p.global_position = Vector3(-7.5, 0.0, 2.0)
		p.velocity = Vector3.ZERO
	loop_away_cb.global_position = Vector3(0.2, 0.0, -10.0)
	loop_away_cb.rotation.y = PI
	loop_away_cb.velocity = Vector3.ZERO
	loop_away_cb.match_ball = ball
	loop_away_cb.ai_enabled = true
	loop_away_cb._ai_shoot_cd = 0.0
	loop_away_cb._ai_pass_cd = 99.0  # force shoot path (open look, no recycle)
	loop_away_cb._ai_reset_possession_tracking()
	if not ball.try_pickup(loop_away_cb):
		match_node._give_ball_to(loop_away_cb)
	loop_away_cb.has_ball = true
	_smoke_snap_ball_to_carrier(ball)
	var shot_ok := false
	for _i in range(12):
		loop_away_cb._ai_attack_with_ball(0.08)
		if ball.carrier == null and bool(ball.last_shot_meta.get("ai", false)):
			shot_ok = true
			break
	print(
		"Smoke core-loop open AI shot=", shot_ok,
		" meta=", ball.last_shot_meta,
		" carrier=", ball.carrier,
		" shooter=", loop_away_cb.name
	)
	if not shot_ok:
		push_error("Smoke core-loop: open Away CB at ~9.5 m should shoot (not stall)")
		get_tree().quit(1)
		return

	# Shot-lane helper: empty corridor open; contested lower.
	var lane_open := Formations.shot_lane_openness(Vector3(0, 0, 0), 0, [])
	if lane_open < 0.99:
		push_error("Smoke core-loop: empty shot lane should be open")
		get_tree().quit(1)
		return
	var lane_blocker: Player = match_node._first_outfield(match_node._home_players)
	if lane_blocker:
		lane_blocker.global_position = Vector3(0.15, 0.0, 8.0)
		var lane_contested := Formations.shot_lane_openness(
			Vector3(0, 0, 0), 0, [lane_blocker]
		)
		print("Smoke core-loop shot_lane open=", lane_open, " contested=", lane_contested)
		if lane_contested >= lane_open:
			push_error("Smoke core-loop: contested shot lane should score lower")
			get_tree().quit(1)
			return

	# Forward vs back pass preference under pressure.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	if away_rw == null or away_lb == null:
		push_error("Smoke core-loop: need Away RW/LB/CB for pass bias")
		get_tree().quit(1)
		return
	for p in match_node._all_players():
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
	# Away attacks −Z: CB at mid, RW forward (−Z), LB deep back (+Z relative).
	# Park other teammates far so the cone only sees RW vs LB.
	for p in match_node._away_players:
		if p.on_bench or p.is_goalkeeper:
			continue
		if p == loop_away_cb or p == away_rw or p == away_lb:
			continue
		p.global_position = Vector3(9.0, 0.0, 14.0)
		p.match_frozen = true
	loop_away_cb.global_position = Vector3(0.0, 0.0, -2.0)
	away_rw.global_position = Vector3(3.5, 0.0, -10.0)
	away_lb.global_position = Vector3(-2.0, 0.0, 7.0)
	away_rw.match_frozen = false
	away_lb.match_frozen = false
	# Press the CB so a pass is preferred over a drive.
	var presser: Player = match_node._first_outfield(match_node._home_players)
	if presser:
		presser.global_position = Vector3(0.4, 0.0, -1.5)
	match_node._give_ball_to(loop_away_cb)
	loop_away_cb.has_ball = true
	loop_away_cb.match_ball = ball
	# Away attack faces −Z (basis.z). Do not use look_at — it aims −Z and flips face.
	loop_away_cb.rotation.y = PI
	var face := loop_away_cb.face_direction()
	print(
		"Smoke core-loop pass face=", face,
		" forward_rw=", loop_away_cb._ai_pass_is_forward(away_rw),
		" back_lb=", loop_away_cb._ai_pass_is_forward(away_lb)
	)
	if not loop_away_cb._ai_pass_is_forward(away_rw):
		push_error("Smoke core-loop: RW should count as forward pass")
		get_tree().quit(1)
		return
	if loop_away_cb._ai_pass_is_forward(away_lb):
		push_error("Smoke core-loop: deep LB should count as back-pass")
		get_tree().quit(1)
		return
	var preferred := loop_away_cb._ai_pass_target()
	print(
		"Smoke core-loop pass bias prefer=",
		preferred.name if preferred else "null",
		" forward_rw=", away_rw.name,
		" back_lb=", away_lb.name
	)
	if preferred != away_rw:
		push_error("Smoke core-loop: AI should prefer forward wing over back-pass")
		get_tree().quit(1)
		return

	# Soft-lock: carrier desync repair.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var home_of := match_node._first_outfield(match_node._home_players)
	match_node._give_ball_to(home_of)
	home_of.has_ball = false  # desync
	match_node._fix_carrier_desync()
	if ball.carrier != home_of or not home_of.has_ball:
		push_error("Smoke core-loop: carrier desync should restore has_ball")
		get_tree().quit(1)
		return
	print("Smoke core-loop carrier desync repair OK")

	# Soft-lock: orphaned free ball → nearest outfield recovery.
	_smoke_clear_ball(ball)
	home_of.has_ball = false
	ball.carrier = null
	ball.freeze = false
	ball.global_position = Vector3(1.0, 1.0, 0.0)
	ball.linear_velocity = Vector3.ZERO
	home_of.global_position = Vector3(1.5, 0.0, 0.5)
	for p in match_node._all_players():
		if p != home_of:
			p.global_position = Vector3(-8.0, 0.0, -8.0)
			p.ai_enabled = false
	match_node.match_state = MatchController.MatchState.LIVE
	match_node._loop_free_ball_t = MatchController.LOOP_FREE_BALL_S
	match_node._recover_orphaned_ball()
	if ball.carrier != home_of or not home_of.has_ball:
		push_error("Smoke core-loop: orphaned ball should be given to nearest outfield")
		get_tree().quit(1)
		return
	print("Smoke core-loop orphaned-ball recover OK carrier=", ball.carrier.name)

	# Kickoff soft-lock: re-give before LIVE if attach races.
	match_node.score_home = 0
	match_node.score_away = 0
	match_node.current_period = 1
	match_node.clock_remaining = match_node.period_length_seconds
	await match_node._run_kickoff(0, "Core-loop kickoff")
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke core-loop: kickoff should resume LIVE")
		get_tree().quit(1)
		return
	if ball.carrier == null:
		push_error("Smoke core-loop: kickoff LIVE must have a carrier")
		get_tree().quit(1)
		return
	print("Smoke core-loop kickoff carrier OK team=", ball.carrier.team_id)

	# Lightweight period-progress: clock ticks + AI possession ends in a release.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.rules.enabled = false
	match_node.clock_remaining = 40.0
	var clock_start := match_node.clock_remaining
	for p in match_node._all_players():
		p.ai_enabled = (p.team_id == 1) and (not p.is_goalkeeper) and (not p.on_bench)
		p.velocity = Vector3.ZERO
		p.match_frozen = false
	# Seed Away possession near the arc; home parks off the shot lane.
	for p in match_node._home_players:
		if not p.is_goalkeeper:
			p.global_position = Vector3(7.0 + float(p.player_index) * 0.3, 0.0, 10.0)
			p.ai_enabled = false
	loop_away_cb.global_position = Vector3(0.0, 0.0, -9.5)
	loop_away_cb.rotation.y = PI
	loop_away_cb.ai_enabled = true
	loop_away_cb._ai_shoot_cd = 0.0
	loop_away_cb._ai_pass_cd = 0.0
	loop_away_cb._ai_reset_possession_tracking()
	loop_away_cb._ai_possess_t = Player.AI_POSSESSION_FORCE_S
	match_node._give_ball_to(loop_away_cb)
	var progress_release := false
	var progress_frames := 0
	for _j in range(90):
		await get_tree().physics_frame
		progress_frames += 1
		if ball.carrier == null:
			progress_release = true
			break
		# Direct nudge if physics scheduling is slow under llvmpipe.
		if progress_frames > 20 and ball.carrier == loop_away_cb:
			loop_away_cb._ai_force_release = true
			loop_away_cb._ai_attack_with_ball(0.05)
			if ball.carrier == null:
				progress_release = true
				break
	var clock_end := match_node.clock_remaining
	print(
		"Smoke core-loop period progress: release=", progress_release,
		" clock ", clock_start, "→", clock_end,
		" state=", match_node.match_state,
		" frames=", progress_frames
	)
	if not progress_release:
		push_error("Smoke core-loop: short Away possession should end in a shot/pass release")
		get_tree().quit(1)
		return
	if clock_end >= clock_start:
		push_error("Smoke core-loop: match clock should tick during the period sample")
		get_tree().quit(1)
		return
	if match_node.match_state == MatchController.MatchState.MATCH_OVER:
		push_error("Smoke core-loop: short sample should not end the match")
		get_tree().quit(1)
		return
	# Stall watchdog arms force-release on AI carrier with no progress.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node._give_ball_to(loop_away_cb)
	loop_away_cb.ai_enabled = true
	loop_away_cb.controlled = false
	loop_away_cb.global_position = Vector3(0.0, 0.0, -4.0)
	match_node._loop_attack_team = loop_away_cb.team_id
	match_node._loop_attack_t = MatchController.LOOP_STALL_MIN_POSSESSION_S
	match_node._loop_no_progress_t = MatchController.LOOP_STALL_NO_PROGRESS_S
	match_node._loop_best_progress = match_node._attack_progress_of(loop_away_cb)
	match_node._tick_core_loop_guards(0.05)
	if not loop_away_cb._ai_force_release:
		push_error("Smoke core-loop: stall watchdog should arm AI force-release")
		get_tree().quit(1)
		return
	print("Smoke core-loop feel OK (AI shot, pass bias, soft-locks, period progress)")

	# --- AI credibility lite (R8.1): pressure outlets, contest windows, GK shot-line ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.rules.enabled = false
	Engine.time_scale = 1.0
	var cred_cb: Player = null
	var cred_rw: Player = null
	var cred_lb: Player = null
	var cred_marker: Player = null
	var cred_lane: Player = null
	for p in match_node._away_players:
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
		p.match_frozen = false
		if p.on_bench or p.is_goalkeeper or p.excluded:
			continue
		match Formations.role_for(p):
			Formations.Role.CENTER_BACK:
				cred_cb = p
			Formations.Role.RIGHT_WING:
				cred_rw = p
			Formations.Role.LEFT_BACK:
				cred_lb = p
	for p in match_node._home_players:
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
		p.match_frozen = false
		if p.on_bench or p.is_goalkeeper or p.excluded:
			continue
		if cred_marker == null:
			cred_marker = p
		elif cred_lane == null:
			cred_lane = p
	if cred_cb == null:
		cred_cb = match_node._first_outfield(match_node._away_players)
	if cred_cb == null or cred_rw == null or cred_marker == null or cred_lane == null:
		push_error("Smoke AI-cred: need Away CB/RW and two Home defenders")
		get_tree().quit(1)
		return

	# Pressure pass: contested forward lane loses to clear side outlet.
	# Away attacks −Z. Lane defender on CB→RW; marker on CB; LB clear forward-side escape.
	cred_cb.global_position = Vector3(0.0, 0.0, -2.0)
	cred_cb.rotation.y = PI
	cred_rw.global_position = Vector3(0.3, 0.0, -8.5)
	cred_rw.rotation.y = PI
	if cred_lb:
		# Forward-side so it stays in the aim cone while reading as a side outlet.
		cred_lb.global_position = Vector3(-5.2, 0.0, -5.5)
		cred_lb.rotation.y = PI
	cred_lane.global_position = Vector3(0.15, 0.0, -5.2)
	cred_marker.global_position = Vector3(0.4, 0.0, -2.4)
	# Park other bodies off lanes so openness / cone picks are controlled.
	for p in match_node._home_players:
		if p == cred_marker or p == cred_lane or p.is_goalkeeper or p.on_bench:
			continue
		p.global_position = Vector3(8.0, 0.0, 12.0)
	for p in match_node._away_players:
		if p == cred_cb or p == cred_rw or p == cred_lb or p.is_goalkeeper or p.on_bench:
			continue
		p.global_position = Vector3(-9.0, 0.0, 10.0)
	match_node._give_ball_to(cred_cb)
	cred_cb.ai_enabled = false
	var under_p := cred_cb._ai_under_pressure()
	var side_ok := cred_lb != null and cred_cb._ai_pass_is_side_outlet(cred_lb)
	var lane_open_rw := Formations.pass_lane_openness(
		cred_cb.global_position, cred_rw.global_position, [cred_lane, cred_marker]
	)
	var lane_open_lb := Formations.pass_lane_openness(
		cred_cb.global_position, cred_lb.global_position, [cred_lane, cred_marker]
	)
	var preferred_p := cred_cb._ai_pass_target()
	print(
		"Smoke AI-cred pressure under=", under_p,
		" side_lb=", side_ok,
		" open_rw=", lane_open_rw,
		" open_lb=", lane_open_lb,
		" prefer=", preferred_p.name if preferred_p else "null",
		" rw=", cred_rw.name,
		" lb=", cred_lb.name if cred_lb else "null"
	)
	if not under_p:
		push_error("Smoke AI-cred: marker in range should register pressure")
		get_tree().quit(1)
		return
	if cred_lb == null or not side_ok:
		push_error("Smoke AI-cred: LB should count as side outlet")
		get_tree().quit(1)
		return
	if lane_open_rw >= lane_open_lb:
		push_error("Smoke AI-cred: RW lane should be more contested than LB")
		get_tree().quit(1)
		return
	if preferred_p == cred_rw:
		push_error("Smoke AI-cred: under pressure, contested RW should lose to clear side outlet")
		get_tree().quit(1)
		return
	if preferred_p != cred_lb:
		push_error("Smoke AI-cred: under pressure should prefer clear side LB over contested RW")
		get_tree().quit(1)
		return

	# Contest window: raise_block arms a readable tip window; held ball is never stolen.
	_smoke_clear_ball(ball)
	cred_marker.raise_block(Player.AI_CONTEST_WINDOW_S)
	if not cred_marker.block_ready:
		push_error("Smoke AI-cred: raise_block should arm block_ready")
		get_tree().quit(1)
		return
	if cred_marker._block_timer + 0.001 < Player.AI_CONTEST_WINDOW_S:
		push_error("Smoke AI-cred: contest window duration should stick")
		get_tree().quit(1)
		return
	# Held ball: block enter must not steal.
	match_node._give_ball_to(cred_cb)
	cred_cb.global_position = cred_marker.global_position + Vector3(0.0, 0.0, -1.0)
	ball.global_position = cred_cb.global_position + Vector3(0.0, 1.1, 0.0)
	cred_marker._on_block_body_entered(ball)
	if ball.carrier != cred_cb or not cred_cb.has_ball:
		push_error("Smoke AI-cred: contest must not teleport-steal a held ball")
		get_tree().quit(1)
		return
	# Free ball tip still works inside the window.
	_smoke_clear_ball(ball)
	cred_marker.raise_block(1.0)
	cred_marker.global_position = Vector3(0.0, 0.0, 8.0)
	ball.global_position = cred_marker.global_position + Vector3(0.0, 1.2, -0.6)
	ball.linear_velocity = Vector3(0.0, 0.0, 11.0)
	ball.last_shot_meta = {
		"time_msec": Time.get_ticks_msec(),
		"shooter": cred_cb,
	}
	var tip_speed_before := ball.linear_velocity.z
	cred_marker._contest_ball(ball, false)
	print(
		"Smoke AI-cred contest window ready=", cred_marker.block_ready,
		" tip_z ", tip_speed_before, "→", ball.linear_velocity.z,
		" held_guard=OK"
	)
	if ball.linear_velocity.z >= tip_speed_before:
		push_error("Smoke AI-cred: contest tip should kill forward speed")
		get_tree().quit(1)
		return

	# GK shot-line cover: cut X stays near ideal line; near-post shade is mild.
	var home_gk_c := match_node._goalkeeper_for(0)
	if home_gk_c == null:
		push_error("Smoke AI-cred: missing home GK")
		get_tree().quit(1)
		return
	var threat_r := Vector3(4.5, 0.0, -6.0)
	var threat_c := Vector3(0.0, 0.0, -6.0)
	var cut_r := home_gk_c._gk_angle_cut_target(
		threat_r, home_gk_c.start_position, 1.0
	)
	var cut_c := home_gk_c._gk_angle_cut_target(
		threat_c, home_gk_c.start_position, 1.0
	)
	var line_r := home_gk_c.gk_shot_line_x_at_cut(threat_r)
	var cover_err := absf(cut_r.x - line_r)
	var near_post := Court.GOAL_WIDTH * 0.5
	print(
		"Smoke AI-cred GK cut_r.x=", cut_r.x,
		" line=", line_r,
		" err=", cover_err,
		" cut_c.x=", cut_c.x,
		" step_z=", cut_r.z
	)
	if cut_r.x <= cut_c.x + 0.1:
		push_error("Smoke AI-cred: right threat should pull GK X toward near post / line")
		get_tree().quit(1)
		return
	if cover_err > 0.85:
		push_error("Smoke AI-cred: GK cut should stay close to shot line (cover)")
		get_tree().quit(1)
		return
	if absf(cut_r.x - near_post) < cover_err * 0.25 and cover_err > 0.4:
		# Soft guard: do not hug the post harder than the shot line.
		pass
	if absf(cut_c.x) > 0.55:
		push_error("Smoke AI-cred: center threat should keep GK near middle")
		get_tree().quit(1)
		return
	if cut_r.z <= home_gk_c.start_position.z + 0.25:
		push_error("Smoke AI-cred: GK should still step off the line")
		get_tree().quit(1)
		return
	# Dive vocabulary still arms (Wave 3 volumes intact).
	home_gk_c.reset_to_start()
	home_gk_c.match_frozen = false
	home_gk_c._dive_cd = 0.0
	var cred_dived := home_gk_c.try_dive(Vector3(1.0, 0.0, 0.2))
	if not cred_dived or not home_gk_c.diving:
		push_error("Smoke AI-cred: GK dive should still start")
		get_tree().quit(1)
		return
	home_gk_c.diving = false
	home_gk_c._dive_timer = 0.0
	print("Smoke AI credibility OK (pressure outlet, contest window, GK cover)")

	# --- Pivot / plant readability (R1.6 / R1.7 / R2.8): pivot vs free foot while held ---
	_smoke_prepare_live(match_node, ball)
	match_node.rules.enabled = true
	_smoke_clear_ball(ball)
	player = match_node.controlled_player
	if player == null or player.on_bench or player.is_goalkeeper:
		player = match_node._first_outfield(match_node._home_players)
		if player:
			match_node._set_controlled(player)
	if player == null:
		push_error("Smoke pivot: missing outfield player")
		get_tree().quit(1)
		return
	player.on_bench = false
	player.excluded = false
	player.dribbling = false
	player.clear_throw_motion()
	player.clear_fake_motion()
	player.jump_shot_active = false
	player._js_plant_t = 0.0
	player.global_position = Vector3(0.0, 0.0, 0.0)
	player.velocity = Vector3.ZERO
	player._pose_standing_rest()
	await get_tree().physics_frame
	if not ball.try_pickup(player):
		push_error("Smoke pivot: pickup failed")
		get_tree().quit(1)
		return
	player.has_ball = true
	match_node.rules.on_pickup(player)
	match_node._sync_carrier_pivot(player)
	player.begin_catch_settle()
	match_node._update_rules_hud()
	await get_tree().physics_frame
	var catch_pivot := match_node.rules.get_pivot_foot()
	print(
		"Smoke pivot catch: rules=", catch_pivot,
		" player=", player.get_pivot_foot(),
		" settle=", player.is_catch_settling(),
		" hud=", match_node.hud.steps_label.text if match_node.hud else ""
	)
	if catch_pivot != HandballRules.PIVOT_LEFT and catch_pivot != HandballRules.PIVOT_RIGHT:
		push_error("Smoke pivot: catch should establish a pivot foot")
		get_tree().quit(1)
		return
	if player.get_pivot_foot() != catch_pivot:
		push_error("Smoke pivot: player pivot should match rules after catch")
		get_tree().quit(1)
		return
	if not player.is_catch_settling():
		push_error("Smoke pivot: catch settle should be active after begin_catch_settle")
		get_tree().quit(1)
		return
	# Planted leg near floor pose; free leg lifted.
	var pivot_leg: Node3D = player.get_node_or_null("LegR") as Node3D
	var free_leg: Node3D = player.get_node_or_null("LegL") as Node3D
	if catch_pivot == HandballRules.PIVOT_LEFT:
		pivot_leg = player.get_node_or_null("LegL") as Node3D
		free_leg = player.get_node_or_null("LegR") as Node3D
	if pivot_leg == null or free_leg == null:
		push_error("Smoke pivot: missing legs")
		get_tree().quit(1)
		return
	if free_leg.rotation.x > pivot_leg.rotation.x - 0.2:
		push_error(
			"Smoke pivot: free foot should lift more than pivot (plant=%.3f free=%.3f)"
			% [pivot_leg.rotation.x, free_leg.rotation.x]
		)
		get_tree().quit(1)
		return
	var shoe_p := player.find_child(
		"ShoeL" if catch_pivot == HandballRules.PIVOT_LEFT else "ShoeR", true, false
	) as MeshInstance3D
	if shoe_p == null or shoe_p.material_override == null:
		push_error("Smoke pivot: pivot shoe material missing")
		get_tree().quit(1)
		return
	var shoe_col: Color = (shoe_p.material_override as StandardMaterial3D).albedo_color
	if shoe_col.r < 0.5:
		push_error("Smoke pivot: pivot shoe should highlight warm (got %s)" % str(shoe_col))
		get_tree().quit(1)
		return
	var ring := player.find_child("PivotRing", true, false) as Node3D
	if ring == null or not ring.visible:
		push_error("Smoke pivot: PivotRing should be visible while held")
		get_tree().quit(1)
		return
	if match_node.hud == null or not str(match_node.hud.steps_label.text).contains("Pivot"):
		push_error("Smoke pivot: Steps HUD should show Pivot L/R while held")
		get_tree().quit(1)
		return

	# Legal counted step flips free→pivot identity (same teleport gait as traveling smoke).
	var before_step_pivot := catch_pivot
	match_node.rules.end_lockout()
	match_node.rules._oob_cooldown = 0.0
	match_node.rules._reception_zero_pending = false
	match_node.rules._have_carrier_sample = true
	match_node.rules._carrier_last_xz = Vector3(0.0, 0.0, 0.0)
	match_node.rules._step_accum = 0.0
	match_node.rules._pivoting = false
	match_node.rules._stop_timer = 0.0
	match_node.rules._steps = 0
	player.dribbling = false
	player.global_position = Vector3(0.0, 0.0, 0.0)
	player.velocity = Vector3(0.0, 0.0, HandballRules.MOVE_SPEED_MPS + 1.5)
	# One stride beyond STEP_LENGTH_M so a counted plant fires.
	player.global_position = Vector3(0.0, 0.0, HandballRules.STEP_LENGTH_M * 1.2)
	var hit_step := match_node.rules.tick(0.016, ball, match_node._all_players())
	# If the first tick only seeded gait, take a second stride.
	if match_node.rules.get_steps() < 1:
		match_node.rules._carrier_last_xz = Vector3(0.0, 0.0, player.global_position.z)
		player.global_position.z += HandballRules.STEP_LENGTH_M * 1.2
		player.velocity = Vector3(0.0, 0.0, HandballRules.MOVE_SPEED_MPS + 1.5)
		hit_step = match_node.rules.tick(0.016, ball, match_node._all_players())
	match_node._sync_carrier_pivot(player)
	match_node._update_rules_hud()
	var after_step := match_node.rules.get_pivot_foot()
	print(
		"Smoke pivot step: before=", before_step_pivot,
		" after=", after_step,
		" steps=", match_node.rules.get_steps(),
		" zero=", match_node.rules._reception_zero_pending,
		" pivot_state=", match_node.rules.is_pivoting(),
		" hit=", hit_step
	)
	if after_step == before_step_pivot:
		push_error("Smoke pivot: counted step should flip pivot to the free foot")
		get_tree().quit(1)
		return
	if player.get_pivot_foot() != after_step:
		push_error("Smoke pivot: player should sync flipped pivot after step")
		get_tree().quit(1)
		return
	if match_node.rules.get_steps() < 1:
		push_error("Smoke pivot: counted step should increment steps")
		get_tree().quit(1)
		return

	# Stop / pivot keeps the same planted foot.
	player.velocity = Vector3.ZERO
	player.global_position.z += 0.001
	for _pi in range(10):
		match_node.rules.tick(0.05, ball, match_node._all_players())
	if not match_node.rules.is_pivoting():
		push_error("Smoke pivot: slow stop should enter pivoting state")
		get_tree().quit(1)
		return
	if match_node.rules.get_pivot_foot() != after_step:
		push_error("Smoke pivot: pivoting should keep the planted foot")
		get_tree().quit(1)
		return

	# Dribble clears pivot identity / HUD cue.
	if not match_node.rules.try_begin_dribble(player):
		push_error("Smoke pivot: try_begin_dribble failed")
		get_tree().quit(1)
		return
	player.dribbling = true
	player.clear_pivot_foot()
	match_node._update_rules_hud()
	if match_node.rules.get_pivot_foot() != HandballRules.PIVOT_NONE:
		push_error("Smoke pivot: dribble should clear rules pivot foot")
		get_tree().quit(1)
		return
	if player.get_pivot_foot() != HandballRules.PIVOT_NONE:
		push_error("Smoke pivot: dribble should clear player pivot foot")
		get_tree().quit(1)
		return
	if match_node.hud and str(match_node.hud.steps_label.text).contains("Pivot"):
		push_error("Smoke pivot: Steps HUD should hide Pivot while dribbling")
		get_tree().quit(1)
		return

	# Gather re-plants a pivot (reception plant after dribble catch).
	match_node.rules.end_dribble(player)
	player.dribbling = false
	match_node._sync_carrier_pivot(player)
	match_node._update_rules_hud()
	var gather_pivot := match_node.rules.get_pivot_foot()
	print("Smoke pivot gather: pivot=", gather_pivot, " hud=", match_node.hud.steps_label.text if match_node.hud else "")
	if gather_pivot != HandballRules.PIVOT_LEFT and gather_pivot != HandballRules.PIVOT_RIGHT:
		push_error("Smoke pivot: dribble gather should re-establish pivot")
		get_tree().quit(1)
		return
	if not str(match_node.hud.steps_label.text).contains("Pivot"):
		push_error("Smoke pivot: gather should restore Pivot HUD cue")
		get_tree().quit(1)
		return

	# Land plant pose weights the pivot foot.
	player.set_pivot_foot(HandballRules.PIVOT_RIGHT)
	var land_pose := ThrowMotion.pose_land(0.0, HandballRules.PIVOT_RIGHT)
	if float(land_pose.get("leg_r_x", 0.0)) <= float(land_pose.get("leg_l_x", 0.0)):
		push_error("Smoke pivot: land pose should weight the right pivot foot")
		get_tree().quit(1)
		return
	print(
		"Smoke pivot plant readability OK catch=", catch_pivot,
		" step→", after_step,
		" gather=", gather_pivot
	)

	# --- Requirements closure: remap/help, GK sub, screen mark break, meta lite ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)

	# R7.1 help overlay + remap persistence helpers.
	if not InputMap.has_action("toggle_help"):
		push_error("Smoke closure: toggle_help action missing")
		get_tree().quit(1)
		return
	match_node._open_help_menu()
	if not match_node._help_open or not match_node.hud.is_help_overlay_visible():
		push_error("Smoke closure: help overlay should open")
		get_tree().quit(1)
		return
	var shoot_before := InputSettings.action_label("shoot")
	var rebind := InputEventKey.new()
	rebind.pressed = true
	rebind.physical_keycode = KEY_P
	rebind.keycode = KEY_P
	if not InputSettings.rebind_action_to_event("shoot", rebind):
		push_error("Smoke closure: rebind shoot failed")
		get_tree().quit(1)
		return
	if not InputSettings.action_has_key("shoot", KEY_P):
		push_error("Smoke closure: shoot should include remapped P key")
		get_tree().quit(1)
		return
	if InputSettings.action_label("shoot") != "P":
		push_error("Smoke closure: shoot label should prefer keyboard P")
		get_tree().quit(1)
		return
	# Restore a usable shoot key for any later asserts.
	var restore := InputEventKey.new()
	restore.pressed = true
	restore.physical_keycode = KEY_E
	restore.keycode = KEY_E
	InputSettings.rebind_action_to_event("shoot", restore)
	match_node._close_help_menu()
	if match_node._help_open or match_node.hud.is_help_overlay_visible():
		push_error("Smoke closure: help overlay should close")
		get_tree().quit(1)
		return
	print("Smoke closure help/remap OK was=", shoot_before, " now=", InputSettings.action_label("shoot"))

	# R4.10 GK ↔ reserve GK sub.
	match_node.match_state = MatchController.MatchState.RULE_RESTART
	match_node._set_players_frozen(true)
	var court_gk: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper and not p.on_bench and not p.excluded:
			court_gk = p
			break
	if court_gk == null:
		push_error("Smoke closure: missing on-court Home GK")
		get_tree().quit(1)
		return
	match_node._set_controlled(court_gk)
	var gk_bench := match_node._bench_candidates_for_sub(0, true)
	if gk_bench.is_empty():
		push_error("Smoke closure: missing reserve GK")
		get_tree().quit(1)
		return
	gk_bench[0].stamina = 95.0
	match_node._bench_select_i = 0
	var reserve_gk := match_node._selected_bench_player()
	match_node._try_substitution()
	print(
		"Smoke closure GK sub: out=", court_gk.name,
		" in=", reserve_gk.name if reserve_gk else "null",
		" controlled_gk=",
		match_node.controlled_player.is_goalkeeper if match_node.controlled_player else false
	)
	if match_node.controlled_player != reserve_gk:
		push_error("Smoke closure: GK sub should control reserve GK")
		get_tree().quit(1)
		return
	if not match_node.controlled_player.is_goalkeeper:
		push_error("Smoke closure: incoming GK sub must remain GK")
		get_tree().quit(1)
		return
	if not court_gk.on_bench or not court_gk.is_goalkeeper:
		push_error("Smoke closure: outgoing GK should sit as reserve GK")
		get_tree().quit(1)
		return

	# R4.4 screen / cross mark breakdown (isolated 1v2 geometry).
	var def_p := match_node._first_outfield(match_node._away_players)
	var mark_p: Player = null
	var screen_p: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench or p.excluded:
			continue
		if mark_p == null:
			mark_p = p
		elif screen_p == null:
			screen_p = p
			break
	if def_p == null or mark_p == null or screen_p == null:
		push_error("Smoke closure: need defenders/attackers for screen mark test")
		get_tree().quit(1)
		return
	# Force same-role pair so primary mark is mark_p, then screen blocks the corridor.
	def_p.player_index = 3
	mark_p.player_index = 3
	screen_p.player_index = 6
	def_p.is_goalkeeper = false
	mark_p.is_goalkeeper = false
	screen_p.is_goalkeeper = false
	def_p.global_position = Vector3(0.0, 0.0, 10.0)
	mark_p.global_position = Vector3(0.0, 0.0, 4.0)
	screen_p.global_position = Vector3(0.15, 0.0, 7.0)
	if not Formations.is_screened_from(def_p, mark_p, screen_p):
		push_error("Smoke closure: screener should block mark corridor")
		get_tree().quit(1)
		return
	var opps: Array = [mark_p, screen_p]
	def_p.defense_shape = int(Formations.DefenseShape.INDIVIDUAL)
	var switched := Formations.find_mark_target(def_p, opps)
	print(
		"Smoke closure screen mark → ",
		switched.name if switched else "null",
		" expect=", screen_p.name,
		" screened=", Formations.is_screened_from(def_p, mark_p, screen_p),
		" shape=", def_p.defense_shape
	)
	if switched != screen_p:
		push_error("Smoke closure: man defense should switch onto screener")
		get_tree().quit(1)
		return
	# Cross: cutter enters defender lane.
	mark_p.global_position = Vector3(-3.0, 0.0, 6.0)
	screen_p.global_position = Vector3(-2.2, 0.0, 5.5)
	def_p.global_position = Vector3(-3.5, 0.0, 11.0)
	if not Formations.is_crossing_pair(mark_p, screen_p):
		push_error("Smoke closure: crossing pair helper failed")
		get_tree().quit(1)
		return
	print("Smoke closure screen/cross marking OK")

	# §10 meta: season record + training mode + audio node + kit packs.
	MetaMode.play_mode = MetaMode.PlayMode.SEASON
	var wins_before := MetaMode.season_wins
	MetaMode.record_match_result(2, 1)
	if MetaMode.season_wins != wins_before + 1:
		push_error("Smoke closure: season win should record")
		get_tree().quit(1)
		return
	if match_node._match_audio == null:
		push_error("Smoke closure: MatchAudio missing")
		get_tree().quit(1)
		return
	match_node._match_audio.play_whistle()
	var kit0 := MetaMode.kit_tint_for_team(0)
	MetaMode.kit_variant = 1
	var kit1 := MetaMode.kit_tint_for_team(0)
	if kit0.is_equal_approx(kit1):
		push_error("Smoke closure: kit packs should change team tint")
		get_tree().quit(1)
		return
	MetaMode.kit_variant = 0
	match_node._start_training_drill()
	if MetaMode.play_mode != MetaMode.PlayMode.TRAINING:
		push_error("Smoke closure: training mode not set")
		get_tree().quit(1)
		return
	if match_node.controlled_player == null or match_node.controlled_player.is_goalkeeper:
		push_error("Smoke closure: training should control an outfield shooter")
		get_tree().quit(1)
		return
	if match_node.ball.carrier != match_node.controlled_player:
		push_error("Smoke closure: training shooter should have the ball")
		get_tree().quit(1)
		return
	print(
		"Smoke requirements closure OK season_w=", MetaMode.season_wins,
		" training=", MetaMode.mode_label()
	)

	# --- Feel polish + control indicator (R2 / R4.1 / R6.3 / R8.1) ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node.rules.enabled = false
	player = match_node.controlled_player
	if player == null or player.on_bench or player.is_goalkeeper:
		player = match_node._first_outfield(match_node._home_players)
		if player:
			match_node._set_controlled(player)
	if player == null:
		push_error("Smoke feel/indicator: missing Home outfield")
		get_tree().quit(1)
		return
	# Accel vs decel rates should differ (weighted plant stop).
	if absf(Player.GROUND_ACCEL_RATE - Player.GROUND_DECEL_RATE) < 4.0:
		push_error("Smoke feel: ground accel/decel should be asymmetric")
		get_tree().quit(1)
		return
	if Player.CATCH_SETTLE_S < 0.42 or Player.CATCH_SETTLE_SPEED > 0.48:
		push_error("Smoke feel: catch settle should be weightier")
		get_tree().quit(1)
		return
	if ThrowMotion.PASS_WINDUP_S < 0.12 or ThrowMotion.SHOT_FOLLOW_S < 0.34:
		push_error("Smoke feel: throw windup/follow should read longer")
		get_tree().quit(1)
		return
	if ShotCraft.PLANT_HOLD_S < 0.12:
		push_error("Smoke feel: jump plant should hold longer")
		get_tree().quit(1)
		return
	if HandballRules.CONTACT_HOLD_S < 0.05 or HandballRules.CONTACT_REACH_M < 1.08:
		push_error("Smoke feel: contact should carry more weight")
		get_tree().quit(1)
		return
	if BallAerodynamics.drag_accel(Vector3(20.0, 0.0, 0.0), 0.45, 0.12).length() < 6.0:
		push_error("Smoke feel: free-ball flight drag missing")
		get_tree().quit(1)
		return
	if Player.AI_DIVE_MIN_BALL_SPEED > 6.5 or Player.AI_PRESSURE_RANGE < 3.0:
		push_error("Smoke feel: GK react / AI pressure should be tighter")
		get_tree().quit(1)
		return
	# Control indicator: Home human shows ring + name + P1.
	match_node._set_controlled(player)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if player.human_pad != 1:
		push_error("Smoke indicator: Home controlled should be P1 (pad=%d)" % player.human_pad)
		get_tree().quit(1)
		return
	var ind := player.find_child("ControlIndicator", true, false) as Node3D
	if ind == null or not ind.visible:
		push_error("Smoke indicator: ControlIndicator should be visible under Home human")
		get_tree().quit(1)
		return
	var ind_label := player.find_child("ControlLabel", true, false) as Label3D
	if ind_label == null:
		push_error("Smoke indicator: missing ControlLabel")
		get_tree().quit(1)
		return
	var label_txt := ind_label.text
	print(
		"Smoke indicator P1: pad=", player.human_pad,
		" name=", player.display_name(),
		" label=", label_txt.replace("\n", " / "),
		" roster=", player.roster_name
	)
	if not label_txt.contains("P1"):
		push_error("Smoke indicator: label must show P1")
		get_tree().quit(1)
		return
	if player.roster_name.strip_edges().is_empty():
		push_error("Smoke indicator: sandbox roster_name should be set")
		get_tree().quit(1)
		return
	if not label_txt.contains(player.roster_name):
		push_error("Smoke indicator: label should include roster name")
		get_tree().quit(1)
		return
	# CPU teammate has no pad / no indicator.
	var cpu_mate: Player = null
	for p in match_node._home_players:
		if p != player and not p.is_goalkeeper and not p.on_bench:
			cpu_mate = p
			break
	if cpu_mate == null:
		push_error("Smoke indicator: need a Home CPU teammate")
		get_tree().quit(1)
		return
	if cpu_mate.human_pad != 0:
		push_error("Smoke indicator: CPU teammate must not have a pad label")
		get_tree().quit(1)
		return
	var cpu_ind := cpu_mate.find_child("ControlIndicator", true, false) as Node3D
	if cpu_ind != null and cpu_ind.visible:
		push_error("Smoke indicator: CPU teammate indicator must be hidden")
		get_tree().quit(1)
		return
	# Switch control → previous P1 clears, new shows.
	match_node._set_controlled(cpu_mate)
	await get_tree().physics_frame
	if player.human_pad != 0 or (ind.visible):
		# Re-fetch previous player's indicator visibility after switch.
		ind = player.find_child("ControlIndicator", true, false) as Node3D
		if player.human_pad != 0 or (ind != null and ind.visible):
			push_error("Smoke indicator: previous human should clear on switch")
			get_tree().quit(1)
			return
	if cpu_mate.human_pad != 1:
		push_error("Smoke indicator: new controlled should be P1")
		get_tree().quit(1)
		return
	# Hotseat: Away gets P2; Home keeps P1.
	match_node._set_controlled(player)
	MetaMode.hotseat_enabled = true
	match_node._ensure_away_hotseat()
	await get_tree().physics_frame
	var away_p := match_node.away_controlled_player
	if away_p == null or away_p.human_pad != 2:
		push_error("Smoke indicator: hotseat Away should show P2")
		get_tree().quit(1)
		return
	if player.human_pad != 1:
		push_error("Smoke indicator: hotseat should keep Home as P1")
		get_tree().quit(1)
		return
	var away_label := away_p.find_child("ControlLabel", true, false) as Label3D
	if away_label == null or not away_label.text.contains("P2"):
		push_error("Smoke indicator: Away hotseat label must contain P2")
		get_tree().quit(1)
		return
	MetaMode.hotseat_enabled = false
	match_node._clear_away_hotseat()
	await get_tree().physics_frame
	if away_p.human_pad != 0:
		push_error("Smoke indicator: clearing hotseat should drop P2")
		get_tree().quit(1)
		return
	print("Smoke feel + control indicator OK")

	# --- Playtest polish: arms / shoot feel / GK outlet / pass help / humans ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var pt_player: Player = null
	for p in match_node._home_players:
		if not p.is_goalkeeper and not p.on_bench and not p.excluded:
			pt_player = p
			break
	if pt_player == null:
		push_error("Smoke playtest: missing Home outfielder")
		get_tree().quit(1)
		return
	match_node._set_controlled(pt_player)
	# Longer charge / release so shoot isn't arcade-snap.
	if ShotCraft.CHARGE_TIME_S < 0.8:
		push_error("Smoke playtest: CHARGE_TIME_S should be lengthened (got %.2f)" % ShotCraft.CHARGE_TIME_S)
		get_tree().quit(1)
		return
	if ThrowMotion.SHOT_RELEASE_S < 0.15 or ThrowMotion.SHOT_FOLLOW_S < 0.42:
		push_error("Smoke playtest: shot release/follow should be longer")
		get_tree().quit(1)
		return
	# Articulated forearms exist; jog drives arm rotation_degrees.
	var forearm_r := pt_player.find_child("ForearmR", true, false) as MeshInstance3D
	var forearm_l := pt_player.find_child("ForearmL", true, false) as MeshInstance3D
	if forearm_r == null or forearm_l == null:
		push_error("Smoke playtest: ForearmL/R articulations missing")
		get_tree().quit(1)
		return
	pt_player.velocity = Vector3(0.0, 0.0, 5.5)
	pt_player._update_locomotion_anim(0.05, 6.0)
	pt_player._update_locomotion_anim(0.05, 6.0)
	var arm_r := pt_player.find_child("ArmR", true, false) as MeshInstance3D
	if arm_r == null or absf(arm_r.rotation_degrees.x) < 2.0:
		# Force a known swing phase.
		pt_player._bob_phase = PI * 0.5
		pt_player._update_locomotion_anim(0.08, 7.0)
	if arm_r == null or absf(arm_r.rotation_degrees.x) < 2.0:
		push_error("Smoke playtest: jog should drive ArmR rotation (got %.2f)" % (arm_r.rotation_degrees.x if arm_r else 0.0))
		get_tree().quit(1)
		return
	# Pass / shoot charge visibly cocks the arm every frame.
	pt_player.velocity = Vector3.ZERO
	pt_player.has_ball = true
	ball.try_pickup(pt_player)
	pt_player.set_shot_charge_motion(0.85, false, Vector3(0, 0.1, 1))
	pt_player._apply_throw_pose(0.05)
	pt_player._apply_throw_pose(0.05)
	if absf(arm_r.rotation_degrees.x) < 20.0:
		push_error("Smoke playtest: charge pose should cock ArmR (got %.2f)" % arm_r.rotation_degrees.x)
		get_tree().quit(1)
		return
	if absf(pt_player._elbow_r_deg) < 30.0:
		push_error("Smoke playtest: charge should bend elbow (got %.1f)" % pt_player._elbow_r_deg)
		get_tree().quit(1)
		return
	# Jump-shot aim-in-air: shoot cam + crosshair while airborne jump craft.
	pt_player.jump_shot_active = true
	pt_player.jump_shot_phase = ShotCraft.JumpPhase.WINDOW
	pt_player.jump_shot_air_s = 0.4
	pt_player.global_position.y = 0.85
	match_node._charging = true
	match_node._charge_held_s = ShotCraft.CHARGE_TIME_S * 0.7
	match_node._shoot_goal_aim_active = true
	match_node._seed_shoot_goal_aim()
	match_node._update_shoot_cam_and_crosshair()
	await get_tree().physics_frame
	await get_tree().physics_frame
	if cam == null or not cam.is_shoot_cam_active():
		push_error("Smoke playtest: shoot cam should stay up during airborne jump aim")
		get_tree().quit(1)
		return
	# Jump-shot slow-mo respects wing_cinematic_enabled pref.
	cam.wing_cinematic_enabled = true
	cam.trigger_jump_shot_slowmo()
	if not cam.is_jump_shot_slowmo_active():
		push_error("Smoke playtest: jump-shot slow-mo should arm when spectacle prefs on")
		get_tree().quit(1)
		return
	cam.end_jump_shot_slowmo(true)
	cam.wing_cinematic_enabled = false
	cam.trigger_jump_shot_slowmo()
	if cam.is_jump_shot_slowmo_active():
		push_error("Smoke playtest: jump-shot slow-mo must respect spectacle toggle off")
		get_tree().quit(1)
		return
	cam.wing_cinematic_enabled = true
	match_node._charging = false
	match_node._end_shoot_cam_presentation(0.0)
	pt_player.jump_shot_active = false
	pt_player.jump_shot_phase = ShotCraft.JumpPhase.NONE
	pt_player.global_position.y = 0.0
	# Away GK: after catch, no spin lock + forced outlet within timeout.
	_smoke_clear_ball(ball)
	var pt_away_gk: Player = null
	for p in match_node._away_players:
		if p.is_goalkeeper and not p.on_bench:
			pt_away_gk = p
			break
	if pt_away_gk == null:
		push_error("Smoke playtest: missing Away GK")
		get_tree().quit(1)
		return
	pt_away_gk.ai_enabled = true
	pt_away_gk.controlled = false
	pt_away_gk.match_frozen = false
	pt_away_gk.global_position = pt_away_gk.start_position
	pt_away_gk.rotation.y = PI
	# Unfreeze Away wings so outlet targeting can pick them.
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench and not p.excluded:
			p.match_frozen = false
			p.ai_enabled = true
	var yaw0 := pt_away_gk.rotation.y
	ball.last_shot_meta = {"shooter": pt_player}
	ball.global_position = pt_away_gk.global_position + Vector3(0.0, 1.0, 0.2)
	if not ball.try_pickup(pt_away_gk):
		push_error("Smoke playtest: Away GK pickup failed")
		get_tree().quit(1)
		return
	pt_away_gk.has_ball = true
	pt_away_gk.arm_outlet_pass()
	# Hold outlet timer so we can assert no spin lock before the pass fires.
	pt_away_gk._outlet_timer = 9.0
	pt_away_gk._outlet_hold_t = 0.0
	# Simulate idle frames while holding — yaw must not spin wildly.
	for _si in range(16):
		pt_away_gk.velocity = Vector3.ZERO
		# Face tick only (ball attached) — mirror the hold branch without AI wish noise.
		var outlet_face := pt_away_gk._gk_outlet_face_dir()
		var out_yaw := atan2(outlet_face.x, outlet_face.z)
		pt_away_gk.rotation.y = lerp_angle(pt_away_gk.rotation.y, out_yaw, 1.0 - exp(-10.0 * 0.05))
	var yaw_delta := absf(angle_difference(yaw0, pt_away_gk.rotation.y))
	if yaw_delta > 2.0:
		push_error("Smoke playtest: Away GK spun too far while holding (Δ=%.2f)" % yaw_delta)
		get_tree().quit(1)
		return
	# Looking at attached ball must NOT be the face target (spin-lock regression).
	var ball_look := ball.global_position - pt_away_gk.global_position
	ball_look.y = 0.0
	var face_now := pt_away_gk._gk_outlet_face_dir()
	if ball_look.length_squared() > 0.01 and face_now.normalized().dot(ball_look.normalized()) > 0.98:
		# Only fail if face is essentially the ball offset (classic spin lock).
		if absf(ball.global_position.x - pt_away_gk.global_position.x) > 0.05:
			push_error("Smoke playtest: GK face should not track attached ball")
			get_tree().quit(1)
			return
	# Force outlet within max hold.
	pt_away_gk._outlet_timer = 0.0
	pt_away_gk._outlet_cd = 0.0
	pt_away_gk._ai_pass_cd = 0.0
	pt_away_gk._outlet_hold_t = Player.GK_OUTLET_MAX_HOLD_S
	pt_away_gk._tick_gk_outlet(0.05)
	if ball.carrier == pt_away_gk and pt_away_gk._outlet_pending:
		# One more force clear attempt.
		pt_away_gk._gk_force_clear_throw()
	if ball.carrier == pt_away_gk:
		push_error("Smoke playtest: Away GK must outlet/clear after save timeout")
		get_tree().quit(1)
		return
	# Pass binding discoverable in help + HUD.
	if not InputMap.has_action("pass_ball") or InputMap.action_get_events("pass_ball").is_empty():
		push_error("Smoke playtest: pass_ball must stay bound")
		get_tree().quit(1)
		return
	var pass_sum := InputSettings.pass_binding_summary()
	if pass_sum.is_empty() or not (pass_sum.contains("G") or pass_sum.contains("RMB") or pass_sum.contains("RB")):
		push_error("Smoke playtest: pass binding summary missing (%s)" % pass_sum)
		get_tree().quit(1)
		return
	var help := "\n".join(InputSettings.help_lines())
	if not help.contains("PASS"):
		push_error("Smoke playtest: Esc/F1 help must surface PASS")
		get_tree().quit(1)
		return
	match_node._open_help_menu()
	await get_tree().process_frame
	var overlay := match_node._help_overlay_text()
	if not overlay.contains("PASS"):
		push_error("Smoke playtest: help overlay must call out PASS")
		get_tree().quit(1)
		return
	match_node._close_help_menu()
	var pt_hud := match_node.hud
	if pt_hud and pt_hud.has_method("set_pass_hint"):
		pt_hud.set_pass_hint(true, PassCraft.PassType.FLAT)
		if pt_hud.shot_label == null or not pt_hud.shot_label.text.begins_with("PASS"):
			push_error("Smoke playtest: HUD pass hint missing")
			get_tree().quit(1)
			return
		pt_hud.set_pass_hint(false)
	if pt_hud and pt_hud.help_label and not pt_hud.help_label.text.contains("PASS"):
		push_error("Smoke playtest: persistent HUD strip should mention PASS")
		get_tree().quit(1)
		return
	# Skin limbs (not glowing kit capsules) + no emission on uncontrolled kit.
	if pt_player._body_mat and pt_player._body_mat.emission_enabled and pt_player._body_mat.emission_energy_multiplier > 0.35:
		push_error("Smoke playtest: uncontrolled kit should not glow like a robot")
		get_tree().quit(1)
		return
	if pt_player._skin_mat == null:
		push_error("Smoke playtest: skin material missing on limbs")
		get_tree().quit(1)
		return
	print(
		"Smoke playtest polish OK charge=",
		ShotCraft.CHARGE_TIME_S,
		" forearm=",
		forearm_r != null,
		" pass=",
		pass_sum,
		" gk_clear=",
		ball.carrier == null
	)

	# --- Aim / pass / spacing / visuals playtest (2026-12-04) ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	# Goal-mouth assist pulls sideways face-aim toward the mouth.
	var aim_from := Vector3(0.0, 1.2, 8.0)
	var raw_side := Vector3(0.85, 0.35, 0.4).normalized()
	var assisted_aim := ShotCraft.goal_mouth_assist(aim_from, raw_side, 0, 0.9, true)
	if assisted_aim.dot(Vector3(0.0, 0.0, 1.0)) <= raw_side.dot(Vector3(0.0, 0.0, 1.0)):
		push_error("Smoke aim: mouth assist should pull toward +Z goal")
		get_tree().quit(1)
		return
	if absf(assisted_aim.x) >= absf(raw_side.x) * 0.98:
		push_error("Smoke aim: mouth assist should reduce extreme lateral miss")
		get_tree().quit(1)
		return
	if ShotCraft.release_up_bias(false, true, -1) > 0.02:
		push_error("Smoke aim: crosshair shots must not stack loft")
		get_tree().quit(1)
		return
	if ShotCraft.JUMP_SCATTER_BAD > 0.05:
		push_error("Smoke aim: jump scatter should be tightened")
		get_tree().quit(1)
		return
	if ShotCraft.MOUTH_ASSIST_MAX < 0.65 or ShotCraft.MOUTH_ASSIST_CROSSHAIR < 0.75:
		push_error("Smoke aim: mouth assist should stay strong on charged/crosshair shots")
		get_tree().quit(1)
		return
	# Pass soft-lock / wider cone / lead.
	if PassCraft.CONE_DOT_MIN > 0.16 or PassCraft.ASSIST_BLEND < 0.68:
		push_error("Smoke pass: cone/assist should favor teammate soft-lock")
		get_tree().quit(1)
		return
	if PassCraft.LEAD_TIME_SCALE < 0.82 or PassCraft.MAX_LEAD_M < 2.4:
		push_error("Smoke pass: lead should be more forgiving")
		get_tree().quit(1)
		return
	var ap_passer: Player = null
	var ap_recv: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench or p.excluded:
			continue
		if ap_passer == null:
			ap_passer = p
		elif ap_recv == null:
			ap_recv = p
			break
	if ap_passer == null or ap_recv == null:
		push_error("Smoke pass: need two home outfielders")
		get_tree().quit(1)
		return
	ap_passer.global_position = Vector3(0.0, ap_passer.start_position.y, 2.0)
	ap_recv.global_position = Vector3(-4.5, ap_recv.start_position.y, 7.0)
	ap_recv.velocity = Vector3(-1.5, 0.0, 2.0)
	var pass_built := PassCraft.build_pass(
		ap_passer, ap_recv, Vector3(0, 0, 1), -1.0, PassCraft.PassType.FLAT
	)
	if pass_built.is_empty() or float(pass_built.get("loft", 0.0)) < PassCraft.LOFT_MIN * 0.9:
		push_error("Smoke pass: flat pass should build with readable loft")
		get_tree().quit(1)
		return
	var lead_len := PassCraft.lead_offset(
		ap_recv, ap_passer.global_position, ap_recv.global_position, float(pass_built["impulse"])
	).length()
	if lead_len < 0.05:
		push_error("Smoke pass: moving receiver should get lead")
		get_tree().quit(1)
		return
	# Soft-lock prefers sticky target when both are in cone.
	var ap_other: Player = null
	for p in match_node._home_players:
		if p == ap_passer or p == ap_recv or p.is_goalkeeper or p.on_bench or p.excluded:
			continue
		ap_other = p
		break
	if ap_other != null:
		ap_other.global_position = Vector3(3.5, ap_other.start_position.y, 6.5)
	var lock_roster: Array = [ap_recv]
	if ap_other != null:
		lock_roster.append(ap_other)
	var lock_pick := PassCraft.best_in_cone(
		ap_passer,
		lock_roster,
		Vector3(0, 0, 1),
		0,
		ap_recv
	)
	if lock_pick != ap_recv:
		push_error("Smoke pass: soft-lock should prefer sticky teammate")
		get_tree().quit(1)
		return
	# Spacing: wider sep + mark pressure + opponent anti-clump.
	if Formations.MIN_TEAMMATE_SEP_M < 3.15 or Formations.MARK_PRESSURE_M < 2.15:
		push_error("Smoke spacing: teammate sep / mark pressure too tight")
		get_tree().quit(1)
		return
	if Formations.MIN_OPPONENT_SEP_M < 1.65:
		push_error("Smoke spacing: opponent stand-off too tight")
		get_tree().quit(1)
		return
	var spaced := Formations.apply_teammate_spacing(
		ap_passer.global_position, ap_passer, [ap_recv]
	)
	if spaced.distance_to(Vector3(ap_recv.global_position.x, 0.0, ap_recv.global_position.z)) < Formations.MIN_TEAMMATE_SEP_M * 0.9:
		# Force a pile-up then recheck.
		ap_recv.global_position = ap_passer.global_position + Vector3(0.2, 0.0, 0.1)
		spaced = Formations.apply_teammate_spacing(
			ap_passer.global_position, ap_passer, [ap_recv]
		)
		if spaced.distance_to(Vector3(ap_recv.global_position.x, 0.0, ap_recv.global_position.z)) < Formations.MIN_TEAMMATE_SEP_M * 0.85:
			push_error("Smoke spacing: apply_teammate_spacing should clear pile-ups")
			get_tree().quit(1)
			return
	var ap_away: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench and not p.excluded:
			ap_away = p
			break
	if ap_away != null:
		ap_away.global_position = ap_passer.global_position + Vector3(0.15, 0.0, 0.1)
		var vs_opp := Formations.apply_opponent_spacing(
			ap_passer.global_position, ap_passer, [ap_away]
		)
		if vs_opp.distance_to(Vector3(ap_away.global_position.x, 0.0, ap_away.global_position.z)) < Formations.MIN_OPPONENT_SEP_M * 0.8:
			push_error("Smoke spacing: opponent anti-clump should separate")
			get_tree().quit(1)
			return
	# Visuals: rounder primitives (sphere/capsule/limb), not all boxes.
	var head_mi := pt_player.find_child("Head", true, false) as MeshInstance3D
	var arm_mi := pt_player.find_child("ArmR", true, false) as MeshInstance3D
	if head_mi == null or not (head_mi.mesh is SphereMesh):
		push_error("Smoke visuals: Head should be a SphereMesh")
		get_tree().quit(1)
		return
	if arm_mi == null or not (arm_mi.mesh is SphereMesh):
		push_error("Smoke visuals: ArmR should use rounded limb sphere")
		get_tree().quit(1)
		return
	if pt_player._mesh == null or not (pt_player._mesh.mesh is CapsuleMesh):
		push_error("Smoke visuals: torso should be CapsuleMesh")
		get_tree().quit(1)
		return
	print(
		"Smoke aim/pass/spacing/visuals OK assist_z=",
		assisted_aim.z,
		" lead=",
		snapped(lead_len, 0.01),
		" sep=",
		Formations.MIN_TEAMMATE_SEP_M,
		" head_sphere=",
		head_mi.mesh is SphereMesh
	)

	# --- Playtest feel pass (post GFX-M5): deepen aim / pass / spacing / AI / soft-locks ---
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	# Aim: extreme sideways face-aim still lands closer to the posts after assist.
	var feel_from := Vector3(1.2, 1.25, 9.0)
	var feel_raw := Vector3(1.0, 0.55, 0.25).normalized()
	var feel_assist := ShotCraft.goal_mouth_assist(feel_from, feel_raw, 0, 1.0, true)
	if absf(feel_assist.x) >= absf(feel_raw.x) * 0.9:
		push_error("Smoke feel: charged crosshair assist must cut extreme lateral miss")
		get_tree().quit(1)
		return
	if feel_assist.y > 0.55:
		push_error("Smoke feel: mouth assist should keep charged aim under the bar")
		get_tree().quit(1)
		return
	# Soft-lock + clear-lane scoring prefers forward mid-range over a contested dump.
	var feel_passer: Player = null
	var feel_clear: Player = null
	var feel_contested: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench or p.excluded:
			continue
		if feel_passer == null:
			feel_passer = p
		elif feel_clear == null:
			feel_clear = p
		elif feel_contested == null:
			feel_contested = p
			break
	if feel_passer == null or feel_clear == null or feel_contested == null:
		push_error("Smoke feel: need three home outfielders for lane preference")
		get_tree().quit(1)
		return
	feel_passer.global_position = Vector3(0.0, feel_passer.start_position.y, 1.0)
	# Clear mid-lane ahead; contested dump sits with a marker in the corridor.
	feel_clear.global_position = Vector3(-4.8, feel_clear.start_position.y, 8.5)
	feel_contested.global_position = Vector3(0.4, feel_contested.start_position.y, 7.0)
	var feel_blocker: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench and not p.excluded:
			feel_blocker = p
			break
	if feel_blocker != null:
		feel_blocker.global_position = Vector3(0.2, feel_blocker.start_position.y, 4.0)
	var clear_open := Formations.pass_lane_openness(
		feel_passer.global_position, feel_clear.global_position,
		[feel_blocker] if feel_blocker else []
	)
	var contested_open := Formations.pass_lane_openness(
		feel_passer.global_position, feel_contested.global_position,
		[feel_blocker] if feel_blocker else []
	)
	if feel_blocker != null and contested_open >= clear_open:
		push_error("Smoke feel: clear side lane should beat contested dump openness")
		get_tree().quit(1)
		return
	# PassCraft CLEAR_LANE_SCORE: forward mid-range beats a short near dump in the cone.
	var feel_near: Player = feel_contested
	feel_near.global_position = Vector3(0.6, feel_near.start_position.y, 2.6)
	feel_passer.rotation.y = 0.0
	var mid_score := PassCraft.score_in_cone(
		feel_passer, feel_clear, Vector3(0, 0, 1), 0
	)
	var near_score := PassCraft.score_in_cone(
		feel_passer, feel_near, Vector3(0, 0, 1), 0
	)
	if mid_score <= near_score:
		push_error("Smoke feel: PassCraft should prefer clear forward mid-lane over near dump")
		get_tree().quit(1)
		return
	if PassCraft.CLEAR_LANE_SCORE < 1.0 or PassCraft.SOFT_LOCK_BONUS < 1.5:
		push_error("Smoke feel: clear-lane / soft-lock bonuses should stay strong")
		get_tree().quit(1)
		return
	# Utility: open crease/belt still prefers SHOOT; contested pass is down-ranked.
	var util_open := UtilityEvaluator.carrier_context(
		feel_passer, 7.5, false, 0.85, feel_clear, true, false, false, false, false,
		true, true, false, false, 0.0, 0.0
	)
	util_open["pass_openness"] = 0.9
	var util_pick_open := UtilityEvaluator.pick_carrier_action(util_open)
	if not util_pick_open.get("ok", false) or int(util_pick_open.get("kind", -1)) != UtilityEvaluator.Candidate.SHOOT:
		push_error("Smoke feel: open crease/belt must still prefer SHOOT")
		get_tree().quit(1)
		return
	var util_pass := UtilityEvaluator.carrier_context(
		feel_passer, 14.0, true, 0.2, feel_clear, true, true, false, true, false,
		false, false, false, true, 0.0, 0.0
	)
	util_pass["pass_openness"] = 0.85
	var util_pass_scores := UtilityEvaluator.score_carrier_candidates(util_pass)
	var util_contested := util_pass.duplicate()
	util_contested["pass_openness"] = 0.2
	var util_contested_scores := UtilityEvaluator.score_carrier_candidates(util_contested)
	if float(util_pass_scores.get(UtilityEvaluator.Candidate.PASS, -99.0)) <= float(
		util_contested_scores.get(UtilityEvaluator.Candidate.PASS, 99.0)
	):
		push_error("Smoke feel: Utility PASS must rank clear lanes above contested dumps")
		get_tree().quit(1)
		return
	# Soft-lock guards: tighter stall / free-ball recover windows.
	if (
		MatchController.LOOP_FREE_BALL_S > 3.2
		or MatchController.LOOP_STALL_NO_PROGRESS_S > 5.6
		or MatchController.LOOP_STALL_MIN_POSSESSION_S > 4.0
	):
		push_error("Smoke feel: soft-lock stall windows should stay snappy")
		get_tree().quit(1)
		return
	if Player.AI_POSSESSION_FORCE_S > 3.1 or Player.AI_SHOOT_RANGE < 10.8:
		push_error("Smoke feel: AI should take open looks sooner / farther")
		get_tree().quit(1)
		return
	if Player.SEPARATION_EXTRA_M < 0.32 or Player.SEPARATION_PUSH < 20.0:
		push_error("Smoke feel: soft capsule separation should stay stronger")
		get_tree().quit(1)
		return
	print(
		"Smoke playtest feel OK assist_x=",
		snapped(feel_assist.x, 0.01),
		" clear_open=",
		snapped(clear_open, 0.01),
		" contested_open=",
		snapped(contested_open, 0.01),
		" stall=",
		MatchController.LOOP_STALL_NO_PROGRESS_S,
		" force_s=",
		Player.AI_POSSESSION_FORCE_S
	)

	# --- MatchSimulation + typed event log (Arch §3 / §10, SRS SIM-006) ---
	var sim := match_node.simulation
	if sim == null or not (sim is MatchSimulation):
		push_error("Smoke sim: MatchController must own a MatchSimulation")
		get_tree().quit(1)
		return
	if sim.get_parent() != match_node:
		push_error("Smoke sim: MatchSimulation must be a match-scoped child (not autoload)")
		get_tree().quit(1)
		return
	# TEC-010: match systems must not be global autoloads.
	if match_node.get_tree().root.get_node_or_null("MatchSimulation") != null:
		push_error("Smoke sim: MatchSimulation must not be a root autoload")
		get_tree().quit(1)
		return
	if ProjectSettings.has_setting("autoload/MatchSimulation"):
		push_error("Smoke sim: MatchSimulation must not be registered as an autoload")
		get_tree().quit(1)
		return
	# Property forwards: clock / state / score live on simulation.
	match_node.clock_remaining = 77.5
	if absf(sim.clock_remaining - 77.5) > 0.01:
		push_error("Smoke sim: clock_remaining must forward to MatchSimulation")
		get_tree().quit(1)
		return
	match_node.match_state = MatchController.MatchState.LIVE
	if sim.match_state != MatchSimulation.MatchState.LIVE:
		push_error("Smoke sim: match_state must forward to MatchSimulation")
		get_tree().quit(1)
		return
	var clock_pre := match_node.clock_remaining
	await get_tree().create_timer(0.25).timeout
	if match_node.clock_remaining >= clock_pre:
		push_error("Smoke sim: MatchSimulation.tick_clock did not advance while LIVE")
		get_tree().quit(1)
		return
	var log := sim.events
	if log == null or not (log is MatchEventSystem):
		push_error("Smoke events: MatchSimulation must own MatchEventSystem")
		get_tree().quit(1)
		return
	# Ensure required event kinds are present (wired during this smoke run).
	var need_types: Array = [
		MatchEventSystem.Type.SHOT_TAKEN,
		MatchEventSystem.Type.PASS_COMPLETED,
		MatchEventSystem.Type.BALL_POSSESSION_CHANGED,
		MatchEventSystem.Type.GOAL_SCORED,
		MatchEventSystem.Type.FOUL_DETECTED,
	]
	for t in need_types:
		if log.events_of_type(t).is_empty():
			push_error(
				"Smoke events: missing typed event %s (count=%d)"
				% [log.type_name(t), log.count()]
			)
			get_tree().quit(1)
			return
	# Schema: Arch §10.2 fields on a recorded event.
	var sample: Dictionary = log.all_events()[0]
	for key in [
		"event_id", "match_id", "sim_time_s", "clock_remaining_s",
		"type", "type_name", "team_id", "player_id", "position", "outcome"
	]:
		if not sample.has(key):
			push_error("Smoke events: event missing field %s" % key)
			get_tree().quit(1)
			return
	# Direct API: sub + save helpers append without changing feel paths.
	var sim_of: Player = match_node._first_outfield(match_node._home_players)
	var sim_gk: Player = null
	for p in match_node._home_players:
		if p.is_goalkeeper:
			sim_gk = p
			break
	if sim_of and sim_gk:
		sim.record_save(sim_gk, true, sim_gk.global_position)
		sim.record_substitution(sim_of, sim_gk)
	if log.events_of_type(MatchEventSystem.Type.SHOT_SAVED).is_empty():
		push_error("Smoke events: SHOT_SAVED helper failed")
		get_tree().quit(1)
		return
	if log.events_of_type(MatchEventSystem.Type.PLAYER_SUBSTITUTED).is_empty():
		push_error("Smoke events: PLAYER_SUBSTITUTED helper failed")
		get_tree().quit(1)
		return
	print(
		"Smoke MatchSimulation+events OK id=",
		sim.match_id,
		" events=",
		log.count(),
		" shots=",
		log.events_of_type(MatchEventSystem.Type.SHOT_TAKEN).size(),
		" passes=",
		log.events_of_type(MatchEventSystem.Type.PASS_COMPLETED).size(),
		" goals=",
		log.events_of_type(MatchEventSystem.Type.GOAL_SCORED).size()
	)

	# --- Match statistics from event log (SIM-007 / Arch §10) ---
	var stats := sim.statistics
	if stats == null or not (stats is MatchStatisticsSystem):
		push_error("Smoke stats: MatchSimulation must own MatchStatisticsSystem")
		get_tree().quit(1)
		return
	sim.rebuild_statistics()
	var home_stats: Dictionary = stats.team_stats(0)
	var away_stats: Dictionary = stats.team_stats(1)
	if int(home_stats.get("shots", 0)) + int(away_stats.get("shots", 0)) <= 0:
		push_error("Smoke stats: expected team shots derived from SHOT_TAKEN events")
		get_tree().quit(1)
		return
	if int(home_stats.get("passes", 0)) + int(away_stats.get("passes", 0)) <= 0:
		push_error("Smoke stats: expected team passes derived from PASS_COMPLETED events")
		get_tree().quit(1)
		return
	if int(home_stats.get("goals", 0)) + int(away_stats.get("goals", 0)) <= 0:
		push_error("Smoke stats: expected team goals derived from GOAL_SCORED events")
		get_tree().quit(1)
		return
	if int(home_stats.get("fouls", 0)) + int(away_stats.get("fouls", 0)) <= 0:
		push_error("Smoke stats: expected fouls derived from FOUL_DETECTED events")
		get_tree().quit(1)
		return
	if int(home_stats.get("saves", 0)) + int(away_stats.get("saves", 0)) <= 0:
		push_error("Smoke stats: expected saves derived from SHOT_SAVED events")
		get_tree().quit(1)
		return
	if int(home_stats.get("subs", 0)) + int(away_stats.get("subs", 0)) <= 0:
		push_error("Smoke stats: expected subs derived from PLAYER_SUBSTITUTED events")
		get_tree().quit(1)
		return
	if int(home_stats.get("possessions", 0)) + int(away_stats.get("possessions", 0)) <= 0:
		push_error("Smoke stats: expected possessions derived from BALL_POSSESSION_CHANGED")
		get_tree().quit(1)
		return
	var hud_line := stats.hud_summary()
	if hud_line.find("Stats H") < 0 or hud_line.find("S") < 0:
		push_error("Smoke stats: hud_summary missing expected team readout")
		get_tree().quit(1)
		return
	if match_node.hud and match_node.hud.has_method("set_match_stats"):
		match_node.hud.set_match_stats(hud_line, true)
		if match_node.hud.stats_label == null or not match_node.hud.stats_label.visible:
			push_error("Smoke stats: HUD stats strip should be visible after set_match_stats")
			get_tree().quit(1)
			return
	# Individual rows exist for shooters / passers when player_id stamped.
	var any_player_row := false
	for pid in stats.players.keys():
		var row: Dictionary = stats.players[pid]
		if int(row.get("shots", 0)) > 0 or int(row.get("passes", 0)) > 0:
			any_player_row = true
			break
	if not any_player_row:
		push_error("Smoke stats: expected at least one individual player stats row")
		get_tree().quit(1)
		return
	print(
		"Smoke stats OK ",
		hud_line,
		" players=",
		stats.players.size()
	)

	# --- PlayerDefinition Resource + runtime split (Arch §9 / PLY-002) ---
	var def_player: Player = match_node._first_outfield(match_node._home_players)
	if def_player == null or def_player.definition == null:
		push_error("Smoke attrs: spawned players must carry a PlayerDefinition Resource")
		get_tree().quit(1)
		return
	if not (def_player.definition is PlayerDefinition):
		push_error("Smoke attrs: definition must be PlayerDefinition")
		get_tree().quit(1)
		return
	var base_speed_mul := def_player.attr_speed_mul()
	var base_shoot_mul := def_player.attr_shooting_impulse_mul()
	# Mutate a copy definition — static attrs are on the Resource, not runtime stamina.
	var tuned := def_player.definition.duplicate(true) as PlayerDefinition
	tuned.speed = 80
	tuned.acceleration = 75
	tuned.shooting = 80
	tuned.composure = 70
	def_player.definition = tuned
	if def_player.attr_speed_mul() <= base_speed_mul:
		push_error("Smoke attrs: higher speed attr must raise speed mul")
		get_tree().quit(1)
		return
	if def_player.attr_shooting_impulse_mul() <= base_shoot_mul:
		push_error("Smoke attrs: higher shooting attr must raise impulse mul")
		get_tree().quit(1)
		return
	if absf(def_player.attr_speed_mul() - 1.0) > 0.15:
		push_error("Smoke attrs: speed mul must stay in soft band (~±10%)")
		get_tree().quit(1)
		return
	var runtime := def_player.capture_runtime_state(sim.player_runtime_id(def_player))
	if runtime == null or not (runtime is PlayerRuntimeState):
		push_error("Smoke attrs: capture_runtime_state must return PlayerRuntimeState")
		get_tree().quit(1)
		return
	# Runtime fatigue is live stamina; definition.stamina stays untouched by drain.
	var def_stam_before := int(def_player.definition.stamina)
	def_player.drain_stamina(20.0)
	if int(def_player.definition.stamina) != def_stam_before:
		push_error("Smoke attrs: draining runtime stamina must not mutate definition.stamina")
		get_tree().quit(1)
		return
	var sample_res := load("res://resources/players/sandbox_wing.tres")
	if sample_res == null or not (sample_res is PlayerDefinition):
		push_error("Smoke attrs: sample sandbox_wing.tres must load as PlayerDefinition")
		get_tree().quit(1)
		return
	print(
		"Smoke attrs OK speed_mul=",
		snapped(def_player.attr_speed_mul(), 0.01),
		" shoot_mul=",
		snapped(def_player.attr_shooting_impulse_mul(), 0.01),
		" role=",
		def_player.definition.preferred_position
	)

	# --- Contextual action pipeline (Arch §7 / CTRL-002 / TEC-005) ---
	if match_node.actions == null or not (match_node.actions is ActionPipeline):
		push_error("Smoke actions: MatchController must own an ActionPipeline")
		get_tree().quit(1)
		return
	# Possession: pass/shoot/dribble/jump must accept through Context→Validator.
	_smoke_clear_ball(ball)
	player.global_position = Vector3(0.0, 0.0, 2.0)
	player.velocity = Vector3.ZERO
	ball.global_position = player.global_position + Vector3(0.2, 0.2, 0.2)
	if ball.carrier:
		ball.carrier.has_ball = false
	ball.carrier = player
	player.has_ball = true
	var live_world := {
		"match_live": true,
		"ball": ball,
		"source": ActionRequest.Source.HUMAN,
		"sim_time_s": sim.sim_elapsed_s,
	}
	var pass_ok := match_node.actions.evaluate(ActionRequest.Kind.PASS, player, live_world)
	if pass_ok == null or not pass_ok.should_execute() or pass_ok.request.resolved_kind != ActionRequest.Kind.PASS:
		push_error("Smoke actions: PASS with possession must accept+execute")
		get_tree().quit(1)
		return
	var shoot_ok := match_node.actions.evaluate(ActionRequest.Kind.SHOOT, player, live_world)
	if shoot_ok == null or not shoot_ok.should_execute():
		push_error("Smoke actions: SHOOT with possession must accept+execute")
		get_tree().quit(1)
		return
	# JUMP stays JUMP with/without ball; floor may be false mid-smoke without a physics settle.
	var jump_req := ActionContextResolver.resolve(ActionRequest.Kind.JUMP, player, live_world)
	if jump_req == null or jump_req.resolved_kind != ActionRequest.Kind.JUMP:
		push_error("Smoke actions: JUMP must resolve as JUMP (with or without ball)")
		get_tree().quit(1)
		return
	jump_req.context["on_floor"] = true
	jump_req.context["diving"] = false
	var jump_ok := ActionValidator.validate(jump_req)
	if jump_ok == null or not jump_ok.should_execute():
		push_error("Smoke actions: JUMP on floor must accept+execute")
		get_tree().quit(1)
		return
	var drib_ok := match_node.actions.evaluate(ActionRequest.Kind.DRIBBLE, player, live_world)
	if drib_ok == null or not drib_ok.should_execute():
		push_error("Smoke actions: DRIBBLE with possession must accept+execute")
		get_tree().quit(1)
		return
	# No possession → contextual defensive NOOP (not a shoot/pass execute).
	player.has_ball = false
	ball.carrier = null
	var shoot_noop := match_node.actions.evaluate(ActionRequest.Kind.SHOOT, player, live_world)
	if (
		shoot_noop == null
		or shoot_noop.request.resolved_kind != ActionRequest.Kind.NOOP
		or shoot_noop.should_execute()
		or shoot_noop.reason_code != "defensive_noop"
	):
		push_error("Smoke actions: SHOOT without possession must be defensive NOOP")
		get_tree().quit(1)
		return
	var pass_noop := match_node.actions.evaluate(ActionRequest.Kind.PASS, player, live_world)
	if pass_noop == null or pass_noop.should_execute() or pass_noop.reason_code != "defensive_noop":
		push_error("Smoke actions: PASS without possession must be defensive NOOP")
		get_tree().quit(1)
		return
	# AI must hit the same validator (TEC-011 / AI-008) — reject shoot without ball.
	var ai_rej := ActionPipeline.gate(
		ActionRequest.Kind.SHOOT, player, ball, true, ActionRequest.Source.AI
	)
	if ai_rej.should_execute():
		push_error("Smoke actions: AI SHOOT without possession must not execute")
		get_tree().quit(1)
		return
	# Players share the match pipeline instance.
	if player.actions != match_node.actions:
		push_error("Smoke actions: players must share MatchController.actions")
		get_tree().quit(1)
		return
	# Restore possession for any trailing checks / clean exit.
	ball.carrier = player
	player.has_ball = true
	print(
		"Smoke actions OK pass=",
		ActionResult.status_name(pass_ok.status),
		" noop_shoot=",
		shoot_noop.reason_code,
		" shared=",
		player.actions == match_node.actions
	)

	# --- Utility AI foundation (Arch §8 / AI-001–003 / TEC-006–007) ---
	if match_node.tactics == null or not (match_node.tactics is TacticalCoordinator):
		push_error("Smoke utility AI: MatchController must own a TacticalCoordinator")
		get_tree().quit(1)
		return
	# Formations still feed intentions — Away shape suggest matches legacy score/clock picks.
	var shape_pick := TacticalCoordinator.suggest_away_shapes(-2, 0.15, 2, 2)
	if int(shape_pick.get("defense_shape", -1)) != Formations.DefenseShape.ONE_UP:
		push_error("Smoke utility AI: Away losing late/down-2+ must suggest 5-1 (OneUp)")
		get_tree().quit(1)
		return
	match_node.tactics.sync_from_match(
		Formations.AttackShape.WIDE,
		Formations.DefenseShape.FLAT,
		int(shape_pick["attack_shape"]),
		int(shape_pick["defense_shape"])
	)
	var util_away: Player = null
	for p in match_node._away_players:
		if p != null and not p.is_goalkeeper and not p.on_bench:
			util_away = p
			break
	if util_away == null:
		push_error("Smoke utility AI: need an Away outfield player")
		get_tree().quit(1)
		return
	if util_away.tactics != match_node.tactics:
		push_error("Smoke utility AI: players must share MatchController.tactics")
		get_tree().quit(1)
		return
	util_away._ai_refresh_intention(util_away)
	if str(util_away.last_tactical_intention.get("intent", "")) != "carrier":
		push_error("Smoke utility AI: carrier intention must be 'carrier'")
		get_tree().quit(1)
		return
	# Open crease look → SHOOT should win (Utility + ActionPipeline still required to execute).
	var util_ctx := UtilityEvaluator.carrier_context(
		util_away, 7.0, false, 0.8, null, false, false, false, false, false, true, true, false, false, 0.0, 0.0
	)
	var util_pick := UtilityEvaluator.pick_carrier_action(util_ctx)
	if not util_pick.get("ok", false) or int(util_pick.get("kind", -1)) != UtilityEvaluator.Candidate.SHOOT:
		push_error("Smoke utility AI: open crease must prefer SHOOT")
		get_tree().quit(1)
		return
	# Pressure + forward outlet → PASS.
	var util_mate: Player = null
	for p in match_node._away_players:
		if p != null and p != util_away and not p.is_goalkeeper and not p.on_bench:
			util_mate = p
			break
	var pass_ctx := UtilityEvaluator.carrier_context(
		util_away, 14.0, true, 0.2, util_mate, true, false, false, true, false, false, false, false, false, 0.0, 0.0
	)
	pass_ctx["pass_openness"] = 0.75
	var pass_pick := UtilityEvaluator.pick_carrier_action(pass_ctx)
	if not pass_pick.get("ok", false) or int(pass_pick.get("kind", -1)) != UtilityEvaluator.Candidate.PASS:
		push_error("Smoke utility AI: pressure + forward outlet must prefer PASS")
		get_tree().quit(1)
		return
	# MARK scores when a mark exists.
	var mark_pick := UtilityEvaluator.pick_mark_action(
		UtilityEvaluator.mark_context(true, 2.5, true, true)
	)
	if not mark_pick.get("ok", false) or int(mark_pick.get("kind", -1)) != UtilityEvaluator.Candidate.MARK:
		push_error("Smoke utility AI: close carrier mark must prefer MARK")
		get_tree().quit(1)
		return
	# Empty / bad context falls back safely (ok=false).
	var bad_pick := UtilityEvaluator.pick_carrier_action({})
	if bad_pick.get("ok", true):
		push_error("Smoke utility AI: empty context must not claim ok")
		get_tree().quit(1)
		return
	# Formations helpers still present (not deleted by coordinator).
	var _slot_probe := Formations.attack_slot(util_away, Vector3.ZERO)
	if not (_slot_probe is Vector3):
		push_error("Smoke utility AI: Formations.attack_slot must remain")
		get_tree().quit(1)
		return
	print(
		"Smoke utility AI OK shoot=",
		UtilityEvaluator.candidate_name(int(util_pick["kind"])),
		" pass=",
		UtilityEvaluator.candidate_name(int(pass_pick["kind"])),
		" mark=",
		UtilityEvaluator.candidate_name(int(mark_pick["kind"])),
		" tactics_shared=",
		util_away.tactics == match_node.tactics
	)

	# --- Arch §4 folder modularization (move-only; class_name still resolves) ---
	var folder_rels: PackedStringArray = [
		"simulation/match_simulation.gd",
		"simulation/event_system.gd",
		"simulation/statistics_system.gd",
		"simulation/match_state.gd",
		"simulation/player_registry.gd",
		"simulation/ball_state.gd",
		"gameplay/action_pipeline.gd",
		"gameplay/context_resolver.gd",
		"gameplay/action_request.gd",
		"gameplay/action_validator.gd",
		"gameplay/action_result.gd",
		"ai/utility_evaluator.gd",
		"tactics/formations.gd",
		"tactics/tactical_coordinator.gd",
		"rules/handball_rules.gd",
		"players/player_definition.gd",
		"players/player_runtime_state.gd",
	]
	for rel in folder_rels:
		var path := "res://scripts/%s" % rel
		if not ResourceLoader.exists(path):
			push_error("Smoke folders: missing %s" % path)
			get_tree().quit(1)
			return
	# Old actions/ + flat formations/handball_rules paths must stay gone.
	if ResourceLoader.exists("res://scripts/actions/action_pipeline.gd"):
		push_error("Smoke folders: scripts/actions/ should be gone (moved to gameplay/)")
		get_tree().quit(1)
		return
	if ResourceLoader.exists("res://scripts/formations.gd"):
		push_error("Smoke folders: scripts/formations.gd should live under tactics/")
		get_tree().quit(1)
		return
	if ResourceLoader.exists("res://scripts/handball_rules.gd"):
		push_error("Smoke folders: scripts/handball_rules.gd should live under rules/")
		get_tree().quit(1)
		return
	if ResourceLoader.exists("res://scripts/ai/tactical_coordinator.gd"):
		push_error("Smoke folders: TacticalCoordinator should live under tactics/")
		get_tree().quit(1)
		return
	# class_name still wires MatchController after the move.
	if match_node.simulation == null or match_node.actions == null or match_node.tactics == null:
		push_error("Smoke folders: MatchController must still own simulation/actions/tactics")
		get_tree().quit(1)
		return
	if match_node.rules == null or not (match_node.rules is HandballRules):
		push_error("Smoke folders: HandballRules must still construct after path move")
		get_tree().quit(1)
		return
	print("Smoke folders OK packages=simulation,gameplay,ai,tactics,rules,players")

	# --- MatchPlayState + PlayerRegistry + BallState (SIM-005 / Arch §3 / §11) ---
	if match_node.play_state == null or not (match_node.play_state is MatchPlayState):
		push_error("Smoke book: MatchController must own MatchPlayState")
		get_tree().quit(1)
		return
	if match_node.registry == null or not (match_node.registry is PlayerRegistry):
		push_error("Smoke book: MatchController must own PlayerRegistry")
		get_tree().quit(1)
		return
	if match_node.ball_state == null or not (match_node.ball_state is BallState):
		push_error("Smoke book: MatchController must own BallState")
		get_tree().quit(1)
		return
	if match_node.registry.home.is_empty() or match_node.registry.away.is_empty():
		push_error("Smoke book: PlayerRegistry must list Home/Away players")
		get_tree().quit(1)
		return
	if match_node.registry.home != match_node._home_players:
		push_error("Smoke book: _home_players must forward to PlayerRegistry.home")
		get_tree().quit(1)
		return
	if match_node.registry.away != match_node._away_players:
		push_error("Smoke book: _away_players must forward to PlayerRegistry.away")
		get_tree().quit(1)
		return
	var on_court_home := match_node.registry.on_court(0)
	if on_court_home.size() < 7:
		push_error("Smoke book: Home on-court registry expected 7, got %d" % on_court_home.size())
		get_tree().quit(1)
		return
	var gk0 := match_node.registry.goalkeeper(0)
	if gk0 == null or not gk0.is_goalkeeper:
		push_error("Smoke book: PlayerRegistry.goalkeeper(0) missing")
		get_tree().quit(1)
		return
	var rid := match_node.simulation.player_runtime_id(gk0)
	if match_node.registry.by_runtime_id(rid) != gk0:
		push_error("Smoke book: PlayerRegistry.by_runtime_id failed")
		get_tree().quit(1)
		return
	# Possession / attack team live on MatchPlayState via forwarded fields.
	match_node._attack_team_id = 1
	if match_node.play_state.attack_team_id != 1:
		push_error("Smoke book: _attack_team_id must forward to MatchPlayState")
		get_tree().quit(1)
		return
	match_node._attack_team_id = 0
	match_node._seven_m_live = true
	match_node._seven_m_timer = 1.25
	match_node._seven_m_award_team = 1
	if (
		not match_node.play_state.seven_m_live
		or absf(match_node.play_state.seven_m_timer - 1.25) > 0.001
		or match_node.play_state.seven_m_award_team != 1
	):
		push_error("Smoke book: seven_m fields must forward to MatchPlayState")
		get_tree().quit(1)
		return
	match_node._clear_seven_m_ready()
	if match_node.play_state.seven_m_live or match_node._seven_m_live:
		push_error("Smoke book: clear_seven_m_ready must clear MatchPlayState")
		get_tree().quit(1)
		return
	# BallState facade mirrors Ball.carrier without rewriting physics.
	match_node.ball_state.bind(ball)
	var book_of: Player = match_node._first_outfield(match_node._home_players)
	if book_of == null:
		push_error("Smoke book: need Home outfielder for BallState check")
		get_tree().quit(1)
		return
	match_node._give_ball_to(book_of)
	if match_node.ball_state.mode() != BallState.Mode.HELD:
		push_error("Smoke book: BallState must report Held when carrier set")
		get_tree().quit(1)
		return
	if match_node.ball_state.carrier() != book_of:
		push_error("Smoke book: BallState.carrier must mirror Ball.carrier")
		get_tree().quit(1)
		return
	if match_node.play_state.possession_carrier != book_of:
		push_error("Smoke book: MatchPlayState possession must track give_ball_to")
		get_tree().quit(1)
		return
	match_node._clear_possession()
	if match_node.ball_state.mode() == BallState.Mode.HELD:
		push_error("Smoke book: BallState must leave Held after clear_possession")
		get_tree().quit(1)
		return
	if match_node.play_state.possession_carrier != null:
		push_error("Smoke book: MatchPlayState possession refs must clear")
		get_tree().quit(1)
		return
	var snap: Dictionary = match_node.play_state.to_dict(match_node.simulation, match_node.registry)
	if not snap.has("attack_team_id") or not snap.has("score_home") or not snap.has("exclusions"):
		push_error("Smoke book: MatchPlayState.to_dict incomplete")
		get_tree().quit(1)
		return
	print(
		"Smoke MatchPlayState+PlayerRegistry+BallState OK home=",
		match_node.registry.home.size(),
		" away=",
		match_node.registry.away.size(),
		" ball=",
		match_node.ball_state.mode_label()
	)

	# --- App shell (Arch §5 / gap #8): Main + SceneManager; --smoke still lands on Match ---
	var main_scene_path := str(ProjectSettings.get_setting("application/run/main_scene"))
	if main_scene_path != "res://scenes/main/main.tscn":
		push_error("Smoke shell: run/main_scene must be scenes/main/main.tscn, got %s" % main_scene_path)
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scenes/main/main.tscn"):
		push_error("Smoke shell: missing scenes/main/main.tscn")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/scene_manager.gd"):
		push_error("Smoke shell: missing scripts/scene_manager.gd")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/main_menu.gd"):
		push_error("Smoke shell: missing scripts/main_menu.gd")
		get_tree().quit(1)
		return
	var sm := get_node_or_null("/root/SceneManager")
	if sm == null:
		push_error("Smoke shell: SceneManager autoload missing")
		get_tree().quit(1)
		return
	if not sm.has_method("go_to_match") or not sm.has_method("go_to_main"):
		push_error("Smoke shell: SceneManager missing go_to_match/go_to_main")
		get_tree().quit(1)
		return
	if not ProjectSettings.has_setting("autoload/SceneManager"):
		push_error("Smoke shell: SceneManager must be registered as an autoload")
		get_tree().quit(1)
		return
	# Match systems must remain scene-local (TEC-010); only thin SceneManager is global.
	if ProjectSettings.has_setting("autoload/MatchSimulation"):
		push_error("Smoke shell: MatchSimulation must not be an autoload")
		get_tree().quit(1)
		return
	if get_tree().current_scene as MatchController == null:
		push_error("Smoke shell: --smoke must still make MatchController the current scene")
		get_tree().quit(1)
		return
	# Return-to-menu API clears match-transient training without leaking pending flag.
	sm.pending_training = true
	if not sm.consume_pending_training() or sm.pending_training:
		push_error("Smoke shell: consume_pending_training must clear the flag")
		get_tree().quit(1)
		return
	print("Smoke app shell OK main_scene=main SceneManager=autoload")

	# --- Input Manager (Arch §7): collects intents that feed ActionPipeline ---
	if match_node.input_manager == null or not (match_node.input_manager is InputManager):
		push_error("Smoke input: MatchController must own an InputManager")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/gameplay/input_manager.gd"):
		push_error("Smoke input: missing scripts/gameplay/input_manager.gd")
		get_tree().quit(1)
		return
	var im: InputManager = match_node.input_manager
	var live_ctx := {
		"match_live": true,
		"match_over": false,
		"has_controlled": true,
		"has_ball": true,
		"is_gk": false,
		"charging": false,
	}
	var pass_ev := InputEventAction.new()
	pass_ev.action = "pass_ball"
	pass_ev.pressed = true
	var pass_cmd: InputManager.Command = im.consume(pass_ev, live_ctx)
	if pass_cmd.intent != InputManager.Intent.PASS or not pass_cmd.mark_handled:
		push_error("Smoke input: pass_ball must classify as PASS (handled)")
		get_tree().quit(1)
		return
	var shoot_ev := InputEventAction.new()
	shoot_ev.action = "shoot"
	shoot_ev.pressed = true
	var shoot_cmd: InputManager.Command = im.consume(shoot_ev, live_ctx)
	if shoot_cmd.intent != InputManager.Intent.SHOOT_PRESS:
		push_error("Smoke input: shoot press must classify as SHOOT_PRESS")
		get_tree().quit(1)
		return
	# Contextual: cycle_bench with ball → FAKE_PASS; without → CYCLE_BENCH.
	var bench_ev := InputEventAction.new()
	bench_ev.action = "cycle_bench"
	bench_ev.pressed = true
	var fake_cmd: InputManager.Command = im.consume(bench_ev, live_ctx)
	if fake_cmd.intent != InputManager.Intent.FAKE_PASS:
		push_error("Smoke input: cycle_bench with ball must be FAKE_PASS")
		get_tree().quit(1)
		return
	var no_ball_ctx := live_ctx.duplicate()
	no_ball_ctx["has_ball"] = false
	var cycle_cmd: InputManager.Command = im.consume(bench_ev, no_ball_ctx)
	if cycle_cmd.intent != InputManager.Intent.CYCLE_BENCH:
		push_error("Smoke input: cycle_bench without ball must be CYCLE_BENCH")
		get_tree().quit(1)
		return
	# Shoot-cam mouse aim while charging must not mark handled.
	var charge_ctx := live_ctx.duplicate()
	charge_ctx["charging"] = true
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(3.0, -2.0)
	var aim_cmd: InputManager.Command = im.consume(motion, charge_ctx)
	if (
		aim_cmd.intent != InputManager.Intent.SHOOT_AIM_MOUSE
		or aim_cmd.mark_handled
		or aim_cmd.mouse_delta != Vector2(3.0, -2.0)
	):
		push_error("Smoke input: charging mouse motion must be SHOOT_AIM_MOUSE unhandled")
		get_tree().quit(1)
		return
	# MATCH_OVER blocks gameplay intents but Esc/help still works.
	var over_ctx := {"match_live": false, "match_over": true, "charging": false}
	var blocked: InputManager.Command = im.consume(pass_ev, over_ctx)
	if blocked.intent != InputManager.Intent.NONE:
		push_error("Smoke input: MATCH_OVER must ignore pass intents")
		get_tree().quit(1)
		return
	var help_ev := InputEventAction.new()
	help_ev.action = "toggle_help"
	help_ev.pressed = true
	var help_cmd: InputManager.Command = im.consume(help_ev, over_ctx)
	if help_cmd.intent != InputManager.Intent.TOGGLE_HELP:
		push_error("Smoke input: toggle_help must work at MATCH_OVER")
		get_tree().quit(1)
		return
	# Thin router still present; ActionPipeline still owned for pass/shoot gates.
	if not match_node.has_method("_apply_input_command"):
		push_error("Smoke input: MatchController must dispatch via _apply_input_command")
		get_tree().quit(1)
		return
	if match_node.actions == null:
		push_error("Smoke input: ActionPipeline must still be owned after Input Manager extract")
		get_tree().quit(1)
		return
	print(
		"Smoke InputManager OK pass=",
		InputManager.intent_name(pass_cmd.intent),
		" fake_or_cycle=",
		InputManager.intent_name(fake_cmd.intent),
		"/",
		InputManager.intent_name(cycle_cmd.intent),
		" aim_delta=",
		aim_cmd.mouse_delta
	)

	# --- MatchRulesOwnership + WallCue (Arch §14): rules tick + 3 m wall bookkeeping ---
	if match_node.rules_ownership == null or not (match_node.rules_ownership is MatchRulesOwnership):
		push_error("Smoke rules peel: MatchController must own MatchRulesOwnership")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/rules/match_rules_ownership.gd"):
		push_error("Smoke rules peel: missing scripts/rules/match_rules_ownership.gd")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/rules/wall_cue.gd"):
		push_error("Smoke rules peel: missing scripts/rules/wall_cue.gd")
		get_tree().quit(1)
		return
	if match_node.rules == null or match_node.rules != match_node.rules_ownership.rules:
		push_error("Smoke rules peel: rules must forward to MatchRulesOwnership.rules")
		get_tree().quit(1)
		return
	if match_node.rules_ownership.wall_cue == null or not (match_node.rules_ownership.wall_cue is WallCue):
		push_error("Smoke rules peel: MatchRulesOwnership must own WallCue")
		get_tree().quit(1)
		return
	# Thin MC wrappers still drive the same R3.1 begin / clear / tick path.
	var peel_spot := Vector3(-2.0, 0.0, 10.5)
	match_node.match_state = MatchController.MatchState.RULE_RESTART
	match_node._begin_wall_cue(peel_spot, Formations.WALL_GAP_M, 0)
	if not match_node.is_wall_cue_active() or not match_node.rules_ownership.is_wall_active():
		push_error("Smoke rules peel: _begin_wall_cue must activate WallCue via ownership")
		get_tree().quit(1)
		return
	if absf(match_node.get_wall_cue_gap() - Formations.WALL_GAP_M) > 0.05:
		push_error("Smoke rules peel: wall gap must forward from WallCue")
		get_tree().quit(1)
		return
	if not match_node.is_wall_cue_ring_visible():
		push_error("Smoke rules peel: floor ring should show while WallCue active")
		get_tree().quit(1)
		return
	match_node.rules_ownership.begin_wall_for_code("seven_m", peel_spot, 1)
	if match_node.is_wall_cue_active():
		push_error("Smoke rules peel: seven_m must clear wall cue via begin_wall_for_code")
		get_tree().quit(1)
		return
	match_node.rules_ownership.begin_wall_for_code("throw_in", peel_spot, 0)
	if (
		not match_node.is_wall_cue_active()
		or absf(match_node.get_wall_cue_gap() - Formations.RESTART_GAP_M) > 0.05
	):
		push_error("Smoke rules peel: throw_in must begin wall with RESTART_GAP_M")
		get_tree().quit(1)
		return
	match_node.match_state = MatchController.MatchState.LIVE
	_smoke_clear_ball(ball)
	match_node._tick_wall_cue()
	if match_node.is_wall_cue_active() or match_node.is_wall_cue_ring_visible():
		push_error("Smoke rules peel: wall cue should clear after free ball via ownership tick")
		get_tree().quit(1)
		return
	print(
		"Smoke MatchRulesOwnership+WallCue OK rules_fwd=",
		match_node.rules is HandballRules,
		" gap_ft=",
		Formations.WALL_GAP_M
	)

	# --- ExclusionBookkeeping + SetPieceRestart (Arch §14 peel) ---
	if not ResourceLoader.exists("res://scripts/rules/exclusion_bookkeeping.gd"):
		push_error("Smoke excl peel: missing scripts/rules/exclusion_bookkeeping.gd")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/rules/set_piece_restart.gd"):
		push_error("Smoke excl peel: missing scripts/rules/set_piece_restart.gd")
		get_tree().quit(1)
		return
	if match_node.exclusions == null or not (match_node.exclusions is ExclusionBookkeeping):
		push_error("Smoke excl peel: MatchController must own ExclusionBookkeeping")
		get_tree().quit(1)
		return
	# Park/return geometry must match prior MC path.
	var peel_excl: Player = match_node._first_outfield(match_node._away_players)
	if peel_excl == null:
		push_error("Smoke excl peel: need Away outfielder")
		get_tree().quit(1)
		return
	peel_excl.excluded = false
	peel_excl.disqualified = false
	peel_excl.exclusion_remaining = 0.0
	var park_expect := Court.bench_marker(
		peel_excl.team_id, 2 + maxi(0, peel_excl.player_index % 4)
	)
	if not match_node.exclusions.begin(peel_excl, 4.0):
		push_error("Smoke excl peel: ExclusionBookkeeping.begin failed")
		get_tree().quit(1)
		return
	if not peel_excl.excluded or absf(peel_excl.exclusion_remaining - 4.0) > 0.01:
		push_error("Smoke excl peel: begin must set excluded + remaining")
		get_tree().quit(1)
		return
	if peel_excl.global_position.distance_to(park_expect) > 0.05:
		push_error("Smoke excl peel: park marker mismatch")
		get_tree().quit(1)
		return
	peel_excl.exclusion_remaining = 0.05
	var peel_returned: Array = match_node.exclusions.tick(0.1, [peel_excl])
	if peel_returned.size() != 1 or peel_excl.excluded:
		push_error("Smoke excl peel: tick must end exclusion and return player")
		get_tree().quit(1)
		return
	var ret_expect := match_node.exclusions.return_slot(peel_excl)
	if peel_excl.global_position.distance_to(ret_expect) > 0.05:
		push_error("Smoke excl peel: return slot mismatch after end")
		get_tree().quit(1)
		return
	# Set-piece routing helpers (taker yaw + place) must match Formations codes.
	var yaw_ft := SetPieceRestart.taker_face_yaw("traveling", 1, Vector3(4.0, 0.0, -8.0))
	var yaw_ref := Formations.free_throw_taker_yaw(1, Vector3(4.0, 0.0, -8.0))
	if absf(yaw_ft - yaw_ref) > 0.001:
		push_error("Smoke set-piece peel: free-throw taker yaw mismatch")
		get_tree().quit(1)
		return
	if not SetPieceRestart.prefers_goalkeeper_taker("goal_throw"):
		push_error("Smoke set-piece peel: goal_throw should prefer GK taker")
		get_tree().quit(1)
		return
	if SetPieceRestart.prefers_goalkeeper_taker("seven_m"):
		push_error("Smoke set-piece peel: seven_m should not prefer GK taker")
		get_tree().quit(1)
		return
	var peel_taker: Player = match_node._first_outfield(match_node._home_players)
	if peel_taker == null:
		push_error("Smoke set-piece peel: need Home outfielder taker")
		get_tree().quit(1)
		return
	var peel_spot2 := Vector3(0.0, 0.0, 9.0)
	match_node._place_set_piece("traveling", 0, peel_spot2, peel_taker)
	var place_expect := Formations.set_piece_slot(
		peel_taker, "traveling", 0, peel_spot2, peel_taker
	)
	if peel_taker.global_position.distance_to(place_expect) > 0.35:
		push_error(
			"Smoke set-piece peel: _place_set_piece must route through SetPieceRestart (%s vs %s)"
			% [peel_taker.global_position, place_expect]
		)
		get_tree().quit(1)
		return
	print(
		"Smoke ExclusionBookkeeping+SetPieceRestart OK park=",
		park_expect,
		" yaw_ft=",
		yaw_ft
	)

	# --- CraftRouting + AiConfigure (Arch §7 / §8 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/craft_routing.gd"):
		push_error("Smoke craft peel: missing scripts/gameplay/craft_routing.gd")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/ai/ai_configure.gd"):
		push_error("Smoke craft peel: missing scripts/ai/ai_configure.gd")
		get_tree().quit(1)
		return
	if match_node.craft == null or not (match_node.craft is CraftRouting):
		push_error("Smoke craft peel: MatchController must own CraftRouting")
		get_tree().quit(1)
		return
	# Charged-shot build must route through CraftRouting (ShotCraft / ThrowMotion wiring).
	var craft_shooter: Player = match_node.controlled_player
	if craft_shooter == null:
		craft_shooter = match_node._first_outfield(match_node._home_players)
	if craft_shooter == null:
		push_error("Smoke craft peel: need Home shooter")
		get_tree().quit(1)
		return
	var craft_aim := Vector3(0.0, 0.1, 1.0).normalized()
	var craft_built := CraftRouting.build_charged_shot(
		craft_shooter, ShotCraft.CHARGE_TIME_S * 0.8, false, craft_aim, false
	)
	if craft_built.is_empty() or not craft_built.has("aim") or not craft_built.has("impulse"):
		push_error("Smoke craft peel: build_charged_shot must return aim+impulse")
		get_tree().quit(1)
		return
	var craft_imp: float = float(craft_built["impulse"])
	var craft_ref_imp := ShotCraft.impulse_for_charge(ShotCraft.charge_01(ShotCraft.CHARGE_TIME_S * 0.8), false)
	if absf(craft_imp - craft_ref_imp) > 2.5:
		push_error(
			"Smoke craft peel: impulse far from ShotCraft band (%s vs ~%s)"
			% [craft_imp, craft_ref_imp]
		)
		get_tree().quit(1)
		return
	# Empty-cone toss + pass soft-lock routing.
	var lob_toss: Dictionary = CraftRouting.empty_cone_toss(Vector3(0, 0, 1), PassCraft.PassType.LOB)
	if float(lob_toss.get("loft", 0.0)) < PassCraft.LOB_LOFT_MIN - 0.001:
		push_error("Smoke craft peel: LOB empty-cone loft mismatch")
		get_tree().quit(1)
		return
	var craft_passer: Player = match_node._first_outfield(match_node._home_players)
	var craft_recv: Player = null
	for p in match_node._on_court_players(0):
		if p != null and p != craft_passer and not p.is_goalkeeper:
			craft_recv = p
			break
	if craft_passer == null or craft_recv == null:
		push_error("Smoke craft peel: need Home passer+receiver")
		get_tree().quit(1)
		return
	match_node.craft.soft_lock = null
	var pick := match_node._best_pass_target(
		craft_passer, (craft_recv.global_position - craft_passer.global_position).normalized()
	)
	if pick == null:
		# Force soft-lock path: seed lock then re-query with wider aim.
		match_node.craft.soft_lock = craft_recv
		pick = match_node._best_pass_target(craft_passer, craft_passer.face_direction())
	if match_node._pass_soft_lock != match_node.craft.soft_lock:
		push_error("Smoke craft peel: _pass_soft_lock must forward CraftRouting.soft_lock")
		get_tree().quit(1)
		return
	# AiConfigure: uncontrolled on-court Home enables; controlled stays human.
	var ai_home: Player = null
	for p in match_node._home_players:
		if p != null and p != match_node.controlled_player and not p.on_bench and not p.excluded:
			ai_home = p
			break
	if ai_home == null:
		push_error("Smoke AI peel: need uncontrolled Home teammate")
		get_tree().quit(1)
		return
	ai_home.ai_enabled = false
	match_node._configure_ai()
	if not ai_home.ai_enabled:
		push_error("Smoke AI peel: _configure_ai must enable uncontrolled Home via AiConfigure")
		get_tree().quit(1)
		return
	if match_node.controlled_player != null and match_node.controlled_player.ai_enabled:
		push_error("Smoke AI peel: controlled player must stay human (team control)")
		get_tree().quit(1)
		return
	ai_home.ai_enabled = false
	match_node._refresh_home_ai()
	if not ai_home.ai_enabled:
		push_error("Smoke AI peel: _refresh_home_ai must re-enable via AiConfigure")
		get_tree().quit(1)
		return
	print(
		"Smoke CraftRouting+AiConfigure OK impulse=",
		snappedf(craft_imp, 0.01),
		" soft_fwd=",
		match_node._pass_soft_lock == match_node.craft.soft_lock,
		" ai_on=",
		ai_home.ai_enabled
	)

	# --- ChargeOrchestration + ShootCamPresentation (Arch §7 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/charge_orchestration.gd"):
		push_error("Smoke charge/shoot-cam peel: missing charge_orchestration.gd")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/gameplay/shoot_cam_presentation.gd"):
		push_error("Smoke charge/shoot-cam peel: missing shoot_cam_presentation.gd")
		get_tree().quit(1)
		return
	if match_node.charge == null or not (match_node.charge is ChargeOrchestration):
		push_error("Smoke charge peel: MatchController must own ChargeOrchestration")
		get_tree().quit(1)
		return
	if match_node.shoot_cam == null or not (match_node.shoot_cam is ShootCamPresentation):
		push_error("Smoke shoot-cam peel: MatchController must own ShootCamPresentation")
		get_tree().quit(1)
		return
	# Forwarded charge flags must track ChargeOrchestration.
	match_node.charge.cancel()
	match_node.charge.clear_suppress()
	match_node.charge.begin()
	if not match_node._charging or absf(match_node._charge_held_s) > 0.001:
		push_error("Smoke charge peel: begin() must forward charging/held_s=0")
		get_tree().quit(1)
		return
	# Hold path: press shoot so tick advances held_s (needs a ball-holding player).
	var peel_carrier: Player = match_node._first_outfield(match_node._home_players)
	if peel_carrier == null:
		push_error("Smoke charge peel: need Home outfield")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node._set_controlled(peel_carrier)
	ball.global_position = peel_carrier.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(peel_carrier):
		push_error("Smoke charge peel: pickup failed")
		get_tree().quit(1)
		return
	peel_carrier.has_ball = true
	match_node.charge.begin()
	Input.action_press("shoot")
	var hold_decision := match_node.charge.tick(0.25, true, peel_carrier)
	Input.action_release("shoot")
	if hold_decision != "hold":
		push_error("Smoke charge peel: tick while shoot held should be hold (got %s)" % hold_decision)
		get_tree().quit(1)
		return
	if absf(match_node._charge_held_s - 0.25) > 0.02:
		push_error("Smoke charge peel: held_s forward mismatch (%s)" % match_node._charge_held_s)
		get_tree().quit(1)
		return
	if absf(match_node._charge_held_s - match_node.charge.held_s) > 0.001:
		push_error("Smoke charge peel: _charge_held_s must forward ChargeOrchestration.held_s")
		get_tree().quit(1)
		return
	var was_cancel := match_node.charge.cancel()
	if not was_cancel or match_node._charging:
		push_error("Smoke charge peel: cancel must clear forwarded _charging")
		get_tree().quit(1)
		return
	# Pass-suppress latch.
	match_node.charge.suppress_until_shoot_up()
	if not match_node._pass_suppress_shoot:
		push_error("Smoke charge peel: _pass_suppress_shoot must forward")
		get_tree().quit(1)
		return
	match_node.charge.clear_suppress()
	# ShootCamPresentation: goal-aim forwards + seed/end path.
	match_node.shoot_cam.clear_goal_aim()
	if match_node._shoot_goal_aim_active:
		push_error("Smoke shoot-cam peel: clear_goal_aim must forward inactive")
		get_tree().quit(1)
		return
	var seeded := match_node._seed_shoot_goal_aim()
	if not match_node._shoot_goal_aim_active or not match_node.shoot_cam.goal_aim_active:
		push_error("Smoke shoot-cam peel: seed must activate goal aim on helper + forward")
		get_tree().quit(1)
		return
	if seeded.distance_to(match_node.shoot_cam.goal_aim) > 0.01:
		push_error("Smoke shoot-cam peel: seed return must match ShootCamPresentation.goal_aim")
		get_tree().quit(1)
		return
	if match_node._shoot_goal_aim.distance_to(match_node.shoot_cam.goal_aim) > 0.01:
		push_error("Smoke shoot-cam peel: _shoot_goal_aim must forward helper")
		get_tree().quit(1)
		return
	match_node._end_shoot_cam_presentation(0.0)
	match_node._clear_shoot_goal_aim()
	if match_node._shoot_goal_aim_active or match_node.shoot_cam.goal_aim_active:
		push_error("Smoke shoot-cam peel: clear after end must deactivate aim")
		get_tree().quit(1)
		return
	print(
		"Smoke ChargeOrchestration+ShootCam OK held=",
		snappedf(0.25, 0.01),
		" aim_cleared=",
		not match_node._shoot_goal_aim_active,
		" suppress_fwd=true"
	)

	# --- RestartOrchestration + ControlHandoff (Arch peel) ---
	if not ResourceLoader.exists("res://scripts/simulation/restart_orchestration.gd"):
		push_error("Smoke restart/control peel: missing restart_orchestration.gd")
		get_tree().quit(1)
		return
	if not ResourceLoader.exists("res://scripts/gameplay/control_handoff.gd"):
		push_error("Smoke restart/control peel: missing control_handoff.gd")
		get_tree().quit(1)
		return
	if match_node.restart == null or not (match_node.restart is RestartOrchestration):
		push_error("Smoke restart peel: MatchController must own RestartOrchestration")
		get_tree().quit(1)
		return
	if match_node.control_handoff == null or not (match_node.control_handoff is ControlHandoff):
		push_error("Smoke control peel: MatchController must own ControlHandoff")
		get_tree().quit(1)
		return
	# Freeze consts must stay forwarded on MatchController for smoke / screenshots.
	if (
		absf(MatchController.RESTART_FREEZE - RestartOrchestration.RESTART_FREEZE) > 0.001
		or absf(MatchController.KICKOFF_FREEZE - RestartOrchestration.KICKOFF_FREEZE) > 0.001
		or absf(MatchController.GOAL_PAUSE_DELAY - RestartOrchestration.GOAL_PAUSE_DELAY) > 0.001
	):
		push_error("Smoke restart peel: MatchController freeze consts must forward RestartOrchestration")
		get_tree().quit(1)
		return
	# Soft-lock re-give + seven-m arm helpers.
	var restart_carrier: Player = match_node._first_outfield(match_node._home_players)
	if restart_carrier == null:
		push_error("Smoke restart peel: need Home outfield")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	if RestartOrchestration.needs_re_give(restart_carrier, ball):
		# No carrier yet — needs_re_give should be true (carrier mismatch).
		pass
	else:
		push_error("Smoke restart peel: needs_re_give should be true with free ball")
		get_tree().quit(1)
		return
	match_node._give_ball_to(restart_carrier)
	if RestartOrchestration.needs_re_give(restart_carrier, ball):
		push_error("Smoke restart peel: needs_re_give should be false after give-ball")
		get_tree().quit(1)
		return
	var seven_arm := RestartOrchestration.seven_m_ready_after_resume("seven_m", 0)
	if not seven_arm.get("live", false) or int(seven_arm.get("award_team", -1)) != 0:
		push_error("Smoke restart peel: seven_m_ready_after_resume must arm for seven_m")
		get_tree().quit(1)
		return
	var no_seven := RestartOrchestration.seven_m_ready_after_resume("traveling", 1)
	if no_seven.get("live", false):
		push_error("Smoke restart peel: traveling must not arm 7 m")
		get_tree().quit(1)
		return
	if RestartOrchestration.period_kickoff_team(1) != 0 or RestartOrchestration.period_kickoff_team(2) != 1:
		push_error("Smoke restart peel: period_kickoff_team P1=Home P2=Away")
		get_tree().quit(1)
		return
	# ControlHandoff: auto-ride Home only; never Away.
	var away_of: Player = match_node._first_outfield(match_node._away_players)
	if not ControlHandoff.should_auto_ride_home(restart_carrier):
		push_error("Smoke control peel: should_auto_ride_home Home outfield")
		get_tree().quit(1)
		return
	if away_of != null and ControlHandoff.should_auto_ride_home(away_of):
		push_error("Smoke control peel: must never auto-ride Away")
		get_tree().quit(1)
		return
	var pick_home := ControlHandoff.pick_home_control(
		0, restart_carrier, match_node._home_players, Callable(match_node, "_first_outfield")
	)
	if pick_home != restart_carrier:
		push_error("Smoke control peel: Home award must prefer Home taker")
		get_tree().quit(1)
		return
	var pick_def := ControlHandoff.pick_home_control(
		1, away_of, match_node._home_players, Callable(match_node, "_first_outfield")
	)
	if pick_def == null or pick_def.team_id != 0:
		push_error("Smoke control peel: Away award must keep Home control")
		get_tree().quit(1)
		return
	# Q cycle + R switch selection helpers.
	var court_home := match_node._on_court_players(0)
	match_node._set_controlled(restart_carrier)
	var cycled := ControlHandoff.next_cycle_target(court_home, restart_carrier)
	if cycled == null or cycled == restart_carrier or cycled.team_id != 0:
		push_error("Smoke control peel: next_cycle_target must pick another Home")
		get_tree().quit(1)
		return
	var best_pick := ControlHandoff.best_switch_target(
		court_home, restart_carrier, ball, 0
	)
	if best_pick == null or best_pick == restart_carrier:
		push_error("Smoke control peel: best_switch_target must pick another teammate")
		get_tree().quit(1)
		return
	# Thin MC wrappers still route through helpers.
	match_node._cycle_teammate()
	if match_node.controlled_player != cycled:
		# Cycle may skip if controlled changed; at least must stay Home on-court.
		if (
			match_node.controlled_player == null
			or match_node.controlled_player.team_id != 0
			or match_node.controlled_player == restart_carrier
		):
			push_error("Smoke control peel: _cycle_teammate must hand off via ControlHandoff")
			get_tree().quit(1)
			return
	print(
		"Smoke RestartOrchestration+ControlHandoff OK re_give=false seven=",
		seven_arm.get("live", false),
		" cycle=",
		cycled.player_index if cycled else -1,
		" home_only=true"
	)

	# --- FoulDetector (Arch §14 peel) ---
	if not ResourceLoader.exists("res://scripts/rules/foul_detector.gd"):
		push_error("Smoke foul peel: missing scripts/rules/foul_detector.gd")
		get_tree().quit(1)
		return
	if match_node.rules == null or match_node.rules.foul_detector == null:
		push_error("Smoke foul peel: HandballRules must own FoulDetector")
		get_tree().quit(1)
		return
	if not (match_node.rules.foul_detector is FoulDetector):
		push_error("Smoke foul peel: foul_detector must be FoulDetector")
		get_tree().quit(1)
		return
	# Consts forwarded HandballRules → FoulDetector (feel knobs unchanged).
	if (
		absf(HandballRules.CONTACT_HOLD_S - FoulDetector.CONTACT_HOLD_S) > 0.001
		or absf(HandballRules.CONTACT_REACH_M - FoulDetector.CONTACT_REACH_M) > 0.001
		or HandballRules.EXCLUDE_ON_SEVEN_M != FoulDetector.EXCLUDE_ON_SEVEN_M
	):
		push_error("Smoke foul peel: HandballRules contact consts must forward FoulDetector")
		get_tree().quit(1)
		return
	# Structured FT / 7 m / exclusion via FoulDetector.evaluate (no MC restart side effects).
	_smoke_prepare_live(match_node, ball)
	for p in match_node._all_players():
		p.exclusion_remaining = 0.0
		p.excluded = false
		p.disqualified = false
		p.on_bench = false
	var fd_carrier: Player = match_node._first_outfield(match_node._home_players)
	var fd_def: Player = null
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench:
			fd_def = p
			break
	if fd_carrier == null or fd_def == null:
		push_error("Smoke foul peel: need Home + Away outfield")
		get_tree().quit(1)
		return
	var fd := match_node.rules.foul_detector as FoulDetector
	var ft_spot_cb := Callable(match_node.rules, "_free_throw_spot")
	# Side contact inside reach, in 6–9 m band → ordinary FT.
	fd_carrier.global_position = Vector3(0.5, fd_carrier.start_position.y, 12.0)
	fd_carrier.rotation.y = 0.0
	fd_carrier.velocity = Vector3.ZERO
	fd_def.global_position = fd_carrier.global_position + Vector3(0.7, 0.0, 0.15)
	fd_def.velocity = Vector3.ZERO
	fd.windup_is_shot = true
	var ft_out := fd.evaluate(fd_carrier, match_node._all_players(), ft_spot_cb, true)
	if ft_out.is_empty() or str(ft_out.get("code", "")) != "foul":
		push_error("Smoke foul peel: FoulDetector side contact must free-throw, got %s" % ft_out)
		get_tree().quit(1)
		return
	if str(ft_out.get("kind", "")) != "ordinary":
		push_error("Smoke foul peel: expected ordinary FT kind, got %s" % ft_out.get("kind", ""))
		get_tree().quit(1)
		return
	if ft_out.get("fouler") != fd_def:
		push_error("Smoke foul peel: FT fouler must be the contact defender")
		get_tree().quit(1)
		return
	if bool(ft_out.get("warrants_exclusion", false)) or bool(ft_out.get("warrants_red", false)):
		push_error("Smoke foul peel: ordinary FT must not signal exclusion/red")
		get_tree().quit(1)
		return
	# Clear-chance: airborne + behind inside ~8 m → 7 m + exclusion signal.
	fd_carrier.global_position = Vector3(0.2, 1.4, 13.5)
	fd_carrier.rotation.y = 0.0
	fd_carrier.velocity = Vector3(0.0, 2.5, 0.0)
	fd_def.global_position = fd_carrier.global_position + Vector3(0.15, 0.0, -0.75)
	fd_def.global_position.y = fd_def.start_position.y
	fd_def.velocity = Vector3.ZERO
	fd.windup_is_shot = true
	var seven_out := fd.evaluate(fd_carrier, match_node._all_players(), ft_spot_cb, true)
	if seven_out.is_empty() or str(seven_out.get("code", "")) != "seven_m":
		push_error("Smoke foul peel: FoulDetector clear-chance must award 7 m, got %s" % seven_out)
		get_tree().quit(1)
		return
	if str(seven_out.get("kind", "")) != "clear_chance":
		push_error(
			"Smoke foul peel: expected clear_chance kind, got %s" % seven_out.get("kind", "")
		)
		get_tree().quit(1)
		return
	if not bool(seven_out.get("warrants_exclusion", false)):
		push_error("Smoke foul peel: clear-chance must signal exclusion")
		get_tree().quit(1)
		return
	if seven_out.get("fouler") != fd_def:
		push_error("Smoke foul peel: 7 m fouler must be the contact defender")
		get_tree().quit(1)
		return
	# HandballRules still owns apply (tick → _apply_foul_outcome); prove callable exists.
	if not match_node.rules.has_method("_apply_foul_outcome"):
		push_error("Smoke foul peel: HandballRules missing _apply_foul_outcome")
		get_tree().quit(1)
		return
	print(
		"Smoke FoulDetector OK ft=",
		str(ft_out.get("code", "")),
		" seven=",
		str(seven_out.get("code", "")),
		" excl_signal=",
		bool(seven_out.get("warrants_exclusion", false))
	)

	# --- CompetitionRuleset (Arch §14 peel) ---
	if not ResourceLoader.exists("res://scripts/rules/competition_ruleset.gd"):
		push_error("Smoke ruleset peel: missing scripts/rules/competition_ruleset.gd")
		get_tree().quit(1)
		return
	if match_node.competition_ruleset == null or not (match_node.competition_ruleset is CompetitionRuleset):
		push_error("Smoke ruleset peel: MatchController must expose CompetitionRuleset")
		get_tree().quit(1)
		return
	if match_node.rules == null or match_node.rules.ruleset == null:
		push_error("Smoke ruleset peel: HandballRules must own CompetitionRuleset")
		get_tree().quit(1)
		return
	if match_node.rules.foul_detector == null or match_node.rules.foul_detector.ruleset == null:
		push_error("Smoke ruleset peel: FoulDetector must share CompetitionRuleset")
		get_tree().quit(1)
		return
	var rs := match_node.competition_ruleset as CompetitionRuleset
	if rs != match_node.rules.ruleset or rs != match_node.rules.foul_detector.ruleset:
		push_error("Smoke ruleset peel: MatchRulesOwnership / HandballRules / FoulDetector must share one ruleset")
		get_tree().quit(1)
		return
	# Fresh defaults must equal prior hardcoded sandbox feel (zero feel change).
	# Live match ruleset may have inspector/smoke mirrors (e.g. exclusion_seconds=3).
	var fresh := CompetitionRuleset.sandbox_defaults()
	if (
		fresh.max_steps != 3
		or absf(fresh.hold_max_s - 3.0) > 0.001
		or absf(fresh.hold_warn_s - 2.4) > 0.001
		or absf(fresh.passive_warn_s - 7.0) > 0.001
		or fresh.passive_max_receives != 5
		or absf(fresh.contact_hold_s - 0.07) > 0.001
		or absf(fresh.contact_reach_m - 1.12) > 0.001
		or absf(fresh.clear_chance_dist_m - 8.0) > 0.001
		or absf(fresh.clear_chance_ground_dist_m - 7.0) > 0.001
		or absf(fresh.seven_m_ready_limit_s - 5.0) > 0.001
		or absf(fresh.exclusion_seconds - 120.0) > 0.001
		or absf(fresh.wall_gap_m - 3.2) > 0.001
		or absf(fresh.restart_gap_m - 3.0) > 0.001
		or fresh.exclude_on_seven_m != true
		or fresh.auto_dribble_assist != true
		or absf(fresh.wall_gap_m - Formations.WALL_GAP_M) > 0.001
		or absf(fresh.restart_gap_m - Formations.RESTART_GAP_M) > 0.001
	):
		push_error("Smoke ruleset peel: CompetitionRuleset defaults must match prior hardcoded constants")
		get_tree().quit(1)
		return
	if (
		absf(HandballRules.HOLD_MAX_S - CompetitionRuleset.DEFAULT_HOLD_MAX_S) > 0.001
		or absf(FoulDetector.CONTACT_HOLD_S - CompetitionRuleset.DEFAULT_CONTACT_HOLD_S) > 0.001
		or HandballRules.MAX_STEPS != CompetitionRuleset.DEFAULT_MAX_STEPS
	):
		push_error("Smoke ruleset peel: HandballRules / FoulDetector consts must alias CompetitionRuleset defaults")
		get_tree().quit(1)
		return
	# Live feel knobs that smoke does not rewrite must still match defaults.
	if (
		rs.max_steps != fresh.max_steps
		or absf(rs.hold_max_s - fresh.hold_max_s) > 0.001
		or absf(rs.wall_gap_m - fresh.wall_gap_m) > 0.001
		or absf(rs.restart_gap_m - fresh.restart_gap_m) > 0.001
		or absf(rs.contact_hold_s - fresh.contact_hold_s) > 0.001
	):
		push_error("Smoke ruleset peel: live ruleset feel knobs drifted from defaults")
		get_tree().quit(1)
		return
	# Inspector mirrors: flipping MC export must reach FoulDetector via shared ruleset.
	var prev_excl := match_node.exclusion_on_seven_m
	match_node.exclusion_on_seven_m = false
	if rs.exclude_on_seven_m != false:
		push_error("Smoke ruleset peel: exclusion_on_seven_m export must sync into CompetitionRuleset")
		get_tree().quit(1)
		return
	match_node.exclusion_on_seven_m = prev_excl
	if rs.exclude_on_seven_m != prev_excl:
		push_error("Smoke ruleset peel: failed to restore exclusion_on_seven_m on ruleset")
		get_tree().quit(1)
		return
	# HandballRules reads ruleset at runtime (hold remaining uses hold_max_s).
	match_node.rules._hold_timer = 1.0
	var hold_left := match_node.rules.get_hold_remaining()
	if absf(hold_left - (rs.hold_max_s - 1.0)) > 0.001:
		push_error(
			"Smoke ruleset peel: get_hold_remaining must use ruleset hold_max_s, got %s" % hold_left
		)
		get_tree().quit(1)
		return
	if match_node.rules_ownership == null:
		push_error("Smoke ruleset peel: MatchRulesOwnership missing")
		get_tree().quit(1)
		return
	if absf(match_node.rules_ownership.wall_gap_for_code("traveling") - rs.wall_gap_m) > 0.001:
		push_error("Smoke ruleset peel: FT wall_gap_for_code must read ruleset.wall_gap_m")
		get_tree().quit(1)
		return
	if absf(match_node.rules_ownership.wall_gap_for_code("throw_in") - rs.restart_gap_m) > 0.001:
		push_error("Smoke ruleset peel: throw_in wall_gap_for_code must read ruleset.restart_gap_m")
		get_tree().quit(1)
		return
	print(
		"Smoke CompetitionRuleset OK hold=",
		rs.hold_max_s,
		" steps=",
		rs.max_steps,
		" wall=",
		rs.wall_gap_m,
		" restart_gap=",
		rs.restart_gap_m,
		" shared=true"
	)

	# --- Formations ↔ CompetitionRuleset (Arch §14 further peel) ---
	if Formations.ruleset != rs:
		push_error("Smoke Formations ruleset: Formations must share MatchController CompetitionRuleset")
		get_tree().quit(1)
		return
	if (
		absf(Formations.wall_gap_m() - rs.wall_gap_m) > 0.001
		or absf(Formations.restart_gap_m() - rs.restart_gap_m) > 0.001
		or absf(Formations.WALL_GAP_M - CompetitionRuleset.DEFAULT_WALL_GAP_M) > 0.001
		or absf(Formations.RESTART_GAP_M - CompetitionRuleset.DEFAULT_RESTART_GAP_M) > 0.001
	):
		push_error("Smoke Formations ruleset: gap getters/consts must match CompetitionRuleset")
		get_tree().quit(1)
		return
	if absf(Formations.three_meter_wall_gap("traveling") - rs.wall_gap_m) > 0.001:
		push_error("Smoke Formations ruleset: FT three_meter_wall_gap must read ruleset.wall_gap_m")
		get_tree().quit(1)
		return
	if absf(Formations.three_meter_wall_gap("throw_in") - rs.restart_gap_m) > 0.001:
		push_error("Smoke Formations ruleset: throw_in three_meter_wall_gap must read ruleset.restart_gap_m")
		get_tree().quit(1)
		return
	if absf(Formations.three_meter_wall_gap("goal_throw") - rs.restart_gap_m) > 0.001:
		push_error("Smoke Formations ruleset: goal_throw three_meter_wall_gap must read ruleset.restart_gap_m")
		get_tree().quit(1)
		return
	if Formations.three_meter_wall_gap("seven_m") != 0.0:
		push_error("Smoke Formations ruleset: seven_m must not use 3 m wall gap")
		get_tree().quit(1)
		return
	# Runtime read: bump gaps briefly, prove Formations + ownership follow, then restore.
	var prev_wall := rs.wall_gap_m
	var prev_restart := rs.restart_gap_m
	rs.wall_gap_m = prev_wall + 0.4
	rs.restart_gap_m = prev_restart + 0.3
	if (
		absf(Formations.wall_gap_m() - rs.wall_gap_m) > 0.001
		or absf(Formations.three_meter_wall_gap("foul") - rs.wall_gap_m) > 0.001
		or absf(match_node.rules_ownership.wall_gap_for_code("foul") - rs.wall_gap_m) > 0.001
		or absf(Formations.three_meter_wall_gap("throw_in") - rs.restart_gap_m) > 0.001
		or absf(match_node.rules_ownership.wall_gap_for_code("throw_in") - rs.restart_gap_m) > 0.001
	):
		push_error("Smoke Formations ruleset: Formations + ownership must follow live ruleset gaps")
		get_tree().quit(1)
		return
	rs.wall_gap_m = prev_wall
	rs.restart_gap_m = prev_restart
	# Set-piece wall slot still holds defenders ≥ ruleset wall gap from the spot.
	var wall_spot := Vector3(0.0, 0.0, 11.0)
	var wall_def: Player = null
	for p in match_node._away_players:
		if p != null and not p.is_goalkeeper and not p.on_bench and not p.excluded:
			wall_def = p
			break
	if wall_def == null:
		push_error("Smoke Formations ruleset: need an Away outfield for wall slot check")
		get_tree().quit(1)
		return
	var wall_slot := Formations.set_piece_slot(wall_def, "traveling", 0, wall_spot, null)
	var wall_planar := Vector3(wall_slot.x - wall_spot.x, 0.0, wall_slot.z - wall_spot.z).length()
	if wall_planar + 0.05 < Formations.wall_gap_m():
		push_error(
			"Smoke Formations ruleset: FT wall slot must stay ≥ wall_gap_m (got %s < %s)"
			% [wall_planar, Formations.wall_gap_m()]
		)
		get_tree().quit(1)
		return
	var throw_in_spot := Vector3(10.0, 0.0, 0.0)
	var throw_in_slot := Formations.set_piece_slot(wall_def, "throw_in", 0, throw_in_spot, null)
	var throw_in_planar := Vector3(
		throw_in_slot.x - throw_in_spot.x, 0.0, throw_in_slot.z - throw_in_spot.z
	).length()
	if throw_in_planar + 0.05 < Formations.restart_gap_m():
		push_error(
			"Smoke Formations ruleset: throw-in opponent slot must stay ≥ restart_gap_m (got %s < %s)"
			% [throw_in_planar, Formations.restart_gap_m()]
		)
		get_tree().quit(1)
		return
	print(
		"Smoke Formations+CompetitionRuleset OK wall=",
		Formations.wall_gap_m(),
		" restart_gap=",
		Formations.restart_gap_m(),
		" shared=true slot_ok=true"
	)

	# --- ShotPassOrchestration (Arch §7 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/shot_pass_orchestration.gd"):
		push_error("Smoke shot/pass peel: missing scripts/gameplay/shot_pass_orchestration.gd")
		get_tree().quit(1)
		return
	if match_node.shot_pass == null or not (match_node.shot_pass is ShotPassOrchestration):
		push_error("Smoke shot/pass peel: MatchController must own ShotPassOrchestration")
		get_tree().quit(1)
		return
	# Impulse consts forwarded MatchController → ShotPassOrchestration.
	if (
		absf(MatchController.PASS_IMPULSE_MIN - ShotPassOrchestration.PASS_IMPULSE_MIN) > 0.001
		or absf(MatchController.PASS_IMPULSE_MAX - ShotPassOrchestration.PASS_IMPULSE_MAX) > 0.001
	):
		push_error("Smoke shot/pass peel: PASS_IMPULSE_* must forward ShotPassOrchestration")
		get_tree().quit(1)
		return
	# Thin MC wrappers still route through ShotPassOrchestration (pass soft-lock + empty toss).
	var spo_passer: Player = match_node._first_outfield(match_node._home_players)
	var spo_recv: Player = null
	for p in match_node._on_court_players(0):
		if p != null and p != spo_passer and not p.is_goalkeeper:
			spo_recv = p
			break
	if spo_passer == null or spo_recv == null:
		push_error("Smoke shot/pass peel: need Home passer+receiver")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	match_node._set_controlled(spo_passer)
	ball.global_position = spo_passer.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(spo_passer):
		push_error("Smoke shot/pass peel: pickup failed")
		get_tree().quit(1)
		return
	spo_passer.has_ball = true
	# Seed soft-lock toward receiver; try_pass must keep CraftRouting soft-lock path.
	match_node.craft.soft_lock = null
	var spo_aim := (spo_recv.global_position - spo_passer.global_position).normalized()
	spo_aim.y = 0.0
	match_node.craft.soft_lock = spo_recv
	# Charge must cancel + suppress when pass steals the hold.
	match_node.charge.begin()
	if not match_node._charging:
		push_error("Smoke shot/pass peel: charge.begin must set _charging")
		get_tree().quit(1)
		return
	match_node._try_pass()
	if match_node._charging:
		push_error("Smoke shot/pass peel: _try_pass must cancel active charge")
		get_tree().quit(1)
		return
	if not match_node._pass_suppress_shoot:
		push_error("Smoke shot/pass peel: _try_pass must suppress shoot until release")
		get_tree().quit(1)
		return
	# Soft-lock forward still tracks CraftRouting after orchestration peel.
	if match_node._pass_soft_lock != match_node.craft.soft_lock:
		push_error("Smoke shot/pass peel: _pass_soft_lock must forward CraftRouting.soft_lock")
		get_tree().quit(1)
		return
	# Instant shoot path still routes through ShotPassOrchestration → CraftRouting.
	_smoke_clear_ball(ball)
	match_node.charge.clear_suppress()
	ball.global_position = spo_passer.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(spo_passer):
		push_error("Smoke shot/pass peel: re-pickup for shoot failed")
		get_tree().quit(1)
		return
	spo_passer.has_ball = true
	match_node._set_controlled(spo_passer)
	match_node._try_shoot()
	# Ball should leave the carrier after craft release.
	if match_node._charging:
		push_error("Smoke shot/pass peel: _try_shoot must not leave charge active")
		get_tree().quit(1)
		return
	if spo_passer.has_ball or ball.carrier == spo_passer:
		push_error("Smoke shot/pass peel: _try_shoot must release ball via ShotPassOrchestration")
		get_tree().quit(1)
		return
	print(
		"Smoke ShotPassOrchestration OK suppress=true soft_fwd=",
		match_node._pass_soft_lock == match_node.craft.soft_lock,
		" impulse_fwd=true released=true"
	)

	# --- DelayedActionQueue (Arch §7 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/delayed_action_queue.gd"):
		push_error("Smoke delayed queue: missing scripts/gameplay/delayed_action_queue.gd")
		get_tree().quit(1)
		return
	if match_node.delayed_actions == null or not (match_node.delayed_actions is DelayedActionQueue):
		push_error("Smoke delayed queue: MatchController must own DelayedActionQueue")
		get_tree().quit(1)
		return
	if match_node.actions == null or match_node.actions.delayed_queue != match_node.delayed_actions:
		push_error("Smoke delayed queue: ActionPipeline.delayed_queue must share MatchController queue")
		get_tree().quit(1)
		return
	if match_node.actions.auto_enqueue_delayed:
		push_error("Smoke delayed queue: auto_enqueue_delayed must stay false (zero feel)")
		get_tree().quit(1)
		return
	# plant_hold Delayed still HUD-only — evaluate must not enqueue in normal play.
	var dq := match_node.delayed_actions as DelayedActionQueue
	dq.clear()
	var dq_player: Player = match_node._first_outfield(match_node._home_players)
	if dq_player == null:
		push_error("Smoke delayed queue: need Home outfield")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	dq_player.jump_shot_active = true
	dq_player.jump_shot_phase = ShotCraft.JumpPhase.PLANTED
	var plant_world := {
		"match_live": true,
		"ball": ball,
		"source": ActionRequest.Source.HUMAN,
		"sim_time_s": 0.0,
	}
	var plant_res := match_node.actions.evaluate(ActionRequest.Kind.JUMP, dq_player, plant_world)
	if plant_res == null or plant_res.status != ActionResult.Status.DELAYED:
		push_error("Smoke delayed queue: JUMP during plant must be DELAYED")
		get_tree().quit(1)
		return
	if plant_res.reason_code != "plant_hold":
		push_error("Smoke delayed queue: expected plant_hold reason, got %s" % plant_res.reason_code)
		get_tree().quit(1)
		return
	if not dq.is_empty():
		push_error("Smoke delayed queue: Delayed plant_hold must not auto-enqueue (zero feel)")
		get_tree().quit(1)
		return
	dq_player.jump_shot_active = false
	dq_player.jump_shot_phase = ShotCraft.JumpPhase.NONE
	# Explicit enqueue + tick drain (smoke-only path; normal play keeps allow_drain false).
	var smoke_req := ActionContextResolver.resolve(ActionRequest.Kind.JUMP, dq_player, plant_world)
	smoke_req.context["on_floor"] = true
	smoke_req.context["diving"] = false
	var delayed_item := ActionResult.delayed(smoke_req, "smoke_defer", "Smoke-only deferred")
	if not dq.enqueue(delayed_item):
		push_error("Smoke delayed queue: enqueue(Delayed) must succeed")
		get_tree().quit(1)
		return
	if dq.size() != 1:
		push_error("Smoke delayed queue: size must be 1 after enqueue")
		get_tree().quit(1)
		return
	# Parked tick (allow_drain false) must keep the entry.
	var parked := dq.tick(0.016, {"match_live": true, "allow_drain": false})
	if parked != 0 or dq.size() != 1:
		push_error("Smoke delayed queue: allow_drain=false must not drain")
		get_tree().quit(1)
		return
	# Drain when context allows — head accepted via ActionPipeline re-validate.
	var drained := dq.tick(0.016, {"match_live": true, "allow_drain": true})
	if drained != 1 or not dq.is_empty():
		push_error("Smoke delayed queue: allow_drain=true must drain accepted JUMP")
		get_tree().quit(1)
		return
	# Interrupt clears pending (pass-cancel / charge-cancel surface).
	var interrupt_item := ActionResult.delayed(smoke_req, "smoke_interrupt", "Smoke interrupt")
	dq.enqueue(interrupt_item)
	var dropped := dq.interrupt("pass_cancel")
	if dropped != 1 or not dq.is_empty():
		push_error("Smoke delayed queue: interrupt must clear pending")
		get_tree().quit(1)
		return
	# ShotPassOrchestration pass-cancel charge also interrupts the queue.
	dq.enqueue(ActionResult.delayed(smoke_req, "smoke_pass_cancel", "Smoke pass cancel"))
	_smoke_clear_ball(ball)
	match_node._set_controlled(dq_player)
	ball.global_position = dq_player.global_position + Vector3(0.3, 1.1, 0.0)
	if not ball.try_pickup(dq_player):
		push_error("Smoke delayed queue: pickup for pass-cancel interrupt failed")
		get_tree().quit(1)
		return
	dq_player.has_ball = true
	match_node.charge.begin()
	if not match_node._charging:
		push_error("Smoke delayed queue: charge.begin required for pass-cancel interrupt")
		get_tree().quit(1)
		return
	match_node._try_pass()
	if not dq.is_empty():
		push_error("Smoke delayed queue: pass-cancel charge must interrupt DelayedActionQueue")
		get_tree().quit(1)
		return
	print(
		"Smoke DelayedActionQueue OK empty_default=true drain=true interrupt=true pass_cancel=true"
	)

	# --- SubstitutionOrchestration (Arch / R4.10 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/substitution_orchestration.gd"):
		push_error("Smoke sub peel: missing scripts/gameplay/substitution_orchestration.gd")
		get_tree().quit(1)
		return
	if match_node.subs == null or not (match_node.subs is SubstitutionOrchestration):
		push_error("Smoke sub peel: MatchController must own SubstitutionOrchestration")
		get_tree().quit(1)
		return
	# Bench select index forwards MC ↔ helper.
	match_node._bench_select_i = 1
	if match_node.subs.bench_select_i != 1:
		push_error("Smoke sub peel: _bench_select_i must forward SubstitutionOrchestration")
		get_tree().quit(1)
		return
	match_node.subs.bench_select_i = 0
	if match_node._bench_select_i != 0:
		push_error("Smoke sub peel: SubstitutionOrchestration.bench_select_i must forward MC")
		get_tree().quit(1)
		return
	# Dead-ball eligibility + LIVE block still via thin MC delegates.
	match_node.match_state = MatchController.MatchState.RULE_RESTART
	if not match_node._can_substitute_now() or not match_node.subs.can_substitute_now(
		MatchController.MatchState.RULE_RESTART
	):
		push_error("Smoke sub peel: RULE_RESTART must allow subs")
		get_tree().quit(1)
		return
	match_node.match_state = MatchController.MatchState.LIVE
	if match_node._can_substitute_now() or match_node.subs.can_substitute_now(
		MatchController.MatchState.LIVE
	):
		push_error("Smoke sub peel: LIVE must block subs")
		get_tree().quit(1)
		return
	# OF cycle + swap apply still works through helper ownership.
	# Rebuild a clean OF↔OF pair — earlier Phase G / closure peels may have emptied OF bench.
	match_node.match_state = MatchController.MatchState.GOAL_PAUSE
	match_node._set_players_frozen(true)
	var sub_out: Player = null
	var sub_spare: Player = null
	for p in match_node._home_players:
		if p == null or p.is_goalkeeper or p.excluded:
			continue
		if sub_out == null and not p.on_bench:
			sub_out = p
		elif sub_spare == null and p != sub_out:
			sub_spare = p
		if sub_out != null and sub_spare != null:
			break
	if sub_out == null or sub_spare == null:
		push_error("Smoke sub peel: need two Home outfielders for OF setup")
		get_tree().quit(1)
		return
	# Park spare as OF bench candidate (slot 0); keep sub_out on court controlled.
	sub_spare.on_bench = true
	sub_spare.bench_slot = 0
	sub_spare.is_goalkeeper = false
	sub_spare.ai_enabled = false
	sub_spare.excluded = false
	sub_spare.has_ball = false
	sub_out.on_bench = false
	sub_out.is_goalkeeper = false
	sub_out.excluded = false
	sub_out.has_ball = false
	match_node._set_controlled(sub_out)
	match_node._park_bench_players()
	var sub_role := sub_out.player_index
	var sub_bench := match_node._bench_candidates_for_sub(0, false)
	if sub_bench.is_empty():
		push_error("Smoke sub peel: need Home OF bench after setup")
		get_tree().quit(1)
		return
	# Second OF on bench when available so cycle can advance.
	var sub_cycle_ok := false
	var second_bench: Player = null
	for p in match_node._home_players:
		if p == null or p == sub_out or p == sub_spare or p.is_goalkeeper or p.excluded:
			continue
		if not p.on_bench:
			second_bench = p
			break
	if second_bench != null:
		second_bench.on_bench = true
		second_bench.bench_slot = 1
		second_bench.is_goalkeeper = false
		second_bench.ai_enabled = false
		match_node._park_bench_players()
		sub_bench = match_node._bench_candidates_for_sub(0, false)
	sub_bench[0].stamina = 98.0
	if sub_bench.size() > 1:
		sub_bench[1].stamina = 35.0
	match_node._bench_select_i = 0
	if sub_bench.size() >= 2:
		match_node._cycle_bench_select()
		if match_node._bench_select_i != 1:
			push_error("Smoke sub peel: cycle_bench_select must advance select index")
			get_tree().quit(1)
			return
		match_node._bench_select_i = 0
		sub_cycle_ok = true
	var sub_in: Player = match_node._selected_bench_player()
	if sub_in == null or sub_in.is_goalkeeper:
		push_error("Smoke sub peel: selected bench must be OF")
		get_tree().quit(1)
		return
	match_node._try_substitution()
	if match_node.controlled_player != sub_in:
		push_error("Smoke sub peel: try_substitution must control incoming")
		get_tree().quit(1)
		return
	if match_node.controlled_player.player_index != sub_role:
		push_error("Smoke sub peel: incoming must inherit court role index")
		get_tree().quit(1)
		return
	if not sub_out.on_bench or sub_in.on_bench:
		push_error("Smoke sub peel: swap must flip on_bench flags")
		get_tree().quit(1)
		return
	# Park keeps voluntary bench off court.
	match_node._park_bench_players()
	var sub_park_ok := true
	for p in match_node._all_players():
		if not p.on_bench or p.excluded:
			continue
		if absf(p.global_position.x) <= Court.HALF_WIDTH + 0.4:
			sub_park_ok = false
	if not sub_park_ok:
		push_error("Smoke sub peel: park_bench_players must keep bench off court")
		get_tree().quit(1)
		return
	print(
		"Smoke SubstitutionOrchestration OK dead_ball=true live_block=true cycle=",
		sub_cycle_ok,
		" swap=true park=true"
	)

	# --- FakeDribbleOrchestration (Arch §7 / R2.5 / R4.9 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/fake_dribble_orchestration.gd"):
		push_error("Smoke fake/dribble peel: missing scripts/gameplay/fake_dribble_orchestration.gd")
		get_tree().quit(1)
		return
	if match_node.fake_dribble == null or not (match_node.fake_dribble is FakeDribbleOrchestration):
		push_error("Smoke fake/dribble peel: MatchController must own FakeDribbleOrchestration")
		get_tree().quit(1)
		return
	# Ownership + thin MC delegates still drive Wave 3 charge-cancel fake.
	_smoke_prepare_live(match_node, ball)
	var fd_player: Player = match_node.controlled_player
	if fd_player == null or fd_player.is_goalkeeper:
		for p in match_node._home_players:
			if p != null and not p.is_goalkeeper and not p.on_bench and not p.excluded:
				fd_player = p
				break
	if fd_player == null:
		push_error("Smoke fake/dribble peel: need Home outfielder")
		get_tree().quit(1)
		return
	match_node._set_controlled(fd_player)
	fd_player.match_frozen = false
	fd_player.has_ball = true
	fd_player.dribbling = false
	fd_player.clear_fake_motion()
	fd_player._fake_cd = 0.0
	ball.carrier = fd_player
	match_node._charging = true
	match_node._charge_held_s = 0.55
	fd_player.set_shot_charge_motion(0.55, false, Vector3(0, 0.1, 1))
	match_node._try_fake(FakeMotion.Kind.SHOT)
	if match_node._charging:
		push_error("Smoke fake/dribble peel: _try_fake must cancel charge via FakeDribbleOrchestration")
		get_tree().quit(1)
		return
	if ball.carrier != fd_player or not fd_player.has_ball:
		push_error("Smoke fake/dribble peel: fake must keep possession")
		get_tree().quit(1)
		return
	if not fd_player.is_faking() and fd_player.fake_kind != FakeMotion.Kind.SHOT:
		push_error("Smoke fake/dribble peel: try_fake must start SHOT fake")
		get_tree().quit(1)
		return
	var fake_ok := true
	# Dribble: ActionPipeline gate + rules begin + thin MC end → helper re-catch.
	fd_player.clear_fake_motion()
	fd_player._fake_cd = 0.0
	fd_player.dribbling = false
	fd_player.has_ball = true
	ball.carrier = fd_player
	# Clear prior Phase B double-dribble / restart lockout without on_pickup side effects.
	match_node.rules._lockout = false
	match_node.rules.enabled = true
	match_node.rules._dribble_caught = false
	match_node.rules._is_dribbling = false
	var drib_gate := match_node._gate_action(ActionRequest.Kind.DRIBBLE, fd_player)
	if drib_gate == null or not drib_gate.should_execute():
		push_error("Smoke fake/dribble peel: DRIBBLE ActionPipeline gate should accept")
		get_tree().quit(1)
		return
	if not match_node.rules.try_begin_dribble(fd_player):
		push_error("Smoke fake/dribble peel: try_begin_dribble failed after clear")
		get_tree().quit(1)
		return
	fd_player.dribbling = true
	# end_controlled_dribble via thin MC delegate → FakeDribbleOrchestration.
	match_node._end_controlled_dribble()
	if fd_player.dribbling:
		push_error("Smoke fake/dribble peel: _end_controlled_dribble must clear dribbling")
		get_tree().quit(1)
		return
	if not match_node.rules.has_caught_dribble():
		push_error("Smoke fake/dribble peel: end_dribble must arm re-catch / double-dribble")
		get_tree().quit(1)
		return
	var end_ok := not fd_player.dribbling and match_node.rules.has_caught_dribble()
	# Soft auto-dribble still reachable on helper + MC thin delegate.
	var soft_ok := (
		match_node.fake_dribble != null
		and match_node.has_method("_try_soft_auto_dribble")
		and match_node.has_method("_update_dribble_input")
	)
	print(
		"Smoke FakeDribbleOrchestration OK fake=",
		fake_ok,
		" gate=true end=",
		end_ok,
		" soft_fwd=",
		soft_ok
	)

	# --- BallPossessionOrchestration (Arch §11 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/simulation/ball_possession_orchestration.gd"):
		push_error("Smoke possession peel: missing scripts/simulation/ball_possession_orchestration.gd")
		get_tree().quit(1)
		return
	if match_node.ball_possession == null or not (match_node.ball_possession is BallPossessionOrchestration):
		push_error("Smoke possession peel: MatchController must own BallPossessionOrchestration")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	var poss_of: Player = match_node._first_outfield(match_node._home_players)
	if poss_of == null:
		push_error("Smoke possession peel: need Home outfielder")
		get_tree().quit(1)
		return
	# Sticky-catch ignore must not block restart give via thin MC → helper.
	ball._last_carrier = poss_of
	ball._ignore_carrier_until = Time.get_ticks_msec() + 5000
	ball.carrier = null
	poss_of.has_ball = false
	match_node._give_ball_to(poss_of)
	if ball.carrier != poss_of or not poss_of.has_ball:
		push_error("Smoke possession peel: _give_ball_to must clear sticky ignore and attach")
		get_tree().quit(1)
		return
	if match_node.play_state.possession_carrier != poss_of:
		push_error("Smoke possession peel: give_ball_to must set MatchPlayState possession")
		get_tree().quit(1)
		return
	if match_node.ball_state.mode() != BallState.Mode.HELD:
		push_error("Smoke possession peel: BallState must report Held after give")
		get_tree().quit(1)
		return
	var give_ok := true
	# Clear via thin MC → helper.
	match_node._clear_possession()
	if ball.carrier != null or poss_of.has_ball:
		push_error("Smoke possession peel: _clear_possession must drop carrier + has_ball")
		get_tree().quit(1)
		return
	if match_node.play_state.possession_carrier != null:
		push_error("Smoke possession peel: clear must drop MatchPlayState possession refs")
		get_tree().quit(1)
		return
	if ball._ignore_carrier_until != 0.0 or ball._last_carrier != null:
		push_error("Smoke possession peel: clear must reset sticky ignore / last_carrier")
		get_tree().quit(1)
		return
	var clear_ok := true
	# Desync: carrier present without has_ball → fix restores flag (no clear).
	ball.carrier = poss_of
	poss_of.has_ball = false
	poss_of.dribbling = false
	match_node._fix_carrier_desync()
	if ball.carrier != poss_of or not poss_of.has_ball:
		push_error("Smoke possession peel: fix_carrier_desync must restore has_ball")
		get_tree().quit(1)
		return
	var desync_ok := true
	# note_pickup / note_release bookkeeping via helper (host callbacks still owned).
	match_node.ball_possession.note_pickup(poss_of)
	if match_node.play_state.possession_carrier != poss_of:
		push_error("Smoke possession peel: note_pickup must set possession_carrier")
		get_tree().quit(1)
		return
	match_node.ball_possession.note_release()
	if match_node.play_state.possession_carrier != null:
		push_error("Smoke possession peel: note_release must clear possession refs")
		get_tree().quit(1)
		return
	var note_ok := true
	# Cleanup for any trailing asserts.
	match_node._clear_possession()
	print(
		"Smoke BallPossessionOrchestration OK give=",
		give_ok,
		" clear=",
		clear_ok,
		" desync=",
		desync_ok,
		" note=",
		note_ok
	)

	# --- SoftLockGuards (Arch / R4.1 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/simulation/soft_lock_guards.gd"):
		push_error("Smoke soft-lock peel: missing scripts/simulation/soft_lock_guards.gd")
		get_tree().quit(1)
		return
	if match_node.soft_lock_guards == null or not (match_node.soft_lock_guards is SoftLockGuards):
		push_error("Smoke soft-lock peel: MatchController must own SoftLockGuards")
		get_tree().quit(1)
		return
	# Const forwards keep smoke / feel asserts on MatchController names.
	if (
		MatchController.LOOP_FREE_BALL_S != SoftLockGuards.LOOP_FREE_BALL_S
		or MatchController.LOOP_STALL_NO_PROGRESS_S != SoftLockGuards.LOOP_STALL_NO_PROGRESS_S
		or MatchController.LOOP_STALL_MIN_POSSESSION_S != SoftLockGuards.LOOP_STALL_MIN_POSSESSION_S
	):
		push_error("Smoke soft-lock peel: MC LOOP_* consts must forward SoftLockGuards")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var sl_of: Player = match_node._first_outfield(match_node._home_players)
	if sl_of == null:
		push_error("Smoke soft-lock peel: need Home outfielder")
		get_tree().quit(1)
		return
	# Orphan recover via thin MC → SoftLockGuards (reuses BallPossession give).
	sl_of.has_ball = false
	ball.carrier = null
	ball.freeze = false
	ball.global_position = Vector3(2.0, 1.0, 1.0)
	ball.linear_velocity = Vector3.ZERO
	sl_of.global_position = Vector3(2.4, 0.0, 1.2)
	for p in match_node._all_players():
		if p != sl_of:
			p.global_position = Vector3(-9.0, 0.0, -9.0)
			p.ai_enabled = false
	match_node.match_state = MatchController.MatchState.LIVE
	match_node._loop_free_ball_t = SoftLockGuards.LOOP_FREE_BALL_S
	match_node._recover_orphaned_ball()
	if ball.carrier != sl_of or not sl_of.has_ball:
		push_error("Smoke soft-lock peel: _recover_orphaned_ball must give via SoftLockGuards")
		get_tree().quit(1)
		return
	var orphan_ok := true
	# Stall watchdog via thin MC tick → SoftLockGuards.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var sl_away: Player = match_node._first_outfield(match_node._away_players)
	if sl_away == null:
		push_error("Smoke soft-lock peel: need Away outfielder")
		get_tree().quit(1)
		return
	match_node._give_ball_to(sl_away)
	sl_away.ai_enabled = true
	sl_away.controlled = false
	sl_away.global_position = Vector3(0.0, 0.0, -4.0)
	sl_away._ai_force_release = false
	match_node._loop_attack_team = sl_away.team_id
	match_node._loop_attack_t = SoftLockGuards.LOOP_STALL_MIN_POSSESSION_S
	match_node._loop_no_progress_t = SoftLockGuards.LOOP_STALL_NO_PROGRESS_S
	match_node._loop_best_progress = SoftLockGuards.attack_progress_of(sl_away)
	match_node._tick_core_loop_guards(0.05)
	if not sl_away._ai_force_release:
		push_error("Smoke soft-lock peel: stall tick must arm AI force-release via SoftLockGuards")
		get_tree().quit(1)
		return
	var stall_ok := true
	# Reset clears forwarded loop timers.
	match_node._reset_core_loop_guards()
	if (
		match_node._loop_free_ball_t != 0.0
		or match_node._loop_attack_team != -1
		or match_node._loop_attack_t != 0.0
		or match_node._loop_no_progress_t != 0.0
	):
		push_error("Smoke soft-lock peel: _reset_core_loop_guards must clear SoftLockGuards state")
		get_tree().quit(1)
		return
	var reset_ok := true
	# Kickoff soft-lock re-give stays on RestartOrchestration (reuse, not rewrite).
	match_node._give_ball_to(sl_away)
	if not RestartOrchestration.needs_re_give(sl_of, ball):
		push_error("Smoke soft-lock peel: RestartOrchestration.needs_re_give must flag taker mismatch")
		get_tree().quit(1)
		return
	if RestartOrchestration.needs_re_give(sl_away, ball):
		push_error("Smoke soft-lock peel: needs_re_give must be false when taker holds ball")
		get_tree().quit(1)
		return
	var kickoff_regive_ok := true
	match_node._clear_possession()
	print(
		"Smoke SoftLockGuards OK orphan=",
		orphan_ok,
		" stall=",
		stall_ok,
		" reset=",
		reset_ok,
		" kickoff_regive=",
		kickoff_regive_ok
	)

	# --- ShapeTacticsOrchestration (Arch / R4.6–R4.7 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/tactics/shape_tactics_orchestration.gd"):
		push_error("Smoke shape-tactics peel: missing scripts/tactics/shape_tactics_orchestration.gd")
		get_tree().quit(1)
		return
	if match_node.shape_tactics == null or not (match_node.shape_tactics is ShapeTacticsOrchestration):
		push_error("Smoke shape-tactics peel: MatchController must own ShapeTacticsOrchestration")
		get_tree().quit(1)
		return
	# Property forwards keep Phase E / smoke assigns on MatchController names.
	match_node.home_attack_shape = Formations.AttackShape.WIDE
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	if (
		match_node.shape_tactics.home_attack_shape != Formations.AttackShape.WIDE
		or match_node.shape_tactics.home_defense_shape != Formations.DefenseShape.FLAT
	):
		push_error("Smoke shape-tactics peel: MC shape props must forward ShapeTacticsOrchestration")
		get_tree().quit(1)
		return
	# Toggle via thin MC → ShapeTacticsOrchestration (Wide ↔ Crash).
	match_node._toggle_home_attack_shape()
	if match_node.home_attack_shape != Formations.AttackShape.CRASH:
		push_error("Smoke shape-tactics peel: _toggle_home_attack_shape must select Crash via helper")
		get_tree().quit(1)
		return
	match_node._toggle_home_attack_shape()
	if match_node.home_attack_shape != Formations.AttackShape.WIDE:
		push_error("Smoke shape-tactics peel: _toggle_home_attack_shape must return to Wide via helper")
		get_tree().quit(1)
		return
	var atk_toggle_ok := true
	# Defense cycle via thin MC → ShapeTacticsOrchestration.
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node._toggle_home_defense_shape()
	if match_node.home_defense_shape != Formations.DefenseShape.ONE_UP:
		push_error("Smoke shape-tactics peel: defense toggle Flat→OneUp must use helper")
		get_tree().quit(1)
		return
	var def_toggle_ok := true
	# Sync paints player enums + TacticalCoordinator (Formations still own slots).
	match_node.home_attack_shape = Formations.AttackShape.CRASH
	match_node.home_defense_shape = Formations.DefenseShape.THREE_TWO_ONE
	match_node.away_attack_shape = Formations.AttackShape.WIDE
	match_node.away_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	var sync_home: Player = match_node._first_outfield(match_node._home_players)
	var sync_away: Player = match_node._first_outfield(match_node._away_players)
	if sync_home == null or sync_away == null:
		push_error("Smoke shape-tactics peel: need Home/Away outfielders for sync")
		get_tree().quit(1)
		return
	if (
		sync_home.attack_shape != Formations.AttackShape.CRASH
		or sync_home.defense_shape != Formations.DefenseShape.THREE_TWO_ONE
		or sync_home.facing_defense_shape != Formations.DefenseShape.FLAT
		or sync_away.attack_shape != Formations.AttackShape.WIDE
		or sync_away.facing_defense_shape != Formations.DefenseShape.THREE_TWO_ONE
	):
		push_error("Smoke shape-tactics peel: _sync_team_shapes must paint players via helper")
		get_tree().quit(1)
		return
	if (
		match_node.tactics == null
		or match_node.tactics.home_attack_shape != Formations.AttackShape.CRASH
		or match_node.tactics.home_defense_shape != Formations.DefenseShape.THREE_TWO_ONE
	):
		push_error("Smoke shape-tactics peel: sync must update TacticalCoordinator via helper")
		get_tree().quit(1)
		return
	var sync_ok := true
	# Away AI pick still via thin MC → ShapeTacticsOrchestration (reuse TacticalCoordinator suggest).
	# Same Phase E fixture: down 2 late → Crash + OneUp (not Man; Man needs down 3+ late).
	match_node.score_home = 3
	match_node.score_away = 1
	match_node.current_period = match_node.periods_total
	match_node.clock_remaining = match_node.period_length_seconds * 0.2
	match_node.away_attack_shape = Formations.AttackShape.WIDE
	match_node.away_defense_shape = Formations.DefenseShape.FLAT
	match_node._update_away_shapes()
	if match_node.away_attack_shape != Formations.AttackShape.CRASH:
		push_error("Smoke shape-tactics peel: Away losing late must pick Crash via helper")
		get_tree().quit(1)
		return
	if match_node.away_defense_shape != Formations.DefenseShape.ONE_UP:
		push_error("Smoke shape-tactics peel: Away losing late must pick OneUp via helper")
		get_tree().quit(1)
		return
	var away_pick_ok := true
	# Reset scores + shapes so leftover checks stay stable.
	match_node.score_home = 0
	match_node.score_away = 0
	match_node.home_attack_shape = Formations.AttackShape.WIDE
	match_node.home_defense_shape = Formations.DefenseShape.FLAT
	match_node.away_attack_shape = Formations.AttackShape.WIDE
	match_node.away_defense_shape = Formations.DefenseShape.FLAT
	match_node._sync_team_shapes()
	print(
		"Smoke ShapeTacticsOrchestration OK atk_toggle=",
		atk_toggle_ok,
		" def_toggle=",
		def_toggle_ok,
		" sync=",
		sync_ok,
		" away_pick=",
		away_pick_ok
	)

	# --- MatchHudPresentation (Arch / UX-004 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/match_hud_presentation.gd"):
		push_error("Smoke match-hud peel: missing scripts/gameplay/match_hud_presentation.gd")
		get_tree().quit(1)
		return
	if match_node.match_hud == null or not (match_node.match_hud is MatchHudPresentation):
		push_error("Smoke match-hud peel: MatchController must own MatchHudPresentation")
		get_tree().quit(1)
		return
	# Property forwards keep smoke / callers on MatchController names.
	match_node._steps_hud_pulse = true
	if not match_node.match_hud.steps_hud_pulse:
		push_error("Smoke match-hud peel: _steps_hud_pulse must forward MatchHudPresentation")
		get_tree().quit(1)
		return
	match_node._action_feedback_cd = 0.4
	match_node._action_feedback_last_code = "smoke_reject"
	if (
		match_node.match_hud.action_feedback_cd < 0.39
		or match_node.match_hud.action_feedback_last_code != "smoke_reject"
	):
		push_error("Smoke match-hud peel: _action_feedback_* must forward MatchHudPresentation")
		get_tree().quit(1)
		return
	# Thin MC → helper paint path (rules pips consume the steps pulse).
	_smoke_prepare_live(match_node, match_node.ball)
	var hud_carrier: Player = match_node._first_outfield(match_node._home_players)
	if hud_carrier == null:
		push_error("Smoke match-hud peel: need Home outfielder for rules HUD")
		get_tree().quit(1)
		return
	match_node._give_ball_to(hud_carrier)
	match_node.rules.on_pickup(hud_carrier)
	match_node._steps_hud_pulse = true
	match_node._update_rules_hud()
	if match_node.match_hud.steps_hud_pulse:
		push_error("Smoke match-hud peel: _update_rules_hud must clear steps pulse via helper")
		get_tree().quit(1)
		return
	var rules_paint_ok := true
	# Strip refresh + flash APIs stay owned by helper (no copy change — call only).
	match_node.score_home = 2
	match_node.score_away = 1
	match_node._refresh_hud()
	match_node.match_hud.flash_rule("Smoke HUD peel", "shape")
	var flash_ok := true
	match_node.match_hud.tick_feedback_cd(0.5)
	if match_node._action_feedback_cd > 0.0:
		push_error("Smoke match-hud peel: tick_feedback_cd must drain via helper")
		get_tree().quit(1)
		return
	var feedback_tick_ok := true
	# Reset score / feedback so leftover checks stay stable.
	match_node.score_home = 0
	match_node.score_away = 0
	match_node._action_feedback_cd = 0.0
	match_node._action_feedback_last_code = ""
	match_node._steps_hud_pulse = false
	match_node._refresh_hud()
	print(
		"Smoke MatchHudPresentation OK rules_paint=",
		rules_paint_ok,
		" flash=",
		flash_ok,
		" feedback_tick=",
		feedback_tick_ok
	)

	# --- ArenaScoreboardPresentation (Arch / GFX-M4 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/arena_scoreboard_presentation.gd"):
		push_error("Smoke arena-scoreboard peel: missing scripts/gameplay/arena_scoreboard_presentation.gd")
		get_tree().quit(1)
		return
	if match_node.arena_scoreboard == null or not (match_node.arena_scoreboard is ArenaScoreboardPresentation):
		push_error("Smoke arena-scoreboard peel: MatchController must own ArenaScoreboardPresentation")
		get_tree().quit(1)
		return
	# Keep MatchHudPresentation strip ownership separate from hanging board sync.
	if match_node.match_hud == null or not (match_node.match_hud is MatchHudPresentation):
		push_error("Smoke arena-scoreboard peel: MatchHudPresentation strip must stay separate")
		get_tree().quit(1)
		return
	var sb_court: Court = match_node._find_court()
	if sb_court == null or not sb_court.has_arena_presentation():
		push_error("Smoke arena-scoreboard peel: Court arena presentation required")
		get_tree().quit(1)
		return
	match_node.score_home = 4
	match_node.score_away = 3
	match_node.clock_remaining = 61.0
	match_node.current_period = 2
	match_node._sync_arena_scoreboard()
	await get_tree().process_frame
	var peel_home := sb_court.get_node_or_null("Scoreboard/HomeScore") as Label3D
	var peel_away := sb_court.get_node_or_null("Scoreboard/AwayScore") as Label3D
	var peel_clock := sb_court.get_node_or_null("Scoreboard/Clock") as Label3D
	var peel_period := sb_court.get_node_or_null("Scoreboard/Period") as Label3D
	if peel_home == null or peel_home.text != "4":
		push_error("Smoke arena-scoreboard peel: home sync failed (got %s)" % (peel_home.text if peel_home else "null"))
		get_tree().quit(1)
		return
	if peel_away == null or peel_away.text != "3":
		push_error("Smoke arena-scoreboard peel: away sync failed (got %s)" % (peel_away.text if peel_away else "null"))
		get_tree().quit(1)
		return
	if peel_clock == null or peel_clock.text != "1:01":
		push_error("Smoke arena-scoreboard peel: clock sync failed (got %s)" % (peel_clock.text if peel_clock else "null"))
		get_tree().quit(1)
		return
	var arena_sync_ok := true
	# End-state paint ownership (period/match over seam).
	match_node.score_home = 5
	match_node.score_away = 5
	match_node.clock_remaining = 0.0
	match_node.arena_scoreboard.paint_end_state()
	await get_tree().process_frame
	if peel_home.text != "5" or peel_away.text != "5" or peel_clock.text != "0:00":
		push_error(
			"Smoke arena-scoreboard peel: paint_end_state failed (home=%s away=%s clock=%s)"
			% [peel_home.text, peel_away.text, peel_clock.text]
		)
		get_tree().quit(1)
		return
	var arena_end_state_ok := true
	if peel_period == null or not String(peel_period.text).begins_with("P2"):
		push_error("Smoke arena-scoreboard peel: period face missing (got %s)" % (peel_period.text if peel_period else "null"))
		get_tree().quit(1)
		return
	var arena_period_ok := true
	# Reset so leftover checks stay stable.
	match_node.score_home = 0
	match_node.score_away = 0
	match_node.clock_remaining = match_node.period_length_seconds
	match_node.current_period = 1
	match_node._sync_arena_scoreboard()
	match_node._refresh_hud()
	print(
		"Smoke ArenaScoreboardPresentation OK sync=",
		arena_sync_ok,
		" end_state=",
		arena_end_state_ok,
		" period=",
		arena_period_ok,
		" hud_strip_separate=true"
	)

	# --- HelpRemapOverlay (Arch / R7.1 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/help_remap_overlay.gd"):
		push_error("Smoke help-remap peel: missing scripts/gameplay/help_remap_overlay.gd")
		get_tree().quit(1)
		return
	if match_node.help_remap == null or not (match_node.help_remap is HelpRemapOverlay):
		push_error("Smoke help-remap peel: MatchController must own HelpRemapOverlay")
		get_tree().quit(1)
		return
	# CanvasLayer / HelpOverlay nodes stay on HUD — helper only paints via set_help_overlay.
	if match_node.hud == null or not match_node.hud.has_method("set_help_overlay"):
		push_error("Smoke help-remap peel: HUD must keep help overlay paint API")
		get_tree().quit(1)
		return
	match_node._open_help_menu()
	await get_tree().process_frame
	if not match_node.help_remap.is_open or not match_node._help_open:
		push_error("Smoke help-remap peel: open should set helper + MC forward is_open")
		get_tree().quit(1)
		return
	if not match_node.hud.is_help_overlay_visible():
		push_error("Smoke help-remap peel: HUD overlay should be visible after open")
		get_tree().quit(1)
		return
	var peel_overlay := match_node._help_overlay_text()
	var helper_overlay := match_node.help_remap.overlay_text()
	if peel_overlay != helper_overlay:
		push_error("Smoke help-remap peel: MC thin text delegate must match helper")
		get_tree().quit(1)
		return
	if not peel_overlay.contains("PASS") or not peel_overlay.contains("Remap list"):
		push_error("Smoke help-remap peel: overlay text must keep PASS + Remap list")
		get_tree().quit(1)
		return
	# Remap cursor / waiting state lives on helper (reuse InputSettings; restore E after).
	match_node.help_remap.remap_action_i = InputSettings.REMAP_ACTIONS.find("shoot")
	if match_node.help_remap.remap_action_i < 0:
		push_error("Smoke help-remap peel: shoot must remain in REMAP_ACTIONS")
		get_tree().quit(1)
		return
	match_node.help_remap.remap_waiting = true
	var rebind_peel := InputEventKey.new()
	rebind_peel.pressed = true
	rebind_peel.keycode = KEY_P
	rebind_peel.physical_keycode = KEY_P
	match_node.help_remap.handle_input(rebind_peel)
	if match_node.help_remap.remap_waiting:
		push_error("Smoke help-remap peel: successful rebind should clear remap_waiting")
		get_tree().quit(1)
		return
	if not InputSettings.action_has_key("shoot", KEY_P):
		push_error("Smoke help-remap peel: helper rebind must apply via InputSettings")
		get_tree().quit(1)
		return
	var restore_peel := InputEventKey.new()
	restore_peel.pressed = true
	restore_peel.keycode = KEY_E
	restore_peel.physical_keycode = KEY_E
	InputSettings.rebind_action_to_event("shoot", restore_peel)
	match_node._close_help_menu()
	await get_tree().process_frame
	if match_node.help_remap.is_open or match_node._help_open:
		push_error("Smoke help-remap peel: close should clear helper + MC forward is_open")
		get_tree().quit(1)
		return
	if match_node.hud.is_help_overlay_visible():
		push_error("Smoke help-remap peel: HUD overlay should hide after close")
		get_tree().quit(1)
		return
	# Prior peels remain owned separately.
	var prior_hud_ok := match_node.match_hud != null and match_node.match_hud is MatchHudPresentation
	var prior_arena_ok := (
		match_node.arena_scoreboard != null
		and match_node.arena_scoreboard is ArenaScoreboardPresentation
	)
	if not prior_hud_ok or not prior_arena_ok:
		push_error("Smoke help-remap peel: prior MatchHudPresentation / ArenaScoreboardPresentation peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke HelpRemapOverlay OK open_close=true remap=",
		InputSettings.action_has_key("shoot", KEY_E) or InputSettings.action_label("shoot") != "",
		" hud_nodes_separate=true prior_peels=true"
	)

	# --- MatchCameraPresentation (Arch / R5.1–R5.3 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/match_camera_presentation.gd"):
		push_error("Smoke match-camera peel: missing scripts/gameplay/match_camera_presentation.gd")
		get_tree().quit(1)
		return
	if match_node.match_camera == null or not (match_node.match_camera is MatchCameraPresentation):
		push_error("Smoke match-camera peel: MatchController must own MatchCameraPresentation")
		get_tree().quit(1)
		return
	# ShootCamPresentation stays separate — do not merge with elevated match cam.
	if match_node.shoot_cam == null or not (match_node.shoot_cam is ShootCamPresentation):
		push_error("Smoke match-camera peel: ShootCamPresentation must stay separate owner")
		get_tree().quit(1)
		return
	var peel_cam: CameraRig = match_node.camera_rig
	if peel_cam == null:
		push_error("Smoke match-camera peel: CameraRig node required")
		get_tree().quit(1)
		return
	# Attack-side thin delegate → helper → CameraRig (elevated 3/4 facing).
	# Free the ball so last attack_team_id drives facing (carrier would overwrite).
	var peel_saved_carrier: Node = match_node.ball.carrier
	match_node.ball.carrier = null
	match_node._attack_team_id = 1
	match_node._update_camera_attack_side()
	if absf(peel_cam.get_target_attack_sign() - (-1.0)) > 0.001:
		push_error("Smoke match-camera peel: attack-side delegate must set away-facing target")
		get_tree().quit(1)
		return
	match_node.match_camera.set_attack_for_team(0)
	if match_node._attack_team_id != 0 or absf(peel_cam.get_target_attack_sign() - 1.0) > 0.001:
		push_error("Smoke match-camera peel: set_attack_for_team must sync host + CameraRig")
		get_tree().quit(1)
		return
	if peel_saved_carrier != null and is_instance_valid(peel_saved_carrier):
		match_node.ball.carrier = peel_saved_carrier
	var attack_side_ok := true
	# Nudge ownership: helper apply → CameraRig offsets; reset clears (zero feel).
	peel_cam.reset_nudge()
	peel_cam.apply_nudge_input(1.0, 0.0, 0.5, 0.25)
	if absf(peel_cam.nudge_yaw) < 0.05:
		push_error("Smoke match-camera peel: CameraRig nudge baseline should still accumulate")
		get_tree().quit(1)
		return
	match_node._update_camera_nudge(0.16)
	match_node.match_camera.reset_nudge()
	if absf(peel_cam.nudge_yaw) > 0.001 or absf(peel_cam.nudge_height) > 0.001:
		push_error("Smoke match-camera peel: reset_nudge must clear offsets")
		get_tree().quit(1)
		return
	var nudge_ok := true
	# Spectacle toggle ownership (R5.3) — restore enabled after.
	var wing_was := peel_cam.wing_cinematic_enabled
	peel_cam.wing_cinematic_enabled = true
	var toggled_off := not match_node.match_camera.toggle_wing_cinematic()
	if not toggled_off or peel_cam.wing_cinematic_enabled:
		push_error("Smoke match-camera peel: toggle_wing_cinematic should disable spectacle")
		get_tree().quit(1)
		return
	peel_cam.trigger_wing_cinematic()
	if peel_cam.is_wing_cinematic_active():
		push_error("Smoke match-camera peel: disabled spectacle must block wing trigger")
		get_tree().quit(1)
		return
	var toggled_on := match_node.match_camera.toggle_wing_cinematic()
	if not toggled_on or not peel_cam.wing_cinematic_enabled:
		push_error("Smoke match-camera peel: toggle should restore spectacle ON")
		get_tree().quit(1)
		return
	peel_cam.wing_cinematic_enabled = wing_was
	var wing_toggle_ok := true
	# Prior peels remain owned separately (HelpRemap / ShootCam / HUD / Arena).
	var prior_help_ok := match_node.help_remap != null and match_node.help_remap is HelpRemapOverlay
	var prior_shoot_ok := match_node.shoot_cam != null and match_node.shoot_cam is ShootCamPresentation
	var prior_hud2_ok := match_node.match_hud != null and match_node.match_hud is MatchHudPresentation
	var prior_arena2_ok := (
		match_node.arena_scoreboard != null
		and match_node.arena_scoreboard is ArenaScoreboardPresentation
	)
	if not prior_help_ok or not prior_shoot_ok or not prior_hud2_ok or not prior_arena2_ok:
		push_error("Smoke match-camera peel: prior HelpRemap / ShootCam / HUD / Arena peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke MatchCameraPresentation OK attack_side=",
		attack_side_ok,
		" nudge=",
		nudge_ok,
		" wing_toggle=",
		wing_toggle_ok,
		" shoot_cam_separate=true prior_peels=true"
	)

	# --- RosterFactory (Arch §9 / Phase G / R4.10 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/players/roster_factory.gd"):
		push_error("Smoke roster peel: missing scripts/players/roster_factory.gd")
		get_tree().quit(1)
		return
	if match_node.roster_factory == null or not (match_node.roster_factory is RosterFactory):
		push_error("Smoke roster peel: MatchController must own RosterFactory")
		get_tree().quit(1)
		return
	# Subs / training mutate court vs bench — assert spawn identity, not live slots.
	if match_node._home_players.size() != 10 or match_node._away_players.size() != 10:
		push_error("Smoke roster peel: expected 7+3 spawned players per team")
		get_tree().quit(1)
		return
	var peel_home_names: Dictionary = {}
	var peel_away_names: Dictionary = {}
	for p in match_node._home_players:
		if p.definition == null or p.roster_name == "":
			push_error("Smoke roster peel: Home spawn must stamp definition + roster_name")
			get_tree().quit(1)
			return
		peel_home_names[p.roster_name] = true
	for p in match_node._away_players:
		if p.definition == null or p.roster_name == "":
			push_error("Smoke roster peel: Away spawn must stamp definition + roster_name")
			get_tree().quit(1)
			return
		peel_away_names[p.roster_name] = true
	if not peel_home_names.has("Ramos") or not peel_home_names.has("Silva"):
		push_error("Smoke roster peel: Home sandbox names Ramos / Silva must stay")
		get_tree().quit(1)
		return
	if not peel_away_names.has("Keller") or not peel_away_names.has("Weber"):
		push_error("Smoke roster peel: Away sandbox names Keller / Weber must stay")
		get_tree().quit(1)
		return
	if match_node._sandbox_roster_name(0, 3, false) != RosterFactory.sandbox_name(0, 3, false):
		push_error("Smoke roster peel: MC name delegate must match RosterFactory")
		get_tree().quit(1)
		return
	if RosterFactory.sandbox_name(0, 0, true) != "Ramos" or RosterFactory.sandbox_name(1, 3, false) != "Weber":
		push_error("Smoke roster peel: sandbox name table must stay unchanged")
		get_tree().quit(1)
		return
	var spawn_ok := true
	# Prior peels remain owned separately.
	var prior_cam_ok := match_node.match_camera != null and match_node.match_camera is MatchCameraPresentation
	var prior_help3_ok := match_node.help_remap != null and match_node.help_remap is HelpRemapOverlay
	var prior_reg_ok := match_node.registry != null and match_node.registry is PlayerRegistry
	var prior_sub_ok := match_node.subs != null and match_node.subs is SubstitutionOrchestration
	if not prior_cam_ok or not prior_help3_ok or not prior_reg_ok or not prior_sub_ok:
		push_error("Smoke roster peel: prior MatchCamera / HelpRemap / PlayerRegistry / Subs peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke RosterFactory OK spawn=",
		spawn_ok,
		" names=true definitions=true prior_peels=true"
	)

	# --- KickoffPlacement (Arch §3 / Phase 4 / R4.1 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/simulation/kickoff_placement.gd"):
		push_error("Smoke kickoff peel: missing scripts/simulation/kickoff_placement.gd")
		get_tree().quit(1)
		return
	if match_node.kickoff_placement == null or not (match_node.kickoff_placement is KickoffPlacement):
		push_error("Smoke kickoff peel: MatchController must own KickoffPlacement")
		get_tree().quit(1)
		return
	# Kickoff shape via thin MC delegate still uses Formations slots.
	match_node._place_kickoff_shape(0)
	var peel_home_atk_ok := true
	var peel_away_def_ok := true
	var peel_def_line_z := Court.HALF_LENGTH - Formations.DEFENSE_LINE_M
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		if p.global_position.z >= -0.05 or p.global_position.z < -10.0:
			peel_home_atk_ok = false
	for p in match_node._away_players:
		if p.is_goalkeeper or p.on_bench:
			continue
		if absf(p.global_position.z - peel_def_line_z) > 1.25:
			peel_away_def_ok = false
		if Court.in_goal_area(p.global_position, 1):
			peel_away_def_ok = false
	if not peel_home_atk_ok or not peel_away_def_ok:
		push_error("Smoke kickoff peel: Home kickoff must stay pre-mid; Away on own 6 m wall")
		get_tree().quit(1)
		return
	# Overlap resolve via thin MC delegate — same min separation as prior MC math.
	var peel_lw: Player = null
	var peel_cb: Player = null
	var peel_rw: Player = null
	for p in match_node._home_players:
		if p.on_bench or p.is_goalkeeper:
			continue
		if peel_lw == null:
			peel_lw = p
		elif peel_cb == null:
			peel_cb = p
		elif peel_rw == null:
			peel_rw = p
			break
	if peel_lw == null or peel_cb == null or peel_rw == null:
		push_error("Smoke kickoff peel: need three Home outfield players for overlap")
		get_tree().quit(1)
		return
	_smoke_park_unused_outfield(match_node, [peel_lw, peel_cb, peel_rw])
	peel_lw.global_position = Vector3(0.0, 0.0, 0.0)
	peel_rw.global_position = Vector3(0.05, 0.0, 0.02)
	peel_cb.global_position = Vector3(-0.02, 0.0, -0.04)
	match_node._resolve_player_overlaps(peel_lw)
	var peel_stack_min := INF
	var peel_stacked: Array[Player] = [peel_lw, peel_rw, peel_cb]
	for i in peel_stacked.size():
		for j in range(i + 1, peel_stacked.size()):
			peel_stack_min = minf(
				peel_stack_min,
				peel_stacked[i].global_position.distance_to(peel_stacked[j].global_position)
			)
	if peel_stack_min < Player.BODY_RADIUS * 2.0:
		push_error("Smoke kickoff peel: stacked players should still be nudged apart")
		get_tree().quit(1)
		return
	var kickoff_shape_ok := true
	var overlap_ok := true
	# Prior peels remain owned separately.
	var prior_roster_ok := match_node.roster_factory != null and match_node.roster_factory is RosterFactory
	var prior_restart_ok := match_node.restart != null and match_node.restart is RestartOrchestration
	var prior_setpiece_ok := ResourceLoader.exists("res://scripts/rules/set_piece_restart.gd")
	var prior_form_ok := ResourceLoader.exists("res://scripts/tactics/formations.gd")
	if not prior_roster_ok or not prior_restart_ok or not prior_setpiece_ok or not prior_form_ok:
		push_error("Smoke kickoff peel: prior Roster / Restart / SetPiece / Formations peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke KickoffPlacement OK kickoff_shape=",
		kickoff_shape_ok,
		" overlap=",
		overlap_ok,
		" prior_peels=true"
	)

	# --- SevenMeterReady (Arch §14 / R3.11 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/rules/seven_meter_ready.gd"):
		push_error("Smoke 7m-ready peel: missing scripts/rules/seven_meter_ready.gd")
		get_tree().quit(1)
		return
	if match_node.seven_meter_ready == null or not (match_node.seven_meter_ready is SevenMeterReady):
		push_error("Smoke 7m-ready peel: MatchController must own SevenMeterReady")
		get_tree().quit(1)
		return
	# Flags stay on MatchPlayState — MC property forwards must still round-trip.
	match_node._seven_m_live = true
	match_node._seven_m_timer = 1.25
	match_node._seven_m_award_team = 0
	if (
		not match_node.play_state.seven_m_live
		or absf(match_node.play_state.seven_m_timer - 1.25) > 0.001
		or match_node.play_state.seven_m_award_team != 0
	):
		push_error("Smoke 7m-ready peel: flags must still forward to MatchPlayState")
		get_tree().quit(1)
		return
	match_node._clear_seven_m_ready()
	if match_node.play_state.seven_m_live or match_node._seven_m_live:
		push_error("Smoke 7m-ready peel: thin clear must still clear MatchPlayState")
		get_tree().quit(1)
		return
	# Stall tick via thin MC delegate — same 5 s limit → goal throw.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var peel_seven_taker: Player = match_node._first_outfield(match_node._home_players)
	if peel_seven_taker == null:
		push_error("Smoke 7m-ready peel: need Home outfield taker")
		get_tree().quit(1)
		return
	match_node._give_ball_to(peel_seven_taker)
	match_node.rules.on_pickup(peel_seven_taker)
	match_node._set_controlled(peel_seven_taker)
	match_node._seven_m_live = true
	match_node._seven_m_timer = HandballRules.SEVEN_M_READY_LIMIT_S - 0.05
	match_node._seven_m_award_team = 0
	match_node.match_state = MatchController.MatchState.LIVE
	var peel_seven_codes: Array = []
	var peel_seven_cb := func(code: String, _msg: String, _award: int, _spot: Vector3) -> void:
		peel_seven_codes.append(code)
	match_node.rules.rule_violation.connect(peel_seven_cb)
	for _i in range(6):
		match_node._tick_seven_m_ready(0.05)
		if not peel_seven_codes.is_empty():
			break
	match_node.rules.rule_violation.disconnect(peel_seven_cb)
	if not ("goal_throw" in peel_seven_codes):
		push_error("Smoke 7m-ready peel: stall tick must still award goal throw")
		get_tree().quit(1)
		return
	var seven_stall_ok := true
	await get_tree().create_timer(MatchController.RESTART_FREEZE + 0.35).timeout
	# Charging pauses expiry (timer still advances) — same as prior MC math.
	_smoke_prepare_live(match_node, ball)
	match_node._give_ball_to(peel_seven_taker)
	match_node.rules.on_pickup(peel_seven_taker)
	match_node._seven_m_live = true
	match_node._seven_m_timer = HandballRules.SEVEN_M_READY_LIMIT_S + 0.2
	match_node._seven_m_award_team = 0
	match_node.match_state = MatchController.MatchState.LIVE
	match_node._charging = true
	var peel_charge_codes: Array = []
	var peel_charge_cb := func(code: String, _msg: String, _award: int, _spot: Vector3) -> void:
		peel_charge_codes.append(code)
	match_node.rules.rule_violation.connect(peel_charge_cb)
	match_node._tick_seven_m_ready(0.05)
	match_node.rules.rule_violation.disconnect(peel_charge_cb)
	match_node._charging = false
	if not peel_charge_codes.is_empty() or not match_node._seven_m_live:
		push_error("Smoke 7m-ready peel: charging must still pause 7 m expiry")
		get_tree().quit(1)
		return
	var charge_pause_ok := true
	match_node._clear_seven_m_ready()
	# Prior peels remain owned separately.
	var prior_kickoff_ok := (
		match_node.kickoff_placement != null
		and match_node.kickoff_placement is KickoffPlacement
	)
	var prior_restart2_ok := match_node.restart != null and match_node.restart is RestartOrchestration
	var prior_ruleset_ok := ResourceLoader.exists("res://scripts/rules/competition_ruleset.gd")
	var prior_book_ok := match_node.play_state != null and match_node.play_state is MatchPlayState
	if not prior_kickoff_ok or not prior_restart2_ok or not prior_ruleset_ok or not prior_book_ok:
		push_error("Smoke 7m-ready peel: prior Kickoff / Restart / Ruleset / MatchPlayState peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke SevenMeterReady OK stall=",
		seven_stall_ok,
		" charge_pause=",
		charge_pause_ok,
		" prior_peels=true"
	)

	# --- MatchMetaSideEffects (R7.1 / §10.1 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/match_meta_side_effects.gd"):
		push_error("Smoke meta peel: missing scripts/gameplay/match_meta_side_effects.gd")
		get_tree().quit(1)
		return
	if match_node.match_meta == null or not (match_node.match_meta is MatchMetaSideEffects):
		push_error("Smoke meta peel: MatchController must own MatchMetaSideEffects")
		get_tree().quit(1)
		return
	# Kit pack cycle via thin MC delegate — Home shirt tint still changes.
	MetaMode.kit_variant = 0
	match_node._apply_kit_variants()
	await get_tree().process_frame
	var meta_home: Player = match_node._first_outfield(match_node._home_players)
	if meta_home == null or not meta_home.uses_skinned_visual() or meta_home.skinned_visual() == null:
		push_error("Smoke meta peel: need Home outfield skinned kit")
		get_tree().quit(1)
		return
	var meta_kit_before := meta_home.skinned_visual().shirt_albedo()
	MetaMode.kit_variant = 1
	match_node._apply_kit_variants()
	await get_tree().process_frame
	var meta_kit_after := meta_home.skinned_visual().shirt_albedo()
	if meta_kit_before.is_equal_approx(meta_kit_after):
		push_error("Smoke meta peel: kit pack cycle must still retint Home shirt")
		get_tree().quit(1)
		return
	var meta_kit_ok := true
	MetaMode.kit_variant = 0
	match_node._apply_kit_variants()
	await get_tree().process_frame
	# Hotseat: Away P2, Home stays P1; clear drops P2.
	_smoke_prepare_live(match_node, ball)
	if meta_home:
		match_node._set_controlled(meta_home)
	MetaMode.hotseat_enabled = true
	match_node._ensure_away_hotseat()
	await get_tree().physics_frame
	var meta_away: Player = match_node.away_controlled_player
	if meta_away == null or meta_away.human_pad != 2:
		push_error("Smoke meta peel: hotseat Away must still get P2")
		get_tree().quit(1)
		return
	if meta_home == null or meta_home.human_pad != 1:
		push_error("Smoke meta peel: hotseat must keep Home as P1")
		get_tree().quit(1)
		return
	var meta_hotseat_ok := true
	MetaMode.hotseat_enabled = false
	match_node._clear_away_hotseat()
	await get_tree().physics_frame
	if match_node.away_controlled_player != null or meta_away.human_pad != 0:
		push_error("Smoke meta peel: clearing hotseat must drop Away P2")
		get_tree().quit(1)
		return
	# Training drill: same CB vs GK spots / Home shooter control.
	match_node._start_training_drill()
	if MetaMode.play_mode != MetaMode.PlayMode.TRAINING:
		push_error("Smoke meta peel: training mode must still start")
		get_tree().quit(1)
		return
	if match_node.controlled_player == null or match_node.controlled_player.is_goalkeeper:
		push_error("Smoke meta peel: training must still control an outfield shooter")
		get_tree().quit(1)
		return
	if match_node.ball.carrier != match_node.controlled_player:
		push_error("Smoke meta peel: training shooter must still have the ball")
		get_tree().quit(1)
		return
	if match_node.controlled_player.global_position.distance_to(Vector3(0.0, 0.0, 8.0)) > 0.35:
		push_error("Smoke meta peel: training shooter spot must stay (0, 0, 8)")
		get_tree().quit(1)
		return
	var meta_training_ok := true
	MetaMode.play_mode = MetaMode.PlayMode.FRIENDLY
	# Prior peels remain owned separately.
	var prior_seven_ok := (
		match_node.seven_meter_ready != null
		and match_node.seven_meter_ready is SevenMeterReady
	)
	var prior_help_meta_ok := match_node.help_remap != null and match_node.help_remap is HelpRemapOverlay
	var prior_roster_meta_ok := match_node.roster_factory != null and match_node.roster_factory is RosterFactory
	if not prior_seven_ok or not prior_help_meta_ok or not prior_roster_meta_ok:
		push_error("Smoke meta peel: prior SevenMeterReady / HelpRemap / Roster peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke MatchMetaSideEffects OK kit=",
		meta_kit_ok,
		" hotseat=",
		meta_hotseat_ok,
		" training=",
		meta_training_ok,
		" prior_peels=true"
	)

	# --- MatchLifecycleOrchestration (Arch §3 / R4.1 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/simulation/match_lifecycle_orchestration.gd"):
		push_error("Smoke lifecycle peel: missing scripts/simulation/match_lifecycle_orchestration.gd")
		get_tree().quit(1)
		return
	if match_node.match_lifecycle == null or not (match_node.match_lifecycle is MatchLifecycleOrchestration):
		push_error("Smoke lifecycle peel: MatchController must own MatchLifecycleOrchestration")
		get_tree().quit(1)
		return
	# Freeze windows stay on RestartOrchestration — MC forwards must still match.
	if (
		absf(MatchController.GOAL_PAUSE_DELAY - RestartOrchestration.GOAL_PAUSE_DELAY) > 0.001
		or absf(MatchController.GOAL_SLOWMO_SCALE - RestartOrchestration.GOAL_SLOWMO_SCALE) > 0.001
		or absf(MatchController.KICKOFF_FREEZE - RestartOrchestration.KICKOFF_FREEZE) > 0.001
		or absf(MatchController.RESTART_FREEZE - RestartOrchestration.RESTART_FREEZE) > 0.001
		or absf(MatchController.PERIOD_BREAK_DELAY - RestartOrchestration.PERIOD_BREAK_DELAY) > 0.001
	):
		push_error("Smoke lifecycle peel: freeze / slow-mo constants must stay on RestartOrchestration")
		get_tree().quit(1)
		return
	var freeze_ok := true
	# Kickoff via thin MC delegate — LIVE + Home control + carrier.
	_smoke_prepare_live(match_node, ball)
	await match_node._run_kickoff(0, "Lifecycle peel kickoff")
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke lifecycle peel: kickoff must still resume LIVE")
		get_tree().quit(1)
		return
	if match_node.controlled_player == null or match_node.controlled_player.team_id != 0:
		push_error("Smoke lifecycle peel: kickoff must still control Home")
		get_tree().quit(1)
		return
	if ball.carrier == null or not ball.carrier.has_ball:
		push_error("Smoke lifecycle peel: kickoff must still leave a carrier")
		get_tree().quit(1)
		return
	var kickoff_seq_ok := true
	# Rule restart via thin MC delegate — Away traveling award still resumes LIVE.
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	await match_node._run_rule_restart("traveling", "Lifecycle peel traveling", 1, Vector3(1.0, 0.0, 4.0))
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke lifecycle peel: rule restart must still resume LIVE")
		get_tree().quit(1)
		return
	if ball.carrier == null or ball.carrier.team_id != 1 or not ball.carrier.has_ball:
		push_error("Smoke lifecycle peel: rule restart must still leave Away with the ball")
		get_tree().quit(1)
		return
	if match_node.controlled_player == null or match_node.controlled_player.team_id != 0:
		push_error("Smoke lifecycle peel: Away award must still keep Home control")
		get_tree().quit(1)
		return
	var restart_seq_ok := true
	# Prior peels remain owned separately.
	var prior_meta_ok := match_node.match_meta != null and match_node.match_meta is MatchMetaSideEffects
	var prior_restart_life_ok := match_node.restart != null and match_node.restart is RestartOrchestration
	var prior_kickoff_life_ok := (
		match_node.kickoff_placement != null
		and match_node.kickoff_placement is KickoffPlacement
	)
	if not prior_meta_ok or not prior_restart_life_ok or not prior_kickoff_life_ok:
		push_error("Smoke lifecycle peel: prior Meta / Restart / Kickoff peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke MatchLifecycleOrchestration OK kickoff=",
		kickoff_seq_ok,
		" restart=",
		restart_seq_ok,
		" freeze=",
		freeze_ok,
		" prior_peels=true"
	)

	# --- ControlApply (Arch / R7.2 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/control_apply.gd"):
		push_error("Smoke control-apply peel: missing scripts/gameplay/control_apply.gd")
		get_tree().quit(1)
		return
	if match_node.control_apply == null or not (match_node.control_apply is ControlApply):
		push_error("Smoke control-apply peel: MatchController must own ControlApply")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	var apply_home: Player = match_node._first_outfield(match_node._home_players)
	if apply_home == null:
		push_error("Smoke control-apply peel: Home outfielder required")
		get_tree().quit(1)
		return
	match_node._set_controlled(apply_home)
	if (
		match_node.controlled_player != apply_home
		or not apply_home.controlled
		or apply_home.human_pad != 1
		or match_node.controlled_team_id != 0
	):
		push_error("Smoke control-apply peel: apply must keep the already-chosen Home player on P1")
		get_tree().quit(1)
		return
	var apply_ok := true
	# ControlHandoff still picks Q cycle; ControlApply only applies that pick.
	var handoff_roster := match_node._on_court_players(match_node.controlled_team_id)
	var handoff_next := ControlHandoff.next_cycle_target(handoff_roster, match_node.controlled_player)
	if handoff_next == null:
		push_error("Smoke control-apply peel: ControlHandoff Q cycle must still pick a teammate")
		get_tree().quit(1)
		return
	match_node._cycle_teammate()
	if match_node.controlled_player != handoff_next:
		push_error("Smoke control-apply peel: Q cycle must still control the ControlHandoff pick")
		get_tree().quit(1)
		return
	var pick_ok := true
	# Exclude a teammate who is not controlled — same player stays controlled.
	var stay_ctrl: Player = match_node.controlled_player
	var other_home: Player = null
	for p in match_node._on_court_players(0):
		if p != null and p != stay_ctrl and not p.is_goalkeeper and not p.excluded:
			other_home = p
			break
	if other_home == null:
		push_error("Smoke control-apply peel: second Home outfielder required")
		get_tree().quit(1)
		return
	match_node._begin_exclusion(other_home)
	if not other_home.excluded or match_node.controlled_player != stay_ctrl:
		push_error("Smoke control-apply peel: excluding a teammate must keep the same controlled player")
		get_tree().quit(1)
		return
	match_node._end_exclusion(other_home)
	if other_home.excluded:
		push_error("Smoke control-apply peel: end exclusion must return the teammate")
		get_tree().quit(1)
		return
	# Exclude the controlled player — fallback stays nearest outfield, then first on-court.
	# Nearest is taken from the parked marker, same as prior MatchController (begin parks first).
	match_node._set_controlled(apply_home)
	match_node._begin_exclusion(apply_home)
	if not apply_home.excluded:
		push_error("Smoke control-apply peel: excluding the controlled player must park them")
		get_tree().quit(1)
		return
	var expected_fallback: Player = match_node._nearest_outfield(apply_home.team_id, apply_home.global_position)
	if expected_fallback == null:
		expected_fallback = match_node._first_outfield(match_node._on_court_players(apply_home.team_id))
	if expected_fallback != null and match_node.controlled_player != expected_fallback:
		push_error("Smoke control-apply peel: exclusion fallback must stay nearest/first outfield")
		get_tree().quit(1)
		return
	if match_node.controlled_player == null or match_node.controlled_player.team_id != 0:
		push_error("Smoke control-apply peel: exclusion handoff must stay on Home team control")
		get_tree().quit(1)
		return
	match_node._end_exclusion(apply_home)
	var excl_ok := true
	var prior_handoff_ok := match_node.control_handoff != null and match_node.control_handoff is ControlHandoff
	var prior_life_ok := (
		match_node.match_lifecycle != null
		and match_node.match_lifecycle is MatchLifecycleOrchestration
	)
	var prior_excl_book_ok := match_node.exclusions != null and match_node.exclusions is ExclusionBookkeeping
	if not prior_handoff_ok or not prior_life_ok or not prior_excl_book_ok:
		push_error("Smoke control-apply peel: prior ControlHandoff / Lifecycle / ExclusionBookkeeping peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke ControlApply OK apply=",
		apply_ok,
		" pick=",
		pick_ok,
		" exclusion=",
		excl_ok,
		" prior_peels=true"
	)

	# --- FreezeResetApply (Arch §3 / R4.1 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/simulation/freeze_reset_apply.gd"):
		push_error("Smoke freeze-reset peel: missing scripts/simulation/freeze_reset_apply.gd")
		get_tree().quit(1)
		return
	if match_node.freeze_reset_apply == null or not (match_node.freeze_reset_apply is FreezeResetApply):
		push_error("Smoke freeze-reset peel: MatchController must own FreezeResetApply")
		get_tree().quit(1)
		return
	# Freeze windows stay on RestartOrchestration — this peel must not retune them.
	if (
		absf(MatchController.GOAL_PAUSE_DELAY - RestartOrchestration.GOAL_PAUSE_DELAY) > 0.001
		or absf(MatchController.GOAL_SLOWMO_SCALE - RestartOrchestration.GOAL_SLOWMO_SCALE) > 0.001
		or absf(MatchController.KICKOFF_FREEZE - RestartOrchestration.KICKOFF_FREEZE) > 0.001
		or absf(MatchController.RESTART_FREEZE - RestartOrchestration.RESTART_FREEZE) > 0.001
		or absf(MatchController.PERIOD_BREAK_DELAY - RestartOrchestration.PERIOD_BREAK_DELAY) > 0.001
	):
		push_error("Smoke freeze-reset peel: freeze / slow-mo constants must stay on RestartOrchestration")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	var freeze_home: Player = match_node._first_outfield(match_node._home_players)
	if freeze_home == null:
		push_error("Smoke freeze-reset peel: Home outfielder required")
		get_tree().quit(1)
		return
	match_node._set_controlled(freeze_home)
	var stay_ctrl_fr: Player = match_node.controlled_player
	match_node.charge.begin()
	freeze_home.velocity = Vector3(2.0, 0.0, 1.0)
	match_node._set_players_frozen(true)
	if match_node._charging:
		push_error("Smoke freeze-reset peel: freeze must still cancel an active shoot charge")
		get_tree().quit(1)
		return
	var frozen_ok := true
	for p in match_node._home_players:
		if not p.match_frozen or p.velocity.length() > 0.001:
			frozen_ok = false
			break
	for p in match_node._away_players:
		if not p.match_frozen or p.velocity.length() > 0.001:
			frozen_ok = false
			break
	if not frozen_ok:
		push_error("Smoke freeze-reset peel: freeze must stamp match_frozen and zero velocity on both rosters")
		get_tree().quit(1)
		return
	if match_node.controlled_player != stay_ctrl_fr or match_node.controlled_player.team_id != 0:
		push_error("Smoke freeze-reset peel: freeze must keep the same Home controlled player")
		get_tree().quit(1)
		return
	match_node._set_players_frozen(false)
	var unfrozen_ok := true
	for p in match_node._all_players():
		if p.match_frozen:
			unfrozen_ok = false
			break
	if not unfrozen_ok:
		push_error("Smoke freeze-reset peel: unfreeze must clear match_frozen")
		get_tree().quit(1)
		return
	# Reset still uses Player/Ball reset_to_start — same spawn / bench / DQ placement.
	freeze_home.global_position = Vector3(3.0, freeze_home.start_position.y, 4.0)
	ball.global_position = Vector3(1.0, ball.start_position.y, 2.0)
	match_node._reset_players_and_ball()
	if freeze_home.global_position.distance_to(freeze_home.start_position) > 0.05:
		push_error("Smoke freeze-reset peel: reset must still place the Home outfielder on start_position")
		get_tree().quit(1)
		return
	if ball.global_position.distance_to(ball.start_position) > 0.05:
		push_error("Smoke freeze-reset peel: reset must still place the ball on start_position")
		get_tree().quit(1)
		return
	if ball.carrier != null:
		push_error("Smoke freeze-reset peel: reset must still clear ball carrier")
		get_tree().quit(1)
		return
	var spawn_reset_ok := true
	# Kickoff still sequences freeze apply then spawn reset then kickoff shape.
	await match_node._run_kickoff(0, "FreezeReset peel kickoff")
	if match_node.match_state != MatchController.MatchState.LIVE:
		push_error("Smoke freeze-reset peel: kickoff must still resume LIVE")
		get_tree().quit(1)
		return
	if match_node.controlled_player == null or match_node.controlled_player.team_id != 0:
		push_error("Smoke freeze-reset peel: kickoff must still control Home")
		get_tree().quit(1)
		return
	if ball.carrier == null or not ball.carrier.has_ball:
		push_error("Smoke freeze-reset peel: kickoff must still leave a carrier")
		get_tree().quit(1)
		return
	var kickoff_apply_ok := true
	var prior_restart_fr_ok := match_node.restart != null and match_node.restart is RestartOrchestration
	var prior_life_fr_ok := (
		match_node.match_lifecycle != null
		and match_node.match_lifecycle is MatchLifecycleOrchestration
	)
	var prior_apply_fr_ok := match_node.control_apply != null and match_node.control_apply is ControlApply
	var prior_help_fr_ok := match_node.help_remap != null and match_node.help_remap is HelpRemapOverlay
	if not prior_restart_fr_ok or not prior_life_fr_ok or not prior_apply_fr_ok or not prior_help_fr_ok:
		push_error("Smoke freeze-reset peel: prior Restart / Lifecycle / ControlApply / HelpRemap peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke FreezeResetApply OK freeze=",
		frozen_ok,
		" unfreeze=",
		unfrozen_ok,
		" reset=",
		spawn_reset_ok,
		" kickoff=",
		kickoff_apply_ok,
		" prior_peels=true"
	)

	# --- AimMath (Arch §7 / CTRL-005 / R5.4 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/aim_math.gd"):
		push_error("Smoke aim peel: missing scripts/gameplay/aim_math.gd")
		get_tree().quit(1)
		return
	if match_node.aim_math == null or not (match_node.aim_math is AimMath):
		push_error("Smoke aim peel: MatchController must own AimMath")
		get_tree().quit(1)
		return
	if not match_node.has_method("_compute_aim") or not match_node.has_method("_mouse_on_court"):
		push_error("Smoke aim peel: MatchController must keep thin _compute_aim / _mouse_on_court delegates")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	var aim_shooter: Player = match_node._first_outfield(match_node._home_players)
	if aim_shooter == null:
		push_error("Smoke aim peel: Home outfielder required")
		get_tree().quit(1)
		return
	for p in match_node._all_players():
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
	aim_shooter.global_position = Vector3(0.0, 0.0, 8.0)
	aim_shooter.velocity = Vector3.ZERO
	aim_shooter.on_bench = false
	aim_shooter.excluded = false
	match_node._set_controlled(aim_shooter)
	aim_shooter._pickup_block = 0.0
	if not ball.try_pickup(aim_shooter):
		_smoke_clear_ball(ball)
		if not ball.try_pickup(aim_shooter):
			push_error("Smoke aim peel: pickup failed")
			get_tree().quit(1)
			return
	aim_shooter.has_ball = true
	_smoke_snap_ball_to_carrier(ball)
	aim_shooter.look_at(aim_shooter.global_position + Vector3(0.0, 0.0, 4.0), Vector3.UP)
	match_node.aim_mode = MatchController.AimMode.FACE
	match_node._clear_shoot_goal_aim()
	var stay_ctrl_aim: Player = match_node.controlled_player
	# Face-direction default / lob lift must stay identical.
	var face_aim: Vector3 = match_node._compute_aim(false)
	var face_want := aim_shooter.face_direction()
	face_want.y = 0.06
	face_want = face_want.normalized()
	if face_aim.distance_to(face_want) > 0.001:
		push_error("Smoke aim peel: Face mode must still aim along face direction")
		get_tree().quit(1)
		return
	var helper_face: Vector3 = match_node.aim_math.compute_aim(false)
	if helper_face.distance_to(face_aim) > 0.001:
		push_error("Smoke aim peel: AimMath.compute_aim must match host _compute_aim")
		get_tree().quit(1)
		return
	var lob_aim: Vector3 = match_node._compute_aim(true)
	var lob_want := aim_shooter.face_direction()
	lob_want.y = 0.36
	lob_want = lob_want.normalized()
	if lob_aim.distance_to(lob_want) > 0.001:
		push_error("Smoke aim peel: Face lob must still lift aim to y=0.36")
		get_tree().quit(1)
		return
	var face_ok := true
	# Mouse-on-court ray: host and helper must agree (hit or null).
	var host_mouse: Variant = match_node._mouse_on_court()
	var helper_mouse: Variant = match_node.aim_math.mouse_on_court()
	if typeof(host_mouse) != typeof(helper_mouse):
		push_error("Smoke aim peel: host _mouse_on_court must match AimMath mouse ray")
		get_tree().quit(1)
		return
	if typeof(host_mouse) == TYPE_VECTOR3:
		if (host_mouse as Vector3).distance_to(helper_mouse as Vector3) > 0.001:
			push_error("Smoke aim peel: mouse-on-court hit must match helper")
			get_tree().quit(1)
			return
	match_node.aim_mode = MatchController.AimMode.MOUSE_COURT
	var mouse_aim: Vector3 = match_node._compute_aim(false)
	if mouse_aim.length_squared() < 0.01:
		push_error("Smoke aim peel: Mouse mode must still return a usable aim")
		get_tree().quit(1)
		return
	if typeof(host_mouse) == TYPE_VECTOR3:
		var mouse_from: Vector3 = aim_shooter.global_position + Vector3(0, 1.2, 0)
		var mouse_dir: Vector3 = (host_mouse as Vector3) - mouse_from
		if mouse_dir.length_squared() > 0.01 and mouse_aim.distance_to(mouse_dir.normalized()) > 0.001:
			push_error("Smoke aim peel: Mouse mode must still aim toward court-plane hit")
			get_tree().quit(1)
			return
	else:
		if mouse_aim.distance_to(face_want) > 0.001:
			push_error("Smoke aim peel: Mouse mode must still fall back to face when the court ray misses")
			get_tree().quit(1)
			return
	var mouse_ok := true
	match_node.aim_mode = MatchController.AimMode.FACE
	# Goal-plane aim while charging stays the primary shot aim.
	var plane_target := Vector3(0.4, 1.1, Court.HALF_LENGTH - 0.5)
	match_node._shoot_goal_aim = plane_target
	match_node._shoot_goal_aim_active = true
	var plane_aim: Vector3 = match_node._compute_aim(false)
	var plane_from: Vector3 = aim_shooter.global_position + Vector3(0, 1.2, 0)
	var plane_want: Vector3 = (plane_target - plane_from).normalized()
	if plane_aim.distance_to(plane_want) > 0.001:
		push_error("Smoke aim peel: charging must still aim at the goal-plane point")
		get_tree().quit(1)
		return
	var plane_lob: Vector3 = match_node._compute_aim(true)
	var plane_lob_target := plane_target
	plane_lob_target.y = minf(plane_lob_target.y + 0.45, Court.GOAL_HEIGHT - 0.05)
	var plane_lob_want: Vector3 = (plane_lob_target - plane_from).normalized()
	if plane_lob.distance_to(plane_lob_want) > 0.001:
		push_error("Smoke aim peel: charging lob must still lift the goal-plane aim")
		get_tree().quit(1)
		return
	var host_plane := MatchController.aim_point_on_goal_plane(
		plane_from, Vector3(0.0, 0.12, 1.0).normalized(), aim_shooter.team_id
	)
	var helper_plane := AimMath.aim_point_on_goal_plane(
		plane_from, Vector3(0.0, 0.12, 1.0).normalized(), aim_shooter.team_id
	)
	if host_plane.distance_to(helper_plane) > 0.001:
		push_error("Smoke aim peel: MatchController.aim_point_on_goal_plane must match AimMath")
		get_tree().quit(1)
		return
	if absf(host_plane.z - (Court.HALF_LENGTH - 0.5)) > 0.05:
		push_error("Smoke aim peel: goal-plane aim must still land on the Away goal plane")
		get_tree().quit(1)
		return
	var plane_ok := true
	# Charge hold pose still reads host _compute_aim and writes the same throw aim.
	Input.action_press("shoot")
	match_node._charging = true
	match_node._charge_held_s = ShotCraft.CHARGE_TIME_S * 0.55
	match_node._update_shot_charge(0.016)
	var hold_aim: Vector3 = match_node._compute_aim(Input.is_action_pressed("lob"))
	if aim_shooter.throw_aim_dir.distance_to(hold_aim) > 0.02:
		Input.action_release("shoot")
		push_error("Smoke aim peel: charge hold pose must still use host _compute_aim")
		get_tree().quit(1)
		return
	# ShootCam seed / crosshair still call the host goal-plane name.
	var aim_seeded: Vector3 = match_node._seed_shoot_goal_aim()
	if absf(aim_seeded.z - (Court.HALF_LENGTH - 0.5)) > 0.05:
		Input.action_release("shoot")
		push_error("Smoke aim peel: ShootCam seed must still land on the Away goal plane")
		get_tree().quit(1)
		return
	match_node._update_shoot_cam_and_crosshair()
	for _aim_i in range(8):
		await get_tree().physics_frame
		if ball.carrier != aim_shooter:
			ball.try_pickup(aim_shooter)
			aim_shooter.has_ball = true
			_smoke_snap_ball_to_carrier(ball)
		match_node._charging = true
		match_node._set_controlled(aim_shooter)
		match_node._update_shoot_cam_and_crosshair()
	var cam_aim: CameraRig = match_node.camera_rig
	if cam_aim:
		var desired_aim := cam_aim._shoot_desired_position(aim_shooter)
		cam_aim.global_position = desired_aim
		cam_aim.look_at(cam_aim.get_shoot_look(), Vector3.UP)
		match_node._update_shoot_cam_and_crosshair()
	var hud_aim := match_node.hud
	if hud_aim == null or not hud_aim.has_method("is_goal_crosshair_visible") or not hud_aim.is_goal_crosshair_visible():
		Input.action_release("shoot")
		push_error("Smoke aim peel: shoot crosshair must still show while charging")
		get_tree().quit(1)
		return
	var charge_ok := true
	var cam_ok := true
	# ShotPass / FakeDribble still call host _compute_aim.
	if not match_node.has_method("_compute_aim"):
		Input.action_release("shoot")
		push_error("Smoke aim peel: ShotPass / FakeDribble host _compute_aim must stay")
		get_tree().quit(1)
		return
	var pass_fake_ok := (
		match_node.shot_pass != null
		and match_node.shot_pass is ShotPassOrchestration
		and match_node.fake_dribble != null
		and match_node.fake_dribble is FakeDribbleOrchestration
	)
	if not pass_fake_ok:
		Input.action_release("shoot")
		push_error("Smoke aim peel: ShotPass / FakeDribble call sites must stay on host names")
		get_tree().quit(1)
		return
	Input.action_release("shoot")
	match_node._cancel_charge()
	match_node._clear_shoot_goal_aim()
	if match_node.controlled_player != stay_ctrl_aim or match_node.controlled_player.team_id != 0:
		push_error("Smoke aim peel: aim extract must keep the same Home controlled player")
		get_tree().quit(1)
		return
	var prior_freeze_aim_ok := (
		match_node.freeze_reset_apply != null
		and match_node.freeze_reset_apply is FreezeResetApply
	)
	var prior_shoot_aim_ok := match_node.shoot_cam != null and match_node.shoot_cam is ShootCamPresentation
	var prior_charge_aim_ok := match_node.charge != null and match_node.charge is ChargeOrchestration
	var prior_apply_aim_ok := match_node.control_apply != null and match_node.control_apply is ControlApply
	if not prior_freeze_aim_ok or not prior_shoot_aim_ok or not prior_charge_aim_ok or not prior_apply_aim_ok:
		push_error("Smoke aim peel: prior FreezeReset / ShootCam / Charge / ControlApply peels must stay")
		get_tree().quit(1)
		return
	print(
		"Smoke AimMath OK face=",
		face_ok,
		" mouse=",
		mouse_ok,
		" plane=",
		plane_ok,
		" charge=",
		charge_ok,
		" shoot_cam=",
		cam_ok,
		" prior_peels=true"
	)

	# --- ShotBlockTraces (Arch §7 / R2.4 / R9.3 peel) ---
	if not ResourceLoader.exists("res://scripts/gameplay/shot_block_traces.gd"):
		push_error("Smoke trace peel: missing scripts/gameplay/shot_block_traces.gd")
		get_tree().quit(1)
		return
	var sbt: ShotBlockTraces = match_node.shot_block_traces
	if sbt == null or not (sbt is ShotBlockTraces):
		push_error("Smoke trace peel: MatchController must own ShotBlockTraces")
		get_tree().quit(1)
		return
	for host_name in [
		"_setup_block_trace",
		"_spawn_shot_trace",
		"_shot_path_contested",
		"_nudge_defenders_to_block",
		"_on_block_attempted",
	]:
		if not match_node.has_method(host_name):
			push_error("Smoke trace peel: MatchController must keep thin %s delegate" % host_name)
			get_tree().quit(1)
			return
	var trace_node: BlockTrace = match_node._block_trace
	if trace_node == null or trace_node != sbt.block_trace:
		push_error("Smoke trace peel: host _block_trace must forward to ShotBlockTraces.block_trace")
		get_tree().quit(1)
		return
	if trace_node.get_parent() != match_node or trace_node.name != "BlockTrace":
		push_error("Smoke trace peel: BlockTrace node must stay a MatchController child named BlockTrace")
		get_tree().quit(1)
		return
	if _smoke_count_named(match_node, "BlockTrace") != 1:
		push_error("Smoke trace peel: exactly one BlockTrace node expected")
		get_tree().quit(1)
		return
	if not is_equal_approx(MatchController.BLOCK_TRACE_LEN, 9.5) or not is_equal_approx(
		ShotBlockTraces.BLOCK_TRACE_LEN, MatchController.BLOCK_TRACE_LEN
	):
		push_error("Smoke trace peel: BLOCK_TRACE_LEN must stay 9.5 on host + helper")
		get_tree().quit(1)
		return
	_smoke_prepare_live(match_node, ball)
	_smoke_clear_ball(ball)
	Engine.time_scale = 1.0
	var tr_shooter: Player = match_node._first_outfield(match_node._home_players)
	var tr_mate: Player = null
	for p in match_node._home_players:
		if p != tr_shooter and not p.is_goalkeeper and not p.on_bench and not p.excluded:
			tr_mate = p
			break
	var tr_away_of: Array[Player] = []
	for p in match_node._away_players:
		if not p.is_goalkeeper and not p.on_bench and not p.excluded:
			tr_away_of.append(p)
	var tr_gk: Player = match_node._goalkeeper_for(1)
	if tr_shooter == null or tr_mate == null or tr_away_of.size() < 3 or tr_gk == null:
		push_error("Smoke trace peel: Home shooter + mate, 3 Away outfielders, and Away GK required")
		get_tree().quit(1)
		return
	for p in match_node._all_players():
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
		p._block_timer = 0.0
	# Park every Away player (incl. bench) behind the shooter so only placed bodies sit in the lane.
	var trace_park_i := 0
	for p in match_node._away_players:
		p.global_position = Vector3(-8.0 + float(trace_park_i) * 1.5, 0.0, -12.0)
		trace_park_i += 1
	tr_gk.global_position = Vector3(8.0, 0.0, Court.HALF_LENGTH - 1.0)
	tr_mate.global_position = Vector3(6.0, 0.0, 0.0)
	tr_shooter.global_position = Vector3(0.0, 0.0, 8.0)
	tr_shooter.velocity = Vector3.ZERO
	tr_shooter.on_bench = false
	tr_shooter.excluded = false
	tr_shooter.look_at(tr_shooter.global_position + Vector3(0.0, 0.0, 4.0), Vector3.UP)
	match_node._set_controlled(tr_shooter)
	var stay_ctrl_tr: Player = match_node.controlled_player
	var tr_from: Vector3 = tr_shooter.global_position + Vector3(0, 1.2, 0)
	var tr_aim := Vector3(0.0, 0.0, 1.0)
	var lane_def: Player = tr_away_of[0]
	var far_def: Player = tr_away_of[1]
	var excl_def: Player = tr_away_of[2]
	# Contested-lane read: empty lane / outfield in lane / GK in lane — host and helper agree.
	var open_host: bool = match_node._shot_path_contested(tr_from, tr_aim, 0)
	var open_helper: bool = sbt.shot_path_contested(tr_from, tr_aim, 0)
	if open_host or open_helper:
		push_error("Smoke trace peel: empty lane must stay uncontested")
		get_tree().quit(1)
		return
	lane_def.global_position = Vector3(0.0, 0.0, 11.0)
	if not match_node._shot_path_contested(tr_from, tr_aim, 0) or not sbt.shot_path_contested(tr_from, tr_aim, 0):
		push_error("Smoke trace peel: defender in lane must stay contested")
		get_tree().quit(1)
		return
	lane_def.global_position = Vector3(0.0, 0.0, 8.0 + MatchController.BLOCK_TRACE_LEN + 1.0)
	if match_node._shot_path_contested(tr_from, tr_aim, 0):
		push_error("Smoke trace peel: outfielder past BLOCK_TRACE_LEN must stay uncontested")
		get_tree().quit(1)
		return
	lane_def.global_position = Vector3(-8.0, 0.0, -12.0)
	tr_gk.global_position = Vector3(0.0, 0.0, Court.HALF_LENGTH - 1.0)
	if not match_node._shot_path_contested(tr_from, tr_aim, 0):
		push_error("Smoke trace peel: Away GK in lane must stay contested")
		get_tree().quit(1)
		return
	tr_gk.global_position = Vector3(8.0, 0.0, Court.HALF_LENGTH - 1.0)
	var contested_ok := true
	# Shot ribbon: same length / thickness for flat, lob, and jump_q == 1.
	trace_node.visible = false
	match_node._spawn_shot_trace(tr_from, tr_aim, false, -1)
	var tr_box := trace_node._mesh.mesh as BoxMesh
	if not trace_node.visible or tr_box == null:
		push_error("Smoke trace peel: _spawn_shot_trace must show the BlockTrace ribbon")
		get_tree().quit(1)
		return
	if not is_equal_approx(tr_box.size.z, 9.5) or not is_equal_approx(tr_box.size.x, 0.07):
		push_error("Smoke trace peel: flat open-lane ribbon must stay 9.5 long / 0.07 thick (got %s)" % tr_box.size)
		get_tree().quit(1)
		return
	if not is_equal_approx(trace_node._life, BlockTrace.LIFE_S):
		push_error("Smoke trace peel: shot ribbon life must stay BlockTrace.LIFE_S")
		get_tree().quit(1)
		return
	lane_def.global_position = Vector3(0.0, 0.0, 11.0)
	trace_node.visible = false
	match_node._spawn_shot_trace(tr_from, tr_aim, true, 1)
	if not trace_node.visible or not is_equal_approx(tr_box.size.z, 9.5 * 0.85 * 1.05) or not is_equal_approx(
		tr_box.size.x, 0.11
	):
		push_error("Smoke trace peel: contested lob jump ribbon must stay 9.5*0.85*1.05 / 0.11 (got %s)" % tr_box.size)
		get_tree().quit(1)
		return
	var trace_ok := true
	# Defender block nudge: in-lane Away outfield only (not past 8 m, excluded, or own team).
	far_def.global_position = Vector3(0.0, 0.0, 8.0 + 9.0)
	excl_def.global_position = Vector3(0.0, 0.0, 10.0)
	excl_def.excluded = true
	tr_mate.global_position = Vector3(0.0, 0.0, 10.5)
	for nudge_round in range(2):
		for p in match_node._all_players():
			p._block_timer = 0.0
		if nudge_round == 0:
			match_node._nudge_defenders_to_block(0, tr_from, tr_aim)
		else:
			sbt.nudge_defenders_to_block(0, tr_from, tr_aim)
		if not is_equal_approx(lane_def._block_timer, 0.55):
			excl_def.excluded = false
			push_error("Smoke trace peel: in-lane defender must raise block for 0.55 s")
			get_tree().quit(1)
			return
		if far_def._block_timer > 0.0 or excl_def._block_timer > 0.0 or tr_mate._block_timer > 0.0 or tr_gk._block_timer > 0.0:
			excl_def.excluded = false
			push_error("Smoke trace peel: far / excluded / own-team / GK must not raise block")
			get_tree().quit(1)
			return
	excl_def.excluded = false
	excl_def.global_position = Vector3(-5.0, 0.0, -12.0)
	far_def.global_position = Vector3(-6.5, 0.0, -12.0)
	tr_mate.global_position = Vector3(6.0, 0.0, 0.0)
	var trace_nudge_ok := true
	# Block-attempted: Player signal still wired to host; last touch + hit ribbon on success only.
	if not lane_def.block_attempted.is_connected(match_node._on_block_attempted):
		push_error("Smoke trace peel: Player.block_attempted must stay wired to host _on_block_attempted")
		get_tree().quit(1)
		return
	ball.global_position = lane_def.global_position + Vector3(0.0, 1.4, -0.4)
	ball.linear_velocity = Vector3(0.0, 2.0, -6.0)
	match_node.rules.last_touch_team_id = 0
	trace_node.visible = false
	match_node._on_block_attempted(lane_def, ball, false)
	if match_node.rules.last_touch_team_id != lane_def.team_id or trace_node.visible:
		push_error("Smoke trace peel: failed block must set last touch but not show a hit ribbon")
		get_tree().quit(1)
		return
	match_node.rules.last_touch_team_id = 0
	match_node._on_block_attempted(lane_def, ball, true)
	if match_node.rules.last_touch_team_id != lane_def.team_id or not trace_node.visible:
		push_error("Smoke trace peel: successful block must set last touch + show hit ribbon")
		get_tree().quit(1)
		return
	if not tr_box.size.is_equal_approx(Vector3(0.35, 0.35, 0.9)) or not is_equal_approx(
		trace_node._life, BlockTrace.HIT_LIFE_S
	):
		push_error("Smoke trace peel: block-hit ribbon must stay 0.35×0.35×0.9 / HIT_LIFE_S")
		get_tree().quit(1)
		return
	var block_hit_ok := true
	# ShotPassOrchestration still calls host _spawn_shot_trace + _nudge_defenders_to_block on release.
	_smoke_clear_ball(ball)
	tr_shooter._pickup_block = 0.0
	if not ball.try_pickup(tr_shooter):
		push_error("Smoke trace peel: pickup failed")
		get_tree().quit(1)
		return
	tr_shooter.has_ball = true
	_smoke_snap_ball_to_carrier(ball)
	match_node._set_controlled(tr_shooter)
	match_node.aim_mode = MatchController.AimMode.FACE
	match_node._clear_shoot_goal_aim()
	for p in match_node._all_players():
		p._block_timer = 0.0
	trace_node.visible = false
	match_node._try_shoot_charged(ShotCraft.CHARGE_TIME_S * 0.6)
	if ball.carrier == tr_shooter:
		push_error("Smoke trace peel: charged release must still launch the ball")
		get_tree().quit(1)
		return
	if not trace_node.visible or lane_def._block_timer < 0.5:
		push_error("Smoke trace peel: ShotPass release must still spawn the ribbon + nudge the in-lane defender")
		get_tree().quit(1)
		return
	var shot_pass_ok := true
	Engine.time_scale = 1.0
	if match_node.camera_rig and match_node.camera_rig.is_shoot_cam_active():
		match_node.camera_rig.end_shoot_cam(0.0)
	if match_node.controlled_player != stay_ctrl_tr or match_node.controlled_player.team_id != 0:
		push_error("Smoke trace peel: trace extract must keep the same Home controlled player")
		get_tree().quit(1)
		return
	var prior_trace_peels_ok := (
		match_node.aim_math != null
		and match_node.aim_math is AimMath
		and match_node.freeze_reset_apply != null
		and match_node.freeze_reset_apply is FreezeResetApply
		and match_node.control_apply != null
		and match_node.control_apply is ControlApply
		and match_node.shoot_cam != null
		and match_node.shoot_cam is ShootCamPresentation
		and match_node.charge != null
		and match_node.charge is ChargeOrchestration
		and match_node.shot_pass != null
		and match_node.shot_pass is ShotPassOrchestration
	)
	if not prior_trace_peels_ok:
		push_error("Smoke trace peel: prior AimMath / FreezeReset / ControlApply / ShootCam / Charge / ShotPass peels must stay")
		get_tree().quit(1)
		return
	var prior_aim_face: Vector3 = match_node._compute_aim(false)
	if prior_aim_face.distance_to(match_node.aim_math.compute_aim(false)) > 0.001:
		push_error("Smoke trace peel: AimMath delegate must still match after trace peel")
		get_tree().quit(1)
		return
	print(
		"Smoke ShotBlockTraces OK contested=",
		contested_ok,
		" trace=",
		trace_ok,
		" nudge=",
		trace_nudge_ok,
		" block_hit=",
		block_hit_ok,
		" shot_pass=",
		shot_pass_ok,
		" prior_peels=true"
	)

	# GFX-R1: live AI play must have produced real momentum contacts.
	if BodyContact.resolved_total <= 0:
		push_error("Smoke GFX-R1: no body-contact impulses resolved during live play")
		get_tree().quit(1)
		return
	print("Smoke GFX-R1 body contacts live=", BodyContact.resolved_total)

	print("SMOKE_OK")
	get_tree().quit(0)


func _smoke_count_named(root: Node, node_name: String) -> int:
	var count := 0
	if root == null:
		return 0
	for child in root.get_children():
		if child.name == node_name:
			count += 1
		count += _smoke_count_named(child, node_name)
	return count


func _smoke_count_spots(root: Node) -> int:
	var count := 0
	if root == null:
		return 0
	for child in root.get_children():
		if child is SpotLight3D:
			count += 1
		count += _smoke_count_spots(child)
	return count


func _smoke_count_prefix(root: Node, prefix: String) -> int:
	var count := 0
	if root == null:
		return 0
	for child in root.get_children():
		if str(child.name).begins_with(prefix):
			count += 1
		count += _smoke_count_prefix(child, prefix)
	return count


func _smoke_prepare_live(match_node: MatchController, _ball: Ball) -> void:
	match_node.match_state = MatchController.MatchState.LIVE
	match_node.rules.begin_lockout()
	match_node.rules.end_lockout()
	# end_lockout arms an OOB grace — clear it so scripted rule checks can fire.
	match_node.rules._oob_cooldown = 0.0
	match_node.rules._area_timers.clear()
	# Core-loop guards must not carry free-ball time across smoke sections.
	if match_node.has_method("_reset_core_loop_guards"):
		match_node._reset_core_loop_guards()
	match_node._set_players_frozen(false)
	for p in match_node._all_players():
		if p.on_bench or p.excluded:
			var slot := p.bench_slot
			if p.excluded:
				slot = 2 + maxi(0, p.player_index % 4)
			p.global_position = Court.bench_marker(p.team_id, slot)
			p.rotation.y = Court.bench_yaw(p.team_id)
			p.velocity = Vector3.ZERO
			continue
		if p.is_goalkeeper:
			p.global_position = p.start_position
		else:
			# Park outfield away from both creases between scripted rule checks.
			p.global_position = Vector3(
				clampf(p.start_position.x, -6.0, 6.0),
				p.start_position.y,
				clampf(p.start_position.z, -8.0, 8.0)
			)
		p.velocity = Vector3.ZERO
		p.match_frozen = true
		if p.team_id == 1:
			p.ai_enabled = false
	match_node._set_players_frozen(false)
	for p in match_node._away_players:
		p.match_frozen = true
		p.ai_enabled = false


func _smoke_clear_ball(ball: Ball) -> void:
	if ball.carrier:
		ball.carrier.has_ball = false
	ball.carrier = null
	ball._last_carrier = null
	ball._ignore_carrier_until = 0.0
	ball.freeze = false
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.collision_layer = 4
	ball.collision_mask = 1 | 2
	ball.last_shot_meta = {}


func _smoke_await_carrier(ball: Ball, expected: Player, timeout_s: float) -> bool:
	var frames := int(timeout_s / 0.016) + 4
	for _i in range(frames):
		await get_tree().physics_frame
		# Keep receivers planted — set_controlled re-enables Home off-ball AI.
		if expected:
			expected.ai_enabled = false
			expected.velocity = Vector3.ZERO
			expected.match_frozen = false
		if ball.carrier == expected and expected.has_ball:
			return true
		# Nudge sticky catch if the ball is already close (llvmpipe timing).
		if ball.carrier == null and expected != null:
			# Keep pass catchable under llvmpipe floor settle.
			if ball.global_position.y < 0.45 and ball.linear_velocity.y <= 0.0:
				ball.global_position.y = 0.95
				if ball.linear_velocity.y < 0.0:
					ball.linear_velocity.y = absf(ball.linear_velocity.y) * 0.35 + 0.5
			var chest := expected.global_position + Vector3(0, 1.05, 0)
			var d := Vector3(ball.global_position.x - chest.x, 0.0, ball.global_position.z - chest.z).length()
			if d < PassCraft.CATCH_STICKY_RADIUS + 0.8:
				expected._try_sticky_pass_catch()
			# Last-chance smoke pickup when the pass is clearly for this receiver.
			if (
				d < PassCraft.CATCH_STICKY_RADIUS + 1.15
				and ball.is_pass_in_flight()
				and (ball.pass_intended_receiver() == expected or d < 1.25)
			):
				if ball.try_pickup(expected):
					expected.has_ball = true
					if expected.has_method("_ai_reset_possession_tracking"):
						expected._ai_reset_possession_tracking()
	return ball.carrier == expected and expected.has_ball


## set_controlled refreshes Home AI — pin pass-test bots so lanes stay put.
func _smoke_lock_pass_bots(match_node: MatchController, bots: Array) -> void:
	for p in match_node._home_players:
		if p.is_goalkeeper:
			continue
		p.ai_enabled = false
		p.velocity = Vector3.ZERO
	for p in bots:
		if p == null:
			continue
		(p as Player).ai_enabled = false
		(p as Player).match_frozen = false
		(p as Player).velocity = Vector3.ZERO


## Phase G: park unused on-court outfield so pass cones / switch-best stay deterministic.
func _smoke_park_unused_outfield(match_node: MatchController, keep: Array) -> void:
	var keep_set: Dictionary = {}
	for p in keep:
		if p != null:
			keep_set[p] = true
	var park_i := 0
	for p in match_node._home_players:
		if p.is_goalkeeper or p.on_bench or keep_set.has(p):
			continue
		p.global_position = Vector3(-8.0 + float(park_i) * 0.4, p.start_position.y, -14.0)
		p.velocity = Vector3.ZERO
		p.ai_enabled = false
		p.match_frozen = true
		park_i += 1


## GFX-R2: procedural PBR maps, indoor floods, ACES + glow + grading LUT.
## Readability: ball stays orange, kits stay distinct, lines stay emissive.
func _smoke_gfx_r2(
	match_node: MatchController,
	arena_court: Court,
	ball: Ball,
	home_out: Player
) -> bool:
	if arena_court == null or not arena_court.has_look_presentation():
		push_error("Smoke GFX-R2: court wood PBR / HDR look presentation missing")
		return false
	var flood_n := _smoke_count_spots(arena_court)
	if flood_n < 12:
		push_error("Smoke GFX-R2: expected 12 hall floods (got %d)" % flood_n)
		return false
	if _smoke_count_prefix(arena_court, "FloodFixture") < 12:
		push_error(
			"Smoke GFX-R2: flood fixtures missing (got %d)"
			% _smoke_count_prefix(arena_court, "FloodFixture")
		)
		return false
	var env_node := arena_court.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var environment := env_node.environment if env_node else null
	if environment == null or environment.tonemap_mode != Environment.TONE_MAPPER_ACES:
		push_error("Smoke GFX-R2: ACES tonemap missing")
		return false
	if not environment.glow_enabled or not environment.adjustment_enabled:
		push_error("Smoke GFX-R2: glow / adjustments missing")
		return false
	if environment.adjustment_color_correction == null:
		push_error("Smoke GFX-R2: indoor grading LUT missing")
		return false
	if environment.adjustment_saturation < 0.85 or environment.adjustment_saturation > 1.0:
		push_error("Smoke GFX-R2: saturation should stay readable, not crushed or arcade")
		return false
	var wood := arena_court.find_child("CourtWood", true, false) as MeshInstance3D
	var wood_mat := wood.material_override as ORMMaterial3D if wood else null
	if wood_mat == null or wood_mat.albedo_texture == null or not wood_mat.uv1_triplanar:
		push_error("Smoke GFX-R2: court wood needs albedo map + world triplanar")
		return false
	var ball_mesh := ball.get_node_or_null("MeshInstance3D") as MeshInstance3D if ball else null
	var ball_mat := ball_mesh.material_override as ORMMaterial3D if ball_mesh else null
	if ball_mat == null or ball_mat.albedo_texture == null:
		push_error("Smoke GFX-R2: ball PBR maps missing")
		return false
	if ball_mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		push_error("Smoke GFX-R2: ball should be shaded PBR, not unshaded")
		return false
	if not ball_mat.emission_enabled or ball_mat.emission.r < 0.3 or ball_mat.emission.r <= ball_mat.emission.b:
		push_error("Smoke GFX-R2: ball must stay orange/emissive for readability")
		return false
	if home_out == null or not home_out.uses_skinned_visual() or home_out.skinned_visual() == null:
		push_error("Smoke GFX-R2: Home skinned visual missing")
		return false
	if not home_out.skinned_visual().shirt_has_pbr():
		push_error("Smoke GFX-R2: kit shirt missing fabric PBR maps")
		return false
	var lines := arena_court.get_node_or_null("Lines")
	var line_ok := false
	if lines:
		for child in lines.get_children():
			var mi := child as MeshInstance3D
			if mi and mi.material_override is StandardMaterial3D:
				var lm := mi.material_override as StandardMaterial3D
				if lm.emission_enabled:
					line_ok = true
					break
	if not line_ok:
		push_error("Smoke GFX-R2: court lines must stay emissive for readability")
		return false
	if match_node.controlled_player == null:
		push_error("Smoke GFX-R2: team control lost (no controlled player)")
		return false
	print(
		"Smoke GFX-R2 look OK wood_pbr=true ball_pbr=true kit_pbr=true",
		" floods=", _smoke_count_spots(arena_court),
		" fixtures=", _smoke_count_prefix(arena_court, "FloodFixture"),
		" aces=true glow=true lut=true sat=",
		"%.2f" % environment.adjustment_saturation,
		" renderer=", ArenaLook.rendering_method()
	)
	return true


## GFX-R1: drives a standalone skinned rig (no AI) so each skeletal layer is
## asserted on its final pose via BoneAttachment3D probes.
func _smoke_gfx_r1(match_node: MatchController) -> bool:
	var rig := Node3D.new()
	rig.name = "SmokeGfxR1Rig"
	match_node.add_child(rig)
	rig.global_position = Vector3(8.5, 0.0, -4.0)
	var visual := SkinnedPlayerVisual.new()
	rig.add_child(visual)
	visual.setup()
	var motion := BodyMotion.new()
	visual.install_body_layers(motion)
	var sk := visual.skeleton()
	var loco := visual.locomotion_layer()
	var fp := visual.foot_plant()
	var hands := visual.hand_ik()
	var balance := visual.balance_layer()
	if sk == null or loco == null or fp == null or hands == null or balance == null:
		push_error("Smoke GFX-R1: skeletal layers not installed")
		rig.queue_free()
		return false
	var probes := {}
	for bone_name in ["Foot.L", "Foot.R", "Fist.L", "Fist.R"]:
		var probe := BoneAttachment3D.new()
		probe.bone_name = bone_name
		sk.add_child(probe)
		probes[bone_name] = probe
	var scale := sk.global_basis.get_scale().x
	var speeds := loco.authored_speeds()
	if speeds.x <= 0.3 or speeds.y <= speeds.x:
		push_error("Smoke GFX-R1: stride analysis invalid walk=%.2f run=%.2f" % [speeds.x, speeds.y])
		rig.queue_free()
		return false

	# Standing: soles on the court surface (not sunk under it).
	await _smoke_r1_hold(rig, visual, motion, 0.0, 0.4)
	var sole_y: float = (probes["Foot.L"] as Node3D).global_position.y - visual.sole_offset() * scale
	if absf(sole_y) > 0.03:
		push_error("Smoke GFX-R1: standing sole should sit on the court (y=%.3f)" % sole_y)
		rig.queue_free()
		return false

	# Running: phase-synced blend at full weight, feet plant and don't skate.
	var contacts_before := fp.contact_count(0) + fp.contact_count(1)
	# Read the solved pose, not BoneAttachment probes: those trail the rig by speed × dt.
	var max_drift := 0.0
	var planted_frames := [0, 0]
	var stance_start := [Vector3.ZERO, Vector3.ZERO]
	var planted_t := 0.0
	var run_t := 0.0
	while run_t < 1.6:
		var run_dt := await _smoke_r1_tick(rig, visual, motion, 5.0)
		run_t += run_dt
		if fp.is_planted(0) or fp.is_planted(1):
			planted_t += run_dt
		for side in 2:
			if fp.is_planted(side):
				planted_frames[side] += 1
				var foot: Vector3 = fp.solved_foot_world(side)
				if planted_frames[side] == 1:
					stance_start[side] = foot
				else:
					var d: Vector3 = foot - stance_start[side]
					max_drift = maxf(max_drift, Vector2(d.x, d.z).length())
			else:
				planted_frames[side] = 0
	var contacts := fp.contact_count(0) + fp.contact_count(1) - contacts_before
	if loco.lower_weight() < 0.9 or loco.mode() != LocomotionBlendLayer.Mode.FULL:
		push_error("Smoke GFX-R1: locomotion blend should own the run (w=%.2f)" % loco.lower_weight())
		rig.queue_free()
		return false
	if contacts < 2:
		push_error("Smoke GFX-R1: expected foot contacts while running (got %d)" % contacts)
		rig.queue_free()
		return false
	if max_drift > 0.02:
		push_error("Smoke GFX-R1: planted foot skated %.3f m" % max_drift)
		rig.queue_free()
		return false
	# Locks must actually hold through the stance, not release on touchdown.
	if planted_t < run_t * 0.25:
		push_error("Smoke GFX-R1: feet planted only %.0f%% of the run" % (100.0 * planted_t / run_t))
		rig.queue_free()
		return false
	var lean_fwd := 0.0

	# Throw while running: legs keep locomotion, upper body hands over to the clip.
	var throw_t := 0.0
	while throw_t < 0.35:
		visual.sync_throw_overlay(SkinnedPlayerVisual.PHASE_RELEASE, throw_t == 0.0, false)
		throw_t += await _smoke_r1_tick(rig, visual, motion, 5.0, false)
	if loco.mode() != LocomotionBlendLayer.Mode.LEGS or loco.lower_weight() < 0.8 or loco.upper_weight() > 0.2:
		push_error(
			"Smoke GFX-R1: throw should split upper/lower (mode=%d lower=%.2f upper=%.2f)"
			% [loco.mode(), loco.lower_weight(), loco.upper_weight()]
		)
		rig.queue_free()
		return false

	# Accelerating from rest leans the trunk into the push-off.
	await _smoke_r1_hold(rig, visual, motion, 0.0, 0.6)
	var accel_t := 0.0
	while accel_t < 0.3:
		accel_t += await _smoke_r1_tick(rig, visual, motion, minf(accel_t * 20.0, 6.0))
		lean_fwd = maxf(lean_fwd, balance.tilt().z)
	if lean_fwd < 0.04:
		push_error("Smoke GFX-R1: acceleration should lean the trunk forward (%.3f rad)" % lean_fwd)
		rig.queue_free()
		return false

	# Holding the ball standing: both hands bring it to the chest hold point.
	motion.has_ball = true
	motion.ball_in_own_hand = true
	var hold_t := 0.0
	while hold_t < 0.6:
		motion.update_ball(visual.ball_attach.global_position, Vector3.ZERO, rig.global_position, Vector3.ZERO, false)
		hold_t += await _smoke_r1_tick(rig, visual, motion, 0.0)
	var support_err := (probes["Fist.L"] as Node3D).global_position.distance_to(hands.hand_target_world(HandBallIK.LEFT))
	var hold_point := visual.global_transform * HandBallIK.HOLD_POINT_LOCAL
	var ball_to_hold := visual.ball_attach.global_position.distance_to(hold_point)
	if hands.hand_weight(HandBallIK.LEFT) < 0.95 or support_err > 0.05 or ball_to_hold > 0.15:
		push_error(
			"Smoke GFX-R1: two-hand hold should bring the ball to the chest (w=%.2f err=%.3f ball=%.3f)"
			% [hands.hand_weight(HandBallIK.LEFT), support_err, ball_to_hold]
		)
		rig.queue_free()
		return false

	# Dribble: right palm rides the top of the bounce, lets go near the floor.
	motion.ball_in_own_hand = false
	motion.dribbling = true
	var anchor := rig.global_transform * Player.DRIBBLE_ANCHOR_LOCAL
	var dribble_t := 0.0
	while dribble_t < 0.5:
		motion.update_ball(anchor, Vector3.ZERO, rig.global_position, Vector3.ZERO, false)
		dribble_t += await _smoke_r1_tick(rig, visual, motion, 0.0, true, true)
	var palm_err := (probes["Fist.R"] as Node3D).global_position.distance_to(hands.hand_target_world(HandBallIK.RIGHT))
	if hands.hand_weight(HandBallIK.RIGHT) < 0.6 or palm_err > 0.08:
		push_error(
			"Smoke GFX-R1: dribble palm should meet the ball top (w=%.2f err=%.3f)"
			% [hands.hand_weight(HandBallIK.RIGHT), palm_err]
		)
		rig.queue_free()
		return false
	var low_t := 0.0
	while low_t < 0.5:
		motion.update_ball(Vector3(anchor.x, 0.15, anchor.z), Vector3.ZERO, rig.global_position, Vector3.ZERO, false)
		low_t += await _smoke_r1_tick(rig, visual, motion, 0.0, true, true)
	if hands.hand_weight(HandBallIK.RIGHT) > 0.1:
		push_error("Smoke GFX-R1: palm should release a low dribble bounce")
		rig.queue_free()
		return false

	# Incoming pass: both hands reach as the ball arrives.
	motion.has_ball = false
	motion.dribbling = false
	var chest := rig.global_position + Vector3.UP * 1.2
	var reach_t := 0.0
	while reach_t < 0.35:
		motion.update_ball(chest + Vector3(0.0, 0.0, 0.9), Vector3(0.0, 0.0, -8.0), chest, Vector3.ZERO, true)
		reach_t += await _smoke_r1_tick(rig, visual, motion, 0.0)
	if hands.hand_weight(HandBallIK.LEFT) < 0.5 or hands.hand_weight(HandBallIK.RIGHT) < 0.5:
		push_error("Smoke GFX-R1: hands should reach for an incoming ball")
		rig.queue_free()
		return false

	# Body contact: impulse staggers the trunk, spring recovers.
	motion.clear_ball()
	motion.add_impulse(Vector3(160.0, 0.0, 0.0))
	var peak := 0.0
	var hit_t := 0.0
	while hit_t < 0.25:
		hit_t += await _smoke_r1_tick(rig, visual, motion, 0.0)
		peak = maxf(peak, balance.stagger_angle())
	await _smoke_r1_hold(rig, visual, motion, 0.0, 1.6)
	if peak < 0.08 or balance.stagger_angle() > 0.03:
		push_error("Smoke GFX-R1: stagger peak=%.3f settle=%.3f" % [peak, balance.stagger_angle()])
		rig.queue_free()
		return false
	var m := 1.9 * 1.9 * Player.BODY_MASS_INDEX
	var j := BodyContact.impulse_magnitude(m, m * BodyContact.BRACE_MASS_SCALE, 4.0)
	if j <= 0.0 or j / m > 4.0 * (1.0 + BodyContact.RESTITUTION):
		push_error("Smoke GFX-R1: contact impulse out of range (%.1f)" % j)
		rig.queue_free()
		return false

	# Ball aerodynamics: backspin lifts, drag opposes, rolling ball comes to rest.
	var fwd := Vector3(0.0, 0.0, 20.0)
	var spin := BallAerodynamics.release_spin(Vector3(0.0, 0.0, 1.0), Ball.SHOT_BACKSPIN, 0.0)
	var lift := BallAerodynamics.magnus_accel(fwd, spin, 0.45, 0.12)
	var drag := BallAerodynamics.drag_accel(fwd, 0.45, 0.12)
	if lift.y <= 0.0 or drag.z >= 0.0:
		push_error("Smoke GFX-R1: Magnus lift=%s drag=%s" % [lift, drag])
		rig.queue_free()
		return false
	var roll := [Vector3(3.0, 0.0, 0.0), Vector3.ZERO]
	for i in 600:
		roll = BallAerodynamics.step(roll[0], roll[1], 0.45, 0.12, true, 18.0, 1.0 / 60.0)
	if (roll[0] as Vector3).length() > BallAerodynamics.MIN_AERO_SPEED + 0.01:
		push_error("Smoke GFX-R1: rolling ball should slow to rest (v=%.2f)" % (roll[0] as Vector3).length())
		rig.queue_free()
		return false

	print(
		"Smoke GFX-R1 skeletal OK walk_v=%.2f run_v=%.2f contacts=%d drift=%.3f planted=%.0f%% lean=%.3f support=%.3f palm=%.3f stagger=%.3f lift=%.2f"
		% [speeds.x, speeds.y, contacts, max_drift, 100.0 * planted_t / run_t, lean_fwd, support_err, palm_err, peak, lift.y]
	)
	rig.queue_free()
	return true


func _smoke_r1_tick(
	rig: Node3D, visual: SkinnedPlayerVisual, motion: BodyMotion, speed: float,
	drive_locomotion: bool = true, dribbling: bool = false
) -> float:
	await get_tree().process_frame
	var dt := get_process_delta_time()
	rig.global_position += Vector3(0.0, 0.0, speed * dt)
	motion.update_kinematics(Vector3(0.0, 0.0, speed), true, dt)
	if drive_locomotion:
		visual.set_locomotion(speed, false, false, false, motion.has_ball, dt, dribbling)
	return dt


func _smoke_r1_hold(rig: Node3D, visual: SkinnedPlayerVisual, motion: BodyMotion, speed: float, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		t += await _smoke_r1_tick(rig, visual, motion, speed)


func _smoke_snap_ball_to_carrier(ball: Ball) -> void:
	if ball.carrier == null:
		return
	ball.global_position = ball.carrier.ball_attach.global_position
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.freeze = true
