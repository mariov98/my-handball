extends Node
class_name MatchSimulation

## Match-scoped simulation coordinator (Arch §3).
## Owns lifecycle + clock + event log. Instantiated with the match scene —
## never as a global autoload (TEC-010 / Arch §3.1).

enum MatchState {
	PRE_KICKOFF,
	LIVE,
	GOAL_PAUSE,
	PERIOD_BREAK,
	MATCH_OVER,
	RULE_RESTART,
}

signal state_changed(from_state: MatchState, to_state: MatchState)
signal clock_ticked(clock_remaining: float)
signal period_clock_expired
signal match_finished

var match_id: String = ""
var period_length_seconds: float = 120.0
var periods_total: int = 2
var current_period: int = 1
var clock_remaining: float = 120.0
var score_home: int = 0
var score_away: int = 0
var match_state: MatchState = MatchState.PRE_KICKOFF
## Simulation-elapsed seconds (runs whenever tick_clock is called).
var sim_elapsed_s: float = 0.0
var events: MatchEventSystem
## SIM-007 stats derived from the typed event log.
var statistics: MatchStatisticsSystem


func _init() -> void:
	events = MatchEventSystem.new()
	statistics = MatchStatisticsSystem.new()
	match_id = "m_%d_%d" % [Time.get_unix_time_from_system(), Time.get_ticks_msec()]
	events.match_id = match_id
	statistics.match_id = match_id
	if not events.event_recorded.is_connected(_on_event_recorded):
		events.event_recorded.connect(_on_event_recorded)


func configure(period_len: float, periods: int) -> void:
	period_length_seconds = maxf(1.0, period_len)
	periods_total = maxi(1, periods)
	clock_remaining = period_length_seconds
	current_period = 1
	score_home = 0
	score_away = 0
	match_state = MatchState.PRE_KICKOFF
	sim_elapsed_s = 0.0
	events.match_id = match_id
	events.clear()
	statistics.clear()
	statistics.match_id = match_id


func set_match_state(new_state: MatchState) -> void:
	if match_state == new_state:
		return
	var prev := match_state
	match_state = new_state
	state_changed.emit(prev, new_state)


func is_live() -> bool:
	return match_state == MatchState.LIVE


## Advance the match clock while LIVE. Returns true when the period hits 0.
func tick_clock(delta: float) -> bool:
	sim_elapsed_s += delta
	if match_state != MatchState.LIVE:
		return false
	clock_remaining = maxf(0.0, clock_remaining - delta)
	clock_ticked.emit(clock_remaining)
	return clock_remaining <= 0.0


func add_goal(scoring_team_id: int) -> void:
	if scoring_team_id == 0:
		score_home += 1
	else:
		score_away += 1


func advance_period() -> void:
	current_period += 1
	clock_remaining = period_length_seconds


func record(
	type: MatchEventSystem.Type,
	team_id: int = -1,
	player_id: int = -1,
	position: Vector3 = Vector3.ZERO,
	associated_player_id: int = -1,
	outcome: String = "",
	context: Dictionary = {}
) -> Dictionary:
	return events.record(
		type,
		sim_elapsed_s,
		clock_remaining,
		team_id,
		player_id,
		position,
		associated_player_id,
		outcome,
		context
	)


func _on_event_recorded(event: Dictionary) -> void:
	if statistics:
		statistics.ingest(event)


func rebuild_statistics() -> void:
	if statistics and events:
		statistics.rebuild(events)


func player_runtime_id(player: Player) -> int:
	if player == null or not is_instance_valid(player):
		return -1
	# Stable within a match: team * 100 + roster index.
	return player.team_id * 100 + player.player_index


func record_match_started(kickoff_team_id: int) -> void:
	record(
		MatchEventSystem.Type.MATCH_STARTED,
		kickoff_team_id,
		-1,
		Vector3.ZERO,
		-1,
		"kickoff",
		{"period": current_period, "periods_total": periods_total}
	)


func record_match_finished() -> void:
	record(
		MatchEventSystem.Type.MATCH_FINISHED,
		-1,
		-1,
		Vector3.ZERO,
		-1,
		"final",
		{"score_home": score_home, "score_away": score_away, "period": current_period}
	)
	match_finished.emit()


func record_goal(
	scoring_team_id: int,
	position: Vector3 = Vector3.ZERO,
	scorer: Player = null
) -> void:
	var pid := player_runtime_id(scorer)
	record(
		MatchEventSystem.Type.GOAL_SCORED,
		scoring_team_id,
		pid,
		position,
		-1,
		"goal",
		{
			"score_home": score_home,
			"score_away": score_away,
			"scorer_id": pid,
		}
	)


func record_shot(shooter: Player, position: Vector3, meta: Dictionary = {}) -> void:
	var team := shooter.team_id if shooter else -1
	var pid := player_runtime_id(shooter)
	record(
		MatchEventSystem.Type.SHOT_TAKEN,
		team,
		pid,
		position,
		-1,
		"shot",
		meta.duplicate(true)
	)


func record_save(gk: Player, caught: bool, position: Vector3 = Vector3.ZERO) -> void:
	var team := gk.team_id if gk else -1
	var pid := player_runtime_id(gk)
	record(
		MatchEventSystem.Type.SHOT_SAVED,
		team,
		pid,
		position,
		-1,
		"caught" if caught else "deflected",
		{"caught": caught}
	)


func record_pass(passer: Player, target: Player, position: Vector3, meta: Dictionary = {}) -> void:
	var team := passer.team_id if passer else -1
	var pid := player_runtime_id(passer)
	var aid := player_runtime_id(target)
	record(
		MatchEventSystem.Type.PASS_COMPLETED,
		team,
		pid,
		position,
		aid,
		"pass",
		meta.duplicate(true)
	)


func record_foul(
	code: String,
	message: String,
	awarding_team_id: int,
	spot: Vector3,
	fouler: Player = null
) -> void:
	var pid := player_runtime_id(fouler)
	var foul_team := fouler.team_id if fouler else -1
	record(
		MatchEventSystem.Type.FOUL_DETECTED,
		foul_team,
		pid,
		spot,
		-1,
		code,
		{"message": message, "awarding_team_id": awarding_team_id, "code": code}
	)


func record_possession(player: Player, gained: bool) -> void:
	if player == null:
		return
	var pos := player.global_position
	record(
		MatchEventSystem.Type.BALL_POSSESSION_CHANGED,
		player.team_id,
		player_runtime_id(player),
		pos,
		-1,
		"gained" if gained else "released",
		{"gained": gained}
	)


func record_substitution(outgoing: Player, incoming: Player) -> void:
	if outgoing == null or incoming == null:
		return
	record(
		MatchEventSystem.Type.PLAYER_SUBSTITUTED,
		outgoing.team_id,
		player_runtime_id(outgoing),
		outgoing.global_position,
		player_runtime_id(incoming),
		"sub",
		{
			"out_name": outgoing.name,
			"in_name": incoming.name,
			"gk": incoming.is_goalkeeper,
		}
	)
