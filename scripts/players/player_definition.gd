extends Resource
class_name PlayerDefinition

## Static player definition (Arch §9.2 / SRS PLY-002).
## Separated from match runtime state on the Player node (fatigue, possession, etc.).
## Attribute scale: 1–99, 50 ≈ average sandbox feel (mul ≈ 1.0).

@export var player_id: String = ""
@export var display_name: String = ""
@export var preferred_position: String = ""
@export var dominant_hand: String = "right"
@export var height_m: float = 1.90
@export var is_goalkeeper: bool = false

# Physical
@export_range(1, 99) var speed: int = 50
@export_range(1, 99) var acceleration: int = 50
@export_range(1, 99) var agility: int = 50
@export_range(1, 99) var jump: int = 50
@export_range(1, 99) var stamina: int = 50

# Technical
@export_range(1, 99) var shooting: int = 50
@export_range(1, 99) var passing: int = 50
@export_range(1, 99) var catching: int = 50

# Mental
@export_range(1, 99) var composure: int = 50
@export_range(1, 99) var decision_making: int = 50


## Soft mul so attrs nudge feel without rewriting craft math. 50 → 1.0; span ~0.88–1.12.
static func attr_mul(value: int, span: float = 0.12) -> float:
	var t := (clampf(float(value), 1.0, 99.0) - 50.0) / 50.0
	return 1.0 + clampf(t, -1.0, 1.0) * span


func speed_mul() -> float:
	return attr_mul(speed, 0.10)


func accel_mul() -> float:
	return attr_mul(acceleration, 0.12)


func agility_mul() -> float:
	return attr_mul(agility, 0.08)


func jump_mul() -> float:
	return attr_mul(jump, 0.08)


func shooting_impulse_mul() -> float:
	return attr_mul(shooting, 0.08)


func shooting_accuracy_mul() -> float:
	# Higher shooting + composure → less scatter (closer to 1.0 = no extra miss).
	var skill := (shooting + composure) * 0.5
	return attr_mul(int(round(skill)), 0.10)


func passing_impulse_mul() -> float:
	return attr_mul(passing, 0.07)


## Sandbox roster factory — role-flavoured subset, still near average so feel holds.
static func sandbox_for(
	team_id: int,
	roster_index: int,
	gk: bool,
	roster_name: String = ""
) -> PlayerDefinition:
	var d := PlayerDefinition.new()
	d.player_id = "t%d_r%d" % [team_id, roster_index]
	d.display_name = roster_name
	d.is_goalkeeper = gk
	d.dominant_hand = "right" if (roster_index % 2) == 0 else "left"

	# Mild role flavour (Arch §9 subset) — stays inside soft mul band.
	if gk:
		d.preferred_position = "GK"
		d.speed = 46
		d.acceleration = 48
		d.agility = 55
		d.jump = 52
		d.shooting = 40
		d.passing = 58
		d.catching = 68
		d.composure = 62
		d.decision_making = 60
		d.stamina = 55
	else:
		match roster_index:
			1, 5: # Wings
				d.preferred_position = "LW" if roster_index == 1 else "RW"
				d.speed = 62
				d.acceleration = 60
				d.agility = 58
				d.jump = 56
				d.shooting = 54
				d.passing = 50
				d.catching = 50
				d.composure = 48
				d.decision_making = 50
			2, 4: # Backs
				d.preferred_position = "LB" if roster_index == 2 else "RB"
				d.speed = 54
				d.acceleration = 52
				d.agility = 50
				d.jump = 54
				d.shooting = 64
				d.passing = 56
				d.catching = 52
				d.composure = 55
				d.decision_making = 54
			3: # CB
				d.preferred_position = "CB"
				d.speed = 52
				d.acceleration = 50
				d.agility = 52
				d.jump = 50
				d.shooting = 58
				d.passing = 62
				d.catching = 54
				d.composure = 58
				d.decision_making = 60
			6: # Pivot
				d.preferred_position = "P"
				d.speed = 48
				d.acceleration = 46
				d.agility = 48
				d.jump = 50
				d.shooting = 56
				d.passing = 52
				d.catching = 58
				d.composure = 54
				d.decision_making = 52
			_: # Bench / other
				d.preferred_position = "BN"
				d.speed = 50
				d.acceleration = 50
				d.agility = 50
				d.jump = 50
				d.shooting = 50
				d.passing = 50
				d.catching = 50
				d.composure = 50
				d.decision_making = 50
		d.stamina = 52 if roster_index >= 7 else 50
	return d
