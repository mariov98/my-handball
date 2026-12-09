extends Node
## Capture GFX-M5 kit / numbers: Home vs Away skinned shirts readable mid-court.


func _ready() -> void:
	await get_tree().process_frame
	await get_tree().create_timer(0.6).timeout
	var match_node := get_tree().current_scene as MatchController
	if match_node == null:
		push_error("Screenshot kits: no MatchController")
		get_tree().quit(1)
		return

	MetaMode.kit_variant = 0
	match_node._apply_kit_variants()

	var home: Player = match_node._first_outfield(match_node._home_players)
	var away: Player = match_node._first_outfield(match_node._away_players)
	if home == null or away == null:
		push_error("Screenshot kits: missing outfield players")
		get_tree().quit(1)
		return

	# Face each other near mid so shirt + chest/back numbers read from 3/4 cam.
	home.global_position = Vector3(-1.6, 0.0, 0.2)
	home.rotation.y = deg_to_rad(40.0)
	away.global_position = Vector3(1.6, 0.0, 1.0)
	away.rotation.y = deg_to_rad(-140.0)
	home.velocity = Vector3.ZERO
	away.velocity = Vector3.ZERO
	# Park other court players so Home/Away kits dominate the frame.
	for p in match_node._home_players:
		if p != home and not p.on_bench:
			p.global_position = Vector3(-8.0 - float(p.player_index), 0.0, -12.0)
	for p in match_node._away_players:
		if p != away and not p.on_bench:
			p.global_position = Vector3(8.0 + float(p.player_index), 0.0, 12.0)
	if home.uses_skinned_visual() and home.skinned_visual():
		home.skinned_visual().set_locomotion(0.0, false, true)
	if away.uses_skinned_visual() and away.skinned_visual():
		away.skinned_visual().set_locomotion(0.0, false, true)

	if match_node.ball and home.ball_attach:
		if match_node.ball.try_pickup(home):
			home.has_ball = true
		match_node.ball.global_position = home.ball_attach.global_position

	match_node.score_home = 8
	match_node.score_away = 6
	match_node.clock_remaining = 601.0
	match_node.current_period = 1
	match_node._refresh_hud()
	if match_node.has_method("_set_controlled"):
		match_node._set_controlled(home)
	match_node._update_camera_attack_side()
	await get_tree().create_timer(1.0).timeout
	_save("gfx-m5-kits.png")
	print("SCREENSHOT_KITS_OK")
	get_tree().quit(0)


func _save(filename: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var user_path := "user://%s" % filename
	img.save_png(user_path)
	print("SCREENSHOT_SAVED:", ProjectSettings.globalize_path(user_path))
