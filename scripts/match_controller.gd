extends Node3D
class_name MatchController

## Routes input, possession, team switch, scoring, kickoff, AI, Phase 2–5
## rules/tactics/presentation, Phase D contact / 7 m / exclusion, Phase E shapes,
## Phase G sim depth (7-man roster, stamina, dead-ball substitutions),
## Wave 7 closure: GK sub, remap/help, career/training lite, audio, hotseat.
## Lifecycle/clock/events: match-scoped MatchSimulation (Arch §3 / §10) — not an autoload.
## Bookkeeping: MatchPlayState + PlayerRegistry + thin BallState (SIM-005 / Arch §3/§11).
## Actions: match-scoped ActionPipeline (Arch §7 / TEC-005) — Input→Context→Validate.
## AI: match-scoped TacticalCoordinator stub (Arch §8) — formation/role intentions.

enum AimMode { FACE, MOUSE_COURT }
## Mirrors MatchSimulation.MatchState for smoke / callers (same ordinal values).
enum MatchState { PRE_KICKOFF, LIVE, GOAL_PAUSE, PERIOD_BREAK, MATCH_OVER, RULE_RESTART }

const SHOOT_IMPULSE := 16.0 ## Fallback / legacy tap strength (charge system preferred).
const GOAL_PAUSE_DELAY := 1.25
const GOAL_SLOWMO_SCALE := 0.38
const KICKOFF_FREEZE := 0.55
const RESTART_FREEZE := 0.5
const PERIOD_BREAK_DELAY := 1.7
const BLOCK_TRACE_LEN := 9.5
## Soft-pass impulse band (kept in sync with PassCraft.IMPULSE_*).
const PASS_IMPULSE_MIN := 8.5
const PASS_IMPULSE_MAX := 13.0
## Core-loop feel: free ball / stalled attack soft-lock guards (R4.1).
const LOOP_FREE_BALL_S := 3.6
const LOOP_STALL_NO_PROGRESS_S := 6.5
const LOOP_STALL_MIN_POSSESSION_S := 4.5
const LOOP_PROGRESS_EPS_M := 0.85

@export var home_team_path: NodePath
@export var away_team_path: NodePath
@export var ball_path: NodePath
@export var camera_rig_path: NodePath
@export var hud_path: NodePath
@export var player_scene: PackedScene
## Sandbox default: 2 minutes per half. Raise toward 1800 for full IHF halves later.
@export var period_length_seconds: float = 120.0
@export var periods_total: int = 2
## Phase D: 2-min exclusion lite duration (match-clock seconds). Tunable.
@export var exclusion_seconds: float = 120.0
## When true, clear-chance → 7 m also benches the fouler for exclusion_seconds.
@export var exclusion_on_seven_m: bool = true
## Wave 4: soft auto-dribble near 3 s / last step when legal (never double-dribble).
@export var auto_dribble_assist: bool = true
## Metres per second on the goal mouth for full stick deflection while charging.
@export var shoot_aim_stick_speed: float = 2.4
## Metres per pixel of mouse motion on the goal mouth while charging.
@export var shoot_aim_mouse_sens: float = 0.012

var aim_mode: AimMode = AimMode.FACE
var controlled_player: Player = null
var controlled_team_id: int = 0
## Match-scoped simulation coordinator (lifecycle, clock, typed event log).
var simulation: MatchSimulation
## SIM-005 MatchState bookkeeping (possession / restart / 7 m flags).
var play_state: MatchPlayState
## Home/Away roster + bench lookup helpers.
var registry: PlayerRegistry
## Thin Free/Held/InFlight facade over Ball.carrier (no physics rewrite).
var ball_state: BallState
## Contextual action pipeline (pass/shoot/jump/dribble gate for human + AI).
var actions: ActionPipeline
## Thin Team AI Director / Tactical Coordinator (Arch §8.3–8.4 / TEC-007).
var tactics: TacticalCoordinator
## CTRL-008 lite: avoid spamming the same reject banner while a button is held.
var _action_feedback_cd: float = 0.0
var _action_feedback_last_code: String = ""
## Forwarded to MatchSimulation so existing callers / smoke keep working.
var score_home: int:
	get:
		return simulation.score_home if simulation else 0
	set(value):
		if simulation:
			simulation.score_home = value
var score_away: int:
	get:
		return simulation.score_away if simulation else 0
	set(value):
		if simulation:
			simulation.score_away = value
var current_period: int:
	get:
		return simulation.current_period if simulation else 1
	set(value):
		if simulation:
			simulation.current_period = value
var clock_remaining: float:
	get:
		return simulation.clock_remaining if simulation else 0.0
	set(value):
		if simulation:
			simulation.clock_remaining = value
var match_state: MatchState:
	get:
		return simulation.match_state as MatchState if simulation else MatchState.PRE_KICKOFF
	set(value):
		if simulation:
			simulation.set_match_state(value as MatchSimulation.MatchState)
## Forwarded to PlayerRegistry (smoke / callers keep `_home_players` / `_away_players`).
var _home_players: Array[Player]:
	get:
		return registry.home if registry else ([] as Array[Player])
	set(value):
		if registry:
			registry.home = value
var _away_players: Array[Player]:
	get:
		return registry.away if registry else ([] as Array[Player])
	set(value):
		if registry:
			registry.away = value
## Last team that possessed the ball — camera stays behind them while the ball is free.
var _attack_team_id: int:
	get:
		return play_state.attack_team_id if play_state else 0
	set(value):
		if play_state:
			play_state.attack_team_id = value
var _pending_kickoff_team: int:
	get:
		return play_state.pending_kickoff_team if play_state else 0
	set(value):
		if play_state:
			play_state.pending_kickoff_team = value
var rules: HandballRules = HandballRules.new()
## Phase E: Home shape presets (player toggles). Away AI picks by score/time.
## Int defaults match Formations.AttackShape.WIDE / DefenseShape.FLAT.
var home_attack_shape: int = 0
var home_defense_shape: int = 0
var away_attack_shape: int = 0
var away_defense_shape: int = 0
## Phase G: selected bench index into the team's bench list (for sub UI).
var _bench_select_i: int = 0
## Set when rules emit step_taken so the HUD can pulse once.
var _steps_hud_pulse: bool = false
## Phase 3 charge-to-shoot.
var _charging: bool = false
var _charge_held_s: float = 0.0
## After a pass steals the hold, ignore shoot until the shoot action is released.
var _pass_suppress_shoot: bool = false
## While charging: aim point on the attacked goal plane (stick / mouse move the crosshair).
var _shoot_goal_aim: Vector3 = Vector3.ZERO
var _shoot_goal_aim_active: bool = false
## Accumulated mouse motion while charging (applied in physics; does not affect shoot release).
var _shoot_aim_mouse_delta: Vector2 = Vector2.ZERO
## Pass soft-lock: stick to last good teammate while they stay roughly in the aim cone.
var _pass_soft_lock: Player = null
var _block_trace: BlockTrace
## Wave 4: live 7 m ready window (taker must shoot before limit) — on MatchPlayState.
var _seven_m_live: bool:
	get:
		return play_state.seven_m_live if play_state else false
	set(value):
		if play_state:
			play_state.seven_m_live = value
var _seven_m_timer: float:
	get:
		return play_state.seven_m_timer if play_state else 0.0
	set(value):
		if play_state:
			play_state.seven_m_timer = value
var _seven_m_award_team: int:
	get:
		return play_state.seven_m_award_team if play_state else 0
	set(value):
		if play_state:
			play_state.seven_m_award_team = value
## R3.1: HUD + floor ring while ~3 m wall / hold-back applies (clears after throw).
var _wall_cue_active: bool = false
var _wall_cue_spot: Vector3 = Vector3.ZERO
var _wall_cue_gap: float = 3.2
var _wall_cue_award_team: int = 0
var _wall_cue_ring: MeshInstance3D
var _wall_cue_mat: StandardMaterial3D
## Core-loop soft-lock tracking (free ball / dead attack).
var _loop_free_ball_t: float = 0.0
var _loop_attack_team: int = -1
var _loop_attack_t: float = 0.0
var _loop_best_progress: float = -INF
var _loop_no_progress_t: float = 0.0
## Esc help / remap / meta menu.
var _help_open: bool = false
var _remap_waiting: bool = false
var _remap_action_i: int = 0
var _match_audio: MatchAudio
## Away hotseat control (local 2P substitute for online).
var away_controlled_player: Player = null

@onready var _home_root: Node = get_node(home_team_path)
@onready var _away_root: Node = get_node(away_team_path)
@onready var ball: Ball = get_node(ball_path)
@onready var camera_rig: CameraRig = get_node(camera_rig_path)
@onready var hud: CanvasLayer = get_node(hud_path)


func _init() -> void:
	# Create before property access; added to the tree in _ready (not an autoload).
	simulation = MatchSimulation.new()
	play_state = MatchPlayState.new()
	registry = PlayerRegistry.new()
	ball_state = BallState.new()
	actions = ActionPipeline.new()
	tactics = TacticalCoordinator.new()


func _ready() -> void:
	MetaMode.load_career()
	InputSettings.load_remaps()
	if simulation.get_parent() == null:
		simulation.name = "MatchSimulation"
		add_child(simulation)
	simulation.configure(period_length_seconds, periods_total)
	if play_state == null:
		play_state = MatchPlayState.new()
	if registry == null:
		registry = PlayerRegistry.new()
	if ball_state == null:
		ball_state = BallState.new()
	if actions == null:
		actions = ActionPipeline.new()
	if tactics == null:
		tactics = TacticalCoordinator.new()
	if not actions.action_evaluated.is_connected(_on_action_evaluated):
		actions.action_evaluated.connect(_on_action_evaluated)
	_spawn_roster()
	_collect_players()
	ball_state.bind(ball)
	_wire_goals()
	_wire_rules()
	_wire_save_events()
	_configure_ai()
	_setup_block_trace()
	_setup_match_audio()
	camera_rig.setup(ball, true)
	_refresh_hud()
	_sync_team_shapes()
	_update_meta_hud()
	print(
		"MyHandball ready. Period=%ds x%d. Roster 7+3 (2 OF + GK bench). Esc help/remap. Mode=%s. Sim=%s."
		% [int(period_length_seconds), periods_total, MetaMode.mode_label(), simulation.match_id]
	)
	var user_args := OS.get_cmdline_user_args()
	if "--smoke" in user_args:
		var smoke := load("res://scripts/smoke_test.gd") as GDScript
		var node := Node.new()
		node.set_script(smoke)
		add_child(node)
		return
	if "--screenshot-demo" in user_args:
		var demo := load("res://scripts/screenshot_demo.gd") as GDScript
		var dn := Node.new()
		dn.set_script(demo)
		add_child(dn)
		return
	if "--screenshot-steps" in user_args:
		# Kickoff first so roster / controlled player exist, then capture Steps HUD.
		await _run_kickoff(0, "Kickoff")
		var steps_shot := load("res://scripts/screenshot_steps_hud.gd") as GDScript
		var sn_steps := Node.new()
		sn_steps.set_script(steps_shot)
		add_child(sn_steps)
		return
	if "--screenshot-phase3" in user_args:
		await _run_kickoff(0, "Kickoff")
		var p3_shot := load("res://scripts/screenshot_phase3.gd") as GDScript
		var sn_p3 := Node.new()
		sn_p3.set_script(p3_shot)
		add_child(sn_p3)
		return
	if "--screenshot-phase4" in user_args:
		await _run_kickoff(0, "Kickoff")
		var p4_shot := load("res://scripts/screenshot_phase4.gd") as GDScript
		var sn_p4 := Node.new()
		sn_p4.set_script(p4_shot)
		add_child(sn_p4)
		return
	if "--screenshot-phase5" in user_args:
		await _run_kickoff(0, "Kickoff")
		var p5_shot := load("res://scripts/screenshot_phase5.gd") as GDScript
		var sn_p5 := Node.new()
		sn_p5.set_script(p5_shot)
		add_child(sn_p5)
		return
	if "--screenshot-camera-feel" in user_args:
		await _run_kickoff(0, "Kickoff")
		var cam_shot := load("res://scripts/screenshot_camera_feel.gd") as GDScript
		var sn_cam := Node.new()
		sn_cam.set_script(cam_shot)
		add_child(sn_cam)
		return
	if "--screenshot" in user_args:
		# Kickoff first so the HUD clock/score are on screen, then capture.
		await _run_kickoff(0, "Kickoff")
		var shot := load("res://scripts/screenshot_once.gd") as GDScript
		var sn := Node.new()
		sn.set_script(shot)
		add_child(sn)
		return
	# Menu → Training: same drill as Esc → T (after roster exists).
	if SceneManager.consume_pending_training():
		_start_training_drill()
		return
	# Normal play: opening kickoff (home).
	await _run_kickoff(0, "Kickoff")


func _setup_match_audio() -> void:
	_match_audio = MatchAudio.new()
	_match_audio.name = "MatchAudio"
	add_child(_match_audio)


func _spawn_roster() -> void:
	if player_scene == null:
		player_scene = load("res://scenes/actors/player.tscn") as PackedScene
	# Home attacks +Z. Full 7 on court + bench: 2 outfield + 1 reserve GK (§10 / R4.10).
	# Spawn mirrors kickoff feel: Home offense pre-mid; Away defense on own 6 m wall.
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
		_spawn_player(_home_root, 0, home_color, spot)
	for spot in away_spots:
		_spawn_player(_away_root, 1, away_color, spot)


func _spawn_player(parent: Node, team_id: int, color: Color, spot: Dictionary) -> void:
	var p := player_scene.instantiate() as Player
	p.team_id = team_id
	p.is_goalkeeper = spot["gk"]
	p.player_index = spot["idx"]
	p.on_bench = bool(spot.get("bench", false))
	p.bench_slot = int(spot.get("slot", maxi(0, int(spot["idx"]) - 7)))
	p.body_color = color.darkened(0.15) if spot["gk"] else color
	p.roster_name = _sandbox_roster_name(team_id, int(spot["idx"]), bool(spot["gk"]))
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


## Sandbox first names by roster slot (indicator uses these when present).
func _sandbox_roster_name(team_id: int, idx: int, is_gk: bool) -> String:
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


func _configure_ai() -> void:
	if tactics == null:
		tactics = TacticalCoordinator.new()
	for p in _home_players:
		p.match_ball = ball
		p.actions = actions
		p.tactics = tactics
		# Phase 4/G: uncontrolled on-court home teammates hold formation slots.
		p.ai_enabled = (not p.excluded) and (not p.on_bench) and p != controlled_player
	for p in _away_players:
		p.match_ball = ball
		p.actions = actions
		p.tactics = tactics
		p.ai_enabled = (
			(not p.excluded)
			and (not p.on_bench)
			and p != away_controlled_player
		)


func _refresh_home_ai() -> void:
	for p in _home_players:
		p.ai_enabled = (not p.excluded) and (not p.on_bench) and p != controlled_player
		p.match_ball = ball
		p.actions = actions
		p.tactics = tactics
	# Hotseat Away stays human (P2) — never re-enable their AI from Home refresh.
	if away_controlled_player and MetaMode.hotseat_enabled:
		away_controlled_player.ai_enabled = false
		if away_controlled_player.has_method("set_human_pad"):
			away_controlled_player.set_human_pad(2)


func _wire_rules() -> void:
	ball.picked_up.connect(_on_ball_picked_up)
	ball.released.connect(_on_ball_released)
	rules.rule_warning.connect(_on_rule_warning)
	rules.rule_violation.connect(_on_rule_violation)
	rules.step_taken.connect(_on_step_taken)
	if rules.has_signal("foot_planted"):
		rules.foot_planted.connect(_on_foot_planted)
	for p in _all_players():
		if not p.block_attempted.is_connected(_on_block_attempted):
			p.block_attempted.connect(_on_block_attempted)


## Arch §10 / SIM-006: GK save outcomes feed the typed event log.
func _wire_save_events() -> void:
	for p in _all_players():
		if p.is_goalkeeper and not p.save_resolved.is_connected(_on_save_resolved):
			p.save_resolved.connect(_on_save_resolved.bind(p))


func _on_save_resolved(caught: bool, gk: Player) -> void:
	if simulation == null or gk == null:
		return
	simulation.record_save(gk, caught, gk.global_position)


func _setup_block_trace() -> void:
	_block_trace = BlockTrace.new()
	_block_trace.name = "BlockTrace"
	add_child(_block_trace)


func _unhandled_input(event: InputEvent) -> void:
	# Help / remap overlay (Esc or F1 / toggle_help). Works even at MATCH_OVER.
	if _help_open:
		_handle_help_input(event)
		return
	if event.is_action_pressed("toggle_help") or (
		event is InputEventKey
		and event.pressed
		and not event.echo
		and (event as InputEventKey).physical_keycode == KEY_ESCAPE
	):
		_open_help_menu()
		get_viewport().set_input_as_handled()
		return
	if match_state == MatchState.MATCH_OVER:
		return
	if event.is_action_pressed("toggle_aim_mode"):
		aim_mode = AimMode.MOUSE_COURT if aim_mode == AimMode.FACE else AimMode.FACE
		if hud and hud.has_method("set_aim_mode"):
			hud.set_aim_mode(_aim_mode_label())
		get_viewport().set_input_as_handled()
		return
	# Phase E: Home shape toggles (1 / D-pad↑ attack, 2 / D-pad↓ defense).
	if event.is_action_pressed("toggle_attack_shape"):
		_toggle_home_attack_shape()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_defense_shape"):
		_toggle_home_defense_shape()
		get_viewport().set_input_as_handled()
		return
	# Wave 6 R5.2: reset camera nudge to elevated 3/4 defaults.
	if event.is_action_pressed("camera_reset"):
		if camera_rig:
			camera_rig.reset_nudge()
		if hud and hud.has_method("flash_rule"):
			hud.flash_rule("Camera reset", "shape")
		get_viewport().set_input_as_handled()
		return
	# Wave 6 R5.3: optional toggle for wing-shot cinematic.
	if event.is_action_pressed("toggle_wing_cine"):
		if camera_rig:
			camera_rig.wing_cinematic_enabled = not camera_rig.wing_cinematic_enabled
			if not camera_rig.wing_cinematic_enabled:
				camera_rig.end_wing_cinematic(true)
				if camera_rig.has_method("end_jump_shot_slowmo"):
					camera_rig.end_jump_shot_slowmo(true)
			if hud and hud.has_method("flash_rule"):
				hud.flash_rule(
					"Spectacle cam %s" % ("ON" if camera_rig.wing_cinematic_enabled else "OFF"),
					"shape"
				)
		get_viewport().set_input_as_handled()
		return
	# Phase G: dead-ball substitutions (, cycle bench / . confirm).
	# Wave 3: D-pad Right / , is pass-fake while LIVE with the ball (else bench cycle).
	if event.is_action_pressed("cycle_bench"):
		if (
			match_state == MatchState.LIVE
			and controlled_player
			and controlled_player.has_ball
			and not controlled_player.is_goalkeeper
		):
			_try_fake(FakeMotion.Kind.PASS)
		else:
			_cycle_bench_select()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("confirm_sub"):
		_try_substitution()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("switch_best"):
		if match_state == MatchState.LIVE:
			_switch_to_best()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("switch_player"):
		if match_state == MatchState.LIVE:
			_cycle_teammate()
		get_viewport().set_input_as_handled()
		return
	# Wave 3 fakes — keep ball; cancel charge; never fire shot/pass.
	# Dive (C/B) on an outfielder with the ball = shot fake (GK still dives in player.gd).
	if (
		event.is_action_pressed("dive")
		and match_state == MatchState.LIVE
		and controlled_player
		and controlled_player.has_ball
		and not controlled_player.is_goalkeeper
	):
		_try_fake(FakeMotion.Kind.SHOT)
		get_viewport().set_input_as_handled()
		return
	if match_state == MatchState.LIVE and controlled_player and controlled_player.has_ball:
		if event.is_action_pressed("fake_shot"):
			_try_fake(FakeMotion.Kind.SHOT)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("fake_pass"):
			_try_fake(FakeMotion.Kind.PASS)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("fake_jab"):
			_try_fake(FakeMotion.Kind.JAB)
			get_viewport().set_input_as_handled()
			return
	# Pass first so RMB/G/RB never starts or finishes a shoot-charge.
	# Arch §7: pass intent → Context Resolver → Validator before craft.
	if event.is_action_pressed("pass_ball") and match_state == MatchState.LIVE:
		var pass_gate := _gate_action(ActionRequest.Kind.PASS, controlled_player)
		if pass_gate == null or not pass_gate.should_execute():
			get_viewport().set_input_as_handled()
			return
		_end_controlled_dribble()
		_try_pass()
		get_viewport().set_input_as_handled()
		return
	# Phase 3: hold shoot to charge, release to fire. Tap still works (min power).
	if event.is_action_pressed("shoot") and match_state == MatchState.LIVE:
		if _pass_suppress_shoot:
			get_viewport().set_input_as_handled()
			return
		var shoot_gate := _gate_action(ActionRequest.Kind.SHOOT, controlled_player)
		if shoot_gate == null or not shoot_gate.should_execute():
			get_viewport().set_input_as_handled()
			return
		_charging = true
		_charge_held_s = 0.0
		_clear_shoot_goal_aim()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_released("shoot"):
		_pass_suppress_shoot = false
		if _charging:
			if controlled_player and controlled_player.is_faking():
				_cancel_charge()
			else:
				_release_charged_shot()
			get_viewport().set_input_as_handled()
		return
	# Relative mouse aim on the goal while charging (does not consume shoot release).
	if event is InputEventMouseMotion and _charging and match_state == MatchState.LIVE:
		var motion := event as InputEventMouseMotion
		_shoot_aim_mouse_delta += motion.relative


func _physics_process(delta: float) -> void:
	if _help_open:
		_park_bench_players()
		return
	_update_camera_attack_side()
	_update_camera_nudge(delta)
	_update_shot_charge(delta)
	_update_shoot_cam_and_crosshair()
	_update_dribble_input()
	_park_bench_players()
	_update_stamina_hud()
	_update_sub_hud()
	if _action_feedback_cd > 0.0:
		_action_feedback_cd = maxf(0.0, _action_feedback_cd - delta)
	if match_state != MatchState.LIVE:
		return
	# Clock ownership lives on MatchSimulation (Arch §3).
	var period_done := simulation.tick_clock(delta)
	if hud and hud.has_method("set_clock"):
		hud.set_clock(clock_remaining)
	_tick_exclusions(delta)
	_tick_seven_m_ready(delta)
	_tick_wall_cue()
	_tick_core_loop_guards(delta)
	_update_away_shapes()
	_update_rules_hud()
	_update_shot_hud()
	_update_shapes_hud()
	# Phase D: shoot charge counts as windup for contact fouls near the arc.
	rules.set_windup(_charging and controlled_player != null and controlled_player.has_ball, true)
	if rules.tick(delta, ball, _all_players()):
		rules.set_windup(false)
		_clear_seven_m_ready()
		_clear_wall_cue()
		return
	if period_done:
		_on_period_expired()


## Wave 3: trigger a fake; cancels shoot charge so release cannot fire.
func _try_fake(kind: int) -> void:
	var p := controlled_player
	if p == null or not p.has_ball or p.is_goalkeeper:
		return
	if ball == null or ball.carrier != p:
		return
	_end_controlled_dribble()
	if _charging:
		_cancel_charge()
	_pass_suppress_shoot = true
	var aim := _aim_direction_for(p)
	if kind == FakeMotion.Kind.PASS:
		var target := _best_pass_target(p, aim)
		if target:
			aim = target.global_position - p.global_position
	elif kind == FakeMotion.Kind.JAB:
		var wish := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if wish.length_squared() > 0.04:
			aim = p.camera_relative_wish(wish)
	p.try_fake(kind, aim)
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule("Fake · %s" % FakeMotion.kind_name(kind), "fake")


func _aim_direction_for(p: Player) -> Vector3:
	if p == null:
		return Vector3.FORWARD
	# Reuse shot/pass aim so fakes match face vs mouse mode.
	if p == controlled_player:
		var aim := _compute_aim(false)
		if aim.length_squared() > 0.01:
			return aim
	return p.face_direction()


## Hold `dribble` (V / R3) while possessing to bounce; release gathers (new steps + 3 s).
## Wave 4: soft auto-start near 3 s / last step when legal (HUD still readable).
## Arch §7: dribble intent gated through ActionPipeline before rules.try_begin_dribble.
func _update_dribble_input() -> void:
	if match_state != MatchState.LIVE:
		_end_controlled_dribble()
		return
	_try_soft_auto_dribble()
	var p := controlled_player
	if p == null or ball == null:
		_end_controlled_dribble()
		return
	var want := Input.is_action_pressed("dribble")
	if want:
		# Gate start attempts (possession / GK / fake / charge → reject or noop).
		# Edge-trigger feedback when holding without possession so banners don't spam.
		if not p.dribbling:
			var edge := Input.is_action_just_pressed("dribble")
			var may_start := p.has_ball and not p.is_goalkeeper and ball.carrier == p
			if may_start or edge:
				var drib_gate := _gate_action(ActionRequest.Kind.DRIBBLE, p)
				if drib_gate == null or not drib_gate.should_execute():
					return
				if rules.try_begin_dribble(p):
					p.dribbling = true
					if p.has_method("clear_pivot_foot"):
						p.clear_pivot_foot()
				# Double-dribble violation is handled by rules → restart.
		elif rules.last_dribble_was_assist:
			# Player takes over the soft-assist stream; release will gather.
			rules.last_dribble_was_assist = false
	elif p.dribbling:
		if rules.last_dribble_was_assist:
			# Soft assist keeps bouncing until pass/shot or player takeover.
			pass
		else:
			_end_controlled_dribble()


## Soft assist for any live carrier (human or AI) near hold/step limits.
func _try_soft_auto_dribble() -> void:
	if not auto_dribble_assist or ball == null:
		return
	var carrier: Player = ball.carrier
	if carrier == null or carrier.is_goalkeeper or carrier.dribbling:
		return
	if _charging and carrier == controlled_player:
		return
	if carrier.has_method("is_faking") and carrier.is_faking():
		return
	if rules.try_auto_dribble_assist(carrier):
		carrier.dribbling = true
		if carrier.has_method("clear_pivot_foot"):
			carrier.clear_pivot_foot()
		_update_rules_hud()


func _end_controlled_dribble() -> void:
	var p := controlled_player
	if p == null or not p.dribbling:
		return
	p.dribbling = false
	rules.end_dribble(p)
	_sync_carrier_pivot(p)
	_update_rules_hud()


func _update_shot_charge(delta: float) -> void:
	# Clear pass→shoot latch once the shoot button is fully up.
	if _pass_suppress_shoot and not Input.is_action_pressed("shoot"):
		_pass_suppress_shoot = false
	if not _charging:
		return
	if match_state != MatchState.LIVE or controlled_player == null or not controlled_player.has_ball:
		_cancel_charge()
		return
	if _pass_suppress_shoot or controlled_player.is_faking():
		_cancel_charge()
		return
	# Keep charging while the shoot action is held (mouse / E / RT).
	if Input.is_action_pressed("shoot"):
		_charge_held_s += delta
		var lob_held := Input.is_action_pressed("lob")
		var charge_01 := ShotCraft.charge_01(_charge_held_s)
		var aim := _compute_aim(lob_held)
		controlled_player.set_shot_charge_motion(charge_01, lob_held, aim)
	else:
		# Released outside _unhandled_input (e.g. focus loss) — still fire.
		_release_charged_shot()


func _all_players() -> Array[Player]:
	if registry == null:
		return []
	return registry.all_players()


func _collect_players() -> void:
	if registry == null:
		registry = PlayerRegistry.new()
	registry.collect(_home_root, _away_root)


func _wire_goals() -> void:
	for goal in get_tree().get_nodes_in_group("goals"):
		if goal is GoalArea:
			(goal as GoalArea).goal_scored.connect(_on_goal_scored)


func _set_controlled(player: Player) -> void:
	if controlled_player:
		controlled_player.controlled = false
		if controlled_player.has_method("set_human_pad"):
			# Keep P2 hotseat pad; only clear the previous P1.
			if controlled_player.human_pad == 1:
				controlled_player.set_human_pad(0)
		if controlled_player.has_method("set_selection_highlight"):
			controlled_player.set_selection_highlight(false)
	controlled_player = player
	controlled_team_id = player.team_id
	controlled_player.controlled = true
	if controlled_player.has_method("set_human_pad"):
		controlled_player.set_human_pad(1)
	if controlled_player.has_method("set_selection_highlight"):
		controlled_player.set_selection_highlight(true)
	_refresh_home_ai()
	_refresh_controlled_hud()


func _refresh_controlled_hud() -> void:
	if controlled_player == null or hud == null or not hud.has_method("set_controlled"):
		return
	var player := controlled_player
	var role := "GK"
	if not player.is_goalkeeper:
		var ball_x := ball.global_position.x if ball else 0.0
		role = Formations.role_label_hud(Formations.role_for(player), ball_x, false)
	var who := player.display_name() if player.has_method("display_name") else role
	hud.set_controlled("P1 %s · %s #%d (%s)" % [
		who,
		"Home" if player.team_id == 0 else "Away",
		player.player_index + 1,
		role
	])
	_update_stamina_hud()
	_update_sub_hud()


func _toggle_home_attack_shape() -> void:
	home_attack_shape = (
		Formations.AttackShape.CRASH
		if home_attack_shape == Formations.AttackShape.WIDE
		else Formations.AttackShape.WIDE
	)
	_sync_team_shapes()
	_update_shapes_hud()
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule(
			"Attack %s" % Formations.attack_shape_label(home_attack_shape as Formations.AttackShape),
			"shape"
		)
	print("Home attack shape → %s" % Formations.attack_shape_label(home_attack_shape as Formations.AttackShape))


func _toggle_home_defense_shape() -> void:
	# Wave 6 R4.7: cycle 6-0 → 5-1 → 3-2-1 → Man → 6-0.
	home_defense_shape = Formations.next_defense_shape(home_defense_shape)
	_sync_team_shapes()
	_update_shapes_hud()
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule(
			"Defense %s" % Formations.defense_shape_label(home_defense_shape as Formations.DefenseShape),
			"shape"
		)
	print("Home defense shape → %s" % Formations.defense_shape_label(home_defense_shape as Formations.DefenseShape))


## Push team shape enums onto each player so Formations slot helpers can read them.
## Intentions also live on TacticalCoordinator (Arch §8) — Formations still own slots.
func _sync_team_shapes() -> void:
	if tactics == null:
		tactics = TacticalCoordinator.new()
	tactics.sync_from_match(
		home_attack_shape, home_defense_shape, away_attack_shape, away_defense_shape
	)
	for p in _home_players:
		p.attack_shape = home_attack_shape
		p.defense_shape = home_defense_shape
		p.facing_defense_shape = away_defense_shape
		p.tactics = tactics
	for p in _away_players:
		p.attack_shape = away_attack_shape
		p.defense_shape = away_defense_shape
		p.facing_defense_shape = home_defense_shape
		p.tactics = tactics


## Away AI: score/time shape picks via TacticalCoordinator (Wave 6 3-2-1 / Man lite).
## Losing late / down 2+ still picks 5-1 (OneUp) so Phase E smoke stays stable.
func _update_away_shapes() -> void:
	var score_diff := score_away - score_home
	var time_frac := clock_remaining / maxf(period_length_seconds, 1.0)
	var pick := TacticalCoordinator.suggest_away_shapes(
		score_diff, time_frac, current_period, periods_total
	)
	var next_atk: int = int(pick.get("attack_shape", Formations.AttackShape.WIDE))
	var next_def: int = int(pick.get("defense_shape", Formations.DefenseShape.FLAT))
	if next_atk != away_attack_shape or next_def != away_defense_shape:
		away_attack_shape = next_atk
		away_defense_shape = next_def
		_sync_team_shapes()


func _update_shapes_hud() -> void:
	if hud == null:
		return
	_refresh_controlled_hud()
	if hud.has_method("set_shapes_status"):
		hud.set_shapes_status(
			Formations.attack_shape_label(home_attack_shape as Formations.AttackShape),
			Formations.defense_shape_label(home_defense_shape as Formations.DefenseShape)
		)


func _cycle_teammate() -> void:
	var roster := _on_court_players(controlled_team_id)
	if roster.size() < 2:
		return
	# Cycle: next on-court index (wrap), skipping excluded players.
	var start_i := 0
	for i in range(roster.size()):
		if roster[i] == controlled_player:
			start_i = i
			break
	for step in range(1, roster.size() + 1):
		var next_i := (start_i + step) % roster.size()
		if roster[next_i].excluded:
			continue
		_set_controlled(roster[next_i])
		return


## Switch-to-best: ball nearest / open receiver / best defender (Phase 4).
func _switch_to_best() -> void:
	var roster := _on_court_players(controlled_team_id)
	if roster.size() < 2:
		return
	var best: Player = null
	var best_score := -INF
	for p in roster:
		if p == controlled_player:
			continue
		var s := Formations.switch_score(p, controlled_player, ball, _attack_team_id)
		if s > best_score:
			best_score = s
			best = p
	if best:
		_set_controlled(best)


func _on_court_players(team_id: int) -> Array[Player]:
	if registry == null:
		return []
	return registry.on_court(team_id)


func _bench_players(team_id: int) -> Array[Player]:
	if registry == null:
		return []
	return registry.bench(team_id)


## Bench candidates matching the controlled player's GK/outfield role (R4.10).
## Sorted freshest-first so stamina influences sub value (R4.10 / R4.11).
func _bench_candidates_for_sub(team_id: int, want_gk: bool) -> Array[Player]:
	if registry == null:
		return []
	return registry.bench_candidates_for_sub(team_id, want_gk)


func _can_substitute_now() -> bool:
	# Dead ball / whistle windows only (Phase G first slice).
	return match_state in [
		MatchState.PRE_KICKOFF,
		MatchState.GOAL_PAUSE,
		MatchState.PERIOD_BREAK,
		MatchState.RULE_RESTART,
	]


func _cycle_bench_select() -> void:
	var want_gk := controlled_player != null and controlled_player.is_goalkeeper
	var bench := _bench_candidates_for_sub(controlled_team_id, want_gk)
	if bench.is_empty():
		_bench_select_i = 0
		_update_sub_hud()
		return
	_bench_select_i = (_bench_select_i + 1) % bench.size()
	_update_sub_hud()
	if hud and hud.has_method("flash_rule"):
		var pick := bench[_bench_select_i]
		var stam := int(round(pick.stamina_01() * 100.0))
		var kind := "GK" if pick.is_goalkeeper else "OF"
		hud.flash_rule("Bench → %s #%d · %d%%" % [kind, pick.player_index + 1, stam], "sub")


func _selected_bench_player() -> Player:
	var want_gk := controlled_player != null and controlled_player.is_goalkeeper
	var bench := _bench_candidates_for_sub(controlled_team_id, want_gk)
	if bench.is_empty():
		return null
	_bench_select_i = clampi(_bench_select_i, 0, bench.size() - 1)
	return bench[_bench_select_i]


## Swap controlled on-court player with matching bench (OF↔OF or GK↔GK). Dead ball only.
func _try_substitution() -> void:
	if not _can_substitute_now():
		if hud and hud.has_method("flash_rule"):
			hud.flash_rule("Subs only on whistle", "sub")
		return
	var outgoing := controlled_player
	if outgoing == null or outgoing.on_bench or outgoing.excluded:
		if hud and hud.has_method("flash_rule"):
			hud.flash_rule("Select a player to sub out", "sub")
		return
	if outgoing.has_ball:
		if hud and hud.has_method("flash_rule"):
			hud.flash_rule("Can't sub the ball carrier", "sub")
		return
	var incoming := _selected_bench_player()
	if incoming == null:
		if hud and hud.has_method("flash_rule"):
			hud.flash_rule(
				"No reserve GK" if outgoing.is_goalkeeper else "No bench outfielder",
				"sub"
			)
		return
	if incoming.is_goalkeeper != outgoing.is_goalkeeper:
		if hud and hud.has_method("flash_rule"):
			hud.flash_rule("GK subs only with reserve GK", "sub")
		return
	_swap_players_for_sub(outgoing, incoming)
	if simulation:
		simulation.record_substitution(outgoing, incoming)
	if hud and hud.has_method("flash_rule"):
		var role_txt := (
			"GK" if incoming.is_goalkeeper
			else Formations.role_label(Formations.role_for(incoming))
		)
		hud.flash_rule(
			"SUB %s ↔ #%d (%d%%)"
			% [role_txt, incoming.player_index + 1, int(round(incoming.stamina_01() * 100.0))],
			"sub"
		)
	print(
		"SUB: %s off, %s on (role idx %d, gk=%s)"
		% [outgoing.name, incoming.name, incoming.player_index, str(incoming.is_goalkeeper)]
	)


func _swap_players_for_sub(outgoing: Player, incoming: Player) -> void:
	var out_idx := outgoing.player_index
	var out_pos := outgoing.global_position
	var out_start := outgoing.start_position
	var out_yaw := outgoing.rotation.y
	var out_start_yaw := outgoing.start_yaw
	var out_was_gk := outgoing.is_goalkeeper
	var in_slot := incoming.bench_slot
	var in_idx := incoming.player_index
	var in_was_gk := incoming.is_goalkeeper

	# Outgoing → bench (keeps a high bench index for identity; role rides with index swap).
	outgoing.on_bench = true
	outgoing.player_index = in_idx
	outgoing.bench_slot = in_slot
	outgoing.is_goalkeeper = in_was_gk
	outgoing.ai_enabled = false
	outgoing.controlled = false
	outgoing.velocity = Vector3.ZERO
	outgoing.global_position = Court.bench_marker(outgoing.team_id, in_slot)
	outgoing.rotation.y = Court.bench_yaw(outgoing.team_id)
	outgoing.start_position = outgoing.global_position
	outgoing.start_yaw = outgoing.rotation.y

	# Incoming inherits the court role / slot / GK flag.
	incoming.on_bench = false
	incoming.player_index = out_idx
	incoming.bench_slot = 0
	incoming.is_goalkeeper = out_was_gk
	incoming.global_position = out_pos
	incoming.start_position = out_start
	incoming.start_yaw = out_start_yaw
	incoming.rotation.y = out_yaw
	incoming.velocity = Vector3.ZERO
	incoming.attack_shape = outgoing.attack_shape
	incoming.defense_shape = outgoing.defense_shape
	incoming.facing_defense_shape = outgoing.facing_defense_shape
	_set_controlled(incoming)
	_configure_ai()
	_park_bench_players()
	_update_sub_hud()


func _park_bench_players() -> void:
	for p in _all_players():
		if not p.on_bench:
			continue
		if p.excluded:
			continue
		p.global_position = Court.bench_marker(p.team_id, maxi(0, p.bench_slot))
		p.rotation.y = Court.bench_yaw(p.team_id)
		p.velocity = Vector3.ZERO
		p.ai_enabled = false
		p.has_ball = false
		p.dribbling = false


func _update_stamina_hud() -> void:
	if hud == null or not hud.has_method("set_stamina"):
		return
	if controlled_player == null:
		hud.set_stamina(1.0, false)
		return
	hud.set_stamina(controlled_player.stamina_01(), controlled_player.sprinting)


func _update_sub_hud() -> void:
	if hud == null or not hud.has_method("set_sub_status"):
		return
	var can_sub := _can_substitute_now()
	var want_gk := controlled_player != null and controlled_player.is_goalkeeper
	var bench := _bench_candidates_for_sub(controlled_team_id, want_gk)
	var label := ""
	if controlled_player != null and controlled_player.stamina_01() < 0.35 and can_sub:
		label = "tired — sub?"
	if not bench.is_empty():
		var pick := _selected_bench_player()
		if pick:
			var stam := int(round(pick.stamina_01() * 100.0))
			var kind := "GK" if pick.is_goalkeeper else "OF"
			label = "%s #%d %d%%" % [kind, pick.player_index + 1, stam]
	hud.set_sub_status(can_sub, label, bench.size())


func _cancel_charge() -> void:
	# Only snap shoot-cam when we actually abort a charge. Release already
	# starts a settle (or hands off to wing cine) before ball.released fires.
	var was_charging := _charging
	_charging = false
	_charge_held_s = 0.0
	_clear_shoot_goal_aim()
	if controlled_player:
		controlled_player.clear_shot_charge_motion()
	if hud and hud.has_method("set_shot_status"):
		hud.set_shot_status(0.0, false, "", false)
	if was_charging:
		_end_shoot_cam_presentation(0.0)


func _release_charged_shot() -> void:
	if not _charging:
		return
	if _pass_suppress_shoot:
		_cancel_charge()
		return
	var held := _charge_held_s
	_charging = false
	_charge_held_s = 0.0
	_try_shoot_charged(held)
	_clear_shoot_goal_aim()


func _try_shoot_charged(held_s: float) -> void:
	if controlled_player == null or not controlled_player.has_ball:
		if hud and hud.has_method("set_shot_status"):
			hud.set_shot_status(0.0, false, "", false)
		_end_shoot_cam_presentation(0.0)
		return
	var charge := ShotCraft.charge_01(held_s)
	var lob := Input.is_action_pressed("lob")
	var aim := _compute_aim(lob)
	var wing := ThrowMotion.is_wing_finish_context(controlled_player)
	# Goal-plane aim (stick/mouse while charging) already encodes wing seed; don't re-warp.
	if wing and not _shoot_goal_aim_active:
		aim = ThrowMotion.wing_aim_assist(controlled_player, aim)
	var from := controlled_player.global_position + Vector3(0, 1.2, 0)
	# Soft goal-mouth assist — stronger with charge / shoot-cam crosshair (playtest: less sideways/over).
	if not lob:
		aim = ShotCraft.goal_mouth_assist(
			from,
			aim,
			controlled_player.team_id,
			charge,
			_shoot_goal_aim_active
		)
	var jump_q := ShotCraft.jump_shot_quality(controlled_player)
	var impulse := ShotCraft.impulse_for_charge(charge, lob)
	var timed := ShotCraft.apply_jump_timing(aim, impulse, jump_q)
	aim = timed["aim"]
	impulse = timed["impulse"]
	# Phase F: timed sweet window stacks a small bonus on top of height sweet.
	if controlled_player.jump_shot_active:
		impulse = ShotCraft.apply_window_bonus(impulse, jump_q, controlled_player.jump_shot_air_s)
	# Phase G: low stamina softens accuracy (lateral scatter) and impulse slightly.
	# PLY-002: definition shooting/composure also nudge scatter (impulse scales in try_shoot).
	var acc := controlled_player.stamina_accuracy_mul()
	acc *= controlled_player.attr_shooting_accuracy_mul()
	if acc < 0.98:
		var scatter := (1.0 - acc) * 0.12
		aim += Vector3(
			randf_range(-scatter, scatter),
			randf_range(-scatter * 0.18, scatter * 0.12),
			randf_range(-scatter * 0.35, scatter * 0.35)
		)
		aim = aim.normalized()
		impulse *= lerpf(0.88, 1.0, acc)
	# Re-pull mildly after scatter so charged / crosshair shots stay skillful-but-fair.
	if not lob and charge >= 0.35:
		aim = ShotCraft.goal_mouth_assist(
			from,
			aim,
			controlled_player.team_id,
			charge * 0.55,
			_shoot_goal_aim_active
		)
	var up := ShotCraft.release_up_bias(lob, _shoot_goal_aim_active, jump_q)
	var meta := {
		"charge": charge,
		"lob": lob,
		"jump_quality": jump_q,
		"impulse": impulse,
		"jump_shot": controlled_player.jump_shot_active,
		"jump_air_s": controlled_player.jump_shot_air_s,
		"jump_phase": controlled_player.jump_shot_phase,
		"stamina": controlled_player.stamina_01(),
		"wing_shot": wing,
		"goal_assist": not lob,
	}
	var was_jump_shot := bool(meta.get("jump_shot", false)) or jump_q >= 0
	if controlled_player.try_shoot(aim, impulse, ball, up, meta):
		_spawn_shot_trace(from, aim, lob, jump_q)
		# Nearby defending outfield raise hands for the contest window.
		_nudge_defenders_to_block(controlled_player.team_id, from, aim)
		# Shoot cam: wing finishes hand off to wing cinematic; jump shot gets short slow-mo.
		if wing and camera_rig:
			_end_shoot_cam_presentation(0.0)
			camera_rig.trigger_wing_cinematic()
		else:
			_end_shoot_cam_presentation(0.55 if was_jump_shot else 0.42)
			if was_jump_shot and camera_rig and camera_rig.has_method("trigger_jump_shot_slowmo"):
				camera_rig.trigger_jump_shot_slowmo()
	else:
		_end_shoot_cam_presentation(0.0)
	if hud and hud.has_method("set_shot_status"):
		hud.set_shot_status(0.0, false, "", false)


## Instant tap path used by smoke / scripts (full mid charge, flat).
func _try_shoot() -> void:
	_try_shoot_charged(ShotCraft.CHARGE_TIME_S * 0.55)


## Arch §7 world snapshot for Context Resolver (shared human path).
func _action_world(extra: Dictionary = {}) -> Dictionary:
	var world := {
		"match_live": match_state == MatchState.LIVE,
		"ball": ball,
		"charging": _charging,
		"source": ActionRequest.Source.HUMAN,
		"sim_time_s": simulation.sim_elapsed_s if simulation else 0.0,
	}
	for k in extra:
		world[k] = extra[k]
	return world


## Evaluate intent through ActionPipeline; returns null if pipeline missing.
func _gate_action(intent: int, player: Player, extra: Dictionary = {}) -> ActionResult:
	if actions == null or player == null:
		return null
	return actions.evaluate(intent, player, _action_world(extra))


## CTRL-008 lite: surface Rejected / Delayed (and defensive no-ball) on HUD.
func _on_action_evaluated(result: ActionResult) -> void:
	if result == null or result.request == null:
		return
	if result.request.source != ActionRequest.Source.HUMAN:
		return
	if hud == null or not hud.has_method("flash_action_feedback"):
		return
	# Accepted offense craft stays silent — existing pass/shoot feel owns feedback.
	if result.is_accepted() and result.should_execute():
		return
	var code := result.reason_code
	if code == _action_feedback_last_code and _action_feedback_cd > 0.0:
		return
	_action_feedback_last_code = code
	_action_feedback_cd = 0.55
	hud.flash_action_feedback(result)


## Soft pass to best teammate in the aim cone (light lead assist). Never fires a shot.
## Pass types: flat (default) · bounce (hold B / D-pad Left) · lob (hold F / LT).
func _try_pass() -> void:
	if controlled_player == null or not controlled_player.has_ball:
		return
	# Harden vs shoot-charge: cancel power hold and suppress shoot until release.
	if _charging:
		_cancel_charge()
	_pass_suppress_shoot = true
	# Phase D: pass act can still draw a contact foul near 6–9 m (FT, not 7 m).
	if rules.probe_pass_act_contact(ball, _all_players()):
		return
	var lob_held := Input.is_action_pressed("lob")
	var bounce_held := Input.is_action_pressed("bounce_pass")
	var pass_type := PassCraft.resolve_pass_type(lob_held, bounce_held)
	var aim_hint := _compute_aim(pass_type == PassCraft.PassType.LOB)
	aim_hint.y = 0.0
	if aim_hint.length_squared() < 0.01:
		aim_hint = controlled_player.face_direction()
		aim_hint.y = 0.0
	var target := _best_pass_target(controlled_player, aim_hint)
	if target:
		_pass_soft_lock = target
		controlled_player.try_pass_to(target, ball, -1.0, aim_hint, pass_type)
		return
	_pass_soft_lock = null
	# No open mate in cone — soft toss along aim so the action never feels dead.
	var toss := aim_hint.normalized()
	var loft := PassCraft.LOFT_MIN + 0.04
	match pass_type:
		PassCraft.PassType.LOB:
			toss.y = 0.35
			loft = PassCraft.LOB_LOFT_MIN
		PassCraft.PassType.BOUNCE:
			toss.y = -0.35
			loft = 0.0
		_:
			toss.y = 0.12
	toss = toss.normalized()
	controlled_player.try_shoot(
		toss,
		PASS_IMPULSE_MIN + 0.5,
		ball,
		loft,
		{"pass": true, "charge": 0.25, "pass_type": pass_type}
	)


func _best_pass_target(passer: Player, aim_hint: Vector3 = Vector3.ZERO) -> Player:
	if passer == null:
		return null
	var roster := _on_court_players(passer.team_id)
	var aim := aim_hint
	if aim.length_squared() < 0.01:
		aim = passer.face_direction()
	# Soft-lock only sticks while still roughly in the wider cone.
	var lock: Player = _pass_soft_lock
	if lock != null:
		if (
			lock.team_id != passer.team_id
			or lock.on_bench
			or lock.excluded
			or lock.match_frozen
			or lock == passer
		):
			lock = null
			_pass_soft_lock = null
	var best := PassCraft.best_in_cone(passer, roster, aim, passer.team_id, lock)
	if best != null:
		_pass_soft_lock = best as Player
	return best as Player


func _compute_aim(lob: bool = false) -> Vector3:
	# While charging with a goal-plane aim point, that is the primary shot aim.
	if _shoot_goal_aim_active and controlled_player != null:
		var from_g: Vector3 = controlled_player.global_position + Vector3(0, 1.2, 0)
		var target_g := _shoot_goal_aim
		if lob:
			target_g.y = minf(target_g.y + 0.45, Court.GOAL_HEIGHT - 0.05)
		var dir_g: Vector3 = target_g - from_g
		if dir_g.length_squared() > 0.01:
			return dir_g.normalized()
	if aim_mode == AimMode.MOUSE_COURT:
		var hit: Variant = _mouse_on_court()
		if typeof(hit) == TYPE_VECTOR3:
			var target: Vector3 = hit
			# Lob aims a bit above the court plane hit so mouse mode can float it.
			if lob:
				target.y = 2.4
			var from: Vector3 = controlled_player.global_position + Vector3(0, 1.2, 0)
			var dir: Vector3 = target - from
			if dir.length_squared() > 0.01:
				return dir.normalized()
	# Face-direction fallback / default — keep flat shots under the bar.
	var face := controlled_player.face_direction()
	face.y = 0.36 if lob else 0.06
	return face.normalized()


func _spawn_shot_trace(from: Vector3, aim: Vector3, lob: bool, jump_q: int) -> void:
	if _block_trace == null:
		return
	var contested := _shot_path_contested(from, aim, controlled_player.team_id)
	var len := BLOCK_TRACE_LEN * (0.85 if lob else 1.0)
	if jump_q == 1:
		len *= 1.05
	_block_trace.show_shot(from, aim, len, contested)


func _shot_path_contested(from: Vector3, aim: Vector3, shooter_team: int) -> bool:
	var dir := aim.normalized()
	for p in _all_players():
		if p.team_id == shooter_team or p.is_goalkeeper:
			continue
		var to_p: Vector3 = p.global_position + Vector3(0, 1.2, 0) - from
		var along := to_p.dot(dir)
		if along < 0.4 or along > BLOCK_TRACE_LEN:
			continue
		var closest := from + dir * along
		if closest.distance_to(p.global_position + Vector3(0, 1.2, 0)) < 1.35:
			return true
	# GK in the lane also counts as contested.
	var gk := _goalkeeper_for(1 - shooter_team)
	if gk:
		var to_gk: Vector3 = gk.global_position + Vector3(0, 1.0, 0) - from
		var along_g := to_gk.dot(dir)
		if along_g > 0.5 and along_g < BLOCK_TRACE_LEN + 4.0:
			var closest_g := from + dir * along_g
			if closest_g.distance_to(gk.global_position + Vector3(0, 1.0, 0)) < 2.2:
				return true
	return false


func _nudge_defenders_to_block(shooter_team: int, from: Vector3, aim: Vector3) -> void:
	var dir := aim.normalized()
	for p in _all_players():
		if p.team_id == shooter_team or p.is_goalkeeper or p.on_bench or p.excluded:
			continue
		var to_p: Vector3 = p.global_position + Vector3(0, 1.2, 0) - from
		var along := to_p.dot(dir)
		if along < 0.5 or along > 8.0:
			continue
		var closest := from + dir * along
		if closest.distance_to(p.global_position + Vector3(0, 1.2, 0)) < 1.6:
			p.raise_block(0.55)


func _on_block_attempted(blocker: Player, ball_ref: Ball, success: bool) -> void:
	if blocker:
		rules.last_touch_team_id = blocker.team_id
	if not success or _block_trace == null or ball_ref == null:
		return
	var n := ball_ref.linear_velocity
	if n.length_squared() < 0.01:
		n = Vector3.UP
	_block_trace.show_block_hit(ball_ref.global_position, n)


func _update_shot_hud() -> void:
	if hud == null or not hud.has_method("set_shot_status"):
		return
	if match_state != MatchState.LIVE or controlled_player == null or not controlled_player.has_ball:
		hud.set_shot_status(0.0, false, "", false)
		if hud.has_method("set_pass_hint"):
			hud.set_pass_hint(false)
		return
	var charge := ShotCraft.charge_01(_charge_held_s) if _charging else 0.0
	var lob := _charging and Input.is_action_pressed("lob")
	var jump_q := ShotCraft.jump_shot_quality(controlled_player)
	var jump_txt := ShotCraft.jump_label(jump_q)
	if jump_txt.is_empty() and controlled_player.jump_shot_active:
		jump_txt = ShotCraft.jump_phase_label(controlled_player.jump_shot_phase)
	# While charging, shot HUD owns the line; otherwise surface a clear PASS prompt.
	hud.set_shot_status(charge, lob, jump_txt, _charging or jump_q >= 0 or controlled_player.jump_shot_active)
	if hud.has_method("set_pass_hint"):
		var pass_type := PassCraft.resolve_pass_type(
			Input.is_action_pressed("lob"),
			Input.is_action_pressed("bounce_pass")
		)
		hud.set_pass_hint(not _charging, pass_type)


func _mouse_on_court() -> Variant:
	var cam := camera_rig.camera
	if cam == null:
		return null
	var mouse := get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(mouse)
	var ray_dir := cam.project_ray_normal(mouse)
	# Intersect y = 0 court plane
	if absf(ray_dir.y) < 0.0001:
		return null
	var t := -from.y / ray_dir.y
	if t < 0.0:
		return null
	var point: Vector3 = from + ray_dir * t
	return point


func _update_camera_attack_side() -> void:
	# Camera sits behind the team that has (or last had) the ball.
	if ball.carrier:
		_attack_team_id = ball.carrier.team_id
	camera_rig.set_attack_direction(_attack_team_id == 0)


## Wave 6 R5.2: nudge yaw / zoom / height from keys or right stick.
func _update_camera_nudge(delta: float) -> void:
	if camera_rig == null or match_state == MatchState.MATCH_OVER:
		return
	# Shoot / spectacle close-up owns the frame — don't fight it with nudge.
	if camera_rig.is_shoot_cam_active():
		return
	if camera_rig.has_method("is_jump_shot_slowmo_active") and camera_rig.is_jump_shot_slowmo_active():
		return
	var yaw := Input.get_axis("camera_yaw_left", "camera_yaw_right")
	var zoom := Input.get_axis("camera_zoom_in", "camera_zoom_out")
	var height := Input.get_axis("camera_height_down", "camera_height_up")
	# Right stick (look_*): X = yaw, Y = zoom (up = closer).
	yaw += Input.get_axis("look_left", "look_right")
	var stick_y := Input.get_axis("look_up", "look_down")
	# Stick up (negative look_down axis in Godot often) → zoom in.
	zoom += -stick_y
	if absf(yaw) < 0.08:
		yaw = 0.0
	if absf(zoom) < 0.08:
		zoom = 0.0
	if absf(height) < 0.08:
		height = 0.0
	if absf(yaw) > 0.001 or absf(zoom) > 0.001 or absf(height) > 0.001:
		camera_rig.apply_nudge_input(yaw, zoom, height, delta)


## Shoot cam + goal crosshair while charging (windup / aim). Restores after release/cancel.
## Jump-to-shoot: keep close-up + crosshair while airborne with the ball (charge or live aim).
func _update_shoot_cam_and_crosshair() -> void:
	if match_state != MatchState.LIVE or controlled_player == null:
		if hud and hud.has_method("set_goal_crosshair"):
			hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	var has_ball := controlled_player.has_ball
	var faking := controlled_player.is_faking()
	var jump_aiming := (
		has_ball
		and not faking
		and controlled_player.jump_shot_active
		and (_charging or _shoot_goal_aim_active)
	)
	var aiming := (
		has_ball
		and not faking
		and (_charging or jump_aiming)
	)
	if not aiming:
		# Reticle is aim-only; shoot-cam settle may still hold the close-up briefly.
		if hud and hud.has_method("set_goal_crosshair"):
			hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	_update_shoot_goal_aim(get_physics_process_delta_time())
	var look := _shoot_goal_aim if _shoot_goal_aim_active else _seed_shoot_goal_aim()
	if camera_rig:
		if camera_rig.is_shoot_cam_active():
			camera_rig.update_shoot_cam_look(look)
		else:
			camera_rig.begin_shoot_cam(controlled_player, look)
	_show_goal_crosshair_at(look)


## Seed / nudge the on-goal aim point from face/mouse, then stick + mouse delta.
func _update_shoot_goal_aim(delta: float) -> void:
	if controlled_player == null:
		return
	if not _shoot_goal_aim_active:
		_seed_shoot_goal_aim()
	# Right stick / look axes move the crosshair on the goal mouth (nudge is blocked).
	var stick_x := Input.get_axis("look_left", "look_right")
	var stick_y := Input.get_axis("look_up", "look_down")
	if absf(stick_x) < 0.08:
		stick_x = 0.0
	if absf(stick_y) < 0.08:
		stick_y = 0.0
	if absf(stick_x) > 0.001 or absf(stick_y) > 0.001:
		_shoot_goal_aim.x += stick_x * shoot_aim_stick_speed * delta
		# Stick up raises the aim on the mouth.
		_shoot_goal_aim.y -= stick_y * shoot_aim_stick_speed * delta
	# Relative mouse motion while charging.
	if _shoot_aim_mouse_delta.length_squared() > 0.0001:
		_shoot_goal_aim.x += _shoot_aim_mouse_delta.x * shoot_aim_mouse_sens
		_shoot_goal_aim.y -= _shoot_aim_mouse_delta.y * shoot_aim_mouse_sens
		_shoot_aim_mouse_delta = Vector2.ZERO
	# Absolute mouse ∩ goal plane when Mouse aim mode is on (precise).
	if aim_mode == AimMode.MOUSE_COURT:
		var mouse_goal: Variant = _mouse_on_goal_plane(controlled_player.team_id)
		if typeof(mouse_goal) == TYPE_VECTOR3:
			_shoot_goal_aim = mouse_goal as Vector3
	_clamp_shoot_goal_aim(controlled_player.team_id)


func _seed_shoot_goal_aim() -> Vector3:
	var lob := Input.is_action_pressed("lob")
	# Temporarily ignore goal-aim so seed uses face / mouse-court base.
	var was_active := _shoot_goal_aim_active
	_shoot_goal_aim_active = false
	var aim := _compute_aim(lob)
	_shoot_goal_aim_active = was_active
	if ThrowMotion.is_wing_finish_context(controlled_player):
		aim = ThrowMotion.wing_aim_assist(controlled_player, aim)
	var from := controlled_player.head_world_position()
	# Soft mouth assist before projecting so the crosshair starts near a scorable spot.
	if not lob:
		aim = ShotCraft.goal_mouth_assist(from, aim, controlled_player.team_id, 0.55, true)
	_shoot_goal_aim = aim_point_on_goal_plane(from, aim, controlled_player.team_id)
	# Bias seed toward mid-mouth height so first-frame aim isn't already over the bar.
	if not lob:
		_shoot_goal_aim.y = clampf(
			lerpf(_shoot_goal_aim.y, ShotCraft.MOUTH_Y_CENTER, 0.55),
			0.18,
			ShotCraft.MOUTH_Y_MAX
		)
	_shoot_goal_aim_active = true
	_shoot_aim_mouse_delta = Vector2.ZERO
	return _shoot_goal_aim


func _clamp_shoot_goal_aim(team_id: int) -> void:
	var goal_z := Court.HALF_LENGTH - 0.5 if team_id == 0 else -(Court.HALF_LENGTH - 0.5)
	var half_w := Court.GOAL_WIDTH * 0.5
	_shoot_goal_aim.x = clampf(_shoot_goal_aim.x, -half_w, half_w)
	# Leave a hair under the crossbar so loft / scatter rarely sail out.
	_shoot_goal_aim.y = clampf(_shoot_goal_aim.y, 0.08, Court.GOAL_HEIGHT - 0.12)
	_shoot_goal_aim.z = goal_z


func _clear_shoot_goal_aim() -> void:
	_shoot_goal_aim_active = false
	_shoot_aim_mouse_delta = Vector2.ZERO


## Mouse ray ∩ attacked goal plane, clamped to the 3×2 mouth. Null if no hit.
func _mouse_on_goal_plane(team_id: int) -> Variant:
	if camera_rig == null or camera_rig.camera == null:
		return null
	var cam := camera_rig.camera
	var mouse := get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(mouse)
	var ray_dir := cam.project_ray_normal(mouse)
	var goal_z := Court.HALF_LENGTH - 0.5 if team_id == 0 else -(Court.HALF_LENGTH - 0.5)
	if absf(ray_dir.z) < 0.0001:
		return null
	var t := (goal_z - from.z) / ray_dir.z
	if t < 0.05:
		return null
	var hit: Vector3 = from + ray_dir * t
	var half_w := Court.GOAL_WIDTH * 0.5
	# Only snap when the ray is near the mouth (avoid yanking aim off-screen).
	if absf(hit.x) > half_w + 0.85 or hit.y < -0.4 or hit.y > Court.GOAL_HEIGHT + 0.85:
		return null
	hit.x = clampf(hit.x, -half_w, half_w)
	hit.y = clampf(hit.y, 0.08, Court.GOAL_HEIGHT - 0.05)
	hit.z = goal_z
	return hit


func _end_shoot_cam_presentation(settle_s: float) -> void:
	if hud and hud.has_method("set_goal_crosshair"):
		hud.set_goal_crosshair(Vector2.ZERO, false)
	if camera_rig:
		camera_rig.end_shoot_cam(settle_s)


func _show_goal_crosshair_at(world_point: Vector3) -> void:
	if hud == null or not hud.has_method("set_goal_crosshair"):
		return
	if camera_rig == null or camera_rig.camera == null:
		hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	var cam := camera_rig.camera
	if cam.is_position_behind(world_point):
		hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	var screen := cam.unproject_position(world_point)
	var vp := get_viewport().get_visible_rect().size
	if screen.x < -40.0 or screen.y < -40.0 or screen.x > vp.x + 40.0 or screen.y > vp.y + 40.0:
		hud.set_goal_crosshair(Vector2.ZERO, false)
		return
	hud.set_goal_crosshair(screen, true)


## Intersect aim ray with the attacked goal plane; clamp to the 3×2 mouth.
static func aim_point_on_goal_plane(from: Vector3, aim: Vector3, team_id: int) -> Vector3:
	var goal_z := Court.HALF_LENGTH - 0.5 if team_id == 0 else -(Court.HALF_LENGTH - 0.5)
	var dir := aim
	if dir.length_squared() < 0.0001:
		dir = Vector3(0.0, 0.12, signf(goal_z))
	dir = dir.normalized()
	var hit: Vector3
	if absf(dir.z) < 0.001:
		hit = Vector3(from.x, from.y, goal_z)
	else:
		var t := (goal_z - from.z) / dir.z
		if t < 0.05:
			# Aiming away from goal — fall back to mouth center.
			hit = Vector3(0.0, Court.GOAL_HEIGHT * 0.55, goal_z)
		else:
			hit = from + dir * t
	var half_w := Court.GOAL_WIDTH * 0.5
	hit.x = clampf(hit.x, -half_w, half_w)
	hit.y = clampf(hit.y, 0.08, Court.GOAL_HEIGHT - 0.05)
	hit.z = goal_z
	return hit


func _on_ball_picked_up(player: Player) -> void:
	rules.on_pickup(player)
	_sync_carrier_pivot(player)
	_attack_team_id = player.team_id
	if play_state:
		play_state.set_possession(player)
	if simulation and player != null:
		simulation.record_possession(player, true)
	# Team control: while Home has the ball, always ride the carrier
	# (pickup, catch, GK gather, restart give). Never force Away control.
	if player != null and player.team_id == 0 and not player.on_bench and not player.excluded:
		if controlled_player != player:
			_set_controlled(player)
	_update_rules_hud()


func _on_ball_released(player: Player) -> void:
	if player == controlled_player:
		_cancel_charge()
	rules.on_release(player)
	if player != null and player.has_method("clear_pivot_foot"):
		player.clear_pivot_foot()
	# Phase C: non-pass shot attempt clears passive (clarification lite).
	var is_pass := bool(ball.last_shot_meta.get("pass", false))
	if not is_pass:
		rules.on_shot_attempt(player)
	# Typed event log: pass vs shot from release meta (covers human + AI paths).
	if simulation and player != null and ball != null:
		var pos := ball.global_position
		var meta: Dictionary = ball.last_shot_meta.duplicate(true)
		if is_pass:
			var target: Player = null
			var raw_target: Variant = meta.get("pass_target", null)
			if raw_target is Player and is_instance_valid(raw_target):
				target = raw_target as Player
			simulation.record_pass(player, target, pos, meta)
		else:
			simulation.record_shot(player, pos, meta)
		simulation.record_possession(player, false)
	if play_state:
		play_state.clear_possession_refs()
	_update_stats_hud(false)
	_update_rules_hud()


func _on_step_taken(_steps: int) -> void:
	_steps_hud_pulse = true
	_sync_carrier_pivot(ball.carrier if ball else null)
	_update_rules_hud()


func _on_foot_planted(_steps: int, _reception_zero: bool) -> void:
	_sync_carrier_pivot(ball.carrier if ball else null)
	_update_rules_hud()


func _sync_carrier_pivot(carrier: Player) -> void:
	if carrier == null:
		return
	if carrier.has_method("set_pivot_foot"):
		carrier.set_pivot_foot(rules.get_pivot_foot())


func _on_rule_warning(code: String, message: String) -> void:
	print("RULE WARN [%s]: %s" % [code, message])
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule(message, code)
	_update_rules_hud()


func _on_rule_violation(code: String, message: String, awarding_team_id: int, spot: Vector3) -> void:
	if match_state != MatchState.LIVE:
		return
	print("RULE [%s]: %s → team %d @ %s" % [code, message, awarding_team_id, str(spot)])
	if simulation:
		var fouler: Player = null
		if rules.last_fouler != null and is_instance_valid(rules.last_fouler):
			fouler = rules.last_fouler
		simulation.record_foul(code, message, awarding_team_id, spot, fouler)
	if _match_audio:
		_match_audio.play_whistle()
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule(message, code)
	_clear_seven_m_ready()
	# Wave 4 foul ladder: red → DQ; else 2-min exclusion on head touch / behind / 7 m.
	if (
		rules.last_foul_warrants_red
		and rules.last_fouler != null
		and is_instance_valid(rules.last_fouler)
	):
		_begin_red_card(rules.last_fouler)
	elif (
		rules.last_foul_warrants_exclusion
		and rules.last_fouler != null
		and is_instance_valid(rules.last_fouler)
	):
		# seven_m still gated by exclusion_on_seven_m; other codes always exclude.
		if code != "seven_m" or exclusion_on_seven_m:
			_begin_exclusion(rules.last_fouler)
	# Fire-and-forget async restart (same pattern as goal kickoff).
	_run_rule_restart(code, message, awarding_team_id, spot)


func _run_rule_restart(code: String, _message: String, awarding_team_id: int, spot: Vector3) -> void:
	match_state = MatchState.RULE_RESTART
	rules.begin_lockout()
	_set_players_frozen(true)
	_clear_possession()
	# Refresh 3 m wall cue for this restart (or clear if this code has no wall).
	if Formations.uses_three_meter_wall(code):
		_begin_wall_cue(spot, Formations.three_meter_wall_gap(code), awarding_team_id)
	else:
		_clear_wall_cue()

	var use_gk := code == "goal_throw"
	var taker: Player = null
	if use_gk:
		taker = _goalkeeper_for(awarding_team_id)
	if taker == null:
		taker = _nearest_outfield(awarding_team_id, spot)
	if taker == null:
		var roster := _home_players if awarding_team_id == 0 else _away_players
		taker = _first_outfield(roster)
		if taker == null and not roster.is_empty():
			taker = roster[0]

	# Phase 4/D: place both teams into set-piece shape (9 m wall / 7 m / throw-in).
	_place_set_piece(code, awarding_team_id, spot, taker)

	if taker:
		var face_yaw := 0.0 if awarding_team_id == 0 else PI
		if code == "throw_in":
			face_yaw = -PI * 0.5 if spot.x > 0.0 else PI * 0.5
		elif Formations.is_seven_meter_code(code):
			face_yaw = 0.0 if awarding_team_id == 0 else PI
		elif Formations.is_free_throw_code(code):
			face_yaw = Formations.free_throw_taker_yaw(awarding_team_id, spot)
		taker.rotation.y = face_yaw
		taker.velocity = Vector3.ZERO
		_give_ball_to(taker)
		_attack_team_id = awarding_team_id
		camera_rig.set_attack_direction(awarding_team_id == 0)
		rules.on_pickup(taker)

	# Prefer controlling the home taker on home awards; else first outfield.
	if awarding_team_id == 0 and taker and taker.team_id == 0:
		_set_controlled(taker)
	else:
		var home_starter := _first_outfield(_home_players)
		if home_starter:
			_set_controlled(home_starter)
		elif not _home_players.is_empty():
			_set_controlled(_home_players[0])

	_refresh_hud()
	_update_rules_hud()
	if hud and hud.has_method("flash_restart"):
		hud.flash_restart(code, awarding_team_id)

	await get_tree().create_timer(RESTART_FREEZE).timeout
	if match_state == MatchState.MATCH_OVER:
		return
	# Soft-lock guard: never leave RULE_RESTART without a live ball + unfrozen roster.
	if taker != null and (ball.carrier != taker or not taker.has_ball):
		_give_ball_to(taker)
		rules.on_pickup(taker)
	rules.end_lockout()
	_set_players_frozen(false)
	match_state = MatchState.LIVE
	_reset_core_loop_guards()
	# Wave 4 / R3.11: arm 7 m ready window once the set piece goes live.
	if Formations.is_seven_meter_code(code):
		_seven_m_live = true
		_seven_m_timer = 0.0
		_seven_m_award_team = awarding_team_id
	else:
		_clear_seven_m_ready()
	_update_rules_hud()


func _place_set_piece(code: String, awarding_team_id: int, spot: Vector3, taker: Player) -> void:
	var seven := Formations.is_seven_meter_code(code)
	for p in _all_players():
		var place := Formations.set_piece_slot(p, code, awarding_team_id, spot, taker)
		if p.excluded:
			place = Court.bench_marker(p.team_id, 3 + maxi(0, p.player_index % 4))
		elif p.on_bench:
			place = Court.bench_marker(p.team_id, maxi(0, p.bench_slot))
		p.global_position = place
		p.velocity = Vector3.ZERO
		# Wave 3: defending GK locked to 4 m restraining line during 7 m.
		if p.is_goalkeeper:
			p.set_seven_meter_lock(seven and p.team_id != awarding_team_id)
		else:
			p.set_seven_meter_lock(false)
		var face := 0.0 if p.team_id == 0 else PI
		if code == "throw_in":
			face = -PI * 0.5 if spot.x > 0.0 else PI * 0.5
		elif seven:
			if p == taker or p.team_id == awarding_team_id:
				face = 0.0 if awarding_team_id == 0 else PI
			elif p.is_goalkeeper:
				face = PI if awarding_team_id == 0 else 0.0
			else:
				var to_spot := spot - p.global_position
				if to_spot.length_squared() > 0.01:
					face = atan2(to_spot.x, to_spot.z)
		elif Formations.is_free_throw_code(code):
			if p.team_id == awarding_team_id:
				face = Formations.free_throw_taker_yaw(awarding_team_id, spot)
			else:
				# Wall faces the taker / midfield.
				var to_spot2 := spot - p.global_position
				if to_spot2.length_squared() > 0.01:
					face = atan2(to_spot2.x, to_spot2.z)
		if p.on_bench or p.excluded:
			face = Court.bench_yaw(p.team_id)
		p.rotation.y = face
	# Teleports skip physics — nudge any stacked capsules apart.
	_resolve_player_overlaps(taker)


func _clear_possession() -> void:
	if ball.carrier:
		ball.carrier.has_ball = false
		ball.carrier.dribbling = false
	ball.carrier = null
	ball._last_carrier = null
	ball._ignore_carrier_until = 0.0
	ball.freeze = false
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.collision_layer = 4
	ball.collision_mask = 1 | 2
	for p in _all_players():
		p.has_ball = false
		p.dribbling = false
	if play_state:
		play_state.clear_possession_refs()


## Reliable restart/kickoff possession — never leave a free ball after a whistle.
func _give_ball_to(taker: Player) -> void:
	if taker == null or ball == null:
		return
	if ball.carrier and ball.carrier != taker:
		ball.carrier.has_ball = false
		ball.carrier.dribbling = false
	ball.carrier = null
	ball._last_carrier = null
	ball._ignore_carrier_until = 0.0
	ball.freeze = false
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.global_position = taker.ball_attach.global_position
	if not ball.try_pickup(taker):
		# Force attach if Area/ignore timing races under load.
		ball.carrier = taker
		ball.freeze = true
		ball.collision_layer = 0
		ball.collision_mask = 0
		ball.global_position = taker.ball_attach.global_position
		ball.picked_up.emit(taker)
	taker.has_ball = true
	taker.dribbling = false
	if play_state:
		play_state.set_possession(taker)
	if taker.has_method("_ai_reset_possession_tracking"):
		taker._ai_reset_possession_tracking()


func _reset_core_loop_guards() -> void:
	_loop_free_ball_t = 0.0
	_loop_attack_team = -1
	_loop_attack_t = 0.0
	_loop_best_progress = -INF
	_loop_no_progress_t = 0.0


## Attack progress: higher when closer to the opponent goal (planar).
func _attack_progress_of(carrier: Player) -> float:
	if carrier == null:
		return -INF
	var goal_z := 20.0 if carrier.team_id == 0 else -20.0
	return -absf(carrier.global_position.z - goal_z)


## R4.1 soft-lock / dead-attack guards while LIVE.
func _tick_core_loop_guards(delta: float) -> void:
	if match_state != MatchState.LIVE or ball == null:
		return
	# Ball under floor / far OOB / NaN — only when free (possessed ball follows attach).
	if ball.carrier == null and ball.has_method("_rescue_if_lost"):
		ball._rescue_if_lost()
	_fix_carrier_desync()
	if ball.carrier == null:
		# Passes/shots in flight are not soft-locks — only recover near-stuck free balls.
		var in_flight := (
			ball.is_pass_in_flight()
			or ball.linear_velocity.length() > 1.25
			or ball.global_position.y > 1.9
		)
		if in_flight:
			_loop_free_ball_t = 0.0
		else:
			_loop_free_ball_t += delta
		_loop_attack_team = -1
		_loop_attack_t = 0.0
		_loop_no_progress_t = 0.0
		_loop_best_progress = -INF
		if (not in_flight) and _loop_free_ball_t >= LOOP_FREE_BALL_S:
			_recover_orphaned_ball()
			_loop_free_ball_t = 0.0
		return
	_loop_free_ball_t = 0.0
	var carrier: Player = ball.carrier
	if carrier.team_id != _loop_attack_team:
		_loop_attack_team = carrier.team_id
		_loop_attack_t = 0.0
		_loop_best_progress = _attack_progress_of(carrier)
		_loop_no_progress_t = 0.0
		return
	_loop_attack_t += delta
	var prog := _attack_progress_of(carrier)
	if prog > _loop_best_progress + LOOP_PROGRESS_EPS_M:
		_loop_best_progress = prog
		_loop_no_progress_t = 0.0
	else:
		_loop_no_progress_t += delta
	# AI dead attack: nudge a forced release so possessions end in shot/turnover.
	if (
		carrier.ai_enabled
		and not carrier.controlled
		and not carrier.is_goalkeeper
		and _loop_attack_t >= LOOP_STALL_MIN_POSSESSION_S
		and _loop_no_progress_t >= LOOP_STALL_NO_PROGRESS_S
	):
		carrier._ai_force_release = true
		carrier._ai_possess_t = maxf(carrier._ai_possess_t, Player.AI_POSSESSION_FORCE_S)
		_loop_no_progress_t = 0.0


## has_ball / carrier mismatches leave the match with no usable control.
func _fix_carrier_desync() -> void:
	if ball == null:
		return
	# Ball thinks it has a carrier that disagrees / is gone.
	if ball.carrier != null:
		var c: Player = ball.carrier
		if not is_instance_valid(c) or c.excluded or c.on_bench:
			_clear_possession()
			return
		if not c.has_ball:
			c.has_ball = true
			c.dribbling = false
		# Clear stray has_ball on others.
		for p in _all_players():
			if p != c and p.has_ball:
				p.has_ball = false
				p.dribbling = false
		return
	# Orphan has_ball with no carrier — drop the flag; free-ball chase resumes.
	for p in _all_players():
		if p.has_ball:
			p.has_ball = false
			p.dribbling = false


## Free ball stuck in play too long → give to nearest live outfielder.
func _recover_orphaned_ball() -> void:
	if ball == null or match_state != MatchState.LIVE:
		return
	if ball.carrier != null:
		return
	if ball.has_method("_rescue_if_lost"):
		ball._rescue_if_lost()
	var best: Player = null
	var best_d := INF
	for p in _all_players():
		if p == null or p.is_goalkeeper or p.excluded or p.on_bench or p.match_frozen:
			continue
		var d := p.global_position.distance_squared_to(ball.global_position)
		if d < best_d:
			best_d = d
			best = p
	if best == null:
		# Absolute fallback: any on-court body.
		for p in _all_players():
			if p != null and not p.excluded and not p.on_bench:
				best = p
				break
	if best == null:
		return
	_give_ball_to(best)
	rules.on_pickup(best)
	_attack_team_id = best.team_id
	if best.team_id == 0:
		_set_controlled(best)
	_reset_core_loop_guards()
	print("CORE LOOP: recovered orphaned ball → %s" % best.name)
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule("Ball recovered", "restart")


func _goalkeeper_for(team_id: int) -> Player:
	if registry == null:
		return null
	return registry.goalkeeper(team_id)


func _nearest_outfield(team_id: int, spot: Vector3) -> Player:
	if registry == null:
		return null
	return registry.nearest_outfield(team_id, spot)


## Short HUD label for exclusion / red pip (role when on-court known, else name).
func _exclusion_hud_label(player: Player) -> String:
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


## Phase D: park fouler on the bench with AI off for exclusion_seconds of match clock.
func _begin_exclusion(fouler: Player) -> void:
	if fouler == null or fouler.is_goalkeeper or fouler.disqualified:
		return
	fouler.excluded = true
	fouler.exclusion_remaining = exclusion_seconds
	fouler.ai_enabled = false
	fouler.controlled = false
	if fouler.has_method("set_human_pad"):
		fouler.set_human_pad(0)
	fouler.has_ball = false
	fouler.dribbling = false
	fouler.velocity = Vector3.ZERO
	# Park beyond voluntary bench slots so exclusion doesn't stack on subs.
	var excl_slot := 2 + maxi(0, fouler.player_index % 4)
	fouler.global_position = Court.bench_marker(fouler.team_id, excl_slot)
	if controlled_player == fouler:
		var fallback := _nearest_outfield(fouler.team_id, fouler.global_position)
		if fallback == null:
			fallback = _first_outfield(_on_court_players(fouler.team_id))
		if fallback:
			_set_controlled(fallback)
	_configure_ai()
	_update_rules_hud()
	print(
		"EXCLUSION lite: %s benched for %.0fs"
		% [fouler.name, exclusion_seconds]
	)
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule("2 min exclusion", "exclusion")


## Wave 4 / R3.6: violent head strike → red card (DQ for the match, roster hole).
func _begin_red_card(fouler: Player) -> void:
	if fouler == null or fouler.is_goalkeeper:
		return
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
	var excl_slot := 2 + maxi(0, fouler.player_index % 4)
	fouler.global_position = Court.bench_marker(fouler.team_id, excl_slot)
	if controlled_player == fouler:
		var fallback := _nearest_outfield(fouler.team_id, fouler.global_position)
		if fallback == null:
			fallback = _first_outfield(_on_court_players(fouler.team_id))
		if fallback:
			_set_controlled(fallback)
	_configure_ai()
	_update_rules_hud()
	print("RED CARD: %s disqualified (head contact)" % fouler.name)
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule("RED — head contact", "red_card")


func _tick_exclusions(delta: float) -> void:
	for p in _all_players():
		if not p.excluded:
			continue
		# Keep parked on the sideline while the clock runs.
		var excl_slot := 2 + maxi(0, p.player_index % 4)
		p.global_position = Court.bench_marker(p.team_id, excl_slot)
		p.velocity = Vector3.ZERO
		p.ai_enabled = false
		if p.disqualified:
			continue
		p.exclusion_remaining = maxf(0.0, p.exclusion_remaining - delta)
		if p.exclusion_remaining <= 0.0:
			_end_exclusion(p)


func _end_exclusion(player: Player) -> void:
	if player == null or player.disqualified:
		return
	player.excluded = false
	player.exclusion_remaining = 0.0
	# Re-enter outside own crease near mid of own half.
	var face := 1.0 if player.team_id == 0 else -1.0
	var slot := Vector3(
		clampf(player.start_position.x, -6.0, 6.0),
		0.0,
		face * -4.0
	)
	slot = Court.clamp_to_court_xz(slot, 1.0)
	if Court.in_goal_area(slot, player.team_id):
		slot = Court.eject_from_goal_area(slot, player.team_id, 0.8)
	player.global_position = slot
	player.velocity = Vector3.ZERO
	_configure_ai()
	_refresh_home_ai()
	_update_rules_hud()
	print("EXCLUSION ended: %s returns" % player.name)


func _clear_seven_m_ready() -> void:
	if play_state:
		play_state.clear_seven_m_ready()
	else:
		_seven_m_live = false
		_seven_m_timer = 0.0


## R3.1: show HUD + floor ring while defenders must observe ~3 m (forming / until throw).
func _begin_wall_cue(spot: Vector3, gap: float, awarding_team_id: int) -> void:
	_wall_cue_active = true
	_wall_cue_spot = Vector3(spot.x, 0.0, spot.z)
	_wall_cue_gap = maxf(gap, 0.5)
	_wall_cue_award_team = awarding_team_id
	_ensure_wall_cue_ring()
	_wall_cue_ring.visible = true
	_wall_cue_ring.global_position = Vector3(_wall_cue_spot.x, 0.018, _wall_cue_spot.z)
	_wall_cue_ring.global_rotation = Vector3.ZERO
	_apply_wall_cue_ring_radius(_wall_cue_gap)
	_refresh_wall_cue_hud()


func _clear_wall_cue() -> void:
	_wall_cue_active = false
	_wall_cue_award_team = 0
	if _wall_cue_ring != null and is_instance_valid(_wall_cue_ring):
		_wall_cue_ring.visible = false
	_refresh_wall_cue_hud()


func is_wall_cue_active() -> bool:
	return _wall_cue_active


func get_wall_cue_spot() -> Vector3:
	return _wall_cue_spot


func get_wall_cue_gap() -> float:
	return _wall_cue_gap


func is_wall_cue_ring_visible() -> bool:
	return (
		_wall_cue_ring != null
		and is_instance_valid(_wall_cue_ring)
		and _wall_cue_ring.visible
	)


## Clear when the restart throw leaves the awarding team (or play leaves the set piece).
func _tick_wall_cue() -> void:
	if not _wall_cue_active:
		return
	if match_state != MatchState.LIVE and match_state != MatchState.RULE_RESTART:
		_clear_wall_cue()
		return
	if match_state == MatchState.RULE_RESTART:
		return
	# LIVE: keep cue until the awarding side releases / loses the ball.
	if ball == null or ball.carrier == null or ball.carrier.team_id != _wall_cue_award_team:
		_clear_wall_cue()


func _refresh_wall_cue_hud() -> void:
	if hud == null or not hud.has_method("set_wall_cue"):
		return
	if _wall_cue_active:
		hud.set_wall_cue(true, "3 m wall")
	else:
		hud.set_wall_cue(false)


func _ensure_wall_cue_ring() -> void:
	if _wall_cue_ring != null and is_instance_valid(_wall_cue_ring):
		return
	_wall_cue_ring = MeshInstance3D.new()
	_wall_cue_ring.name = "ThreeMeterWallCue"
	_wall_cue_mat = StandardMaterial3D.new()
	_wall_cue_mat.albedo_color = Color(0.55, 0.82, 1.0, 0.42)
	_wall_cue_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wall_cue_mat.emission_enabled = true
	_wall_cue_mat.emission = Color(0.45, 0.75, 1.0)
	_wall_cue_mat.emission_energy_multiplier = 0.35
	_wall_cue_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall_cue_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_wall_cue_ring.material_override = _wall_cue_mat
	_wall_cue_ring.visible = false
	_wall_cue_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_wall_cue_ring)
	_apply_wall_cue_ring_radius(_wall_cue_gap)


func _apply_wall_cue_ring_radius(gap: float) -> void:
	if _wall_cue_ring == null or not is_instance_valid(_wall_cue_ring):
		return
	var torus := TorusMesh.new()
	var half_w := 0.05
	torus.inner_radius = maxf(0.2, gap - half_w)
	torus.outer_radius = gap + half_w
	torus.rings = 12
	torus.ring_segments = 48
	_wall_cue_ring.mesh = torus


## Wave 4 / R3.11: approx ready limit on 7 m — stall → goal throw to defense.
func _tick_seven_m_ready(delta: float) -> void:
	if not _seven_m_live or match_state != MatchState.LIVE:
		return
	_seven_m_timer += delta
	# Shot / pass / lost ball clears the window.
	if ball == null or ball.carrier == null or ball.carrier.team_id != _seven_m_award_team:
		_clear_seven_m_ready()
		return
	if _charging:
		return
	if _seven_m_timer < HandballRules.SEVEN_M_READY_LIMIT_S:
		return
	_clear_seven_m_ready()
	var defend := 1 - _seven_m_award_team
	var spot := Vector3(0.0, 0.0, -16.8 if defend == 0 else 16.8)
	# Clear contact-foul warrants so the restart isn't treated as a personal foul.
	rules.last_fouler = null
	rules.last_foul_warrants_exclusion = false
	rules.last_foul_warrants_red = false
	rules.last_foul_kind = ""
	rules.rule_violation.emit(
		"goal_throw",
		"7 m — time expired",
		defend,
		spot
	)


func _update_rules_hud() -> void:
	if hud == null:
		return
	var carrying := match_state == MatchState.LIVE and ball.carrier != null and not ball.carrier.is_goalkeeper
	if hud.has_method("set_steps_status"):
		var pulse := _steps_hud_pulse
		_steps_hud_pulse = false
		var drib_now := false
		if carrying and ball.carrier != null:
			drib_now = rules.is_dribbling() or ball.carrier.dribbling
		# Subtle pivot cue beside Steps while holding without dribbling (R1.6 teaching).
		var pivot_label := ""
		if carrying and not drib_now:
			pivot_label = rules.pivot_foot_label()
			_sync_carrier_pivot(ball.carrier)
		elif ball != null and ball.carrier != null and ball.carrier.has_method("clear_pivot_foot"):
			if drib_now or not carrying:
				if drib_now:
					ball.carrier.clear_pivot_foot()
		hud.set_steps_status(
			rules.get_steps(),
			HandballRules.MAX_STEPS,
			rules.is_steps_warned(),
			carrying,
			pulse,
			pivot_label
		)
	if hud.has_method("set_hold_status"):
		if carrying:
			var drib := rules.is_dribbling() or (ball.carrier != null and ball.carrier.dribbling)
			# Wave 4: AUTO pip when soft assist started the bounce stream.
			hud.set_hold_status(
				rules.get_hold_remaining(),
				HandballRules.HOLD_MAX_S,
				true,
				drib,
				rules.is_hold_warned(),
				rules.last_dribble_was_assist and drib
			)
		else:
			hud.set_hold_status(0.0, HandballRules.HOLD_MAX_S, false, false, false, false)
	if not hud.has_method("set_rules_status"):
		return
	# Passive (lite) stays readable during a pass flight after the warn.
	var parts: PackedStringArray = []
	if rules.is_passive_warned():
		parts.append(
			"Passive (lite) %d/%d"
			% [rules.get_passive_receives(), rules.get_passive_max_receives()]
		)
	elif carrying and rules.get_passive_timer() > 3.0:
		parts.append("Passive (lite) %.0fs" % rules.get_passive_timer())
	# Persistent 2′ / RED pip (R6.3 / R3.5–R3.7) — both teams; not only a flash banner.
	if hud.has_method("set_exclusion_status"):
		var excl_rows: Array = []
		for p in _all_players():
			if p.disqualified:
				excl_rows.append({
					"label": _exclusion_hud_label(p),
					"team_id": p.team_id,
					"remaining": 0.0,
					"red": true,
					"max_s": exclusion_seconds,
				})
			elif p.excluded and p.exclusion_remaining > 0.0 and p.exclusion_remaining < 9000.0:
				excl_rows.append({
					"label": _exclusion_hud_label(p),
					"team_id": p.team_id,
					"remaining": p.exclusion_remaining,
					"red": false,
					"max_s": exclusion_seconds,
				})
		hud.set_exclusion_status(excl_rows)
	if _seven_m_live:
		var left := maxf(0.0, HandballRules.SEVEN_M_READY_LIMIT_S - _seven_m_timer)
		parts.append("7m %.0fs" % left)
	if parts.is_empty() and not carrying:
		hud.set_rules_status("")
		return
	hud.set_rules_status(" · ".join(parts))


func _on_goal_scored(scoring_team_id: int, goal_owner_team_id: int) -> void:
	if match_state != MatchState.LIVE:
		return
	match_state = MatchState.GOAL_PAUSE
	rules.begin_lockout()
	_clear_wall_cue()
	_set_players_frozen(true)
	simulation.add_goal(scoring_team_id)
	var goal_pos := ball.global_position if ball else Vector3.ZERO
	var scorer: Player = null
	if ball != null:
		var raw_shooter: Variant = ball.last_shot_meta.get("shooter", null)
		if raw_shooter == null:
			raw_shooter = ball.last_shot_meta.get("passer", null)
		if raw_shooter is Player and is_instance_valid(raw_shooter):
			scorer = raw_shooter as Player
	simulation.record_goal(scoring_team_id, goal_pos, scorer)
	print("GOAL! Home %d — Away %d (kickoff → team %d)" % [score_home, score_away, goal_owner_team_id])
	if hud and hud.has_method("set_score"):
		hud.set_score(score_home, score_away)
	_update_stats_hud(true)
	if _match_audio:
		_match_audio.play_goal_cheer()
	if MetaMode.play_mode == MetaMode.PlayMode.TRAINING and scoring_team_id == 0:
		MetaMode.training_goals += 1
		_update_meta_hud()
	# Phase 5 juice: slow-mo + punchy banner / screen flash (wall-clock pause).
	Engine.time_scale = GOAL_SLOWMO_SCALE
	if hud and hud.has_method("flash_goal"):
		hud.flash_goal(scoring_team_id)
	# Conceding team (goal owner) restarts from center.
	_pending_kickoff_team = goal_owner_team_id
	await get_tree().create_timer(GOAL_PAUSE_DELAY, true, true).timeout
	Engine.time_scale = 1.0
	if match_state == MatchState.MATCH_OVER:
		return
	await _run_kickoff(_pending_kickoff_team, "Restart")


func _on_period_expired() -> void:
	if match_state != MatchState.LIVE:
		return
	match_state = MatchState.PERIOD_BREAK
	rules.begin_lockout()
	_clear_wall_cue()
	_set_players_frozen(true)
	print("Period %d ended. Score Home %d — Away %d" % [current_period, score_home, score_away])
	_update_stats_hud(true)
	var stats_line := ""
	if simulation and simulation.statistics:
		stats_line = simulation.statistics.period_report()
		print("Period stats: ", stats_line)
	if current_period >= periods_total:
		match_state = MatchState.MATCH_OVER
		simulation.record_match_finished()
		MetaMode.record_match_result(score_home, score_away)
		_update_meta_hud()
		if hud and hud.has_method("flash_match_over"):
			hud.flash_match_over(score_home, score_away, stats_line)
		print(
			"MATCH OVER. Final Home %d — Away %d · %s"
			% [score_home, score_away, MetaMode.season_summary()]
		)
		_set_players_frozen(true)
		return
	if hud and hud.has_method("flash_period_end"):
		hud.flash_period_end(current_period, stats_line)
	await get_tree().create_timer(PERIOD_BREAK_DELAY).timeout
	simulation.advance_period()
	# Alternate kickoff each period: home starts P1, away starts P2, …
	var kick_team := 0 if (current_period % 2) == 1 else 1
	await _run_kickoff(kick_team, "Period %d kickoff" % current_period)


func _run_kickoff(kickoff_team_id: int, reason: String = "Kickoff") -> void:
	match_state = MatchState.PRE_KICKOFF
	rules.begin_lockout()
	_clear_wall_cue()
	_set_players_frozen(true)
	_reset_players_and_ball()
	# First live kickoff of the match → MATCH_STARTED (Arch §10).
	if (
		simulation
		and simulation.events.events_of_type(MatchEventSystem.Type.MATCH_STARTED).is_empty()
	):
		simulation.record_match_started(kickoff_team_id)
	# Phase 4: compact kickoff shape (wings + backcourt) instead of spawn freeze.
	_place_kickoff_shape(kickoff_team_id)
	var roster := _on_court_players(kickoff_team_id)
	var taker := _first_outfield(roster)
	if taker == null and not roster.is_empty():
		taker = roster[0]
	# Place taker near center facing the attack; give possession.
	if taker:
		var face_yaw := 0.0 if kickoff_team_id == 0 else PI
		taker.global_position = Vector3(0.0, 0.0, -1.2 if kickoff_team_id == 0 else 1.2)
		taker.rotation.y = face_yaw
		taker.velocity = Vector3.ZERO
		_resolve_player_overlaps(taker)
		_give_ball_to(taker)
		_attack_team_id = kickoff_team_id
		camera_rig.set_attack_direction(kickoff_team_id == 0)
		rules.on_pickup(taker)
	# Human always controls Home. When Home kicks off, ride the taker;
	# otherwise keep an on-court Home outfielder for defense.
	if kickoff_team_id == 0 and taker != null and taker.team_id == 0:
		_set_controlled(taker)
	else:
		var home_starter := _first_outfield(_home_players)
		if home_starter:
			_set_controlled(home_starter)
		elif not _home_players.is_empty():
			_set_controlled(_home_players[0])
	_refresh_hud()
	_update_rules_hud()
	if hud and hud.has_method("flash_kickoff"):
		hud.flash_kickoff(reason, kickoff_team_id)
	print("%s — team %d has the ball" % [reason, kickoff_team_id])
	await get_tree().create_timer(KICKOFF_FREEZE).timeout
	if match_state == MatchState.MATCH_OVER:
		return
	# Soft-lock guard: same as rule restart — never go LIVE with no carrier.
	if taker != null and (ball.carrier != taker or not taker.has_ball):
		_give_ball_to(taker)
		rules.on_pickup(taker)
	rules.end_lockout()
	_set_players_frozen(false)
	match_state = MatchState.LIVE
	_reset_core_loop_guards()
	_update_rules_hud()


func _place_kickoff_shape(kickoff_team_id: int) -> void:
	for p in _all_players():
		var slot := Formations.kickoff_slot(p, kickoff_team_id)
		p.global_position = slot
		p.rotation.y = 0.0 if p.team_id == 0 else PI
		p.velocity = Vector3.ZERO
		p.set_seven_meter_lock(false)
	_resolve_player_overlaps()


## Nudge CharacterBody capsules apart after teleport placement (set piece / kickoff).
## Prefer keeping `anchor` (taker) near their intended spot when possible.
func _resolve_player_overlaps(anchor: Player = null) -> void:
	var players := _all_players()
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


func _reset_players_and_ball() -> void:
	for p in _home_players:
		p.reset_to_start()
	for p in _away_players:
		p.reset_to_start()
	ball.reset_to_start()
	rules.reset_possession_tracking()


func _set_players_frozen(frozen: bool) -> void:
	if frozen:
		_cancel_charge()
	for p in _home_players:
		p.match_frozen = frozen
		if frozen:
			p.velocity = Vector3.ZERO
	for p in _away_players:
		p.match_frozen = frozen
		if frozen:
			p.velocity = Vector3.ZERO


func _refresh_hud() -> void:
	if hud and hud.has_method("set_score"):
		hud.set_score(score_home, score_away)
	if hud and hud.has_method("set_clock"):
		hud.set_clock(clock_remaining)
	if hud and hud.has_method("set_period"):
		hud.set_period(current_period, periods_total)
	if hud and hud.has_method("set_aim_mode"):
		hud.set_aim_mode(_aim_mode_label())
	_update_shapes_hud()
	_update_stats_hud(false)


func _update_stats_hud(force_visible: bool = false) -> void:
	if hud == null or not hud.has_method("set_match_stats"):
		return
	if simulation == null or simulation.statistics == null:
		return
	hud.set_match_stats(simulation.statistics.hud_summary(), force_visible)


func _first_outfield(roster: Array[Player]) -> Player:
	if registry:
		return registry.first_outfield(roster)
	for p in roster:
		if not p.is_goalkeeper and not p.excluded and not p.on_bench:
			return p
	return null


func _aim_mode_label() -> String:
	return "Aim: Face" if aim_mode == AimMode.FACE else "Aim: Mouse"


func _update_meta_hud() -> void:
	if hud == null or not hud.has_method("set_meta_status"):
		return
	var extra := MetaMode.season_summary()
	if MetaMode.play_mode == MetaMode.PlayMode.TRAINING:
		extra = "Drill shots→goals %d/%d" % [MetaMode.training_goals, maxi(1, MetaMode.training_shots)]
	hud.set_meta_status(
		MetaMode.mode_label(),
		extra,
		MetaMode.hotseat_enabled,
		MetaMode.kit_variant
	)


func _open_help_menu() -> void:
	_help_open = true
	_remap_waiting = false
	# Soft overlay — do not pause the tree (keeps clock/smoke stable).
	_set_players_frozen(true)
	if hud and hud.has_method("set_help_overlay"):
		hud.set_help_overlay(true, _help_overlay_text())


func _close_help_menu() -> void:
	_help_open = false
	_remap_waiting = false
	if match_state == MatchState.LIVE:
		_set_players_frozen(false)
	if hud and hud.has_method("set_help_overlay"):
		hud.set_help_overlay(false, "")


func _help_overlay_text() -> String:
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
		var mark := ">" if i == _remap_action_i else " "
		var wait := "  << press new key >>" if _remap_waiting and i == _remap_action_i else ""
		var label := InputSettings.action_label(action)
		if action == "pass_ball":
			lines.append("%s PASS (pass_ball) = %s%s" % [mark, label, wait])
		else:
			lines.append("%s %s = %s%s" % [mark, action, label, wait])
		i += 1
	for tip in InputSettings.help_lines():
		lines.append(tip)
	return "\n".join(lines)


func _handle_help_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		if event.is_action_pressed("toggle_help"):
			_close_help_menu()
			get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	if _remap_waiting:
		var action := InputSettings.REMAP_ACTIONS[_remap_action_i]
		if InputSettings.rebind_action_to_event(action, event):
			_remap_waiting = false
			if hud and hud.has_method("set_help_overlay"):
				hud.set_help_overlay(true, _help_overlay_text())
			if hud and hud.has_method("flash_rule"):
				hud.flash_rule("Rebound %s" % action, "sub")
		get_viewport().set_input_as_handled()
		return
	if code == KEY_ESCAPE or event.is_action_pressed("toggle_help"):
		_close_help_menu()
		get_viewport().set_input_as_handled()
		return
	if code == KEY_UP or code == KEY_W:
		_remap_action_i = (_remap_action_i - 1 + InputSettings.REMAP_ACTIONS.size()) % InputSettings.REMAP_ACTIONS.size()
	elif code == KEY_DOWN or code == KEY_S:
		_remap_action_i = (_remap_action_i + 1) % InputSettings.REMAP_ACTIONS.size()
	elif code == KEY_ENTER or code == KEY_KP_ENTER:
		_remap_waiting = true
	elif code == KEY_R:
		InputSettings.reset_action_defaults(InputSettings.REMAP_ACTIONS[_remap_action_i])
		# Soft note: full defaults need project reload; clear saved override.
		_remap_waiting = false
	elif code == KEY_M:
		MetaMode.cycle_play_mode()
		_update_meta_hud()
	elif code == KEY_H:
		MetaMode.toggle_hotseat()
		_update_meta_hud()
		if MetaMode.hotseat_enabled:
			_ensure_away_hotseat()
		else:
			_clear_away_hotseat()
	elif code == KEY_K:
		MetaMode.cycle_kit_variant()
		_apply_kit_variants()
		_update_meta_hud()
	elif code == KEY_T:
		_close_help_menu()
		_start_training_drill()
		get_viewport().set_input_as_handled()
		return
	elif code == KEY_B:
		_close_help_menu()
		SceneManager.go_to_main()
		get_viewport().set_input_as_handled()
		return
	if hud and hud.has_method("set_help_overlay"):
		hud.set_help_overlay(true, _help_overlay_text())
	get_viewport().set_input_as_handled()


func _apply_kit_variants() -> void:
	var home_c := MetaMode.kit_tint_for_team(0)
	var away_c := MetaMode.kit_tint_for_team(1)
	for p in _home_players:
		p.body_color = home_c.darkened(0.15) if p.is_goalkeeper else home_c
		if p._body_mat:
			p._body_mat.albedo_color = p.body_color
			p._body_mat.emission = p.body_color.darkened(0.25)
	for p in _away_players:
		p.body_color = away_c.darkened(0.15) if p.is_goalkeeper else away_c
		if p._body_mat:
			p._body_mat.albedo_color = p.body_color
			p._body_mat.emission = p.body_color.darkened(0.25)


func _ensure_away_hotseat() -> void:
	# Local 2P: Away carrier / CB becomes human-controlled (no online).
	# Clear previous P2 indicator if switching pick.
	if away_controlled_player and away_controlled_player.has_method("set_human_pad"):
		if away_controlled_player.human_pad == 2:
			away_controlled_player.set_human_pad(0)
	var pick := _first_outfield(_away_players)
	if pick == null and not _away_players.is_empty():
		pick = _away_players[0]
	away_controlled_player = pick
	if away_controlled_player:
		away_controlled_player.ai_enabled = false
		away_controlled_player.controlled = false  # Home still owns primary controlled flag
		if away_controlled_player.has_method("set_human_pad"):
			away_controlled_player.set_human_pad(2)


func _clear_away_hotseat() -> void:
	if away_controlled_player and away_controlled_player.has_method("set_human_pad"):
		if away_controlled_player.human_pad == 2:
			away_controlled_player.set_human_pad(0)
	if away_controlled_player and away_controlled_player != controlled_player:
		away_controlled_player.ai_enabled = (
			(not away_controlled_player.excluded)
			and (not away_controlled_player.on_bench)
		)
	away_controlled_player = null


## §10.1 Training: park most players, CB vs opposing GK shoot drill.
func _start_training_drill() -> void:
	MetaMode.play_mode = MetaMode.PlayMode.TRAINING
	MetaMode.training_shots = 0
	MetaMode.training_goals = 0
	MetaMode.save_career()
	match_state = MatchState.PRE_KICKOFF
	rules.begin_lockout()
	_set_players_frozen(true)
	_clear_possession()
	var shooter := _home_players[3] if _home_players.size() > 3 else _first_outfield(_home_players)
	var gk: Player = null
	for p in _away_players:
		if p.is_goalkeeper and not p.on_bench:
			gk = p
			break
	for p in _all_players():
		if p == shooter or p == gk:
			p.match_frozen = false
			p.ai_enabled = p == gk
			continue
		p.match_frozen = true
		p.ai_enabled = false
		if not p.on_bench and not p.excluded:
			p.global_position = Court.bench_marker(p.team_id, 3 + (p.player_index % 3))
	if shooter:
		shooter.global_position = Vector3(0.0, 0.0, 8.0)
		shooter.rotation.y = 0.0
		shooter.velocity = Vector3.ZERO
		_give_ball_to(shooter)
		_set_controlled(shooter)
		rules.on_pickup(shooter)
	if gk:
		gk.global_position = Vector3(0.0, 0.0, 17.5)
		gk.rotation.y = PI
		gk.velocity = Vector3.ZERO
	camera_rig.set_attack_direction(true)
	_attack_team_id = 0
	_refresh_hud()
	_update_meta_hud()
	if hud and hud.has_method("flash_rule"):
		hud.flash_rule("TRAINING — shoot on GK · Esc menu", "shape")
	rules.end_lockout()
	_set_players_frozen(false)
	match_state = MatchState.LIVE
	print("Training drill started")
