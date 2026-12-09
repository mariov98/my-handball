extends CanvasLayer
class_name MatchHUD

const COLOR_STEPS_IDLE := Color(0.85, 0.9, 0.95, 0.85)
const COLOR_STEPS_ACTIVE := Color(1.0, 0.98, 0.88, 1.0)
const COLOR_STEPS_WARN := Color(1.0, 0.78, 0.25, 1.0)
const COLOR_STEPS_TRAVEL := Color(1.0, 0.35, 0.28, 1.0)
const COLOR_HOLD_IDLE := Color(0.75, 0.88, 0.95, 0.8)
const COLOR_HOLD_WARN := Color(1.0, 0.72, 0.28, 1.0)
const COLOR_HOLD_DRIBBLE := Color(0.55, 0.95, 0.7, 1.0)
const COLOR_HOLD_AUTO := Color(0.45, 0.9, 1.0, 1.0)
const COLOR_BANNER_RED := Color(1.0, 0.28, 0.28, 1.0)
const COLOR_BANNER_DEFAULT := Color(0.95, 0.98, 1.0, 1.0)
const COLOR_BANNER_WARN := Color(1.0, 0.86, 0.35, 1.0)
const COLOR_BANNER_TRAVEL := Color(1.0, 0.42, 0.32, 1.0)
const COLOR_PASSIVE := Color(1.0, 0.72, 0.45, 1.0)
const COLOR_GOAL_HOME := Color(0.45, 0.85, 1.0, 1.0)
const COLOR_GOAL_AWAY := Color(1.0, 0.72, 0.35, 1.0)
const COLOR_EXCLUSION := Color(1.0, 0.78, 0.35, 1.0)
const COLOR_EXCLUSION_LOW := Color(1.0, 0.55, 0.3, 1.0)
const COLOR_EXCLUSION_RED := Color(1.0, 0.38, 0.32, 1.0)
const COLOR_WALL_CUE := Color(0.72, 0.9, 1.0, 0.92)
## Default 2′ exclusion length for pip fill (match-clock seconds).
const EXCLUSION_PIP_MAX_S := 120.0

@onready var score_label: Label = $Root/ScoreLabel
@onready var clock_label: Label = $Root/ClockLabel
@onready var period_label: Label = $Root/PeriodLabel
@onready var steps_label: Label = $Root/StepsLabel
@onready var hold_label: Label = $Root/HoldLabel
@onready var rules_label: Label = $Root/RulesLabel
@onready var goal_label: Label = $Root/GoalLabel
@onready var banner_label: Label = $Root/BannerLabel
@onready var info_label: Label = $Root/InfoLabel
@onready var aim_label: Label = $Root/AimLabel
@onready var help_label: Label = $Root/HelpLabel
@onready var shot_label: Label = $Root/ShotLabel
@onready var power_bar: ProgressBar = $Root/PowerBar
var shapes_label: Label
var stamina_label: Label
var sub_label: Label
var exclusion_label: Label
var wall_cue_label: Label
var meta_label: Label
var stats_label: Label
var _goal_crosshair: Control
var _help_overlay: ColorRect
var _help_text: Label
## GFX-M4: broadcast-style score strip behind score / clock / period.
var _scoreboard_strip: ColorRect
var _scoreboard_accent: ColorRect

var _steps_pulse: Tween
var _goal_tween: Tween
var _flash_rect: ColorRect


func _ready() -> void:
	goal_label.visible = false
	banner_label.visible = false
	steps_label.visible = false
	if hold_label:
		hold_label.visible = false
	rules_label.text = ""
	if shot_label:
		shot_label.visible = false
	if power_bar:
		power_bar.visible = false
		power_bar.value = 0.0
	help_label.text = "PASS: RMB/G/RB · Esc/F1 help · WASD · Shift sprint · Space jump · V dribble · LMB/E/RT shoot · ,/. sub · Q cycle"
	_ensure_flash_overlay()
	_ensure_scoreboard_strip()
	_ensure_hold_label()
	_ensure_shapes_label()
	_ensure_stamina_label()
	_ensure_sub_label()
	_ensure_exclusion_label()
	_ensure_wall_cue_label()
	_ensure_meta_label()
	_ensure_stats_label()
	_ensure_goal_crosshair()
	_ensure_help_overlay()


func set_score(home: int, away: int) -> void:
	_ensure_scoreboard_strip()
	score_label.text = "HOME  %d   —   %d  AWAY" % [home, away]


## GFX-M4: match presentation strip exists (scoreboard chrome, not career/online).
func has_presentation_strip() -> bool:
	_ensure_scoreboard_strip()
	return (
		_scoreboard_strip != null
		and is_instance_valid(_scoreboard_strip)
		and _scoreboard_strip.visible
		and score_label != null
		and clock_label != null
		and period_label != null
	)


func set_clock(seconds: float) -> void:
	var total := int(ceil(maxf(0.0, seconds)))
	var mins := total / 60
	var secs := total % 60
	clock_label.text = "%d:%02d" % [mins, secs]


func set_period(current: int, total: int) -> void:
	period_label.text = "P%d / %d" % [current, total]


func set_controlled(text: String) -> void:
	info_label.text = "Controlling: %s" % text


func set_aim_mode(text: String) -> void:
	aim_label.text = text


## Phase E: Home attack/defense shape presets (Wide/Crash · Flat/OneUp).
func set_shapes_status(attack_label: String, defense_label: String) -> void:
	_ensure_shapes_label()
	if shapes_label == null:
		return
	shapes_label.visible = true
	shapes_label.text = "Shape Atk %s · Def %s" % [attack_label, defense_label]


## Phase G: controlled player stamina 0–1.
func set_stamina(amount_01: float, sprinting: bool = false) -> void:
	_ensure_stamina_label()
	if stamina_label == null:
		return
	stamina_label.visible = true
	var pct := int(round(clampf(amount_01, 0.0, 1.0) * 100.0))
	var pips_total := 8
	var filled := int(round(clampf(amount_01, 0.0, 1.0) * float(pips_total)))
	filled = clampi(filled, 0, pips_total)
	var pip := ""
	for i in range(pips_total):
		pip += "●" if i < filled else "○"
	var tag := "SPRINT" if sprinting else "Stamina"
	stamina_label.text = "%s %d  %s" % [tag, pct, pip]
	if amount_01 <= 0.28:
		stamina_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35, 1.0))
	elif sprinting:
		stamina_label.add_theme_color_override("font_color", Color(0.55, 0.95, 0.7, 1.0))
	else:
		stamina_label.add_theme_color_override("font_color", Color(0.85, 0.95, 0.9, 0.9))


## Phase G: dead-ball sub hint (includes stamina % / GK candidate).
func set_sub_status(can_sub: bool, bench_label: String, bench_count: int) -> void:
	_ensure_sub_label()
	if sub_label == null:
		return
	if bench_count <= 0:
		sub_label.visible = false
		return
	sub_label.visible = true
	if can_sub:
		sub_label.text = "SUB ready · , cycle · . confirm%s" % (
			(" · %s" % bench_label) if not bench_label.is_empty() else ""
		)
		sub_label.add_theme_color_override("font_color", Color(0.7, 1.0, 0.75, 1.0))
	else:
		sub_label.text = "SUB on whistle · , cycle%s" % (
			(" · %s" % bench_label) if not bench_label.is_empty() else ""
		)
		sub_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.9, 0.75))


## §10 lite career / mode strip.
func set_meta_status(mode: String, detail: String, hotseat: bool, kit: int) -> void:
	_ensure_meta_label()
	if meta_label == null:
		return
	meta_label.visible = true
	meta_label.text = "%s · %s · kit %d%s" % [
		mode,
		detail,
		kit,
		" · HOTSEAT" if hotseat else "",
	]


## R7.1 help / remap overlay.
func set_help_overlay(visible_now: bool, text: String) -> void:
	_ensure_help_overlay()
	if _help_overlay == null:
		return
	_help_overlay.visible = visible_now
	if _help_text:
		_help_text.visible = visible_now
		_help_text.text = text


func is_help_overlay_visible() -> bool:
	return _help_overlay != null and is_instance_valid(_help_overlay) and _help_overlay.visible


## Goal-mouth aim reticle while shooting (screen-space over projected aim).
func set_goal_crosshair(screen_pos: Vector2, visible_now: bool) -> void:
	_ensure_goal_crosshair()
	if _goal_crosshair == null:
		return
	if not visible_now:
		_goal_crosshair.visible = false
		return
	_goal_crosshair.visible = true
	_goal_crosshair.position = screen_pos - _goal_crosshair.size * 0.5


func is_goal_crosshair_visible() -> bool:
	return _goal_crosshair != null and is_instance_valid(_goal_crosshair) and _goal_crosshair.visible


## Phase 3 power / lob / jump-shot readout. Hidden when idle to avoid clutter.
func set_shot_status(charge: float, lob: bool, jump_text: String, visible_now: bool) -> void:
	if power_bar == null or shot_label == null:
		return
	if not visible_now:
		power_bar.visible = false
		# Keep PASS hint visible when set_pass_hint owns the label.
		if not shot_label.text.begins_with("PASS"):
			shot_label.visible = false
		return
	var charging := charge > 0.02
	power_bar.visible = charging
	if charging:
		power_bar.value = clampf(charge, 0.0, 1.0) * 100.0
		if charge >= 0.98:
			power_bar.modulate = Color(1.0, 0.55, 0.35, 1.0)
		elif lob:
			power_bar.modulate = Color(0.55, 0.85, 1.0, 1.0)
		else:
			power_bar.modulate = Color(1.0, 0.92, 0.45, 1.0)
	var bits: PackedStringArray = []
	if charging:
		bits.append("SHOOT")
		bits.append("LOB" if lob else "FLAT")
		bits.append("%d%%" % int(round(clampf(charge, 0.0, 1.0) * 100.0)))
	if not jump_text.is_empty():
		bits.append(jump_text)
	shot_label.visible = not bits.is_empty()
	shot_label.text = " · ".join(bits)
	if jump_text.contains("sweet"):
		shot_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.65, 1.0))
	elif lob:
		shot_label.add_theme_color_override("font_color", Color(0.65, 0.88, 1.0, 1.0))
	else:
		shot_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7, 1.0))


## Clear PASS vs hold-to-shoot: show when possessed and not charging.
## `pass_type` highlights flat / bounce / lob modifiers (PassCraft.PassType).
func set_pass_hint(visible_now: bool, pass_type: int = 0) -> void:
	if shot_label == null:
		return
	if not visible_now:
		if shot_label.text.begins_with("PASS"):
			shot_label.visible = false
			shot_label.text = ""
		return
	# Don't clobber an active charge / jump readout.
	if power_bar and power_bar.visible:
		return
	if shot_label.visible and not shot_label.text.begins_with("PASS") and not shot_label.text.is_empty():
		if shot_label.text.contains("SHOOT") or shot_label.text.contains("JUMP"):
			return
	shot_label.visible = true
	var type_name := PassCraft.pass_type_name(pass_type)
	var bind := InputSettings.pass_binding_summary()
	shot_label.text = "PASS · %s · %s" % [type_name, bind]
	match pass_type:
		PassCraft.PassType.BOUNCE:
			shot_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.55, 1.0))
		PassCraft.PassType.LOB:
			shot_label.add_theme_color_override("font_color", Color(0.65, 0.88, 1.0, 1.0))
		_:
			shot_label.add_theme_color_override("font_color", Color(0.7, 0.95, 1.0, 1.0))


## Glanceable steps readout. `pulse` bumps scale when a new plant lands.
## Optional `pivot_label` ("L"/"R") teaches which foot is planted while holding.
func set_steps_status(
	steps: int,
	max_steps: int,
	warned: bool,
	visible_now: bool,
	pulse: bool = false,
	pivot_label: String = ""
) -> void:
	if not visible_now:
		steps_label.visible = false
		return
	var shown := mini(steps, max_steps)
	steps_label.visible = true
	if pivot_label == "L" or pivot_label == "R":
		steps_label.text = "Steps %d/%d · Pivot %s" % [shown, max_steps, pivot_label]
	else:
		steps_label.text = "Steps %d/%d" % [shown, max_steps]
	if warned or steps >= max_steps:
		steps_label.add_theme_color_override("font_color", COLOR_STEPS_WARN)
	elif steps > 0:
		steps_label.add_theme_color_override("font_color", COLOR_STEPS_ACTIVE)
	else:
		steps_label.add_theme_color_override("font_color", COLOR_STEPS_IDLE)
	if pulse:
		_pulse_steps()


## Small 3 s hold pip beside Steps. Shows remaining time, or DRIBBLE/AUTO while bouncing.
func set_hold_status(
	remaining: float,
	max_s: float,
	visible_now: bool,
	dribbling: bool = false,
	warned: bool = false,
	auto_assist: bool = false
) -> void:
	_ensure_hold_label()
	if hold_label == null:
		return
	if not visible_now:
		hold_label.visible = false
		return
	hold_label.visible = true
	if dribbling:
		if auto_assist:
			hold_label.text = "Hold · AUTO"
			hold_label.add_theme_color_override("font_color", COLOR_HOLD_AUTO)
		else:
			hold_label.text = "Hold · DRIBBLE"
			hold_label.add_theme_color_override("font_color", COLOR_HOLD_DRIBBLE)
		return
	var rem := clampf(remaining, 0.0, max_s)
	# Compact pip: filled blocks drain as the 3 s clock burns.
	var pips_total := 6
	var filled := int(ceil((rem / maxf(max_s, 0.001)) * float(pips_total)))
	filled = clampi(filled, 0, pips_total)
	var pip := ""
	for i in range(pips_total):
		pip += "●" if i < filled else "○"
	hold_label.text = "Hold %.1f  %s" % [rem, pip]
	if warned or rem <= 0.6:
		hold_label.add_theme_color_override("font_color", COLOR_HOLD_WARN)
	else:
		hold_label.add_theme_color_override("font_color", COLOR_HOLD_IDLE)


## Secondary rules line (passive / 7 m ready) — exclusion clocks use set_exclusion_status.
## Phase C: "Passive (lite)" + receive count after warn so the hybrid model is readable.
func set_rules_status(text: String) -> void:
	rules_label.text = text
	rules_label.visible = not text.is_empty()
	if text.contains("Passive (lite)") or text.contains("PASSIVE"):
		rules_label.add_theme_color_override("font_color", COLOR_PASSIVE)
	else:
		rules_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55, 1.0))


## Persistent 2′ / RED exclusion clock pip(s). `rows` is Array of Dictionaries:
## { "label": String, "team_id": int, "remaining": float, "red": bool, "max_s": float }
## Cleared (hidden) when empty — both teams can appear at once.
func set_exclusion_status(rows: Array) -> void:
	_ensure_exclusion_label()
	if exclusion_label == null:
		return
	if rows.is_empty():
		exclusion_label.visible = false
		exclusion_label.text = ""
		return
	var lines: PackedStringArray = []
	var any_red := false
	var any_low := false
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = row
		var who := str(d.get("label", d.get("name", "?")))
		var team_id := int(d.get("team_id", 0))
		var team := "H" if team_id == 0 else "A"
		if bool(d.get("red", false)):
			any_red = true
			lines.append("RED %s %s" % [team, who])
			continue
		var rem := maxf(0.0, float(d.get("remaining", 0.0)))
		var max_s := maxf(1.0, float(d.get("max_s", EXCLUSION_PIP_MAX_S)))
		if rem <= 30.0:
			any_low = true
		var total := int(ceil(rem))
		var clock := "%d:%02d" % [total / 60, total % 60]
		var pips_total := 10
		var filled := int(ceil((rem / max_s) * float(pips_total)))
		filled = clampi(filled, 0, pips_total)
		var pip := ""
		for i in range(pips_total):
			pip += "●" if i < filled else "○"
		lines.append("2′ %s %s  %s  %s" % [team, who, clock, pip])
	if lines.is_empty():
		exclusion_label.visible = false
		exclusion_label.text = ""
		return
	exclusion_label.visible = true
	exclusion_label.text = "\n".join(lines)
	if any_red:
		exclusion_label.add_theme_color_override("font_color", COLOR_EXCLUSION_RED)
	elif any_low:
		exclusion_label.add_theme_color_override("font_color", COLOR_EXCLUSION_LOW)
	else:
		exclusion_label.add_theme_color_override("font_color", COLOR_EXCLUSION)


func is_exclusion_pip_visible() -> bool:
	return (
		exclusion_label != null
		and is_instance_valid(exclusion_label)
		and exclusion_label.visible
		and not exclusion_label.text.is_empty()
	)


func get_exclusion_pip_text() -> String:
	if exclusion_label == null or not is_instance_valid(exclusion_label):
		return ""
	return exclusion_label.text


## Light R3.1 pip while the ~3 m wall / hold-back is active (free throw / throw-in / goal throw).
func set_wall_cue(active: bool, text: String = "3 m wall") -> void:
	_ensure_wall_cue_label()
	if wall_cue_label == null:
		return
	if not active:
		wall_cue_label.visible = false
		wall_cue_label.text = ""
		return
	wall_cue_label.visible = true
	wall_cue_label.text = text if not text.is_empty() else "3 m wall"
	wall_cue_label.add_theme_color_override("font_color", COLOR_WALL_CUE)


func is_wall_cue_visible() -> bool:
	return (
		wall_cue_label != null
		and is_instance_valid(wall_cue_label)
		and wall_cue_label.visible
		and not wall_cue_label.text.is_empty()
	)


func get_wall_cue_text() -> String:
	if wall_cue_label == null or not is_instance_valid(wall_cue_label):
		return ""
	return wall_cue_label.text


## Punchy goal banner + full-screen flash. `scoring_team_id` tints Home/Away.
func flash_goal(scoring_team_id: int = 0) -> void:
	_ensure_flash_overlay()
	# Clear other center banners so GOAL owns the frame.
	banner_label.visible = false
	banner_label.modulate.a = 0.0
	var tint := COLOR_GOAL_HOME if scoring_team_id == 0 else COLOR_GOAL_AWAY
	var team := "HOME" if scoring_team_id == 0 else "AWAY"
	goal_label.text = "GOAL!  %s" % team
	goal_label.visible = true
	goal_label.modulate = Color(1, 1, 1, 1)
	goal_label.add_theme_color_override("font_color", tint)
	goal_label.scale = Vector2(0.55, 0.55)
	goal_label.pivot_offset = goal_label.size * 0.5
	if _goal_tween and _goal_tween.is_valid():
		_goal_tween.kill()
	# Tweens intentionally follow Engine.time_scale so the punch lands in slow-mo.
	_goal_tween = create_tween()
	_goal_tween.tween_property(goal_label, "scale", Vector2(1.18, 1.18), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_goal_tween.tween_property(goal_label, "scale", Vector2(1.0, 1.0), 0.12)
	_goal_tween.tween_interval(0.85)
	_goal_tween.tween_property(goal_label, "modulate:a", 0.0, 0.45)
	_goal_tween.tween_callback(func() -> void: goal_label.visible = false)

	# White → team-tint screen flash.
	_flash_rect.visible = true
	_flash_rect.color = Color(1, 1, 1, 0.55)
	var flash_tw := create_tween()
	flash_tw.tween_property(_flash_rect, "color", Color(tint.r, tint.g, tint.b, 0.28), 0.12)
	flash_tw.tween_property(_flash_rect, "color:a", 0.0, 0.55)
	flash_tw.tween_callback(func() -> void: _flash_rect.visible = false)

	# Score label punch so the new total is noticeable.
	score_label.scale = Vector2(1.0, 1.0)
	score_label.pivot_offset = Vector2(score_label.size.x * 0.5, score_label.size.y * 0.5)
	var score_tw := create_tween()
	score_tw.tween_property(score_label, "scale", Vector2(1.2, 1.2), 0.1)
	score_tw.tween_property(score_label, "scale", Vector2.ONE, 0.2)


func flash_kickoff(reason: String, team_id: int) -> void:
	var team := "Home" if team_id == 0 else "Away"
	_flash_center(banner_label, "%s — %s ball" % [reason, team], 0.7, 0.4, COLOR_BANNER_DEFAULT)


func flash_restart(code: String, team_id: int) -> void:
	var team := "Home" if team_id == 0 else "Away"
	var title := "Restart"
	var color := COLOR_BANNER_DEFAULT
	match code:
		"throw_in":
			title = "Throw-in"
		"goal_throw":
			title = "Goal throw"
		"traveling":
			title = "TRAVELING"
			color = COLOR_BANNER_TRAVEL
			_flash_center(banner_label, "%s — 9m free throw %s" % [title, team], 1.05, 0.4, color)
			steps_label.add_theme_color_override("font_color", COLOR_STEPS_TRAVEL)
			return
		"hold":
			title = "3 SECONDS"
			color = COLOR_BANNER_TRAVEL
			_flash_center(banner_label, "%s — 9m free throw %s" % [title, team], 1.05, 0.4, color)
			return
		"double_dribble":
			title = "DOUBLE DRIBBLE"
			color = COLOR_BANNER_TRAVEL
			_flash_center(banner_label, "%s — 9m free throw %s" % [title, team], 1.05, 0.4, color)
			return
		"passive":
			title = "Passive (lite) — 9m free throw"
			color = COLOR_BANNER_WARN
		"goal_area":
			title = "Free throw (9m wall)"
		"foul":
			title = "FOUL — 9m free throw"
			color = COLOR_BANNER_TRAVEL
		"seven_m":
			title = "7 m PENALTY"
			color = COLOR_BANNER_TRAVEL
			_flash_center(banner_label, "%s — %s" % [title, team], 1.1, 0.45, color)
			return
		_:
			title = code.capitalize()
	_flash_center(banner_label, "%s — %s" % [title, team], 0.75, 0.35, color)


## CTRL-008 lite: Accepted/Rejected/Delayed/Interrupted taxonomy for action pipeline.
func flash_action_feedback(result: ActionResult) -> void:
	if result == null or result.request == null:
		return
	var kind := ActionRequest.kind_name(result.request.intent_kind)
	var status := ActionResult.status_name(result.status)
	var detail := result.reason
	if detail.is_empty():
		detail = result.reason_code
	# Defensive noop (shoot/pass/dribble without ball) — short readable cue.
	if result.reason_code == "defensive_noop":
		_flash_center(
			banner_label,
			"%s — no ball" % kind.capitalize(),
			0.45,
			0.2,
			COLOR_BANNER_WARN
		)
		return
	var msg := "%s %s" % [kind.capitalize(), status]
	if not detail.is_empty() and detail != "ok":
		msg = "%s — %s" % [msg, detail]
	var color := COLOR_BANNER_WARN
	var hold := 0.55
	match result.status:
		ActionResult.Status.REJECTED:
			color = COLOR_BANNER_WARN
			hold = 0.55
		ActionResult.Status.DELAYED:
			color = COLOR_BANNER_DEFAULT
			hold = 0.4
		ActionResult.Status.INTERRUPTED:
			color = COLOR_BANNER_TRAVEL
			hold = 0.55
		_:
			color = COLOR_BANNER_DEFAULT
			hold = 0.35
	_flash_center(banner_label, msg, hold, 0.22, color)


func flash_rule(message: String, code: String = "") -> void:
	var color := COLOR_BANNER_DEFAULT
	var hold := 0.85
	match code:
		"steps":
			color = COLOR_BANNER_WARN
			hold = 0.7
		"traveling":
			color = COLOR_BANNER_TRAVEL
			hold = 1.0
			message = "TRAVELING — steps"
		"hold":
			color = COLOR_BANNER_WARN if message.contains("pass") else COLOR_BANNER_TRAVEL
			hold = 0.85 if message.contains("pass") else 1.0
		"double_dribble":
			color = COLOR_BANNER_TRAVEL
			hold = 1.0
			message = "DOUBLE DRIBBLE"
		"passive":
			color = COLOR_BANNER_WARN
			hold = 0.9
		"exclusion":
			color = COLOR_BANNER_WARN
			hold = 1.0
		"red_card":
			color = COLOR_BANNER_RED
			hold = 1.2
			if message.is_empty():
				message = "RED — head contact"
		_:
			if message.to_lower().begins_with("traveling"):
				color = COLOR_BANNER_TRAVEL
				hold = 1.0
			elif message.to_lower().begins_with("red"):
				color = COLOR_BANNER_RED
				hold = 1.2
			elif message.to_lower().begins_with("2 min"):
				color = COLOR_BANNER_WARN
				hold = 1.0
	_flash_center(banner_label, message, hold, 0.35, color)


func flash_period_end(period: int, stats_line: String = "") -> void:
	var msg := "End of period %d" % period
	if not stats_line.is_empty():
		msg = "%s\n%s" % [msg, stats_line]
	_flash_center(banner_label, msg, 1.6 if stats_line.is_empty() else 2.2, 0.5, COLOR_BANNER_DEFAULT)
	if not stats_line.is_empty():
		set_match_stats(stats_line, true)


func flash_match_over(home: int, away: int, stats_line: String = "") -> void:
	var msg := "FULL TIME  %d — %d" % [home, away]
	if not stats_line.is_empty():
		msg = "%s\n%s" % [msg, stats_line]
	_flash_center(banner_label, msg, 2.5 if stats_line.is_empty() else 3.2, 0.8, COLOR_BANNER_DEFAULT)
	if not stats_line.is_empty():
		set_match_stats(stats_line, true)


## SIM-007 live / end-of-period stats strip derived from the event log.
func set_match_stats(text: String, force_visible: bool = false) -> void:
	_ensure_stats_label()
	if stats_label == null:
		return
	if text.is_empty():
		stats_label.visible = false
		stats_label.text = ""
		return
	stats_label.visible = true
	stats_label.text = text
	if force_visible:
		stats_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.75, 1.0))
	else:
		stats_label.add_theme_color_override("font_color", Color(0.82, 0.9, 0.95, 0.88))


func _pulse_steps() -> void:
	if _steps_pulse and _steps_pulse.is_valid():
		_steps_pulse.kill()
	steps_label.scale = Vector2.ONE
	_steps_pulse = create_tween()
	_steps_pulse.tween_property(steps_label, "scale", Vector2(1.12, 1.12), 0.07)
	_steps_pulse.tween_property(steps_label, "scale", Vector2.ONE, 0.12)


func _ensure_flash_overlay() -> void:
	if _flash_rect and is_instance_valid(_flash_rect):
		return
	var existing := get_node_or_null("Root/FlashOverlay") as ColorRect
	if existing:
		_flash_rect = existing
		_flash_rect.visible = false
		return
	_flash_rect = ColorRect.new()
	_flash_rect.name = "FlashOverlay"
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(1, 1, 1, 0)
	_flash_rect.visible = false
	$Root.add_child(_flash_rect)
	# Keep flash under banners so GOAL text stays readable.
	$Root.move_child(_flash_rect, 0)


## GFX-M4: compact broadcast scoreboard chrome behind score / clock / period.
func _ensure_scoreboard_strip() -> void:
	if _scoreboard_strip and is_instance_valid(_scoreboard_strip):
		return
	var existing := get_node_or_null("Root/ScoreboardStrip") as ColorRect
	if existing:
		_scoreboard_strip = existing
	else:
		_scoreboard_strip = ColorRect.new()
		_scoreboard_strip.name = "ScoreboardStrip"
		_scoreboard_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scoreboard_strip.color = Color(0.05, 0.07, 0.1, 0.78)
		$Root.add_child(_scoreboard_strip)
	_scoreboard_strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_scoreboard_strip.offset_left = 360.0
	_scoreboard_strip.offset_right = -360.0
	_scoreboard_strip.offset_top = 8.0
	_scoreboard_strip.offset_bottom = 86.0
	_scoreboard_strip.visible = true
	# Accent bar under the strip (reads like LED board edge).
	var accent_existing := get_node_or_null("Root/ScoreboardAccent") as ColorRect
	if accent_existing:
		_scoreboard_accent = accent_existing
	else:
		_scoreboard_accent = ColorRect.new()
		_scoreboard_accent.name = "ScoreboardAccent"
		_scoreboard_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scoreboard_accent.color = Color(0.35, 0.72, 1.0, 0.85)
		$Root.add_child(_scoreboard_accent)
	_scoreboard_accent.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_scoreboard_accent.offset_left = 360.0
	_scoreboard_accent.offset_right = -360.0
	_scoreboard_accent.offset_top = 86.0
	_scoreboard_accent.offset_bottom = 90.0
	_scoreboard_accent.visible = true
	# Keep strip behind score / clock / period labels.
	var root := $Root as Control
	root.move_child(_scoreboard_strip, 0)
	root.move_child(_scoreboard_accent, 1)
	if score_label:
		score_label.add_theme_font_size_override("font_size", 26)
		score_label.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0, 1.0))
	if clock_label:
		clock_label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.62, 1.0))
	if period_label:
		period_label.add_theme_color_override("font_color", Color(0.88, 0.94, 1.0, 1.0))


func _ensure_hold_label() -> void:
	if hold_label and is_instance_valid(hold_label):
		return
	hold_label = get_node_or_null("Root/HoldLabel") as Label
	if hold_label:
		return
	hold_label = Label.new()
	hold_label.name = "HoldLabel"
	hold_label.visible = false
	hold_label.position = Vector2(200, 18)
	hold_label.size = Vector2(220, 36)
	hold_label.add_theme_font_size_override("font_size", 20)
	hold_label.add_theme_color_override("font_color", COLOR_HOLD_IDLE)
	hold_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	hold_label.add_theme_constant_override("shadow_offset_x", 1)
	hold_label.add_theme_constant_override("shadow_offset_y", 1)
	$Root.add_child(hold_label)


func _ensure_shapes_label() -> void:
	if shapes_label and is_instance_valid(shapes_label):
		return
	shapes_label = get_node_or_null("Root/ShapesLabel") as Label
	if shapes_label:
		return
	shapes_label = Label.new()
	shapes_label.name = "ShapesLabel"
	shapes_label.visible = true
	# Sit under the aim / info cluster on the right without fighting Steps/Hold.
	shapes_label.position = Vector2(980, 52)
	shapes_label.size = Vector2(280, 28)
	shapes_label.add_theme_font_size_override("font_size", 16)
	shapes_label.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0, 0.9))
	shapes_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	shapes_label.add_theme_constant_override("shadow_offset_x", 1)
	shapes_label.add_theme_constant_override("shadow_offset_y", 1)
	shapes_label.text = "Shape Atk Wide · Def 6-0"
	$Root.add_child(shapes_label)


func _ensure_stamina_label() -> void:
	if stamina_label and is_instance_valid(stamina_label):
		return
	stamina_label = get_node_or_null("Root/StaminaLabel") as Label
	if stamina_label:
		return
	stamina_label = Label.new()
	stamina_label.name = "StaminaLabel"
	stamina_label.visible = true
	stamina_label.position = Vector2(200, 52)
	stamina_label.size = Vector2(280, 28)
	stamina_label.add_theme_font_size_override("font_size", 16)
	stamina_label.add_theme_color_override("font_color", Color(0.85, 0.95, 0.9, 0.9))
	stamina_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	stamina_label.add_theme_constant_override("shadow_offset_x", 1)
	stamina_label.add_theme_constant_override("shadow_offset_y", 1)
	stamina_label.text = "Stamina 100  ●●●●●●●●"
	$Root.add_child(stamina_label)


func _ensure_sub_label() -> void:
	if sub_label and is_instance_valid(sub_label):
		return
	sub_label = get_node_or_null("Root/SubLabel") as Label
	if sub_label:
		return
	sub_label = Label.new()
	sub_label.name = "SubLabel"
	sub_label.visible = true
	sub_label.position = Vector2(980, 78)
	sub_label.size = Vector2(320, 28)
	sub_label.add_theme_font_size_override("font_size", 15)
	sub_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.9, 0.75))
	sub_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	sub_label.add_theme_constant_override("shadow_offset_x", 1)
	sub_label.add_theme_constant_override("shadow_offset_y", 1)
	sub_label.text = "SUB on whistle · , cycle"
	$Root.add_child(sub_label)


## Persistent 2′ / RED pip under the rules line — survives after the flash banner fades.
func _ensure_exclusion_label() -> void:
	if exclusion_label and is_instance_valid(exclusion_label):
		return
	exclusion_label = get_node_or_null("Root/ExclusionLabel") as Label
	if exclusion_label:
		exclusion_label.visible = false
		return
	exclusion_label = Label.new()
	exclusion_label.name = "ExclusionLabel"
	exclusion_label.visible = false
	# Stack under RulesLabel so passive/7m stay above; multi-line for both teams.
	exclusion_label.position = Vector2(16, 82)
	exclusion_label.size = Vector2(420, 56)
	exclusion_label.add_theme_font_size_override("font_size", 18)
	exclusion_label.add_theme_color_override("font_color", COLOR_EXCLUSION)
	exclusion_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	exclusion_label.add_theme_constant_override("shadow_offset_x", 2)
	exclusion_label.add_theme_constant_override("shadow_offset_y", 2)
	exclusion_label.text = ""
	$Root.add_child(exclusion_label)


func _ensure_meta_label() -> void:
	if meta_label and is_instance_valid(meta_label):
		return
	meta_label = get_node_or_null("Root/MetaLabel") as Label
	if meta_label:
		return
	meta_label = Label.new()
	meta_label.name = "MetaLabel"
	meta_label.visible = true
	meta_label.position = Vector2(200, 78)
	meta_label.size = Vector2(520, 24)
	meta_label.add_theme_font_size_override("font_size", 14)
	meta_label.add_theme_color_override("font_color", Color(0.78, 0.88, 0.95, 0.85))
	meta_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	meta_label.add_theme_constant_override("shadow_offset_x", 1)
	meta_label.add_theme_constant_override("shadow_offset_y", 1)
	meta_label.text = "Friendly · Season 0W-0D-0L · kit 0"
	$Root.add_child(meta_label)


func _ensure_stats_label() -> void:
	if stats_label and is_instance_valid(stats_label):
		return
	stats_label = get_node_or_null("Root/StatsLabel") as Label
	if stats_label:
		return
	stats_label = Label.new()
	stats_label.name = "StatsLabel"
	stats_label.visible = false
	stats_label.position = Vector2(200, 102)
	stats_label.size = Vector2(880, 28)
	stats_label.add_theme_font_size_override("font_size", 13)
	stats_label.add_theme_color_override("font_color", Color(0.82, 0.9, 0.95, 0.88))
	stats_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	stats_label.add_theme_constant_override("shadow_offset_x", 1)
	stats_label.add_theme_constant_override("shadow_offset_y", 1)
	stats_label.text = ""
	$Root.add_child(stats_label)


func _ensure_help_overlay() -> void:
	if _help_overlay and is_instance_valid(_help_overlay):
		return
	_help_overlay = get_node_or_null("Root/HelpOverlay") as ColorRect
	if _help_overlay:
		_help_text = get_node_or_null("Root/HelpOverlayText") as Label
		_help_overlay.visible = false
		if _help_text:
			_help_text.visible = false
		return
	_help_overlay = ColorRect.new()
	_help_overlay.name = "HelpOverlay"
	_help_overlay.visible = false
	_help_overlay.color = Color(0.04, 0.06, 0.1, 0.82)
	_help_overlay.position = Vector2(40, 40)
	_help_overlay.size = Vector2(1200, 640)
	_help_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_overlay.z_index = 40
	$Root.add_child(_help_overlay)
	_help_text = Label.new()
	_help_text.name = "HelpOverlayText"
	_help_text.visible = false
	_help_text.position = Vector2(56, 52)
	_help_text.size = Vector2(1160, 620)
	_help_text.add_theme_font_size_override("font_size", 15)
	_help_text.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0, 1.0))
	_help_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_text.z_index = 41
	$Root.add_child(_help_text)


## Subtle 3 m wall pip — sits under exclusion so it does not crowd Steps/Hold.
func _ensure_wall_cue_label() -> void:
	if wall_cue_label and is_instance_valid(wall_cue_label):
		return
	wall_cue_label = get_node_or_null("Root/WallCueLabel") as Label
	if wall_cue_label:
		wall_cue_label.visible = false
		return
	wall_cue_label = Label.new()
	wall_cue_label.name = "WallCueLabel"
	wall_cue_label.visible = false
	wall_cue_label.position = Vector2(16, 140)
	wall_cue_label.size = Vector2(280, 28)
	wall_cue_label.add_theme_font_size_override("font_size", 16)
	wall_cue_label.add_theme_color_override("font_color", COLOR_WALL_CUE)
	wall_cue_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	wall_cue_label.add_theme_constant_override("shadow_offset_x", 1)
	wall_cue_label.add_theme_constant_override("shadow_offset_y", 1)
	wall_cue_label.text = ""
	$Root.add_child(wall_cue_label)


## Compact goal-plane reticle — readable, not a cluttered HUD badge.
func _ensure_goal_crosshair() -> void:
	if _goal_crosshair and is_instance_valid(_goal_crosshair):
		return
	_goal_crosshair = get_node_or_null("Root/GoalCrosshair") as Control
	if _goal_crosshair:
		_goal_crosshair.visible = false
		return
	_goal_crosshair = Control.new()
	_goal_crosshair.name = "GoalCrosshair"
	_goal_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_goal_crosshair.visible = false
	_goal_crosshair.size = Vector2(28, 28)
	_goal_crosshair.z_index = 20
	var ink := Color(0.98, 0.98, 0.92, 0.92)
	var shadow := Color(0.05, 0.08, 0.12, 0.55)
	# Shadow arms then bright arms (open center so the goal paint stays readable).
	_add_cross_arm(_goal_crosshair, Rect2(12, 2, 4, 8), shadow)
	_add_cross_arm(_goal_crosshair, Rect2(12, 18, 4, 8), shadow)
	_add_cross_arm(_goal_crosshair, Rect2(2, 12, 8, 4), shadow)
	_add_cross_arm(_goal_crosshair, Rect2(18, 12, 8, 4), shadow)
	_add_cross_arm(_goal_crosshair, Rect2(13, 3, 2, 7), ink)
	_add_cross_arm(_goal_crosshair, Rect2(13, 18, 2, 7), ink)
	_add_cross_arm(_goal_crosshair, Rect2(3, 13, 7, 2), ink)
	_add_cross_arm(_goal_crosshair, Rect2(18, 13, 7, 2), ink)
	var dot := ColorRect.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.position = Vector2(13, 13)
	dot.size = Vector2(2, 2)
	dot.color = Color(1.0, 0.82, 0.35, 0.95)
	_goal_crosshair.add_child(dot)
	$Root.add_child(_goal_crosshair)


func _add_cross_arm(parent: Control, rect: Rect2, color: Color) -> void:
	var arm := ColorRect.new()
	arm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arm.position = rect.position
	arm.size = rect.size
	arm.color = color
	parent.add_child(arm)


func _flash_center(label: Label, text: String, hold: float, fade: float, color: Color = COLOR_BANNER_DEFAULT) -> void:
	label.text = text
	label.visible = true
	label.modulate = Color(color.r, color.g, color.b, 1.0)
	label.add_theme_color_override("font_color", color)
	var tw := create_tween()
	tw.tween_interval(hold)
	tw.tween_property(label, "modulate:a", 0.0, fade)
	tw.tween_callback(func() -> void: label.visible = false)
