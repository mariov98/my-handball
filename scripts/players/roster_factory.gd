extends RefCounted
class_name RosterFactory

## Sandbox 7+3 roster spawn peeled from MatchController (Arch §9 / Phase G / R4.10).
## Instantiates player.tscn, stamps identity / PlayerDefinition / kit / start pose.
## PlayerRegistry collects after spawn. SubstitutionOrchestration still owns swaps.
## Zero feel change — same spots, names, and definitions as prior MatchController spawn.


## Sandbox first names by roster slot (indicator uses these when present).
static func sandbox_name(team_id: int, idx: int, is_gk: bool) -> String:
	var home := [
		"Ramos", "Nunes", "Costa", "Silva", "Martins", "Almeida", "Pinto",
		"Rocha", "Teixeira", "Sousa"
	]
	var away := [
		"Keller", "Brandt", "Hoffmann", "Weber", "Schulz", "Wagner", "Becker",
		"Klein", "Richter", "Neumann"
	]
	var pool: Array = home if team_id == 0 else away
	var i := clampi(idx, 0, pool.size() - 1)
	if is_gk and idx == 0:
		return str(pool[0])
	return str(pool[i])


## Home attacks +Z. Full 7 on court + bench: 2 outfield + 1 reserve GK.
## Spawn mirrors kickoff feel: Home offense pre-mid; Away defense on own 6 m wall.
func spawn_sandbox(home_root: Node, away_root: Node, player_scene: PackedScene) -> void:
	if player_scene == null:
		player_scene = load("res://scenes/actors/player.tscn") as PackedScene
	var home_color := MetaMode.kit_tint_for_team(0)
	var away_color := MetaMode.kit_tint_for_team(1)
	var home_spots: Array = [
		{"pos": Vector3(0, 0, -17.5), "yaw": 0.0, "gk": true, "idx": 0},
		{"pos": Vector3(-6.8, 0, -5.8), "yaw": 0.0, "gk": false, "idx": 1}, # LW
		{"pos": Vector3(-3.6, 0, -4.2), "yaw": 0.0, "gk": false, "idx": 2}, # LB
		{"pos": Vector3(0.0, 0, -3.4), "yaw": 0.0, "gk": false, "idx": 3}, # CB
		{"pos": Vector3(3.6, 0, -4.2), "yaw": 0.0, "gk": false, "idx": 4}, # RB
		{"pos": Vector3(6.8, 0, -5.8), "yaw": 0.0, "gk": false, "idx": 5}, # RW
		{"pos": Vector3(0.0, 0, -6.6), "yaw": 0.0, "gk": false, "idx": 6}, # Pivot
		{"pos": Court.bench_marker(0, 0), "yaw": 0.0, "gk": false, "idx": 7, "bench": true, "slot": 0},
		{"pos": Court.bench_marker(0, 1), "yaw": 0.0, "gk": false, "idx": 8, "bench": true, "slot": 1},
		{"pos": Court.bench_marker(0, 2), "yaw": 0.0, "gk": true, "idx": 9, "bench": true, "slot": 2},
	]
	# Away default spawn = defensive wall just outside own 6 m (z≈+12.4).
	# Lanes match Formations absolute X (LW negative, RW positive).
	var away_spots: Array = [
		{"pos": Vector3(0, 0, 17.5), "yaw": PI, "gk": true, "idx": 0},
		{"pos": Vector3(-6.2, 0, 12.4), "yaw": PI, "gk": false, "idx": 1}, # LW
		{"pos": Vector3(-3.6, 0, 12.4), "yaw": PI, "gk": false, "idx": 2}, # LB
		{"pos": Vector3(-1.1, 0, 12.4), "yaw": PI, "gk": false, "idx": 3}, # CB
		{"pos": Vector3(3.6, 0, 12.4), "yaw": PI, "gk": false, "idx": 4}, # RB
		{"pos": Vector3(6.2, 0, 12.4), "yaw": PI, "gk": false, "idx": 5}, # RW
		{"pos": Vector3(1.1, 0, 12.4), "yaw": PI, "gk": false, "idx": 6}, # Pivot
		{"pos": Court.bench_marker(1, 0), "yaw": PI, "gk": false, "idx": 7, "bench": true, "slot": 0},
		{"pos": Court.bench_marker(1, 1), "yaw": PI, "gk": false, "idx": 8, "bench": true, "slot": 1},
		{"pos": Court.bench_marker(1, 2), "yaw": PI, "gk": true, "idx": 9, "bench": true, "slot": 2},
	]
	for spot in home_spots:
		spawn_player(home_root, 0, home_color, spot, player_scene)
	for spot in away_spots:
		spawn_player(away_root, 1, away_color, spot, player_scene)


func spawn_player(
	parent: Node,
	team_id: int,
	color: Color,
	spot: Dictionary,
	player_scene: PackedScene
) -> void:
	var p := player_scene.instantiate() as Player
	p.team_id = team_id
	p.is_goalkeeper = spot["gk"]
	p.player_index = spot["idx"]
	p.on_bench = bool(spot.get("bench", false))
	p.bench_slot = int(spot.get("slot", maxi(0, int(spot["idx"]) - 7)))
	p.body_color = color.darkened(0.15) if spot["gk"] else color
	p.roster_name = sandbox_name(team_id, int(spot["idx"]), bool(spot["gk"]))
	# Arch §9: static definition Resource vs live runtime on the node.
	p.definition = PlayerDefinition.sandbox_for(
		team_id, int(spot["idx"]), bool(spot["gk"]), p.roster_name
	)
	var kind := "GK" if spot["gk"] else ("BN" if p.on_bench else "OF")
	p.name = "%s_%s%d" % [
		"Home" if team_id == 0 else "Away",
		kind,
		spot["idx"] + 1
	]
	parent.add_child(p)
	p.global_position = spot["pos"]
	p.rotation.y = spot["yaw"]
	p.start_position = spot["pos"]
	p.start_yaw = spot["yaw"]
	if p.on_bench:
		p.rotation.y = Court.bench_yaw(team_id)
		p.start_yaw = p.rotation.y
		p.ai_enabled = false
		p.visible = true
