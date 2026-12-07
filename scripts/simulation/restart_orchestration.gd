extends RefCounted
class_name RestartOrchestration

## Async restart freeze / give-ball / resume bookkeeping peeled from MatchController.
## Coordinates kickoff, goal pause, rule restarts, and period breaks without duplicating
## SetPieceRestart slot placement (call SetPieceRestart for faces / place).
## MatchController keeps scene tree / HUD banner nodes; this helper drives timing
## and soft-lock re-give checks via thin callbacks. Zero feel change.

const GOAL_PAUSE_DELAY := 1.25
const GOAL_SLOWMO_SCALE := 0.38
const KICKOFF_FREEZE := 0.55
const RESTART_FREEZE := 0.5
const PERIOD_BREAK_DELAY := 1.7

## Host provides get_tree() for freeze timers (MatchController).
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Soft-lock: never leave a freeze without the intended carrier holding the ball.
static func needs_re_give(taker: Player, ball: Ball) -> bool:
	if taker == null or ball == null:
		return false
	return ball.carrier != taker or not taker.has_ball


## Pick rule-restart taker: GK for goal_throw, else nearest / first outfield.
## `goalkeeper_for(team_id)`, `nearest_outfield(team_id, spot)`, `first_outfield(roster)`,
## and `roster_for(team_id)` are MatchController helpers passed as Callables.
static func pick_rule_taker(
	code: String,
	awarding_team_id: int,
	spot: Vector3,
	goalkeeper_for: Callable,
	nearest_outfield: Callable,
	roster_for: Callable,
	first_outfield: Callable
) -> Player:
	var taker: Player = null
	if SetPieceRestart.prefers_goalkeeper_taker(code) and goalkeeper_for.is_valid():
		taker = goalkeeper_for.call(awarding_team_id) as Player
	if taker == null and nearest_outfield.is_valid():
		taker = nearest_outfield.call(awarding_team_id, spot) as Player
	if taker == null and roster_for.is_valid() and first_outfield.is_valid():
		var roster: Array = roster_for.call(awarding_team_id) as Array
		taker = first_outfield.call(roster) as Player
		if taker == null and not roster.is_empty():
			taker = roster[0] as Player
	return taker


## Face + zero velocity for a rule-restart taker (SetPieceRestart yaw).
static func pose_rule_taker(
	taker: Player,
	code: String,
	awarding_team_id: int,
	spot: Vector3
) -> void:
	if taker == null:
		return
	taker.rotation.y = SetPieceRestart.taker_face_yaw(code, awarding_team_id, spot)
	taker.velocity = Vector3.ZERO


## Kickoff taker near center facing the attack.
static func pose_kickoff_taker(taker: Player, kickoff_team_id: int) -> void:
	if taker == null:
		return
	var face_yaw := 0.0 if kickoff_team_id == 0 else PI
	taker.global_position = Vector3(0.0, 0.0, -1.2 if kickoff_team_id == 0 else 1.2)
	taker.rotation.y = face_yaw
	taker.velocity = Vector3.ZERO


## Seven-metre ready arm after RULE_RESTART goes LIVE. Empty when not a 7 m code.
static func seven_m_ready_after_resume(code: String, awarding_team_id: int) -> Dictionary:
	if Formations.is_seven_meter_code(code):
		return {
			"live": true,
			"timer": 0.0,
			"award_team": awarding_team_id,
		}
	return {
		"live": false,
		"timer": 0.0,
		"award_team": 0,
	}


## Alternate kickoff each period: home starts P1, away starts P2, …
static func period_kickoff_team(current_period: int) -> int:
	return 0 if (current_period % 2) == 1 else 1


## Await a wall-clock or scaled freeze. `process_always` matches goal slow-mo pause.
func await_freeze(duration: float, process_always: bool = false) -> void:
	if _host == null or not is_instance_valid(_host):
		return
	var tree := _host.get_tree()
	if tree == null:
		return
	if process_always:
		await tree.create_timer(duration, true, true).timeout
	else:
		await tree.create_timer(duration).timeout
