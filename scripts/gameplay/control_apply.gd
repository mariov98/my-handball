extends RefCounted
class_name ControlApply

## Team-control apply + exclusion HUD/AI side effects peeled from MatchController
## (Arch / CTRL / R7.2 / R9.3). ControlHandoff still picks Home auto-ride, Q cycle,
## R switch-to-best, and restart/kickoff Home control. ExclusionBookkeeping still
## parks / returns / DQ. This helper only applies the already-chosen player
## (P1 pad, highlight, Home AI refresh, controlled HUD) and the post-bookkeeping
## control / AI / HUD flashes after exclusion, red card, tick return, and end.
## Exclusion fallback stays nearest outfield, then first on-court outfielder —
## same player as prior MatchController. Team-based control stays; do not flip
## to one-player + tactical-only. Zero feel change.


## Host is MatchController — roster lookups / AiConfigure / HUD stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Apply an already-chosen Home (or smoke/debug) controlled player.
func set_controlled(player: Player) -> void:
	if _host == null:
		return
	var previous: Player = _host.get("controlled_player") as Player
	if previous:
		previous.controlled = false
		if previous.has_method("set_human_pad"):
			# Keep P2 hotseat pad; only clear the previous P1.
			if previous.human_pad == 1:
				previous.set_human_pad(0)
		if previous.has_method("set_selection_highlight"):
			previous.set_selection_highlight(false)
	_host.set("controlled_player", player)
	_host.set("controlled_team_id", player.team_id)
	player.controlled = true
	if player.has_method("set_human_pad"):
		player.set_human_pad(1)
	if player.has_method("set_selection_highlight"):
		player.set_selection_highlight(true)
	_call_host("_refresh_home_ai")
	_call_host("_refresh_controlled_hud")


## Phase D: park fouler via ExclusionBookkeeping; helper keeps control / AI / HUD side effects.
func begin_exclusion(fouler: Player) -> void:
	if _host == null:
		return
	var exclusions := _ensure_exclusions()
	exclusions.duration_seconds = _exclusion_seconds()
	if not exclusions.begin(fouler, _exclusion_seconds()):
		return
	_handoff_if_controlled(fouler)
	_call_host("_configure_ai")
	_call_host("_update_rules_hud")
	print(
		"EXCLUSION lite: %s benched for %.0fs"
		% [fouler.name, _exclusion_seconds()]
	)
	_call_host("_ensure_match_hud")
	var match_hud: Variant = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("flash_rule"):
		match_hud.flash_rule("2 min exclusion", "exclusion")


## Wave 4 / R3.6: violent head strike → red card (DQ for the match, roster hole).
func begin_red_card(fouler: Player) -> void:
	if _host == null:
		return
	var exclusions := _ensure_exclusions()
	if not exclusions.begin_red(fouler):
		return
	_handoff_if_controlled(fouler)
	_call_host("_configure_ai")
	_call_host("_update_rules_hud")
	print("RED CARD: %s disqualified (head contact)" % fouler.name)
	_call_host("_ensure_match_hud")
	var match_hud: Variant = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("flash_rule"):
		match_hud.flash_rule("RED — head contact", "red_card")


func tick_exclusions(delta: float) -> void:
	if _host == null:
		return
	var exclusions := _ensure_exclusions()
	exclusions.duration_seconds = _exclusion_seconds()
	var players: Array = []
	if _host.has_method("_all_players"):
		players = _host.call("_all_players")
	var returned: Array = exclusions.tick(delta, players)
	if returned.is_empty():
		return
	_call_host("_configure_ai")
	_call_host("_refresh_home_ai")
	_call_host("_update_rules_hud")
	for p in returned:
		if p != null:
			print("EXCLUSION ended: %s returns" % p.name)


func end_exclusion(player: Player) -> void:
	if _host == null:
		return
	var exclusions := _ensure_exclusions()
	exclusions.duration_seconds = _exclusion_seconds()
	if not exclusions.end(player):
		return
	_call_host("_configure_ai")
	_call_host("_refresh_home_ai")
	_call_host("_update_rules_hud")
	print("EXCLUSION ended: %s returns" % player.name)


## Same fallback as prior MatchController: nearest outfield, else first on-court.
func _handoff_if_controlled(fouler: Player) -> void:
	var controlled: Player = _host.get("controlled_player") as Player
	if controlled != fouler:
		return
	var fallback: Player = null
	if _host.has_method("_nearest_outfield"):
		fallback = _host.call("_nearest_outfield", fouler.team_id, fouler.global_position) as Player
	if fallback == null and _host.has_method("_first_outfield") and _host.has_method("_on_court_players"):
		var roster: Array = _host.call("_on_court_players", fouler.team_id)
		fallback = _host.call("_first_outfield", roster) as Player
	if fallback:
		_call_host("_set_controlled", [fallback])


func _ensure_exclusions() -> ExclusionBookkeeping:
	var exclusions: ExclusionBookkeeping = _host.get("exclusions") as ExclusionBookkeeping
	if exclusions == null:
		exclusions = ExclusionBookkeeping.new()
		_host.set("exclusions", exclusions)
	return exclusions


func _exclusion_seconds() -> float:
	return float(_host.get("exclusion_seconds"))


func _call_host(method: String, args: Array = []) -> void:
	if _host == null or not _host.has_method(method):
		return
	if args.is_empty():
		_host.call(method)
	else:
		_host.callv(method, args)
