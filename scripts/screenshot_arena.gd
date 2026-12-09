extends Node
## Capture GFX-M4 arena presentation: stands, ads, scoreboard, lit mid-court.


func _ready() -> void:
	await get_tree().process_frame
	await get_tree().create_timer(0.8).timeout
	var match_node := get_tree().current_scene as MatchController
	if match_node == null:
		push_error("Screenshot arena: no MatchController")
		get_tree().quit(1)
		return

	var ball: Ball = match_node.ball
	var home: Player = match_node.controlled_player
	if home == null:
		home = match_node._first_outfield(match_node._home_players)
		if home:
			match_node._set_controlled(home)

	# Mid-court possession so hall + stands + hanging scoreboard fill the frame.
	if home and ball:
		if ball.try_pickup(home):
			home.has_ball = true
		home.global_position = Vector3(-2.5, 0.0, 1.5)
		ball.global_position = home.ball_attach.global_position if home.ball_attach else Vector3(-2.5, 0.9, 1.5)
	match_node.score_home = 12
	match_node.score_away = 10
	match_node.clock_remaining = 482.0
	match_node.current_period = 2
	match_node._refresh_hud()
	match_node._update_camera_attack_side()
	await get_tree().create_timer(1.0).timeout
	_save("gfx-m4-arena.png")
	print("SCREENSHOT_ARENA_OK")
	get_tree().quit(0)


func _save(filename: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var user_path := "user://%s" % filename
	img.save_png(user_path)
	print("SCREENSHOT_SAVED:", ProjectSettings.globalize_path(user_path))
