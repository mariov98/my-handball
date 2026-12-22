extends RefCounted
class_name SetPieceRestart

## Set-piece restart placement + face-yaw routing peeled from MatchController (Arch §14).
## Uses Formations for slots; async freeze / give-ball / resume live on
## RestartOrchestration; control handoff on ControlHandoff. Zero feel change.

## True when the awarding team's GK should take the restart (goal throw).
static func prefers_goalkeeper_taker(code: String) -> bool:
	return code == "goal_throw"


## Taker facing yaw for the restart throw (same as prior MatchController path).
static func taker_face_yaw(code: String, awarding_team_id: int, spot: Vector3) -> float:
	var face_yaw := 0.0 if awarding_team_id == 0 else PI
	if code == "throw_in":
		face_yaw = -PI * 0.5 if spot.x > 0.0 else PI * 0.5
	elif Formations.is_seven_meter_code(code):
		face_yaw = 0.0 if awarding_team_id == 0 else PI
	elif Formations.is_free_throw_code(code):
		face_yaw = Formations.free_throw_taker_yaw(awarding_team_id, spot)
	return face_yaw


## Per-player facing after set-piece teleport (bench/excluded → sideline yaw).
static func player_face_yaw(
	player: Player,
	code: String,
	awarding_team_id: int,
	spot: Vector3,
	taker: Player
) -> float:
	if player == null:
		return 0.0
	if player.on_bench or player.excluded:
		return Court.bench_yaw(player.team_id)
	var seven := Formations.is_seven_meter_code(code)
	var face := 0.0 if player.team_id == 0 else PI
	if code == "throw_in":
		face = -PI * 0.5 if spot.x > 0.0 else PI * 0.5
	elif seven:
		if player == taker or player.team_id == awarding_team_id:
			face = 0.0 if awarding_team_id == 0 else PI
		elif player.is_goalkeeper:
			face = PI if awarding_team_id == 0 else 0.0
		else:
			var to_spot := spot - player.global_position
			if to_spot.length_squared() > 0.01:
				face = atan2(to_spot.x, to_spot.z)
	elif Formations.is_free_throw_code(code):
		if player.team_id == awarding_team_id:
			face = Formations.free_throw_taker_yaw(awarding_team_id, spot)
		else:
			# Wall faces the taker / midfield.
			var to_spot2 := spot - player.global_position
			if to_spot2.length_squared() > 0.01:
				face = atan2(to_spot2.x, to_spot2.z)
	return face


## World position for one player during a restart (bench/excluded stay sideline).
static func slot_for(
	player: Player,
	code: String,
	awarding_team_id: int,
	spot: Vector3,
	taker: Player
) -> Vector3:
	if player == null:
		return Vector3.ZERO
	if player.excluded:
		var excl_slot := 3 + maxi(0, player.player_index % 4)
		return Court.bench_marker(player.team_id, excl_slot)
	if player.on_bench:
		return Court.bench_marker(player.team_id, maxi(0, player.bench_slot))
	return Formations.set_piece_slot(player, code, awarding_team_id, spot, taker)


## Place both teams into set-piece shape (9 m wall / 7 m / throw-in / goal throw).
## `resolve_overlaps` is optional Callable(anchor: Player) — KickoffPlacement nudge.
static func place(
	players: Array,
	code: String,
	awarding_team_id: int,
	spot: Vector3,
	taker: Player,
	resolve_overlaps: Callable = Callable()
) -> void:
	var seven := Formations.is_seven_meter_code(code)
	for p in players:
		if p == null:
			continue
		p.global_position = slot_for(p, code, awarding_team_id, spot, taker)
		p.velocity = Vector3.ZERO
		# Wave 3: defending GK locked to 4 m restraining line during 7 m.
		if p.is_goalkeeper:
			p.set_seven_meter_lock(seven and p.team_id != awarding_team_id)
		else:
			p.set_seven_meter_lock(false)
		p.rotation.y = player_face_yaw(p, code, awarding_team_id, spot, taker)
	# Teleports skip physics — nudge any stacked capsules apart.
	if resolve_overlaps.is_valid():
		resolve_overlaps.call(taker)
