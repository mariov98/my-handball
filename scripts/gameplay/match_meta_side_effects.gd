extends RefCounted
class_name MatchMetaSideEffects

## Hotseat P2 apply, kit-pack retint, and training drill peeled from MatchController
## (Arch / R7.1 / §10.1 / R9.3). HelpRemapOverlay still owns Esc H / K / T hotkeys
## and calls thin MatchController delegates. MetaMode still owns flags. Home P1
## team control stays; Away gets P2 only while hotseat is on. Zero feel change —
## same Away pick, P2 pad, kit tint, and CB-vs-GK drill spots as prior MatchController.


## Host is MatchController — roster / camera / HUD / possession stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


func apply_kit_variants() -> void:
	if _host == null:
		return
	var home_c := MetaMode.kit_tint_for_team(0)
	var away_c := MetaMode.kit_tint_for_team(1)
	_retint_roster(_host.get("_home_players"), home_c)
	_retint_roster(_host.get("_away_players"), away_c)


func ensure_away_hotseat() -> void:
	if _host == null:
		return
	# Local 2P: Away carrier / CB becomes human-controlled (no online).
	# Clear previous P2 indicator if switching pick.
	var away_ctrl: Player = _host.get("away_controlled_player") as Player
	if away_ctrl and away_ctrl.has_method("set_human_pad"):
		if away_ctrl.human_pad == 2:
			away_ctrl.set_human_pad(0)
	var away_players: Array = _host.get("_away_players")
	var pick: Player = null
	if _host.has_method("_first_outfield"):
		pick = _host.call("_first_outfield", away_players) as Player
	if pick == null and away_players != null and not away_players.is_empty():
		pick = away_players[0] as Player
	_host.set("away_controlled_player", pick)
	if pick:
		pick.ai_enabled = false
		pick.controlled = false  # Home still owns primary controlled flag
		if pick.has_method("set_human_pad"):
			pick.set_human_pad(2)


func clear_away_hotseat() -> void:
	if _host == null:
		return
	var away_ctrl: Player = _host.get("away_controlled_player") as Player
	var home_ctrl: Player = _host.get("controlled_player") as Player
	if away_ctrl and away_ctrl.has_method("set_human_pad"):
		if away_ctrl.human_pad == 2:
			away_ctrl.set_human_pad(0)
	if away_ctrl and away_ctrl != home_ctrl:
		away_ctrl.ai_enabled = (
			(not away_ctrl.excluded)
			and (not away_ctrl.on_bench)
		)
	_host.set("away_controlled_player", null)


## §10.1 Training: park most players, CB vs opposing GK shoot drill.
func start_training_drill() -> void:
	if _host == null:
		return
	MetaMode.play_mode = MetaMode.PlayMode.TRAINING
	MetaMode.training_shots = 0
	MetaMode.training_goals = 0
	MetaMode.save_career()
	_host.set("match_state", MatchController.MatchState.PRE_KICKOFF)
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules:
		rules.begin_lockout()
	_call_host("_set_players_frozen", [true])
	_call_host("_clear_possession")
	var home_players: Array = _host.get("_home_players")
	var away_players: Array = _host.get("_away_players")
	var shooter: Player = null
	if home_players != null and home_players.size() > 3:
		shooter = home_players[3] as Player
	elif _host.has_method("_first_outfield"):
		shooter = _host.call("_first_outfield", home_players) as Player
	var gk: Player = null
	if away_players != null:
		for p in away_players:
			var away_p: Player = p as Player
			if away_p != null and away_p.is_goalkeeper and not away_p.on_bench:
				gk = away_p
				break
	var all_players: Array = []
	if _host.has_method("_all_players"):
		all_players = _host.call("_all_players")
	for p in all_players:
		var player: Player = p as Player
		if player == null:
			continue
		if player == shooter or player == gk:
			player.match_frozen = false
			player.ai_enabled = player == gk
			continue
		player.match_frozen = true
		player.ai_enabled = false
		if not player.on_bench and not player.excluded:
			player.global_position = Court.bench_marker(player.team_id, 3 + (player.player_index % 3))
	if shooter:
		shooter.global_position = Vector3(0.0, 0.0, 8.0)
		shooter.rotation.y = 0.0
		shooter.velocity = Vector3.ZERO
		_call_host("_give_ball_to", [shooter])
		_call_host("_set_controlled", [shooter])
		if rules:
			rules.on_pickup(shooter)
	if gk:
		gk.global_position = Vector3(0.0, 0.0, 17.5)
		gk.rotation.y = PI
		gk.velocity = Vector3.ZERO
	_call_host("_ensure_match_camera")
	var match_camera: Variant = _host.get("match_camera")
	if match_camera != null and match_camera.has_method("set_attack_for_team"):
		match_camera.set_attack_for_team(0)
	_call_host("_refresh_hud")
	_call_host("_update_meta_hud")
	_call_host("_ensure_match_hud")
	var match_hud: Variant = _host.get("match_hud")
	if match_hud != null and match_hud.has_method("flash_rule"):
		match_hud.flash_rule("TRAINING — shoot on GK · Esc menu", "shape")
	if rules:
		rules.end_lockout()
	_call_host("_set_players_frozen", [false])
	_host.set("match_state", MatchController.MatchState.LIVE)
	print("Training drill started")


func _retint_roster(roster: Variant, team_c: Color) -> void:
	if roster == null:
		return
	for p in roster:
		var player: Player = p as Player
		if player == null:
			continue
		player.body_color = team_c.darkened(0.15) if player.is_goalkeeper else team_c
		if player.has_method("refresh_kit_appearance"):
			player.refresh_kit_appearance()
		elif player._body_mat:
			player._body_mat.albedo_color = player.body_color


func _call_host(method: String, args: Array = []) -> void:
	if _host == null or not _host.has_method(method):
		return
	if args.is_empty():
		_host.call(method)
	else:
		_host.callv(method, args)
