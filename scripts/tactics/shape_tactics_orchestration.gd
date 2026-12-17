extends RefCounted
class_name ShapeTacticsOrchestration

## Attack/defense shape toggle + Away AI pick ownership peeled from MatchController
## (Arch / R4.6–R4.7 / R9.3). Owns Home attack/defense cycle, Away score/clock suggest
## apply, sync onto players + TacticalCoordinator, and shapes HUD paint/flash.
## Reuses Formations + TacticalCoordinator — does not reinvent slot math. Zero feel
## change. Team control stays. Shape intents stay InputManager → thin MC (no
## ActionPipeline rewrite / interrupt FSM).

## Phase E defaults match Formations.AttackShape.WIDE / DefenseShape.FLAT.
var home_attack_shape: int = 0
var home_defense_shape: int = 0
var away_attack_shape: int = 0
var away_defense_shape: int = 0

## Host is MatchController — roster / HUD / control / Formations slots stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Home attack: Wide ↔ Crash (keys 1 / InputManager TOGGLE_ATTACK_SHAPE).
func toggle_home_attack_shape() -> void:
	home_attack_shape = (
		Formations.AttackShape.CRASH
		if home_attack_shape == Formations.AttackShape.WIDE
		else Formations.AttackShape.WIDE
	)
	sync_team_shapes()
	update_shapes_hud()
	var hud: CanvasLayer = _hud()
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule(
			"Attack %s" % Formations.attack_shape_label(home_attack_shape as Formations.AttackShape),
			"shape"
		)
	print("Home attack shape → %s" % Formations.attack_shape_label(home_attack_shape as Formations.AttackShape))


## Home defense: cycle 6-0 → 5-1 → 3-2-1 → Man → 6-0 (Wave 6 R4.7).
func toggle_home_defense_shape() -> void:
	home_defense_shape = Formations.next_defense_shape(home_defense_shape)
	sync_team_shapes()
	update_shapes_hud()
	var hud: CanvasLayer = _hud()
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule(
			"Defense %s" % Formations.defense_shape_label(home_defense_shape as Formations.DefenseShape),
			"shape"
		)
	print("Home defense shape → %s" % Formations.defense_shape_label(home_defense_shape as Formations.DefenseShape))


## Push team shape enums onto each player so Formations slot helpers can read them.
## Intentions also live on TacticalCoordinator (Arch §8) — Formations still own slots.
func sync_team_shapes() -> void:
	if _host == null:
		return
	var tactics: TacticalCoordinator = _host.get("tactics") as TacticalCoordinator
	if tactics == null:
		tactics = TacticalCoordinator.new()
		_host.set("tactics", tactics)
	tactics.sync_from_match(
		home_attack_shape, home_defense_shape, away_attack_shape, away_defense_shape
	)
	var home: Array = _host.get("_home_players") as Array
	var away: Array = _host.get("_away_players") as Array
	for p in home:
		if p == null:
			continue
		p.attack_shape = home_attack_shape
		p.defense_shape = home_defense_shape
		p.facing_defense_shape = away_defense_shape
		p.tactics = tactics
	for p in away:
		if p == null:
			continue
		p.attack_shape = away_attack_shape
		p.defense_shape = away_defense_shape
		p.facing_defense_shape = home_defense_shape
		p.tactics = tactics


## Away AI: score/time shape picks via TacticalCoordinator (Wave 6 3-2-1 / Man lite).
## Losing late / down 2+ still picks 5-1 (OneUp) so Phase E smoke stays stable.
func update_away_shapes() -> void:
	if _host == null:
		return
	var score_home: int = int(_host.get("score_home"))
	var score_away: int = int(_host.get("score_away"))
	var clock_remaining: float = float(_host.get("clock_remaining"))
	var period_length: float = float(_host.get("period_length_seconds"))
	var current_period: int = int(_host.get("current_period"))
	var periods_total: int = int(_host.get("periods_total"))
	var score_diff := score_away - score_home
	var time_frac := clock_remaining / maxf(period_length, 1.0)
	var pick := TacticalCoordinator.suggest_away_shapes(
		score_diff, time_frac, current_period, periods_total
	)
	var next_atk: int = int(pick.get("attack_shape", Formations.AttackShape.WIDE))
	var next_def: int = int(pick.get("defense_shape", Formations.DefenseShape.FLAT))
	if next_atk != away_attack_shape or next_def != away_defense_shape:
		away_attack_shape = next_atk
		away_defense_shape = next_def
		sync_team_shapes()


## Paint Home shape labels on HUD (presentation still host-owned nodes).
func update_shapes_hud() -> void:
	if _host == null:
		return
	var hud: CanvasLayer = _hud()
	if hud == null:
		return
	if _host.has_method("_refresh_controlled_hud"):
		_host.call("_refresh_controlled_hud")
	if hud.has_method("set_shapes_status"):
		hud.set_shapes_status(
			Formations.attack_shape_label(home_attack_shape as Formations.AttackShape),
			Formations.defense_shape_label(home_defense_shape as Formations.DefenseShape)
		)


func _hud() -> CanvasLayer:
	if _host == null:
		return null
	return _host.get("hud") as CanvasLayer
