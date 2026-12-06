extends RefCounted
class_name MatchPlayState

## Authoritative match bookkeeping peeled from MatchController (Arch §3 / SIM-005).
## Named MatchPlayState so it does not clash with MatchSimulation.MatchState /
## MatchController.MatchState lifecycle enums. Owns possession-side + restart
## flags; score/clock/lifecycle stay on MatchSimulation.

var attack_team_id: int = 0
var pending_kickoff_team: int = 0
## Wave 4: live 7 m ready window (taker must shoot before limit).
var seven_m_live: bool = false
var seven_m_timer: float = 0.0
var seven_m_award_team: int = 0
## Optional weak refs — carrier authority remains Ball.carrier.
var possession_team_id: int = -1
var possession_carrier: Player = null


func clear_seven_m_ready() -> void:
	## Matches prior MatchController: leave award_team until next set piece.
	seven_m_live = false
	seven_m_timer = 0.0


func begin_seven_m_ready(award_team: int, ready_seconds: float) -> void:
	seven_m_live = true
	seven_m_award_team = award_team
	seven_m_timer = ready_seconds


func set_possession(carrier: Player) -> void:
	possession_carrier = carrier
	if carrier != null and is_instance_valid(carrier):
		possession_team_id = carrier.team_id
		attack_team_id = carrier.team_id
	else:
		possession_team_id = -1


func clear_possession_refs() -> void:
	possession_carrier = null
	possession_team_id = -1


## Snapshot for HUD / debug — exclusions still live on Player nodes.
func exclusions_from(registry: PlayerRegistry) -> Array[Dictionary]:
	if registry == null:
		return []
	return registry.exclusions_snapshot()


func to_dict(simulation: MatchSimulation = null, registry: PlayerRegistry = null) -> Dictionary:
	var d := {
		"attack_team_id": attack_team_id,
		"pending_kickoff_team": pending_kickoff_team,
		"possession_team_id": possession_team_id,
		"seven_m_live": seven_m_live,
		"seven_m_timer": seven_m_timer,
		"seven_m_award_team": seven_m_award_team,
	}
	if simulation:
		d["score_home"] = simulation.score_home
		d["score_away"] = simulation.score_away
		d["current_period"] = simulation.current_period
		d["clock_remaining"] = simulation.clock_remaining
		d["lifecycle"] = simulation.match_state
	if registry:
		d["exclusions"] = exclusions_from(registry)
	return d
