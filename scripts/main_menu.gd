extends Control
## Thin branded entry shell. Match feel lives entirely in match.tscn.


func _ready() -> void:
	if SceneManager.should_boot_match_directly():
		SceneManager.go_to_match()
		return
	MetaMode.load_career()
	_build_ui()


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.10, 0.14, 1.0)
	add_child(bg)

	var wash := ColorRect.new()
	wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	wash.anchor_top = 0.0
	wash.anchor_bottom = 0.55
	wash.offset_left = 0.0
	wash.offset_top = 0.0
	wash.offset_right = 0.0
	wash.offset_bottom = 0.0
	wash.color = Color(0.10, 0.28, 0.42, 0.55)
	add_child(wash)

	var center := VBoxContainer.new()
	center.set_anchors_preset(Control.PRESET_CENTER)
	center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center.grow_vertical = Control.GROW_DIRECTION_BOTH
	center.offset_left = -220.0
	center.offset_right = 220.0
	center.offset_top = -160.0
	center.offset_bottom = 160.0
	center.add_theme_constant_override("separation", 14)
	add_child(center)

	var brand := Label.new()
	brand.text = "MyHandball"
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand.add_theme_font_size_override("font_size", 56)
	brand.add_theme_color_override("font_color", Color(0.95, 0.97, 0.99))
	center.add_child(brand)

	var tag := Label.new()
	tag.text = "Desktop handball sandbox"
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", 18)
	tag.add_theme_color_override("font_color", Color(0.72, 0.82, 0.88))
	center.add_child(tag)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 18)
	center.add_child(spacer)

	center.add_child(_make_button("Play Match", _on_play_match))
	center.add_child(_make_button("Training", _on_training))
	center.add_child(_make_button("Quit", _on_quit))

	var hint := Label.new()
	hint.text = "In match: Esc help · B returns here · T training · H hotseat"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.55, 0.65, 0.72))
	center.add_child(hint)

	var season := Label.new()
	season.text = MetaMode.season_summary()
	season.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	season.add_theme_font_size_override("font_size", 12)
	season.add_theme_color_override("font_color", Color(0.48, 0.58, 0.64))
	center.add_child(season)


func _make_button(label: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(0, 44)
	btn.pressed.connect(cb)
	return btn


func _on_play_match() -> void:
	MetaMode.play_mode = MetaMode.PlayMode.FRIENDLY
	SceneManager.go_to_match(false)


func _on_training() -> void:
	SceneManager.go_to_match(true)


func _on_quit() -> void:
	get_tree().quit()
