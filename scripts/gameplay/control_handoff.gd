extends RefCounted
class_name ControlHandoff

## Team control handoff peeled from MatchController (Arch / CTRL).
## Owns auto-ride Home carrier on pickup/catch/gather/restart give-ball, plus
## Q cycle / R switch-to-best selection helpers. ControlApply applies the pick.
## Preserve hotseat Away P2 human guard — never force Away control on Away possession.
## Team-based control stays; do not flip to one-player + tactical-only. Zero feel change.


## True when Home should auto-control this carrier (pickup / catch / GK gather / restart).
static func should_auto_ride_home(player: Player) -> bool:
	return (
		player != null
		and player.team_id == 0
		and not player.on_bench
		and not player.excluded
	)


## Prefer Home taker on Home awards; else first Home outfielder (defense).
## `first_outfield(roster)` is MatchController._first_outfield (or equivalent).
static func pick_home_control(
	awarding_team_id: int,
	taker: Player,
	home_roster: Array,
	first_outfield: Callable
) -> Player:
	if awarding_team_id == 0 and taker != null and taker.team_id == 0:
		return taker
	var home_starter: Player = null
	if first_outfield.is_valid():
		home_starter = first_outfield.call(home_roster) as Player
	if home_starter != null:
		return home_starter
	if not home_roster.is_empty():
		return home_roster[0] as Player
	return null


## Next on-court teammate for Q cycle (wrap, skip excluded). Null if nowhere to go.
static func next_cycle_target(roster: Array, controlled: Player) -> Player:
	if roster.size() < 2:
		return null
	var start_i := 0
	for i in range(roster.size()):
		if roster[i] == controlled:
			start_i = i
			break
	for step in range(1, roster.size() + 1):
		var next_i := (start_i + step) % roster.size()
		var candidate: Player = roster[next_i] as Player
		if candidate == null or candidate.excluded:
			continue
		return candidate
	return null


## R switch-to-best: ball nearest / open receiver / best defender (Formations.switch_score).
static func best_switch_target(
	roster: Array,
	controlled: Player,
	ball: Ball,
	attack_team_id: int
) -> Player:
	if roster.size() < 2:
		return null
	var best: Player = null
	var best_score := -INF
	for entry in roster:
		var p: Player = entry as Player
		if p == null or p == controlled:
			continue
		var s := Formations.switch_score(p, controlled, ball, attack_team_id)
		if s > best_score:
			best_score = s
			best = p
	return best
