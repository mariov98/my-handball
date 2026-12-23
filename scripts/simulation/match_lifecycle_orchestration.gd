extends RefCounted
class_name MatchLifecycleOrchestration

## Goal / period / rule-restart / kickoff sequences peeled from MatchController
## (Arch §3 / R4.1 / R9.3). RestartOrchestration still owns freeze timing,
## taker pose, re-give, 7 m arm, and period kickoff team. FreezeResetApply
## still applies roster freeze flags + spawn reset via thin MatchController
## delegates. KickoffPlacement / SetPieceRestart still own slots.
## ControlHandoff still picks Home control; ControlApply still applies
## `_set_controlled`. Zero feel change — same
## GOAL_PAUSE / PERIOD_BREAK / RULE_RESTART / PRE_KICKOFF order, freeze
## windows, slow-mo, give-ball, and Home team-control picks as prior
## MatchController. Team control stays.


## Host is MatchController — scene tree / HUD / camera stay there; `_set_controlled` is a thin ControlApply delegate; `_set_players_frozen` / `_reset_players_and_ball` are thin FreezeResetApply delegates.
var _host: Node


func bind(host: Node) -> void:
	_host = host


func on_goal_scored(scoring_team_id: int, goal_owner_team_id: int) -> void:
	if _host == null:
		return
	if _host_match_state() != MatchController.MatchState.LIVE:
		return
	_host.set("match_state", MatchController.MatchState.GOAL_PAUSE)
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules:
		rules.begin_lockout()
	_call_host("_clear_wall_cue")
	_call_host("_set_players_frozen", [true])
	var simulation: MatchSimulation = _host.get("simulation") as MatchSimulation
	if simulation:
		simulation.add_goal(scoring_team_id)
	var ball: Ball = _host.get("ball") as Ball
	var goal_pos := ball.global_position if ball else Vector3.ZERO
	var scorer: Player = null
	if ball != null:
		var raw_shooter: Variant = ball.last_shot_meta.get("shooter", null)
		if raw_shooter == null:
			raw_shooter = ball.last_shot_meta.get("passer", null)
		if raw_shooter is Player and is_instance_valid(raw_shooter):
			scorer = raw_shooter as Player
	if simulation:
		simulation.record_goal(scoring_team_id, goal_pos, scorer)
	var score_home: int = int(_host.get("score_home"))
	var score_away: int = int(_host.get("score_away"))
	print("GOAL! Home %d — Away %d (kickoff → team %d)" % [score_home, score_away, goal_owner_team_id])
	_call_host("_ensure_match_hud")
	var match_hud: Variant = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("set_score"):
		match_hud.set_score(score_home, score_away)
	_call_host("_update_stats_hud", [true])
	var match_audio: Variant = _host.get("_match_audio")
	if match_audio != null and match_audio.has_method("play_goal_cheer"):
		match_audio.play_goal_cheer()
	if MetaMode.play_mode == MetaMode.PlayMode.TRAINING and scoring_team_id == 0:
		MetaMode.training_goals += 1
		_call_host("_update_meta_hud")
	# Phase 5 juice: slow-mo + punchy banner / screen flash (wall-clock pause).
	# Goal-pause timing lives on RestartOrchestration.
	var restart := _ensure_restart()
	Engine.time_scale = RestartOrchestration.GOAL_SLOWMO_SCALE
	_call_host("_ensure_match_hud")
	match_hud = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("flash_goal"):
		match_hud.flash_goal(scoring_team_id)
	# Conceding team (goal owner) restarts from center.
	_host.set("_pending_kickoff_team", goal_owner_team_id)
	if restart:
		await restart.await_freeze(RestartOrchestration.GOAL_PAUSE_DELAY, true)
	Engine.time_scale = 1.0
	if _host_match_state() == MatchController.MatchState.MATCH_OVER:
		return
	await run_kickoff(int(_host.get("_pending_kickoff_team")), "Restart")


func on_period_expired() -> void:
	if _host == null:
		return
	if _host_match_state() != MatchController.MatchState.LIVE:
		return
	_host.set("match_state", MatchController.MatchState.PERIOD_BREAK)
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules:
		rules.begin_lockout()
	_call_host("_clear_wall_cue")
	_call_host("_set_players_frozen", [true])
	var current_period: int = int(_host.get("current_period"))
	var score_home: int = int(_host.get("score_home"))
	var score_away: int = int(_host.get("score_away"))
	print("Period %d ended. Score Home %d — Away %d" % [current_period, score_home, score_away])
	# End-state hanging digits — ArenaScoreboardPresentation owns the paint.
	var arena_scoreboard: Variant = _host.get("arena_scoreboard")
	if arena_scoreboard == null:
		arena_scoreboard = ArenaScoreboardPresentation.new()
		_host.set("arena_scoreboard", arena_scoreboard)
		if _host.has_method("_find_court") and arena_scoreboard.has_method("bind"):
			arena_scoreboard.bind(_host, _host.call("_find_court"))
	if arena_scoreboard != null and arena_scoreboard.has_method("paint_end_state"):
		arena_scoreboard.paint_end_state()
	_call_host("_update_stats_hud", [true])
	var stats_line := ""
	var simulation: MatchSimulation = _host.get("simulation") as MatchSimulation
	if simulation and simulation.statistics:
		stats_line = simulation.statistics.period_report()
		print("Period stats: ", stats_line)
	var periods_total: int = int(_host.get("periods_total"))
	if current_period >= periods_total:
		_host.set("match_state", MatchController.MatchState.MATCH_OVER)
		if simulation:
			simulation.record_match_finished()
		MetaMode.record_match_result(score_home, score_away)
		_call_host("_update_meta_hud")
		_call_host("_ensure_match_hud")
		var match_hud_over: Variant = _host.get("match_hud")
		if match_hud_over != null and match_hud_over.has_method("flash_match_over"):
			match_hud_over.flash_match_over(score_home, score_away, stats_line)
		print(
			"MATCH OVER. Final Home %d — Away %d · %s"
			% [score_home, score_away, MetaMode.season_summary()]
		)
		_call_host("_set_players_frozen", [true])
		return
	_call_host("_ensure_match_hud")
	var match_hud: Variant = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("flash_period_end"):
		match_hud.flash_period_end(current_period, stats_line)
	var restart := _ensure_restart()
	if restart:
		await restart.await_freeze(RestartOrchestration.PERIOD_BREAK_DELAY)
	if simulation:
		simulation.advance_period()
	# Alternate kickoff each period: home starts P1, away starts P2, …
	current_period = int(_host.get("current_period"))
	var kick_team := RestartOrchestration.period_kickoff_team(current_period)
	await run_kickoff(kick_team, "Period %d kickoff" % current_period)


func run_rule_restart(
	code: String,
	_message: String,
	awarding_team_id: int,
	spot: Vector3
) -> void:
	if _host == null:
		return
	# Freeze / give-ball / resume timing lives on RestartOrchestration.
	var restart := _ensure_restart()
	_host.set("match_state", MatchController.MatchState.RULE_RESTART)
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules:
		rules.begin_lockout()
	_call_host("_set_players_frozen", [true])
	_call_host("_clear_possession")
	# Refresh 3 m wall cue for this restart (or clear if this code has no wall).
	var rules_ownership: Variant = _host.get("rules_ownership")
	if rules_ownership != null and rules_ownership.has_method("begin_wall_for_code"):
		rules_ownership.begin_wall_for_code(code, spot, awarding_team_id)
	elif Formations.uses_three_meter_wall(code):
		_call_host(
			"_begin_wall_cue",
			[spot, Formations.three_meter_wall_gap(code), awarding_team_id]
		)
	else:
		_call_host("_clear_wall_cue")

	var taker := RestartOrchestration.pick_rule_taker(
		code,
		awarding_team_id,
		spot,
		Callable(_host, "_goalkeeper_for"),
		Callable(_host, "_nearest_outfield"),
		Callable(_host, "_roster_for_team"),
		Callable(_host, "_first_outfield")
	)

	# Phase 4/D: place both teams into set-piece shape (9 m wall / 7 m / throw-in).
	_call_host("_place_set_piece", [code, awarding_team_id, spot, taker])

	if taker:
		RestartOrchestration.pose_rule_taker(taker, code, awarding_team_id, spot)
		_call_host("_give_ball_to", [taker])
		_call_host("_ensure_match_camera")
		var match_camera: Variant = _host.get("match_camera")
		if match_camera != null and match_camera.has_method("set_attack_for_team"):
			match_camera.set_attack_for_team(awarding_team_id)
		if rules:
			rules.on_pickup(taker)

	# Prefer controlling the home taker on home awards; else first outfield.
	var home_players: Array = _host.get("_home_players")
	var home_ctrl := ControlHandoff.pick_home_control(
		awarding_team_id, taker, home_players, Callable(_host, "_first_outfield")
	)
	if home_ctrl:
		_call_host("_set_controlled", [home_ctrl])

	_call_host("_refresh_hud")
	_call_host("_update_rules_hud")
	_call_host("_ensure_match_hud")
	var match_hud: Variant = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("flash_restart"):
		match_hud.flash_restart(code, awarding_team_id)

	if restart:
		await restart.await_freeze(RestartOrchestration.RESTART_FREEZE)
	if _host_match_state() == MatchController.MatchState.MATCH_OVER:
		return
	# Soft-lock guard: never leave RULE_RESTART without a live ball + unfrozen roster.
	var ball: Ball = _host.get("ball") as Ball
	if RestartOrchestration.needs_re_give(taker, ball):
		_call_host("_give_ball_to", [taker])
		if rules:
			rules.on_pickup(taker)
	if rules:
		rules.end_lockout()
	_call_host("_set_players_frozen", [false])
	_host.set("match_state", MatchController.MatchState.LIVE)
	_call_host("_reset_core_loop_guards")
	# Wave 4 / R3.11: arm 7 m ready window once the set piece goes live.
	var seven := RestartOrchestration.seven_m_ready_after_resume(code, awarding_team_id)
	if seven.get("live", false):
		_host.set("_seven_m_live", true)
		_host.set("_seven_m_timer", float(seven.get("timer", 0.0)))
		_host.set("_seven_m_award_team", int(seven.get("award_team", awarding_team_id)))
	else:
		_call_host("_clear_seven_m_ready")
	_call_host("_update_rules_hud")


func run_kickoff(kickoff_team_id: int, reason: String = "Kickoff") -> void:
	if _host == null:
		return
	# Freeze / give-ball / resume timing lives on RestartOrchestration.
	var restart := _ensure_restart()
	_host.set("match_state", MatchController.MatchState.PRE_KICKOFF)
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules:
		rules.begin_lockout()
	_call_host("_clear_wall_cue")
	_call_host("_set_players_frozen", [true])
	_call_host("_reset_players_and_ball")
	# First live kickoff of the match → MATCH_STARTED (Arch §10).
	var simulation: MatchSimulation = _host.get("simulation") as MatchSimulation
	if (
		simulation
		and simulation.events.events_of_type(MatchEventSystem.Type.MATCH_STARTED).is_empty()
	):
		simulation.record_match_started(kickoff_team_id)
	# Phase 4: compact kickoff shape (wings + backcourt) instead of spawn freeze.
	_call_host("_place_kickoff_shape", [kickoff_team_id])
	var roster: Array = []
	if _host.has_method("_on_court_players"):
		roster = _host.call("_on_court_players", kickoff_team_id)
	var taker: Player = null
	if _host.has_method("_first_outfield"):
		taker = _host.call("_first_outfield", roster) as Player
	if taker == null and not roster.is_empty():
		taker = roster[0] as Player
	# Place taker near center facing the attack; give possession.
	if taker:
		RestartOrchestration.pose_kickoff_taker(taker, kickoff_team_id)
		_call_host("_resolve_player_overlaps", [taker])
		_call_host("_give_ball_to", [taker])
		_call_host("_ensure_match_camera")
		var match_camera: Variant = _host.get("match_camera")
		if match_camera != null and match_camera.has_method("set_attack_for_team"):
			match_camera.set_attack_for_team(kickoff_team_id)
		if rules:
			rules.on_pickup(taker)
	# Human always controls Home via ControlHandoff (ride taker or defensive outfielder).
	var home_players: Array = _host.get("_home_players")
	var home_ctrl := ControlHandoff.pick_home_control(
		kickoff_team_id, taker, home_players, Callable(_host, "_first_outfield")
	)
	if home_ctrl:
		_call_host("_set_controlled", [home_ctrl])
	_call_host("_refresh_hud")
	_call_host("_update_rules_hud")
	_call_host("_ensure_match_hud")
	var match_hud: Variant = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("flash_kickoff"):
		match_hud.flash_kickoff(reason, kickoff_team_id)
	print("%s — team %d has the ball" % [reason, kickoff_team_id])
	if restart:
		await restart.await_freeze(RestartOrchestration.KICKOFF_FREEZE)
	if _host_match_state() == MatchController.MatchState.MATCH_OVER:
		return
	# Soft-lock guard: same as rule restart — never go LIVE with no carrier.
	var ball: Ball = _host.get("ball") as Ball
	if RestartOrchestration.needs_re_give(taker, ball):
		_call_host("_give_ball_to", [taker])
		if rules:
			rules.on_pickup(taker)
	if rules:
		rules.end_lockout()
	_call_host("_set_players_frozen", [false])
	_host.set("match_state", MatchController.MatchState.LIVE)
	_call_host("_reset_core_loop_guards")
	_call_host("_update_rules_hud")


func _host_match_state() -> int:
	if _host == null:
		return MatchController.MatchState.PRE_KICKOFF
	return int(_host.get("match_state"))


func _ensure_restart() -> RestartOrchestration:
	if _host == null:
		return null
	var restart: RestartOrchestration = _host.get("restart") as RestartOrchestration
	if restart == null:
		restart = RestartOrchestration.new()
		restart.bind(_host)
		_host.set("restart", restart)
	return restart


func _call_host(method: String, args: Array = []) -> Variant:
	if _host == null or not _host.has_method(method):
		return null
	if args.is_empty():
		return _host.call(method)
	return _host.callv(method, args)
