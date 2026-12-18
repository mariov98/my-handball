extends RefCounted
class_name ArenaScoreboardPresentation

## Hanging dual-face arena scoreboard sync peeled from MatchController
## (Arch / GFX-M4 / R9.3). Owns live score / clock / period push onto Court
## Label3D faces. MatchHudPresentation keeps the 2D strip; Court keeps geometry
## + set_arena_scoreboard paint. MatchController thin-delegates the tick.
## Zero feel / zero copy change. Team control stays. No interrupt FSM rewrite.

## Host is MatchController — simulation score/clock/period stay there.
var _host: Node
## Cached Court when resolved (geometry stays on Court).
var _court: Court


func bind(host: Node, court: Court = null) -> void:
	_host = host
	_court = court


func set_court(court: Court) -> void:
	_court = court


## Live tick + HUD refresh path: push score / clock / period onto hanging board.
func sync() -> void:
	if _host == null:
		return
	var court := _resolve_court()
	if court == null or not court.has_method("set_arena_scoreboard"):
		return
	court.set_arena_scoreboard(
		int(_host.get("score_home")),
		int(_host.get("score_away")),
		float(_host.get("clock_remaining")),
		int(_host.get("current_period")),
		int(_host.get("periods_total"))
	)


## Explicit values (smoke / screenshots) — same Court paint, no host read.
func sync_values(home: int, away: int, seconds: float, period: int, periods: int = 2) -> void:
	var court := _resolve_court()
	if court == null or not court.has_method("set_arena_scoreboard"):
		return
	court.set_arena_scoreboard(home, away, seconds, period, periods)


## Period / match end: same digits push (ownership seam; call sites may reuse sync).
func paint_end_state() -> void:
	sync()


func _resolve_court() -> Court:
	if _court != null and is_instance_valid(_court):
		return _court
	if _host == null:
		return null
	if _host.has_method("_find_court"):
		var found: Variant = _host.call("_find_court")
		if found is Court:
			_court = found as Court
			return _court
	var node := _host.get_node_or_null("Court")
	if node is Court:
		_court = node as Court
		return _court
	for child in _host.get_children():
		if child is Court:
			_court = child as Court
			return _court
	return null
