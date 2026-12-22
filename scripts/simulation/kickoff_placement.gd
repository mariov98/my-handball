extends RefCounted
class_name KickoffPlacement

## Kickoff shape + capsule overlap resolve peeled from MatchController
## (Arch §3 / Phase 4 / R4.1 / R9.3). Formations.kickoff_slot still owns slots.
## SetPieceRestart still owns set-piece slots; this helper only nudges stacked
## CharacterBody capsules after teleport placement. Async freeze / give-ball /
## resume stay on RestartOrchestration. Zero feel change — same spots, yaw,
## min separation, pass count, and court clamp as prior MatchController math.
## Team control stays.


## Compact kickoff shape (wings + backcourt). Home attacks +Z; Away faces −Z.
func place_kickoff_shape(players: Array, kickoff_team_id: int) -> void:
	for p in players:
		if p == null:
			continue
		var slot := Formations.kickoff_slot(p, kickoff_team_id)
		p.global_position = slot
		p.rotation.y = 0.0 if p.team_id == 0 else PI
		p.velocity = Vector3.ZERO
		p.set_seven_meter_lock(false)
	resolve_player_overlaps(players)


## Nudge CharacterBody capsules apart after teleport placement (set piece / kickoff).
## Prefer keeping `anchor` (taker) near their intended spot when possible.
func resolve_player_overlaps(players: Array, anchor: Player = null) -> void:
	# Slightly above 2 * capsule radius so shapes clear without sticky lock.
	var min_sep := Player.BODY_RADIUS * 2.0 + 0.08
	for _pass in range(5):
		var moved := false
		for i in players.size():
			for j in range(i + 1, players.size()):
				var a: Player = players[i]
				var b: Player = players[j]
				if a == null or b == null:
					continue
				# Bench / exclusion sit on the sideline — don't shove them onto court.
				if a.on_bench or b.on_bench or a.excluded or b.excluded:
					continue
				var delta := Vector3(
					b.global_position.x - a.global_position.x,
					0.0,
					b.global_position.z - a.global_position.z
				)
				var dist := delta.length()
				if dist >= min_sep:
					continue
				var dir := delta
				if dist < 0.001:
					dir = Vector3(1.0, 0.0, 0.0)
					dist = 0.001
				else:
					dir /= dist
				var push := (min_sep - dist) * 0.5
				var shift := dir * push
				if a == anchor:
					b.global_position += shift * 2.0
				elif b == anchor:
					a.global_position -= shift * 2.0
				else:
					a.global_position -= shift
					b.global_position += shift
				a.global_position.y = 0.0
				b.global_position.y = 0.0
				a.global_position = Court.clamp_to_court_xz(a.global_position, 0.9)
				b.global_position = Court.clamp_to_court_xz(b.global_position, 0.9)
				a.velocity = Vector3.ZERO
				b.velocity = Vector3.ZERO
				moved = true
		if not moved:
			break
