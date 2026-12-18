extends RefCounted
class_name MatchHudPresentation

## Match HUD flash / status / pip presentation peeled from MatchController
## (Arch / UX-004 / R9.3). Owns flash banners, score/clock/period strip refresh,
## rules pips (steps / hold / passive / exclusion / 7 m), controlled / stamina /
## sub / shot / stats / meta paint, and CTRL-008 action-feedback cooldown.
## MatchController keeps CanvasLayer node ownership and pivot-foot side effects.
## Help/remap overlay is HelpRemapOverlay; hanging arena scoreboard sync is
## ArenaScoreboardPresentation (MC thin-delegates; refresh_hud still calls host
## `_sync_arena_scoreboard`). Zero feel / zero copy change. Team control stays.
## No ActionPipeline / interrupt FSM rewrite.

## CTRL-008 lite: avoid spamming the same reject banner while a button is held.
var action_feedback_cd: float = 0.0
var action_feedback_last_code: String = ""
## Set when rules emit step_taken so the HUD can pulse once.
var steps_hud_pulse: bool = false

## Host is MatchController — roster / rules / control / CameraRig stay there.
var _host: Node
var _hud: CanvasLayer


func bind(host: Node, hud: CanvasLayer = null) -> void:
	_host = host
	if hud != null:
		_hud = hud
	elif host != null:
		_hud = host.get("hud") as CanvasLayer


func set_hud(hud: CanvasLayer) -> void:
	_hud = hud


func tick_feedback_cd(delta: float) -> void:
	if action_feedback_cd > 0.0:
		action_feedback_cd = maxf(0.0, action_feedback_cd - delta)


## --- Flash banners (copy + timings stay on HUD scene methods) ---

func flash_rule(message: String, code: String = "") -> void:
	var h := _hud_layer()
	if h and h.has_method("flash_rule"):
		h.flash_rule(message, code)


func flash_goal(scoring_team_id: int = 0) -> void:
	var h := _hud_layer()
	if h and h.has_method("flash_goal"):
		h.flash_goal(scoring_team_id)


func flash_kickoff(reason: String, team_id: int) -> void:
	var h := _hud_layer()
	if h and h.has_method("flash_kickoff"):
		h.flash_kickoff(reason, team_id)


func flash_restart(code: String, team_id: int) -> void:
	var h := _hud_layer()
	if h and h.has_method("flash_restart"):
		h.flash_restart(code, team_id)


func flash_period_end(period: int, stats_line: String = "") -> void:
	var h := _hud_layer()
	if h and h.has_method("flash_period_end"):
		h.flash_period_end(period, stats_line)


func flash_match_over(home: int, away: int, stats_line: String = "") -> void:
	var h := _hud_layer()
	if h and h.has_method("flash_match_over"):
		h.flash_match_over(home, away, stats_line)


## CTRL-008 lite: surface Rejected / Delayed (and defensive no-ball) on HUD.
## Accepted offense craft stays silent — existing pass/shoot feel owns feedback.
func flash_action_feedback(result: ActionResult) -> void:
	if result == null or result.request == null:
		return
	if result.request.source != ActionRequest.Source.HUMAN:
		return
	var h := _hud_layer()
	if h == null or not h.has_method("flash_action_feedback"):
		return
	if result.is_accepted() and result.should_execute():
		return
	var code := result.reason_code
	if code == action_feedback_last_code and action_feedback_cd > 0.0:
		return
	action_feedback_last_code = code
	action_feedback_cd = 0.55
	h.flash_action_feedback(result)


## --- Strip / pip paint ---

func refresh_hud() -> void:
	if _host == null:
		return
	var h := _hud_layer()
	if h and h.has_method("set_score"):
		h.set_score(int(_host.get("score_home")), int(_host.get("score_away")))
	if h and h.has_method("set_clock"):
		h.set_clock(float(_host.get("clock_remaining")))
	if h and h.has_method("set_period"):
		h.set_period(int(_host.get("current_period")), int(_host.get("periods_total")))
	if h and h.has_method("set_aim_mode"):
		var label := ""
		if _host.has_method("_aim_mode_label"):
			label = str(_host.call("_aim_mode_label"))
		h.set_aim_mode(label)
	if _host.has_method("_sync_arena_scoreboard"):
		_host.call("_sync_arena_scoreboard")
	if _host.has_method("_update_shapes_hud"):
		_host.call("_update_shapes_hud")
	update_stats_hud(false)


func set_clock(remaining: float) -> void:
	var h := _hud_layer()
	if h and h.has_method("set_clock"):
		h.set_clock(remaining)


func set_score(home: int, away: int) -> void:
	var h := _hud_layer()
	if h and h.has_method("set_score"):
		h.set_score(home, away)


func refresh_controlled_hud() -> void:
	if _host == null:
		return
	var h := _hud_layer()
	var controlled: Player = _host.get("controlled_player") as Player
	if controlled == null or h == null or not h.has_method("set_controlled"):
		return
	var role := "GK"
	if not controlled.is_goalkeeper:
		var ball: Ball = _host.get("ball") as Ball
		var ball_x := ball.global_position.x if ball else 0.0
		role = Formations.role_label_hud(Formations.role_for(controlled), ball_x, false)
	var who := controlled.display_name() if controlled.has_method("display_name") else role
	h.set_controlled(
		"P1 %s · %s #%d (%s)"
		% [
			who,
			"Home" if controlled.team_id == 0 else "Away",
			controlled.player_index + 1,
			role
		]
	)
	update_stamina_hud()
	update_sub_hud()


func update_stamina_hud() -> void:
	if _host == null:
		return
	var h := _hud_layer()
	if h == null or not h.has_method("set_stamina"):
		return
	var controlled: Player = _host.get("controlled_player") as Player
	if controlled == null:
		h.set_stamina(1.0, false)
		return
	h.set_stamina(controlled.stamina_01(), controlled.sprinting)


func update_sub_hud() -> void:
	if _host == null:
		return
	var h := _hud_layer()
	if h == null or not h.has_method("set_sub_status"):
		return
	if _host.has_method("_ensure_subs"):
		_host.call("_ensure_subs")
	var subs: SubstitutionOrchestration = _host.get("subs") as SubstitutionOrchestration
	if subs == null:
		return
	var status := subs.sub_hud_status()
	h.set_sub_status(
		bool(status.get("can_sub", false)),
		str(status.get("label", "")),
		int(status.get("bench_count", 0))
	)


func update_shot_hud() -> void:
	if _host == null:
		return
	var h := _hud_layer()
	if h == null or not h.has_method("set_shot_status"):
		return
	var match_state: int = int(_host.get("match_state"))
	var controlled: Player = _host.get("controlled_player") as Player
	var charging: bool = bool(_host.get("_charging"))
	if (
		match_state != MatchController.MatchState.LIVE
		or controlled == null
		or not controlled.has_ball
	):
		h.set_shot_status(0.0, false, "", false)
		if h.has_method("set_pass_hint"):
			h.set_pass_hint(false)
		return
	var held_s: float = float(_host.get("_charge_held_s"))
	var charge := ShotCraft.charge_01(held_s) if charging else 0.0
	var lob := charging and Input.is_action_pressed("lob")
	var jump_q := ShotCraft.jump_shot_quality(controlled)
	var jump_txt := ShotCraft.jump_label(jump_q)
	if jump_txt.is_empty() and controlled.jump_shot_active:
		jump_txt = ShotCraft.jump_phase_label(controlled.jump_shot_phase)
	# While charging, shot HUD owns the line; otherwise surface a clear PASS prompt.
	h.set_shot_status(
		charge, lob, jump_txt, charging or jump_q >= 0 or controlled.jump_shot_active
	)
	if h.has_method("set_pass_hint"):
		var pass_type := PassCraft.resolve_pass_type(
			Input.is_action_pressed("lob"),
			Input.is_action_pressed("bounce_pass")
		)
		h.set_pass_hint(not charging, pass_type)


func clear_shot_status() -> void:
	var h := _hud_layer()
	if h and h.has_method("set_shot_status"):
		h.set_shot_status(0.0, false, "", false)


func update_stats_hud(force_visible: bool = false) -> void:
	if _host == null:
		return
	var h := _hud_layer()
	if h == null or not h.has_method("set_match_stats"):
		return
	var simulation: MatchSimulation = _host.get("simulation") as MatchSimulation
	if simulation == null or simulation.statistics == null:
		return
	h.set_match_stats(simulation.statistics.hud_summary(), force_visible)


func update_meta_hud() -> void:
	var h := _hud_layer()
	if h == null or not h.has_method("set_meta_status"):
		return
	var extra := MetaMode.season_summary()
	if MetaMode.play_mode == MetaMode.PlayMode.TRAINING:
		extra = (
			"Drill shots→goals %d/%d"
			% [MetaMode.training_goals, maxi(1, MetaMode.training_shots)]
		)
	h.set_meta_status(
		MetaMode.mode_label(),
		extra,
		MetaMode.hotseat_enabled,
		MetaMode.kit_variant
	)


## Steps / hold / passive / exclusion / 7 m pips. Pivot sync stays on host.
func update_rules_hud() -> void:
	if _host == null:
		return
	var h := _hud_layer()
	if h == null:
		return
	var match_state: int = int(_host.get("match_state"))
	var ball: Ball = _host.get("ball") as Ball
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules == null:
		return
	var competition_ruleset: CompetitionRuleset = _host.get("competition_ruleset") as CompetitionRuleset
	var carrying := (
		match_state == MatchController.MatchState.LIVE
		and ball != null
		and ball.carrier != null
		and not ball.carrier.is_goalkeeper
	)
	if h.has_method("set_steps_status"):
		var pulse := steps_hud_pulse
		steps_hud_pulse = false
		var drib_now := false
		if carrying and ball.carrier != null:
			drib_now = rules.is_dribbling() or ball.carrier.dribbling
		# Subtle pivot cue beside Steps while holding without dribbling (R1.6 teaching).
		var pivot_label := ""
		if carrying and not drib_now:
			pivot_label = rules.pivot_foot_label()
			if _host.has_method("_sync_carrier_pivot"):
				_host.call("_sync_carrier_pivot", ball.carrier)
		elif ball != null and ball.carrier != null and ball.carrier.has_method("clear_pivot_foot"):
			if drib_now or not carrying:
				if drib_now:
					ball.carrier.clear_pivot_foot()
		var max_steps := (
			competition_ruleset.max_steps if competition_ruleset else HandballRules.MAX_STEPS
		)
		h.set_steps_status(
			rules.get_steps(),
			max_steps,
			rules.is_steps_warned(),
			carrying,
			pulse,
			pivot_label
		)
	if h.has_method("set_hold_status"):
		var hold_max := (
			competition_ruleset.hold_max_s if competition_ruleset else HandballRules.HOLD_MAX_S
		)
		if carrying:
			var drib := rules.is_dribbling() or (ball.carrier != null and ball.carrier.dribbling)
			# Wave 4: AUTO pip when soft assist started the bounce stream.
			h.set_hold_status(
				rules.get_hold_remaining(),
				hold_max,
				true,
				drib,
				rules.is_hold_warned(),
				rules.last_dribble_was_assist and drib
			)
		else:
			h.set_hold_status(0.0, hold_max, false, false, false, false)
	if not h.has_method("set_rules_status"):
		return
	# Passive (lite) stays readable during a pass flight after the warn.
	var parts: PackedStringArray = []
	if rules.is_passive_warned():
		parts.append(
			"Passive (lite) %d/%d"
			% [rules.get_passive_receives(), rules.get_passive_max_receives()]
		)
	elif carrying and rules.get_passive_timer() > 3.0:
		parts.append("Passive (lite) %.0fs" % rules.get_passive_timer())
	# Persistent 2′ / RED pip (R6.3 / R3.5–R3.7) — both teams; not only a flash banner.
	if h.has_method("set_exclusion_status"):
		var excl_rows: Array = []
		var exclusion_seconds: float = float(_host.get("exclusion_seconds"))
		var players: Array = []
		if _host.has_method("_all_players"):
			players = _host.call("_all_players") as Array
		for p in players:
			if p == null:
				continue
			if p.disqualified:
				excl_rows.append({
					"label": _exclusion_hud_label(p),
					"team_id": p.team_id,
					"remaining": 0.0,
					"red": true,
					"max_s": exclusion_seconds,
				})
			elif p.excluded and p.exclusion_remaining > 0.0 and p.exclusion_remaining < 9000.0:
				excl_rows.append({
					"label": _exclusion_hud_label(p),
					"team_id": p.team_id,
					"remaining": p.exclusion_remaining,
					"red": false,
					"max_s": exclusion_seconds,
				})
		h.set_exclusion_status(excl_rows)
	var seven_m_live: bool = bool(_host.get("_seven_m_live"))
	if seven_m_live:
		var seven_max := (
			competition_ruleset.seven_m_ready_limit_s
			if competition_ruleset
			else HandballRules.SEVEN_M_READY_LIMIT_S
		)
		var seven_timer: float = float(_host.get("_seven_m_timer"))
		var left := maxf(0.0, seven_max - seven_timer)
		parts.append("7m %.0fs" % left)
	if parts.is_empty() and not carrying:
		h.set_rules_status("")
		return
	h.set_rules_status(" · ".join(parts))


func _exclusion_hud_label(player: Player) -> String:
	if _host == null:
		return ""
	if _host.has_method("_exclusion_hud_label"):
		return str(_host.call("_exclusion_hud_label", player))
	return ""


func _hud_layer() -> CanvasLayer:
	if _hud != null and is_instance_valid(_hud):
		return _hud
	if _host != null:
		_hud = _host.get("hud") as CanvasLayer
	return _hud
