extends RefCounted
class_name MatchRulesOwnership

## Owns HandballRules + WallCue bookkeeping peeled from MatchController (Arch §14).
## Exclusion park/return → ExclusionBookkeeping; set-piece routing → SetPieceRestart.
## Async restart freeze / give-ball → RestartOrchestration; control → ControlHandoff.
## Contact foul heuristics → FoulDetector (owned by HandballRules).
## CompetitionRuleset holds sandbox rule tunables (defaults = prior hardcoded feel).
## Formations reads the same profile for wall / restart hold-back gaps.
## MatchController remains scene owner for craft, input, HUD/camera nodes.
## Extract + delegate only — zero feel change.

var ruleset: CompetitionRuleset
var rules: HandballRules
var wall_cue: WallCue


func _init() -> void:
	ruleset = CompetitionRuleset.sandbox_defaults()
	rules = HandballRules.new()
	rules.set_ruleset(ruleset)
	Formations.set_ruleset(ruleset)
	wall_cue = WallCue.new()


func ensure_ruleset() -> CompetitionRuleset:
	if ruleset == null:
		ruleset = CompetitionRuleset.sandbox_defaults()
	if rules == null:
		rules = HandballRules.new()
	rules.set_ruleset(ruleset)
	Formations.set_ruleset(ruleset)
	return ruleset


## Replace the shared profile and push it into HandballRules / FoulDetector / Formations.
func set_ruleset(rs: CompetitionRuleset) -> void:
	ruleset = rs if rs else CompetitionRuleset.sandbox_defaults()
	if rules == null:
		rules = HandballRules.new()
	rules.set_ruleset(ruleset)
	Formations.set_ruleset(ruleset)


func bind_presentation(parent: Node3D, hud: CanvasLayer = null) -> void:
	if wall_cue == null:
		wall_cue = WallCue.new()
	wall_cue.bind(parent, hud)


func set_hud(hud: CanvasLayer) -> void:
	if wall_cue:
		wall_cue.set_hud(hud)


## LIVE tick: windup + rules.tick. Returns true if a violation fired (caller stops frame).
func tick_live(delta: float, ball: Ball, players: Array, windup_active: bool) -> bool:
	if rules == null:
		return false
	rules.set_windup(windup_active, true)
	if rules.tick(delta, ball, players):
		rules.set_windup(false)
		clear_wall()
		return true
	return false


## Refresh 3 m wall cue for a restart (or clear if this code has no wall).
func begin_wall_for_code(code: String, spot: Vector3, awarding_team_id: int) -> void:
	var gap := wall_gap_for_code(code)
	if gap > 0.0:
		begin_wall(spot, gap, awarding_team_id)
	else:
		clear_wall()


## CompetitionRuleset-backed wall / hold-back gap for a restart code (0 = none).
func wall_gap_for_code(code: String) -> float:
	var rs := ensure_ruleset()
	if Formations.is_free_throw_code(code):
		return rs.wall_gap_m
	if code == "throw_in" or code == "goal_throw":
		return rs.restart_gap_m
	return 0.0


func begin_wall(spot: Vector3, gap: float, awarding_team_id: int) -> void:
	if wall_cue == null:
		wall_cue = WallCue.new()
	wall_cue.begin(spot, gap, awarding_team_id)


func clear_wall() -> void:
	if wall_cue:
		wall_cue.clear()


func tick_wall(match_state: int, live_state: int, restart_state: int, ball: Ball) -> void:
	if wall_cue:
		wall_cue.tick(match_state, live_state, restart_state, ball)


func is_wall_active() -> bool:
	return wall_cue != null and wall_cue.active


func wall_spot() -> Vector3:
	return wall_cue.spot if wall_cue else Vector3.ZERO


func wall_gap() -> float:
	return wall_cue.gap if wall_cue else 0.0


func is_wall_ring_visible() -> bool:
	return wall_cue != null and wall_cue.is_ring_visible()
