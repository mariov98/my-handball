extends RefCounted
class_name MatchStatisticsSystem

## Derive team + individual match stats from the typed event log (SIM-007 / Arch §10).
## Rebuilt from MatchEventSystem — never mutates the log.

var match_id: String = ""
## team_id → aggregate dictionary
var teams: Dictionary = {}
## player_runtime_id → aggregate dictionary
var players: Dictionary = {}
## Seconds of possession attributed per team (from BALL_POSSESSION_CHANGED spans).
var possession_s: Dictionary = {0: 0.0, 1: 0.0}
var _last_poss_team: int = -1
var _last_poss_sim_t: float = 0.0
var event_count: int = 0


func clear() -> void:
	teams.clear()
	players.clear()
	possession_s = {0: 0.0, 1: 0.0}
	_last_poss_team = -1
	_last_poss_sim_t = 0.0
	event_count = 0
	match_id = ""


func rebuild(events: MatchEventSystem) -> void:
	clear()
	if events == null:
		return
	match_id = events.match_id
	for e in events.all_events():
		ingest(e)
	# Close open possession span at last event sim time.
	if not events.all_events().is_empty():
		var last: Dictionary = events.all_events()[events.all_events().size() - 1]
		_close_possession(float(last.get("sim_time_s", 0.0)))


func ingest(event: Dictionary) -> void:
	event_count += 1
	var type := int(event.get("type", -1))
	var team_id := int(event.get("team_id", -1))
	var player_id := int(event.get("player_id", -1))
	var sim_t := float(event.get("sim_time_s", 0.0))
	var ctx: Dictionary = event.get("context", {})
	if typeof(ctx) != TYPE_DICTIONARY:
		ctx = {}

	match type:
		MatchEventSystem.Type.GOAL_SCORED:
			_bump_team(team_id, "goals", 1)
			# Prefer explicit scorer; else last shot context if stamped.
			var scorer := player_id
			if scorer < 0:
				scorer = int(ctx.get("scorer_id", -1))
			if scorer >= 0:
				_bump_player(scorer, team_id, "goals", 1)
		MatchEventSystem.Type.SHOT_TAKEN:
			_bump_team(team_id, "shots", 1)
			_bump_player(player_id, team_id, "shots", 1)
		MatchEventSystem.Type.SHOT_SAVED:
			_bump_team(team_id, "saves", 1)
			_bump_player(player_id, team_id, "saves", 1)
		MatchEventSystem.Type.PASS_COMPLETED:
			_bump_team(team_id, "passes", 1)
			_bump_player(player_id, team_id, "passes", 1)
		MatchEventSystem.Type.FOUL_DETECTED:
			_bump_team(team_id, "fouls", 1)
			_bump_player(player_id, team_id, "fouls", 1)
		MatchEventSystem.Type.PLAYER_SUBSTITUTED:
			_bump_team(team_id, "subs", 1)
			_bump_player(player_id, team_id, "subs_out", 1)
			var aid := int(event.get("associated_player_id", -1))
			if aid >= 0:
				_bump_player(aid, team_id, "subs_in", 1)
		MatchEventSystem.Type.BALL_POSSESSION_CHANGED:
			var gained := bool(ctx.get("gained", event.get("outcome", "") == "gained"))
			if gained and team_id >= 0:
				_close_possession(sim_t)
				_last_poss_team = team_id
				_last_poss_sim_t = sim_t
				_bump_team(team_id, "possessions", 1)
				_bump_player(player_id, team_id, "possessions", 1)
			elif not gained:
				_close_possession(sim_t)
		_:
			pass


func team_stats(team_id: int) -> Dictionary:
	return _ensure_team(team_id).duplicate(true)


func player_stats(player_id: int) -> Dictionary:
	if not players.has(player_id):
		return _empty_player(player_id, -1)
	return (players[player_id] as Dictionary).duplicate(true)


func shot_accuracy(team_id: int) -> float:
	var t := _ensure_team(team_id)
	var shots := int(t.get("shots", 0))
	if shots <= 0:
		return 0.0
	return float(t.get("goals", 0)) / float(shots)


func possession_share_01(team_id: int) -> float:
	var h := float(possession_s.get(0, 0.0))
	var a := float(possession_s.get(1, 0.0))
	var total := h + a
	if total <= 0.001:
		return 0.5
	return float(possession_s.get(team_id, 0.0)) / total


## Compact HUD / debug line for end-of-period or live strip.
func hud_summary() -> String:
	var h := _ensure_team(0)
	var a := _ensure_team(1)
	var hp := int(round(possession_share_01(0) * 100.0))
	var ap := 100 - hp
	return (
		"Stats H G%d S%d Sv%d P%d F%d %d%% · A G%d S%d Sv%d P%d F%d %d%%"
		% [
			int(h.get("goals", 0)),
			int(h.get("shots", 0)),
			int(h.get("saves", 0)),
			int(h.get("passes", 0)),
			int(h.get("fouls", 0)),
			hp,
			int(a.get("goals", 0)),
			int(a.get("shots", 0)),
			int(a.get("saves", 0)),
			int(a.get("passes", 0)),
			int(a.get("fouls", 0)),
			ap,
		]
	)


## Multi-line period / full-time readout (banner / debug).
func period_report() -> String:
	var h := _ensure_team(0)
	var a := _ensure_team(1)
	return (
		"H %dG/%dSh %dSv %dPa %dF  |  A %dG/%dSh %dSv %dPa %dF  |  Poss %d-%d"
		% [
			int(h.get("goals", 0)),
			int(h.get("shots", 0)),
			int(h.get("saves", 0)),
			int(h.get("passes", 0)),
			int(h.get("fouls", 0)),
			int(a.get("goals", 0)),
			int(a.get("shots", 0)),
			int(a.get("saves", 0)),
			int(a.get("passes", 0)),
			int(a.get("fouls", 0)),
			int(round(possession_share_01(0) * 100.0)),
			int(round(possession_share_01(1) * 100.0)),
		]
	)


func top_scorer_line() -> String:
	var best_id := -1
	var best_goals := 0
	for pid in players.keys():
		var row: Dictionary = players[pid]
		var g := int(row.get("goals", 0))
		if g > best_goals:
			best_goals = g
			best_id = int(pid)
	if best_id < 0 or best_goals <= 0:
		return ""
	return "Top scorer id=%d · %dG" % [best_id, best_goals]


func _close_possession(sim_t: float) -> void:
	if _last_poss_team < 0:
		return
	var dt := maxf(0.0, sim_t - _last_poss_sim_t)
	possession_s[_last_poss_team] = float(possession_s.get(_last_poss_team, 0.0)) + dt
	_last_poss_team = -1
	_last_poss_sim_t = sim_t


func _bump_team(team_id: int, key: String, amount: int) -> void:
	if team_id < 0:
		return
	var row := _ensure_team(team_id)
	row[key] = int(row.get(key, 0)) + amount
	teams[team_id] = row


func _bump_player(player_id: int, team_id: int, key: String, amount: int) -> void:
	if player_id < 0:
		return
	var row := _ensure_player(player_id, team_id)
	row[key] = int(row.get(key, 0)) + amount
	if team_id >= 0:
		row["team_id"] = team_id
	players[player_id] = row


func _ensure_team(team_id: int) -> Dictionary:
	if not teams.has(team_id):
		teams[team_id] = {
			"team_id": team_id,
			"goals": 0,
			"shots": 0,
			"saves": 0,
			"passes": 0,
			"fouls": 0,
			"subs": 0,
			"possessions": 0,
		}
	return teams[team_id]


func _ensure_player(player_id: int, team_id: int) -> Dictionary:
	if not players.has(player_id):
		players[player_id] = _empty_player(player_id, team_id)
	return players[player_id]


func _empty_player(player_id: int, team_id: int) -> Dictionary:
	return {
		"player_id": player_id,
		"team_id": team_id,
		"goals": 0,
		"shots": 0,
		"saves": 0,
		"passes": 0,
		"fouls": 0,
		"subs_out": 0,
		"subs_in": 0,
		"possessions": 0,
	}
