extends RefCounted
class_name SoftLockGuards

## Core-loop soft-lock / stall guards peeled from MatchController (Arch / R4.1 / R9.3).
## Owns free-ball orphan recover timers, attack stall progress tracking, and AI
## force-release arming while LIVE. Reuses BallPossessionOrchestration give/desync
## via thin host delegates; ControlHandoff / RestartOrchestration kickoff re-give
## stay on host. Zero feel change. Team control stays.

## Core-loop feel: free ball / stalled attack soft-lock windows (R4.1).
const LOOP_FREE_BALL_S := 2.9
const LOOP_STALL_NO_PROGRESS_S := 5.2
const LOOP_STALL_MIN_POSSESSION_S := 3.6
const LOOP_PROGRESS_EPS_M := 0.75

## Host is MatchController — roster / rules / control / HUD stay there.
var _host: Node

## Tracking state (MC keeps `_loop_*` property forwards for smoke / callers).
var free_ball_t: float = 0.0
var attack_team: int = -1
var attack_t: float = 0.0
var best_progress: float = -INF
var no_progress_t: float = 0.0


func bind(host: Node) -> void:
	_host = host


func reset() -> void:
	free_ball_t = 0.0
	attack_team = -1
	attack_t = 0.0
	best_progress = -INF
	no_progress_t = 0.0


## Attack progress: higher when closer to the opponent goal (planar).
static func attack_progress_of(carrier: Player) -> float:
	if carrier == null:
		return -INF
	var goal_z := 20.0 if carrier.team_id == 0 else -20.0
	return -absf(carrier.global_position.z - goal_z)


## R4.1 soft-lock / dead-attack guards while LIVE.
func tick(delta: float) -> void:
	if _host == null:
		return
	var match_state: int = int(_host.get("match_state"))
	if match_state != MatchController.MatchState.LIVE:
		return
	var ball: Ball = _host.get("ball") as Ball
	if ball == null:
		return
	# Ball under floor / far OOB / NaN — only when free (possessed ball follows attach).
	if ball.carrier == null and ball.has_method("_rescue_if_lost"):
		ball._rescue_if_lost()
	if _host.has_method("_fix_carrier_desync"):
		_host.call("_fix_carrier_desync")
	if ball.carrier == null:
		# Passes/shots in flight are not soft-locks — only recover near-stuck free balls.
		var in_flight := (
			ball.is_pass_in_flight()
			or ball.linear_velocity.length() > 1.25
			or ball.global_position.y > 1.9
		)
		if in_flight:
			free_ball_t = 0.0
		else:
			free_ball_t += delta
		attack_team = -1
		attack_t = 0.0
		no_progress_t = 0.0
		best_progress = -INF
		if (not in_flight) and free_ball_t >= LOOP_FREE_BALL_S:
			recover_orphaned_ball()
			free_ball_t = 0.0
		return
	free_ball_t = 0.0
	var carrier: Player = ball.carrier
	if carrier.team_id != attack_team:
		attack_team = carrier.team_id
		attack_t = 0.0
		best_progress = attack_progress_of(carrier)
		no_progress_t = 0.0
		return
	attack_t += delta
	var prog := attack_progress_of(carrier)
	if prog > best_progress + LOOP_PROGRESS_EPS_M:
		best_progress = prog
		no_progress_t = 0.0
	else:
		no_progress_t += delta
	# AI dead attack: nudge a forced release so possessions end in shot/turnover.
	if (
		carrier.ai_enabled
		and not carrier.controlled
		and not carrier.is_goalkeeper
		and attack_t >= LOOP_STALL_MIN_POSSESSION_S
		and no_progress_t >= LOOP_STALL_NO_PROGRESS_S
	):
		carrier._ai_force_release = true
		carrier._ai_possess_t = maxf(carrier._ai_possess_t, Player.AI_POSSESSION_FORCE_S)
		no_progress_t = 0.0


## Free ball stuck in play too long → give to nearest live outfielder.
func recover_orphaned_ball() -> void:
	if _host == null:
		return
	var match_state: int = int(_host.get("match_state"))
	if match_state != MatchController.MatchState.LIVE:
		return
	var ball: Ball = _host.get("ball") as Ball
	if ball == null or ball.carrier != null:
		return
	if ball.has_method("_rescue_if_lost"):
		ball._rescue_if_lost()
	var best: Player = null
	var best_d := INF
	var players: Array = []
	if _host.has_method("_all_players"):
		players = _host.call("_all_players") as Array
	for p in players:
		if p == null or p.is_goalkeeper or p.excluded or p.on_bench or p.match_frozen:
			continue
		var d: float = p.global_position.distance_squared_to(ball.global_position)
		if d < best_d:
			best_d = d
			best = p
	if best == null:
		# Absolute fallback: any on-court body.
		for p in players:
			if p != null and not p.excluded and not p.on_bench:
				best = p
				break
	if best == null:
		return
	if _host.has_method("_give_ball_to"):
		_host.call("_give_ball_to", best)
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules:
		rules.on_pickup(best)
	_host.set("_attack_team_id", best.team_id)
	if best.team_id == 0 and _host.has_method("_set_controlled"):
		_host.call("_set_controlled", best)
	reset()
	print("CORE LOOP: recovered orphaned ball → %s" % best.name)
	var hud: CanvasLayer = _host.get("hud") as CanvasLayer
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule("Ball recovered", "restart")
