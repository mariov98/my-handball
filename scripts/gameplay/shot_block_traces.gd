extends RefCounted
class_name ShotBlockTraces

## Shot/block trace ribbon, contested-lane read, defender block nudge, and
## block-attempted trace peeled from MatchController (Arch §7 / R2.4 / R9.3).
## Shot release timing stays on ShotPassOrchestration / ChargeOrchestration;
## block contest physics stays on Player. This helper only paints the same
## BlockTrace ribbon and raises the same defender block windows as prior
## MatchController. Zero feel change. Team-based control stays.

const BLOCK_TRACE_LEN := 9.5

## Host is MatchController — roster, controlled player, and rules stay there.
var _host: Node
## Scene node still lives under MatchController as "BlockTrace".
var block_trace: BlockTrace


func bind(host: Node) -> void:
	_host = host


## Same node as prior MatchController._setup_block_trace.
func setup_block_trace() -> void:
	if _host == null:
		return
	block_trace = BlockTrace.new()
	block_trace.name = "BlockTrace"
	_host.add_child(block_trace)


## Same ribbon as prior MatchController._spawn_shot_trace.
func spawn_shot_trace(from: Vector3, aim: Vector3, lob: bool, jump_q: int) -> void:
	if block_trace == null or _host == null:
		return
	var controlled_player := _host.get("controlled_player") as Player
	if controlled_player == null:
		return
	var contested := shot_path_contested(from, aim, controlled_player.team_id)
	var len := BLOCK_TRACE_LEN * (0.85 if lob else 1.0)
	if jump_q == 1:
		len *= 1.05
	block_trace.show_shot(from, aim, len, contested)


## Same lane read as prior MatchController._shot_path_contested.
func shot_path_contested(from: Vector3, aim: Vector3, shooter_team: int) -> bool:
	var dir := aim.normalized()
	for p in _all_players():
		if p.team_id == shooter_team or p.is_goalkeeper:
			continue
		var to_p: Vector3 = p.global_position + Vector3(0, 1.2, 0) - from
		var along := to_p.dot(dir)
		if along < 0.4 or along > BLOCK_TRACE_LEN:
			continue
		var closest := from + dir * along
		if closest.distance_to(p.global_position + Vector3(0, 1.2, 0)) < 1.35:
			return true
	# GK in the lane also counts as contested.
	var gk: Player = null
	if _host != null and _host.has_method("_goalkeeper_for"):
		gk = _host.call("_goalkeeper_for", 1 - shooter_team) as Player
	if gk:
		var to_gk: Vector3 = gk.global_position + Vector3(0, 1.0, 0) - from
		var along_g := to_gk.dot(dir)
		if along_g > 0.5 and along_g < BLOCK_TRACE_LEN + 4.0:
			var closest_g := from + dir * along_g
			if closest_g.distance_to(gk.global_position + Vector3(0, 1.0, 0)) < 2.2:
				return true
	return false


## Same contest window as prior MatchController._nudge_defenders_to_block.
func nudge_defenders_to_block(shooter_team: int, from: Vector3, aim: Vector3) -> void:
	var dir := aim.normalized()
	for p in _all_players():
		if p.team_id == shooter_team or p.is_goalkeeper or p.on_bench or p.excluded:
			continue
		var to_p: Vector3 = p.global_position + Vector3(0, 1.2, 0) - from
		var along := to_p.dot(dir)
		if along < 0.5 or along > 8.0:
			continue
		var closest := from + dir * along
		if closest.distance_to(p.global_position + Vector3(0, 1.2, 0)) < 1.6:
			p.raise_block(0.55)


## Same last-touch + hit ribbon as prior MatchController._on_block_attempted.
func on_block_attempted(blocker: Player, ball_ref: Ball, success: bool) -> void:
	if blocker and _host != null:
		var rules: HandballRules = _host.get("rules") as HandballRules
		if rules:
			rules.last_touch_team_id = blocker.team_id
	if not success or block_trace == null or ball_ref == null:
		return
	var n := ball_ref.linear_velocity
	if n.length_squared() < 0.01:
		n = Vector3.UP
	block_trace.show_block_hit(ball_ref.global_position, n)


func _all_players() -> Array:
	if _host != null and _host.has_method("_all_players"):
		return _host.call("_all_players") as Array
	return []
