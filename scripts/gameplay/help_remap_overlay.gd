extends RefCounted
class_name HelpRemapOverlay

## Esc/F1 help + remap overlay ownership peeled from MatchController
## (Arch / UX / R7.1 / R9.3). Owns help visibility, remap edit cursor, overlay
## text, and remapping input handling. Reuses InputSettings remap APIs
## (user://input_remap.cfg load/save). CanvasLayer / HelpOverlay nodes stay on
## HUD. MatchController thin-delegates Esc/F1 open/close and parks physics while
## open. Meta side effects (hotseat, kit, training, menu) call thin MC delegates
## (MatchMetaSideEffects owns apply).
## Zero feel / zero binding change. Team control stays. No interrupt FSM rewrite.

## Soft overlay open — do not pause the tree (keeps clock/smoke stable).
var is_open: bool = false
var remap_waiting: bool = false
var remap_action_i: int = 0

## Host is MatchController — roster freeze / meta / hotseat / kit stay there.
var _host: Node
var _hud: CanvasLayer


func bind(host: Node, hud: CanvasLayer = null) -> void:
	_host = host
	if hud != null:
		_hud = hud
	elif host != null:
		_hud = host.get("hud") as CanvasLayer


func set_hud(hud: CanvasLayer) -> void:
	_hud = hud


func open() -> void:
	is_open = true
	remap_waiting = false
	_set_players_frozen(true)
	_paint_overlay(true)


func close() -> void:
	is_open = false
	remap_waiting = false
	if _match_is_live():
		_set_players_frozen(false)
	_paint_overlay(false)


func overlay_text() -> String:
	var lines: PackedStringArray = []
	lines.append("=== MyHandball help / settings (Esc closes) ===")
	lines.append("Mode: %s · %s · Kit pack %d · Hotseat %s" % [
		MetaMode.mode_label(),
		MetaMode.season_summary(),
		MetaMode.kit_variant,
		"ON" if MetaMode.hotseat_enabled else "OFF",
	])
	# Pass must be obvious — live bindings from InputMap (keyboard + pad).
	var pass_keys := InputSettings.pass_binding_summary()
	lines.append("★★ PASS = %s  (instant; cancels shoot charge; never fires a shot)" % pass_keys)
	lines.append("   Bounce pass: hold B / D-pad Left + PASS · Lob pass: hold F / LT + PASS")
	lines.append("M cycle mode · H hotseat · K kit pack · T start training drill")
	lines.append("B back to main menu (unloads match)")
	lines.append("↑↓ select action · Enter rebind · R reset selected key")
	lines.append("--- Remap list ---")
	var i := 0
	for action in InputSettings.REMAP_ACTIONS:
		var mark := ">" if i == remap_action_i else " "
		var wait := "  << press new key >>" if remap_waiting and i == remap_action_i else ""
		var label := InputSettings.action_label(action)
		if action == "pass_ball":
			lines.append("%s PASS (pass_ball) = %s%s" % [mark, label, wait])
		else:
			lines.append("%s %s = %s%s" % [mark, action, label, wait])
		i += 1
	for tip in InputSettings.help_lines():
		lines.append(tip)
	return "\n".join(lines)


## Esc/F1 menu input while overlay is open (remap + meta hotkeys).
func handle_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		if event.is_action_pressed("toggle_help"):
			close()
			_mark_handled()
		return
	var key := event as InputEventKey
	var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	if remap_waiting:
		var action := InputSettings.REMAP_ACTIONS[remap_action_i]
		if InputSettings.rebind_action_to_event(action, event):
			remap_waiting = false
			_paint_overlay(true)
			_flash_rebind(action)
		_mark_handled()
		return
	if code == KEY_ESCAPE or event.is_action_pressed("toggle_help"):
		close()
		_mark_handled()
		return
	if code == KEY_UP or code == KEY_W:
		remap_action_i = (
			(remap_action_i - 1 + InputSettings.REMAP_ACTIONS.size())
			% InputSettings.REMAP_ACTIONS.size()
		)
	elif code == KEY_DOWN or code == KEY_S:
		remap_action_i = (remap_action_i + 1) % InputSettings.REMAP_ACTIONS.size()
	elif code == KEY_ENTER or code == KEY_KP_ENTER:
		remap_waiting = true
	elif code == KEY_R:
		InputSettings.reset_action_defaults(InputSettings.REMAP_ACTIONS[remap_action_i])
		# Soft note: full defaults need project reload; clear saved override.
		remap_waiting = false
	elif code == KEY_M:
		MetaMode.cycle_play_mode()
		_update_meta_hud()
	elif code == KEY_H:
		MetaMode.toggle_hotseat()
		_update_meta_hud()
		if MetaMode.hotseat_enabled:
			_call_host("_ensure_away_hotseat")
		else:
			_call_host("_clear_away_hotseat")
	elif code == KEY_K:
		MetaMode.cycle_kit_variant()
		_call_host("_apply_kit_variants")
		_update_meta_hud()
	elif code == KEY_T:
		close()
		_call_host("_start_training_drill")
		_mark_handled()
		return
	elif code == KEY_B:
		close()
		SceneManager.go_to_main()
		_mark_handled()
		return
	_paint_overlay(true)
	_mark_handled()


func _paint_overlay(visible_now: bool) -> void:
	var h := _hud_layer()
	if h and h.has_method("set_help_overlay"):
		h.set_help_overlay(visible_now, overlay_text() if visible_now else "")


func _hud_layer() -> CanvasLayer:
	if _hud != null and is_instance_valid(_hud):
		return _hud
	if _host != null:
		_hud = _host.get("hud") as CanvasLayer
	return _hud


func _match_is_live() -> bool:
	if _host == null:
		return false
	return int(_host.get("match_state")) == int(MatchController.MatchState.LIVE)


func _set_players_frozen(frozen: bool) -> void:
	if _host and _host.has_method("_set_players_frozen"):
		_host.call("_set_players_frozen", frozen)


func _update_meta_hud() -> void:
	_call_host("_update_meta_hud")


func _flash_rebind(action: String) -> void:
	if _host and _host.has_method("_ensure_match_hud"):
		_host.call("_ensure_match_hud")
	if _host == null:
		return
	var mh: Variant = _host.get("match_hud")
	if mh != null and mh.has_method("flash_rule"):
		mh.flash_rule("Rebound %s" % action, "sub")


func _call_host(method: String) -> void:
	if _host and _host.has_method(method):
		_host.call(method)


func _mark_handled() -> void:
	if _host == null:
		return
	var vp := (_host as Node).get_viewport()
	if vp:
		vp.set_input_as_handled()
