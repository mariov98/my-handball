extends RefCounted
class_name ActionRequest

## Typed gameplay action request (Arch §7.2 / TEC-005).
## Describes intention before validation — not the executed motion.

enum Kind {
	PASS,
	SHOOT,
	JUMP,
	DRIBBLE,
	## Contextual defensive / empty result when offense actions lack possession.
	NOOP,
}

enum Source {
	HUMAN,
	AI,
}

## Player node that wants the action (runtime id via player_index / team).
var player: Player = null
## Original input intention before context mapping.
var intent_kind: int = Kind.NOOP
## Kind after Context Resolver (may become NOOP).
var resolved_kind: int = Kind.NOOP
var source: int = Source.HUMAN
## Optional pass / shoot target.
var target: Player = null
var direction: Vector3 = Vector3.ZERO
## 0–1 input / charge strength when applicable.
var strength: float = 1.0
## Simulation timestamp (MatchSimulation.sim_elapsed_s when available).
var sim_time_s: float = 0.0
## Snapshot used by validator (possession, live, floor, fake, …).
var context: Dictionary = {}


func player_id() -> int:
	if player == null:
		return -1
	return int(player.player_index) + int(player.team_id) * 100


func team_id() -> int:
	if player == null:
		return -1
	return int(player.team_id)


static func kind_name(kind: int) -> String:
	match kind:
		Kind.PASS:
			return "PASS"
		Kind.SHOOT:
			return "SHOOT"
		Kind.JUMP:
			return "JUMP"
		Kind.DRIBBLE:
			return "DRIBBLE"
		Kind.NOOP:
			return "NOOP"
	return "UNKNOWN"
