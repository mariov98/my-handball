extends RefCounted
class_name FreezeResetApply

## Freeze / reset apply peeled from MatchController (Arch §3 / R4.1 / R9.3).
## RestartOrchestration still owns freeze windows / delay timing. MatchLifecycleOrchestration
## still sequences goal / period / restart / kickoff. HelpRemapOverlay and
## MatchMetaSideEffects still call the thin MatchController freeze delegate.
## This helper only applies roster freeze flags / velocity zero and the spawn
## reset of players + ball + possession tracking. Same loops as prior
## MatchController: freeze still cancels charge first; reset still uses
## Player.reset_to_start / Ball.reset_to_start (bench / DQ placement unchanged).
## Zero feel change. Team-based control stays.


## Host is MatchController — roster arrays / ball / rules / charge cancel stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Same apply as prior MatchController: cancel charge, stamp match_frozen, zero velocity when frozen.
func set_players_frozen(frozen: bool) -> void:
	if _host == null:
		return
	if frozen:
		_call_host("_cancel_charge")
	var home_players: Array = []
	var away_players: Array = []
	if _host.get("_home_players") != null:
		home_players = _host.get("_home_players")
	if _host.get("_away_players") != null:
		away_players = _host.get("_away_players")
	for p in home_players:
		var player: Player = p as Player
		if player == null:
			continue
		player.match_frozen = frozen
		if frozen:
			player.velocity = Vector3.ZERO
	for p in away_players:
		var player: Player = p as Player
		if player == null:
			continue
		player.match_frozen = frozen
		if frozen:
			player.velocity = Vector3.ZERO


## Same reset as prior MatchController: spawn pose, ball start, possession tracking.
func reset_players_and_ball() -> void:
	if _host == null:
		return
	var home_players: Array = []
	var away_players: Array = []
	if _host.get("_home_players") != null:
		home_players = _host.get("_home_players")
	if _host.get("_away_players") != null:
		away_players = _host.get("_away_players")
	for p in home_players:
		var player: Player = p as Player
		if player != null:
			player.reset_to_start()
	for p in away_players:
		var player: Player = p as Player
		if player != null:
			player.reset_to_start()
	var ball: Ball = _host.get("ball") as Ball
	if ball != null:
		ball.reset_to_start()
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules != null:
		rules.reset_possession_tracking()


func _call_host(method: String, args: Array = []) -> void:
	if _host == null or not _host.has_method(method):
		return
	if args.is_empty():
		_host.call(method)
	else:
		_host.callv(method, args)
