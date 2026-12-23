extends RefCounted
class_name ExclusionBookkeeping

## Phase D / Wave 4: exclusion park + return + red-card DQ bookkeeping.
## Peeled from MatchController (Arch §14) — extract + delegate only; zero feel change.
## ControlApply owns control switch, AI refresh, and HUD flash side effects via thin MC delegates.

## Default 2-min exclusion duration (match-clock seconds). MatchController may override per call.
var duration_seconds: float = 120.0


## Park fouler on the bench with AI off for `seconds` of match clock.
## Returns true when the exclusion started (caller handles control / AI / HUD).
func begin(fouler: Player, seconds: float = -1.0) -> bool:
	if fouler == null or fouler.is_goalkeeper or fouler.disqualified:
		return false
	var dur := seconds if seconds >= 0.0 else duration_seconds
	fouler.excluded = true
	fouler.exclusion_remaining = dur
	fouler.ai_enabled = false
	fouler.controlled = false
	if fouler.has_method("set_human_pad"):
		fouler.set_human_pad(0)
	fouler.has_ball = false
	fouler.dribbling = false
	fouler.velocity = Vector3.ZERO
	# Park beyond voluntary bench slots so exclusion doesn't stack on subs.
	fouler.global_position = park_marker(fouler)
	return true


## Wave 4 / R3.6: violent head strike → red card (DQ for the match, roster hole).
## Returns true when the DQ started (caller handles control / AI / HUD).
func begin_red(fouler: Player) -> bool:
	if fouler == null or fouler.is_goalkeeper:
		return false
	fouler.disqualified = true
	fouler.excluded = true
	fouler.exclusion_remaining = 9999.0
	fouler.ai_enabled = false
	fouler.controlled = false
	if fouler.has_method("set_human_pad"):
		fouler.set_human_pad(0)
	fouler.has_ball = false
	fouler.dribbling = false
	fouler.velocity = Vector3.ZERO
	fouler.global_position = park_marker(fouler)
	return true


## Keep excluded players parked; countdown; end when timer elapses.
## Returns players whose exclusion just ended (caller refreshes AI / HUD).
func tick(delta: float, players: Array) -> Array:
	var returned: Array = []
	for p in players:
		if p == null or not p.excluded:
			continue
		# Keep parked on the sideline while the clock runs.
		p.global_position = park_marker(p)
		p.velocity = Vector3.ZERO
		p.ai_enabled = false
		if p.disqualified:
			continue
		p.exclusion_remaining = maxf(0.0, p.exclusion_remaining - delta)
		if p.exclusion_remaining <= 0.0:
			if end(p):
				returned.append(p)
	return returned


## Re-enter outside own crease near mid of own half.
## Returns false if player is null or still DQ'd.
func end(player: Player) -> bool:
	if player == null or player.disqualified:
		return false
	player.excluded = false
	player.exclusion_remaining = 0.0
	player.global_position = return_slot(player)
	player.velocity = Vector3.ZERO
	return true


## Sideline park marker beyond voluntary bench slots.
func park_marker(player: Player) -> Vector3:
	if player == null:
		return Vector3.ZERO
	var excl_slot := 2 + maxi(0, player.player_index % 4)
	return Court.bench_marker(player.team_id, excl_slot)


## Re-entry spot after a 2′ exclusion expires.
func return_slot(player: Player) -> Vector3:
	if player == null:
		return Vector3.ZERO
	var face := 1.0 if player.team_id == 0 else -1.0
	var slot := Vector3(
		clampf(player.start_position.x, -6.0, 6.0),
		0.0,
		face * -4.0
	)
	slot = Court.clamp_to_court_xz(slot, 1.0)
	if Court.in_goal_area(slot, player.team_id):
		slot = Court.eject_from_goal_area(slot, player.team_id, 0.8)
	return slot


## Short HUD label for exclusion / red pip (role when on-court known, else name).
func hud_label(player: Player) -> String:
	if player == null:
		return "?"
	if player.is_goalkeeper:
		return "GK"
	var role := Formations.role_for(player)
	var role_txt := Formations.role_label_hud(role)
	if not role_txt.is_empty() and not player.on_bench:
		return role_txt
	# Bench / parked: keep a readable roster tag.
	if not player.name.is_empty():
		return str(player.name)
	return "#%d" % (player.player_index + 1)
