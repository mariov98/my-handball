extends RefCounted
class_name SubstitutionOrchestration

## Dead-ball substitution ownership peeled from MatchController (Arch / R4.10 / R9.3).
## Owns whistle-gated eligibility, OF/GK bench cycle + selection, swap apply, and
## voluntary bench park bookkeeping. HUD paint / Esc help stay presentation-side
## on the host (MatchController). Reuses PlayerRegistry lookups — does not rewrite
## roster spawn or ControlHandoff. Team control stays. Zero feel change.

## Selected index into role-matched, stamina-sorted bench candidates (sub UI).
var bench_select_i: int = 0

## Host is MatchController — control / AI / HUD / simulation side effects stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Dead-ball / whistle windows only (Phase G first slice).
## `match_state` uses MatchController / MatchSimulation ordinals.
func can_substitute_now(match_state: int) -> bool:
	return match_state in [
		MatchSimulation.MatchState.PRE_KICKOFF,
		MatchSimulation.MatchState.GOAL_PAUSE,
		MatchSimulation.MatchState.PERIOD_BREAK,
		MatchSimulation.MatchState.RULE_RESTART,
	]


## Bench candidates matching GK/outfield role, freshest-first (R4.10 / R4.11).
func bench_candidates_for_sub(team_id: int, want_gk: bool) -> Array[Player]:
	var registry: PlayerRegistry = _registry()
	if registry == null:
		return [] as Array[Player]
	return registry.bench_candidates_for_sub(team_id, want_gk)


## Cycle role-matched bench selection for the controlled team. Returns the pick
## (or null when empty) so the host can flash presentation copy.
func cycle_bench_select() -> Player:
	var controlled: Player = null
	var team_id: int = 0
	if _host != null:
		controlled = _host.get("controlled_player") as Player
		team_id = int(_host.get("controlled_team_id"))
	var want_gk: bool = controlled != null and controlled.is_goalkeeper
	var bench: Array[Player] = bench_candidates_for_sub(team_id, want_gk)
	if bench.is_empty():
		bench_select_i = 0
		return null
	bench_select_i = (bench_select_i + 1) % bench.size()
	return bench[bench_select_i]


## Current role-matched bench pick (clamps select index).
func selected_bench_player() -> Player:
	var controlled: Player = null
	var team_id: int = 0
	if _host != null:
		controlled = _host.get("controlled_player") as Player
		team_id = int(_host.get("controlled_team_id"))
	var want_gk: bool = controlled != null and controlled.is_goalkeeper
	var bench: Array[Player] = bench_candidates_for_sub(team_id, want_gk)
	if bench.is_empty():
		return null
	bench_select_i = clampi(bench_select_i, 0, bench.size() - 1)
	return bench[bench_select_i]


## Attempt OF↔OF or GK↔GK swap for the controlled player. Dead ball only.
## Returns a result code for host HUD flashes:
## "ok" | "live" | "no_outgoing" | "has_ball" | "no_incoming" | "role_mismatch"
func try_substitution() -> String:
	if _host == null:
		return "live"
	var match_state: int = int(_host.get("match_state"))
	if not can_substitute_now(match_state):
		return "live"
	var outgoing: Player = _host.get("controlled_player") as Player
	if outgoing == null or outgoing.on_bench or outgoing.excluded:
		return "no_outgoing"
	if outgoing.has_ball:
		return "has_ball"
	var incoming: Player = selected_bench_player()
	if incoming == null:
		return "no_incoming"
	if incoming.is_goalkeeper != outgoing.is_goalkeeper:
		return "role_mismatch"
	swap_players_for_sub(outgoing, incoming)
	var simulation: Object = _host.get("simulation") as Object
	if simulation != null and simulation.has_method("record_substitution"):
		simulation.call("record_substitution", outgoing, incoming)
	return "ok"


## Physical OF/GK role swap + park. Host applies control + AI refresh after.
func swap_players_for_sub(outgoing: Player, incoming: Player) -> void:
	if outgoing == null or incoming == null:
		return
	var out_idx: int = outgoing.player_index
	var out_pos: Vector3 = outgoing.global_position
	var out_start: Vector3 = outgoing.start_position
	var out_yaw: float = outgoing.rotation.y
	var out_start_yaw: float = outgoing.start_yaw
	var out_was_gk: bool = outgoing.is_goalkeeper
	var in_slot: int = incoming.bench_slot
	var in_idx: int = incoming.player_index
	var in_was_gk: bool = incoming.is_goalkeeper

	# Outgoing → bench (keeps a high bench index for identity; role rides with index swap).
	outgoing.on_bench = true
	outgoing.player_index = in_idx
	outgoing.bench_slot = in_slot
	outgoing.is_goalkeeper = in_was_gk
	outgoing.ai_enabled = false
	outgoing.controlled = false
	outgoing.velocity = Vector3.ZERO
	outgoing.global_position = Court.bench_marker(outgoing.team_id, in_slot)
	outgoing.rotation.y = Court.bench_yaw(outgoing.team_id)
	outgoing.start_position = outgoing.global_position
	outgoing.start_yaw = outgoing.rotation.y

	# Incoming inherits the court role / slot / GK flag.
	incoming.on_bench = false
	incoming.player_index = out_idx
	incoming.bench_slot = 0
	incoming.is_goalkeeper = out_was_gk
	incoming.global_position = out_pos
	incoming.start_position = out_start
	incoming.start_yaw = out_start_yaw
	incoming.rotation.y = out_yaw
	incoming.velocity = Vector3.ZERO
	incoming.attack_shape = outgoing.attack_shape
	incoming.defense_shape = outgoing.defense_shape
	incoming.facing_defense_shape = outgoing.facing_defense_shape

	if _host != null and _host.has_method("_set_controlled"):
		_host.call("_set_controlled", incoming)
	if _host != null and _host.has_method("_configure_ai"):
		_host.call("_configure_ai")
	park_bench_players()


## Keep voluntary bench seats parked off-court (skip excluded / DQ parks).
func park_bench_players() -> void:
	var registry: PlayerRegistry = _registry()
	var players: Array = []
	if registry != null:
		players = registry.all_players()
	elif _host != null and _host.has_method("_all_players"):
		players = _host.call("_all_players") as Array
	for entry in players:
		var p: Player = entry as Player
		if p == null or not p.on_bench or p.excluded:
			continue
		p.global_position = Court.bench_marker(p.team_id, maxi(0, p.bench_slot))
		p.rotation.y = Court.bench_yaw(p.team_id)
		p.velocity = Vector3.ZERO
		p.ai_enabled = false
		p.has_ball = false
		p.dribbling = false


## Presentation payload for host HUD `set_sub_status` (no paint here).
## Returns { can_sub: bool, label: String, bench_count: int }.
func sub_hud_status() -> Dictionary:
	var match_state: int = -1
	var controlled: Player = null
	var team_id: int = 0
	if _host != null:
		match_state = int(_host.get("match_state"))
		controlled = _host.get("controlled_player") as Player
		team_id = int(_host.get("controlled_team_id"))
	var can_sub: bool = can_substitute_now(match_state)
	var want_gk: bool = controlled != null and controlled.is_goalkeeper
	var bench: Array[Player] = bench_candidates_for_sub(team_id, want_gk)
	var label: String = ""
	if controlled != null and controlled.stamina_01() < 0.35 and can_sub:
		label = "tired — sub?"
	if not bench.is_empty():
		var pick: Player = selected_bench_player()
		if pick != null:
			var stam: int = int(round(pick.stamina_01() * 100.0))
			var kind: String = "GK" if pick.is_goalkeeper else "OF"
			label = "%s #%d %d%%" % [kind, pick.player_index + 1, stam]
	return {
		"can_sub": can_sub,
		"label": label,
		"bench_count": bench.size(),
	}


func _registry() -> PlayerRegistry:
	if _host == null:
		return null
	return _host.get("registry") as PlayerRegistry
