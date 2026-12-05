extends RefCounted
class_name PlayerRuntimeState

## Live match state that changes during play (Arch §9.3).
## Snapshot helper — authoritative values still live on the Player node this slice.
## Static attrs stay on PlayerDefinition and must not be mutated by ordinary sim.

var player_runtime_id: int = -1
var team_id: int = -1
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var grounded: bool = true
var has_ball: bool = false
var fatigue_01: float = 0.0
var on_bench: bool = false
var excluded: bool = false
var controlled: bool = false
var diving: bool = false


static func from_player(player: Player, runtime_id: int = -1) -> PlayerRuntimeState:
	var s := PlayerRuntimeState.new()
	if player == null or not is_instance_valid(player):
		return s
	s.player_runtime_id = runtime_id
	s.team_id = player.team_id
	s.position = player.global_position
	s.velocity = player.velocity
	s.grounded = player.is_on_floor()
	s.has_ball = player.has_ball
	s.fatigue_01 = 1.0 - player.stamina_01()
	s.on_bench = player.on_bench
	s.excluded = player.excluded
	s.controlled = player.controlled
	s.diving = player.diving
	return s


func to_dict() -> Dictionary:
	return {
		"player_runtime_id": player_runtime_id,
		"team_id": team_id,
		"position": position,
		"velocity": velocity,
		"grounded": grounded,
		"has_ball": has_ball,
		"fatigue_01": fatigue_01,
		"on_bench": on_bench,
		"excluded": excluded,
		"controlled": controlled,
		"diving": diving,
	}
