extends RefCounted
class_name FoulDetector

## Contact foul heuristics peeled from HandballRules (Arch §14).
## Owns windup body-check / head / push-from-behind / clear-chance → FT / 7 m /
## exclusion signals. HandballRules keeps tick ownership and emits rule_violation
## from structured outcomes. Reuses Court + existing restart/exclusion paths.
## Zero feel change — extract + delegate only.

## Defender reach-in / body-check volume while attacker windups near 6–9 m.
const CONTACT_REACH_M := 1.12
## Arc band from defending goal end where contact during windup is a foul.
const FOUL_ARC_MIN_M := 6.0
const FOUL_ARC_MAX_M := 9.5
## Clear-chance heuristic: airborne shooter inside this distance → 7 m.
const CLEAR_CHANCE_DIST_M := 8.0
## Grounded 1v1 clear-chance inside this distance with behind contact.
const CLEAR_CHANCE_GROUND_DIST_M := 7.0
## Brief overlap before whistle — longer = heavier contact weight.
const CONTACT_HOLD_S := 0.07
## Dot of defender direction vs carrier facing; ≤ this = behind/side (not front).
const BEHIND_SIDE_DOT := 0.28
## Strict behind for push/pull exclusion (front defense must not false-positive).
const BEHIND_PUSH_DOT := -0.15
## Head/neck contact uses carrier HeadRegion (Wave 1 anchor) — approx radius.
const HEAD_CONTACT_M := 0.58
## Relative approach speed into the head that upgrades touch → hit (red).
const HEAD_HIT_APPROACH_MPS := 2.45
## When true, seven_m fouls set warrants_exclusion for MatchController.
const EXCLUDE_ON_SEVEN_M := true

## Shot windup vs pass act (set by HandballRules.set_windup).
var windup_is_shot: bool = false
var _contact_timers: Dictionary = {} ## defender instance_id -> float


func clear_timers() -> void:
	_contact_timers.clear()


## Accumulate overlap during windup. Empty dict = no whistle yet.
## `free_throw_spot(near, award_team)` is HandballRules._free_throw_spot.
func tick(
	delta: float,
	carrier: Player,
	players: Array[Player],
	free_throw_spot: Callable
) -> Dictionary:
	var fouler := find_contact_fouler(carrier, players)
	if fouler == null:
		_contact_timers.clear()
		return {}
	var id := fouler.get_instance_id()
	var t: float = float(_contact_timers.get(id, 0.0)) + delta
	_contact_timers[id] = t
	# Drop timers for other defenders so a brush doesn't linger.
	for key in _contact_timers.keys():
		if int(key) != id:
			_contact_timers.erase(key)
	if t < CONTACT_HOLD_S:
		return {}
	return emit_contact_foul(carrier, fouler, free_throw_spot)


## Immediate evaluate (pass act / smoke). Skips the short hold when `instant`.
func evaluate(
	carrier: Player,
	players: Array[Player],
	free_throw_spot: Callable,
	instant: bool = true
) -> Dictionary:
	var fouler := find_contact_fouler(carrier, players)
	if fouler == null:
		return {}
	if not instant:
		var id := fouler.get_instance_id()
		_contact_timers[id] = CONTACT_HOLD_S
	return emit_contact_foul(carrier, fouler, free_throw_spot)


func find_contact_fouler(carrier: Player, players: Array[Player]) -> Player:
	if carrier == null or not in_attack_foul_zone(carrier.global_position, carrier.team_id):
		return null
	var best: Player = null
	var best_d := INF
	for p in players:
		if p == null or p == carrier or p.is_goalkeeper:
			continue
		if p.team_id == carrier.team_id:
			continue
		# Excluded defenders are off the court.
		if p.excluded or p.on_bench:
			continue
		var d := _planar_distance(carrier.global_position, p.global_position)
		if d > CONTACT_REACH_M:
			continue
		if d < best_d:
			best_d = d
			best = p
	return best


## Build structured foul outcome (caller emits rule_violation + sets last_foul_*).
func emit_contact_foul(
	carrier: Player,
	fouler: Player,
	free_throw_spot: Callable
) -> Dictionary:
	var award := carrier.team_id
	var dist_goal := _dist_to_defend_goal(carrier.global_position, 1 - carrier.team_id)
	var behind_side := is_contact_from_behind_or_side(carrier, fouler)
	var behind_push := is_contact_from_behind(carrier, fouler)
	var head_sev := head_contact_severity(carrier, fouler)
	# Clear-chance heuristic (approx): airborne shooter inside ~8 m + behind/side,
	# or grounded 1v1 shot windup inside ~7 m with behind contact (Wave 4 harden).
	# Height/up-velocity count even if floor contact is sticky after a teleport frame.
	var airborne_shot := (
		_is_airborne(carrier)
		or carrier.global_position.y > 0.85
		or carrier.velocity.y > 1.0
	)
	var clear_air := (
		windup_is_shot
		and airborne_shot
		and dist_goal <= CLEAR_CHANCE_DIST_M
		and behind_side
	)
	var clear_ground := (
		windup_is_shot
		and not airborne_shot
		and dist_goal <= CLEAR_CHANCE_GROUND_DIST_M
		and behind_push
	)
	# Illegal defense in the crease during a shot windup near goal → 7 m (approx).
	var illegal_area_def := (
		windup_is_shot
		and dist_goal <= CLEAR_CHANCE_DIST_M
		and Court.in_goal_area(fouler.global_position, 1 - carrier.team_id)
	)
	var clear_chance := clear_air or clear_ground or illegal_area_def

	# Wave 4 foul ladder (severity first):
	# head hit → red; head touch → 2'; clear chance → 7 m; behind push → 2'; else FT.
	if head_sev == "hit":
		if clear_chance:
			return _outcome(
				"seven_m",
				"7 m — red — head contact",
				award,
				Court.seven_meter_spot(1 - award),
				fouler,
				false,
				true,
				"head_hit"
			)
		return _outcome(
			"foul",
			"Red — head contact",
			award,
			_ft_spot(carrier, award, free_throw_spot),
			fouler,
			false,
			true,
			"head_hit"
		)

	if head_sev == "touch":
		if clear_chance:
			return _outcome(
				"seven_m",
				"7 m — head/neck contact",
				award,
				Court.seven_meter_spot(1 - award),
				fouler,
				true,
				false,
				"head_touch"
			)
		return _outcome(
			"foul",
			"2 min — head/neck contact",
			award,
			_ft_spot(carrier, award, free_throw_spot),
			fouler,
			true,
			false,
			"head_touch"
		)

	if clear_chance:
		return _outcome(
			"seven_m",
			"7 m — clear chance (heuristic)",
			award,
			Court.seven_meter_spot(1 - award),
			fouler,
			EXCLUDE_ON_SEVEN_M,
			false,
			"clear_chance"
		)

	if behind_push:
		return _outcome(
			"foul",
			"2 min — push from behind",
			award,
			_ft_spot(carrier, award, free_throw_spot),
			fouler,
			true,
			false,
			"behind_push"
		)

	# Default arcade path: free throw at foul spot (front / ordinary contact).
	return _outcome(
		"foul",
		"Foul — free throw",
		award,
		_ft_spot(carrier, award, free_throw_spot),
		fouler,
		false,
		false,
		"ordinary"
	)


func in_attack_foul_zone(pos: Vector3, attack_team_id: int) -> bool:
	var defend_team := 1 - attack_team_id
	var dist := _dist_to_defend_goal(pos, defend_team)
	# Allow head-contact fouls slightly deeper / wider; zone still centers on 6–9 m.
	return dist >= FOUL_ARC_MIN_M - 0.4 and dist <= FOUL_ARC_MAX_M + 0.6


func is_contact_from_behind_or_side(carrier: Player, defender: Player) -> bool:
	return _facing_dot_to_defender(carrier, defender) <= BEHIND_SIDE_DOT


## Stricter behind heuristic for push/pull exclusion (R3.7) — front defense stays clean.
func is_contact_from_behind(carrier: Player, defender: Player) -> bool:
	return _facing_dot_to_defender(carrier, defender) <= BEHIND_PUSH_DOT


## Uses carrier HeadRegion (Wave 1). Returns "" | "touch" | "hit".
func head_contact_severity(carrier: Player, fouler: Player) -> String:
	if carrier == null or fouler == null:
		return ""
	var head := carrier.get_head_region() if carrier.has_method("get_head_region") else null
	var head_pos: Vector3
	if head != null:
		head_pos = head.global_position
	else:
		head_pos = carrier.global_position + Vector3(0.0, 1.72, 0.0)
	# Defender reach into head/neck height (hands / upper torso approx).
	var reach := fouler.global_position + Vector3(0.0, 1.55, 0.0)
	var d := reach.distance_to(head_pos)
	var planar := _planar_distance(carrier.global_position, fouler.global_position)
	if d > HEAD_CONTACT_M and not (planar <= 0.55 and absf(reach.y - head_pos.y) <= 0.4):
		return ""
	# Approach speed into the head upgrades touch → violent hit (red).
	# Positive = fouler closing on the head relative to the carrier.
	var rel := fouler.velocity - carrier.velocity
	var to_head := Vector3(head_pos.x - reach.x, 0.0, head_pos.z - reach.z)
	var approach := 0.0
	if to_head.length_squared() > 0.0001:
		approach = rel.dot(to_head.normalized())
	var airborne_fouler := (
		fouler.global_position.y > 0.55
		or fouler.velocity.y > 1.4
		or fouler.diving
	)
	if approach >= HEAD_HIT_APPROACH_MPS or airborne_fouler:
		return "hit"
	return "touch"


func _outcome(
	code: String,
	message: String,
	award_team_id: int,
	spot: Vector3,
	fouler: Player,
	warrants_exclusion: bool,
	warrants_red: bool,
	kind: String
) -> Dictionary:
	return {
		"code": code,
		"message": message,
		"award_team_id": award_team_id,
		"spot": spot,
		"fouler": fouler,
		"warrants_exclusion": warrants_exclusion,
		"warrants_red": warrants_red,
		"kind": kind,
	}


func _ft_spot(carrier: Player, award: int, free_throw_spot: Callable) -> Vector3:
	var near := Court.clamp_to_court_xz(carrier.global_position, 1.0)
	if free_throw_spot.is_valid():
		return free_throw_spot.call(near, award) as Vector3
	return near


func _dist_to_defend_goal(pos: Vector3, defending_team_id: int) -> float:
	var end_z := -Court.HALF_LENGTH if defending_team_id == 0 else Court.HALF_LENGTH
	var nearest_x := clampf(pos.x, -Court.GOAL_WIDTH * 0.5, Court.GOAL_WIDTH * 0.5)
	var dx := pos.x - nearest_x
	var dz := pos.z - end_z
	return sqrt(dx * dx + dz * dz)


func _facing_dot_to_defender(carrier: Player, defender: Player) -> float:
	var face := carrier.face_direction()
	face.y = 0.0
	if face.length_squared() < 0.0001:
		face = Vector3(0.0, 0.0, 1.0 if carrier.team_id == 0 else -1.0)
	else:
		face = face.normalized()
	var to_def := Vector3(
		defender.global_position.x - carrier.global_position.x,
		0.0,
		defender.global_position.z - carrier.global_position.z
	)
	if to_def.length_squared() < 0.0001:
		return -1.0
	to_def = to_def.normalized()
	return face.dot(to_def)


func _is_airborne(player: Player) -> bool:
	if player.is_on_floor():
		return false
	return player.global_position.y > 0.35 or player.velocity.y > 1.0


func _planar_distance(a: Vector3, b: Vector3) -> float:
	var dx := a.x - b.x
	var dz := a.z - b.z
	return sqrt(dx * dx + dz * dz)
