extends RefCounted
class_name TacticalCoordinator

## Thin Team AI Director / Tactical Coordinator stub (Arch §8.3–8.4 / AI-003 / TEC-007).
## Owns formation & role *intentions* separately from individual move physics.
## Formations still compute slots / mark targets — this does not delete or replace them.
## No Formations/Player class_name deps (avoids GDScript global-class load cycles).

## Ordinals must stay aligned with Formations.AttackShape / DefenseShape.
const ATK_WIDE := 0
const ATK_CRASH := 1
const DEF_FLAT := 0
const DEF_ONE_UP := 1
const DEF_THREE_TWO_ONE := 2
const DEF_INDIVIDUAL := 3

## Mirrors MatchController shape ints.
var home_attack_shape: int = ATK_WIDE
var home_defense_shape: int = DEF_FLAT
var away_attack_shape: int = ATK_WIDE
var away_defense_shape: int = DEF_FLAT

## Stub tempo / risk knobs (0–1). No adaptive profiles yet (AI-009 later).
var home_tempo: float = 0.5
var away_tempo: float = 0.5
var home_risk: float = 0.5
var away_risk: float = 0.5


func set_shapes(team_id: int, attack_shape: int, defense_shape: int) -> void:
	if team_id == 0:
		home_attack_shape = attack_shape
		home_defense_shape = defense_shape
	else:
		away_attack_shape = attack_shape
		away_defense_shape = defense_shape


func get_attack_shape(team_id: int) -> int:
	return home_attack_shape if team_id == 0 else away_attack_shape


func get_defense_shape(team_id: int) -> int:
	return home_defense_shape if team_id == 0 else away_defense_shape


func get_facing_defense_shape(team_id: int) -> int:
	return away_defense_shape if team_id == 0 else home_defense_shape


func get_tempo(team_id: int) -> float:
	return home_tempo if team_id == 0 else away_tempo


func get_risk(team_id: int) -> float:
	return home_risk if team_id == 0 else away_risk


## Sync from MatchController mirror vars (Home toggles + Away AI picks).
func sync_from_match(
	home_atk: int,
	home_def: int,
	away_atk: int,
	away_def: int
) -> void:
	home_attack_shape = home_atk
	home_defense_shape = home_def
	away_attack_shape = away_atk
	away_defense_shape = away_def


## Away AI shape suggestion from score/clock (extracted from MatchController).
## Losing late / down 2+ still picks 5-1 (OneUp) so Phase E smoke stays stable.
static func suggest_away_shapes(
	score_diff: int,
	time_frac: float,
	current_period: int,
	periods_total: int
) -> Dictionary:
	var late := false
	if current_period >= periods_total:
		late = time_frac < 0.40
	else:
		late = time_frac < 0.20
	var next_atk: int = ATK_WIDE
	var next_def: int = DEF_FLAT
	if score_diff < 0:
		next_atk = ATK_CRASH
		if score_diff <= -3 and late:
			next_def = DEF_INDIVIDUAL
		elif late or score_diff <= -2:
			next_def = DEF_ONE_UP
		else:
			next_def = DEF_FLAT
	elif score_diff > 0:
		next_atk = ATK_WIDE
		next_def = DEF_FLAT
	else:
		next_atk = ATK_CRASH if late else ATK_WIDE
		next_def = DEF_THREE_TWO_ONE if late else DEF_FLAT
	return {"attack_shape": next_atk, "defense_shape": next_def, "late": late}


## Role / tactical intention for one player — not a physics target.
## Callers still ask Formations for slots; use this for AI context / Utility.
## Duck-types team_id / is_goalkeeper on CharacterBody3D players.
func role_intention(player: CharacterBody3D, ball_carrier: CharacterBody3D = null) -> Dictionary:
	if player == null:
		return {}
	var team := int(player.get("team_id"))
	var intent := "hold"
	if bool(player.get("is_goalkeeper")):
		intent = "gk"
	elif ball_carrier == null:
		intent = "loose_ball"
	elif int(ball_carrier.get("team_id")) == team:
		if ball_carrier == player:
			intent = "carrier"
		else:
			intent = "support"
	else:
		intent = "mark"
	return {
		"intent": intent,
		"attack_shape": get_attack_shape(team),
		"defense_shape": get_defense_shape(team),
		"facing_defense": get_facing_defense_shape(team),
		"tempo": get_tempo(team),
		"risk": get_risk(team),
	}
