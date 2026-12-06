extends RefCounted
class_name PlayerRegistry

## Match-scoped Home/Away roster bookkeeping (Arch §3 / SIM-005).
## Owns on-court + bench lists and lookup helpers peeled from MatchController.
## Does not spawn players or change AI/control — pure registry.

var home: Array[Player] = []
var away: Array[Player] = []


func clear() -> void:
	home.clear()
	away.clear()


func collect(home_root: Node, away_root: Node) -> void:
	clear()
	if home_root:
		for child in home_root.get_children():
			if child is Player:
				home.append(child)
	if away_root:
		for child in away_root.get_children():
			if child is Player:
				away.append(child)


func team(team_id: int) -> Array[Player]:
	return home if team_id == 0 else away


func all_players() -> Array[Player]:
	var out: Array[Player] = []
	out.append_array(home)
	out.append_array(away)
	return out


func on_court(team_id: int) -> Array[Player]:
	var out: Array[Player] = []
	for p in team(team_id):
		if p.on_bench:
			continue
		out.append(p)
	return out


func bench(team_id: int) -> Array[Player]:
	var out: Array[Player] = []
	for p in team(team_id):
		if p.on_bench and not p.excluded:
			out.append(p)
	return out


func bench_candidates_for_sub(team_id: int, want_gk: bool) -> Array[Player]:
	var out: Array[Player] = []
	for p in bench(team_id):
		if p.is_goalkeeper == want_gk:
			out.append(p)
	out.sort_custom(func(a: Player, b: Player) -> bool: return a.stamina > b.stamina)
	return out


func goalkeeper(team_id: int) -> Player:
	for p in team(team_id):
		if p.is_goalkeeper:
			return p
	return null


func first_outfield(roster: Array[Player]) -> Player:
	for p in roster:
		if not p.is_goalkeeper and not p.excluded and not p.on_bench:
			return p
	return null


func nearest_outfield(team_id: int, spot: Vector3) -> Player:
	var best: Player = null
	var best_d := INF
	for p in on_court(team_id):
		if p.is_goalkeeper or p.excluded:
			continue
		var d := p.global_position.distance_squared_to(spot)
		if d < best_d:
			best_d = d
			best = p
	return best


## Stable within a match: team * 100 + roster index (matches MatchSimulation.player_runtime_id).
func by_runtime_id(runtime_id: int) -> Player:
	if runtime_id < 0:
		return null
	var team_id := int(runtime_id / 100)
	var idx := runtime_id % 100
	for p in team(team_id):
		if p.player_index == idx:
			return p
	return null


func exclusions_snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in all_players():
		if not p.excluded:
			continue
		out.append({
			"team_id": p.team_id,
			"player_index": p.player_index,
			"name": p.name,
			"remaining": p.exclusion_remaining,
			"disqualified": p.disqualified,
		})
	return out
