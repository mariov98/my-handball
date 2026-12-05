extends RefCounted
class_name MatchEventSystem

## Typed match event log (Arch §10 / SRS SIM-006).
## Match-scoped via MatchSimulation — not a global autoload (TEC-010).

enum Type {
	MATCH_STARTED,
	MATCH_FINISHED,
	GOAL_SCORED,
	SHOT_TAKEN,
	SHOT_SAVED,
	PASS_COMPLETED,
	FOUL_DETECTED,
	BALL_POSSESSION_CHANGED,
	PLAYER_SUBSTITUTED,
}

signal event_recorded(event: Dictionary)

var match_id: String = ""
var _next_id: int = 1
var _log: Array[Dictionary] = []


func clear() -> void:
	_log.clear()
	_next_id = 1


func count() -> int:
	return _log.size()


func all_events() -> Array[Dictionary]:
	return _log.duplicate()


func events_of_type(type: Type) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in _log:
		if int(e.get("type", -1)) == int(type):
			out.append(e)
	return out


func type_name(type: Type) -> String:
	match type:
		Type.MATCH_STARTED:
			return "MATCH_STARTED"
		Type.MATCH_FINISHED:
			return "MATCH_FINISHED"
		Type.GOAL_SCORED:
			return "GOAL_SCORED"
		Type.SHOT_TAKEN:
			return "SHOT_TAKEN"
		Type.SHOT_SAVED:
			return "SHOT_SAVED"
		Type.PASS_COMPLETED:
			return "PASS_COMPLETED"
		Type.FOUL_DETECTED:
			return "FOUL_DETECTED"
		Type.BALL_POSSESSION_CHANGED:
			return "BALL_POSSESSION_CHANGED"
		Type.PLAYER_SUBSTITUTED:
			return "PLAYER_SUBSTITUTED"
	return "UNKNOWN"


## Record a typed event. Required Arch §10.2 fields are always present.
func record(
	type: Type,
	sim_time_s: float,
	clock_remaining_s: float,
	team_id: int = -1,
	player_id: int = -1,
	position: Vector3 = Vector3.ZERO,
	associated_player_id: int = -1,
	outcome: String = "",
	context: Dictionary = {}
) -> Dictionary:
	var event := {
		"event_id": _next_id,
		"match_id": match_id,
		"sim_time_s": sim_time_s,
		"clock_remaining_s": clock_remaining_s,
		"type": int(type),
		"type_name": type_name(type),
		"team_id": team_id,
		"player_id": player_id,
		"associated_player_id": associated_player_id,
		"position": position,
		"outcome": outcome,
		"context": context.duplicate(true),
	}
	_next_id += 1
	_log.append(event)
	event_recorded.emit(event)
	return event
