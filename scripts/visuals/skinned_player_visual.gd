extends Node3D
class_name SkinnedPlayerVisual

## Reusable GFX-M1→M3 player visual: Quaternius CC0 humanoid (glTF) with
## Skeleton3D + AnimationPlayer. Scale target: 1 unit = 1 m, standing ≈ 1.90 m.
## Ball attach lives on Fist.R via a BoneAttachment3D named HandR.
## GFX-M2: landing recovery, Walk/Run/Sprint gait, carry variants.
## GFX-M3: catch / pass / shoot / dribble synced to gameplay events; throw overlay
## seeks Shoot_OneHanded to craft phases. ANM-007 — simulation owns success.
## No dedicated GK dive/ready clips in pack — modular GK proxies remain.

const CHARACTER_SCENE := "res://assets/characters/CHR_Player_Base.glb"
const TARGET_HEAD_Y := 1.78 ## Matches modular Head rest height under VISUAL_HEIGHT_M.
const HAND_BONE := "Fist.R"

const ANIM_IDLE := "Idle"
const ANIM_RUN := "Run"
const ANIM_JUMP := "Jump"
const ANIM_WALK := "Walk"
const ANIM_RUN_CARRY := "Run_Carry"
const ANIM_WALK_CARRY := "Walk_Carry"
const ANIM_SHOOT := "Shoot_OneHanded"
const ANIM_CATCH := "PickUp" ## Best pack gather pose for catch settle.
const ANIM_SIT := "SitDown"

## Speed bands (m/s planar) → walk / run / sprint playback.
const SPEED_WALK := 0.75
const SPEED_RUN := 4.2
const SPEED_SPRINT := 8.0
const SPRINT_PLAYBACK := 1.32
const RUN_PLAYBACK := 1.0
const WALK_PLAYBACK := 1.0
const LANDING_RECOVERY_S := 0.34
## Jump clip seek into the landing portion (Quaternius Jump ≈ 1.04 s).
const JUMP_LAND_SEEK := 0.68

## Shoot_OneHanded ≈ 0.542 s — seek fractions aligned to ThrowMotion phases.
const THROW_SEEK_CHARGE := 0.10
const THROW_SEEK_WINDUP := 0.22
const THROW_SEEK_RELEASE := 0.48
const THROW_SEEK_FOLLOW := 0.72
const THROW_SEEK_LAND := 0.88
const THROW_CHARGE_PLAYBACK := 0.35
const THROW_RELEASE_PLAYBACK := 1.15
const THROW_FOLLOW_PLAYBACK := 0.95

## Catch settle window (aligned with Player.CATCH_SETTLE_S ≈ 0.48).
const CATCH_OVERLAY_S := 0.48
const CATCH_PLAYBACK := 1.15

## ThrowMotion.Phase ints (avoid class_name cycle).
const PHASE_IDLE := 0
const PHASE_WINDUP := 1
const PHASE_CHARGE := 2
const PHASE_RELEASE := 3
const PHASE_FOLLOW := 4
const PHASE_LAND := 5

var _model: Node3D
var _skeleton: Skeleton3D
var _anim: AnimationPlayer
var _body_mesh: MeshInstance3D
var _hand_attach: BoneAttachment3D
var ball_attach: Marker3D
var _kit_mat: StandardMaterial3D
var _current_clip: String = ""
var _blend_s: float = 0.18
var _was_airborne: bool = false
var _landing_t: float = 0.0
var _throw_overlay_active: bool = false
var _catch_overlay_t: float = 0.0
var _throw_phase: int = PHASE_IDLE
var _gait: String = "Idle" ## Idle | Walk | Run | Sprint | Jump | Land | Throw | Catch | Dribble | Sit


func setup() -> void:
	if _model != null:
		return
	var packed := load(CHARACTER_SCENE) as PackedScene
	if packed == null:
		push_warning("SkinnedPlayerVisual: missing %s" % CHARACTER_SCENE)
		return
	_model = packed.instantiate() as Node3D
	_model.name = "CHR_Player_Base"
	add_child(_model)
	_skeleton = _model.find_child("Skeleton3D", true, false) as Skeleton3D
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_body_mesh = _model.find_child("Body", true, false) as MeshInstance3D
	_apply_metric_scale()
	_ensure_hand_ball_attach()
	if _anim:
		_anim.active = true
		_play(ANIM_IDLE, 0.0)
		_gait = "Idle"


func _apply_metric_scale() -> void:
	if _skeleton == null:
		return
	var head_idx := _skeleton.find_bone("Head")
	if head_idx < 0:
		_model.scale = Vector3.ONE * 0.57
		return
	var head_y := _skeleton.get_bone_global_pose(head_idx).origin.y
	var s := TARGET_HEAD_Y / maxf(head_y, 0.01)
	_model.scale = Vector3.ONE * s
	# Plant feet near y=0 using scaled mesh bounds when available.
	if _body_mesh:
		var aabb: AABB = _body_mesh.get_aabb()
		# Mesh AABB is oversized on this pack; nudge by foot bone instead.
		var foot_idx := _skeleton.find_bone("Foot.L")
		if foot_idx >= 0:
			var foot_y := _skeleton.get_bone_global_pose(foot_idx).origin.y * s
			_model.position.y = -foot_y
		else:
			_model.position.y = -aabb.position.y * s


func _ensure_hand_ball_attach() -> void:
	if _skeleton == null:
		return
	var bone_idx := _skeleton.find_bone(HAND_BONE)
	if bone_idx < 0:
		push_warning("SkinnedPlayerVisual: bone %s missing" % HAND_BONE)
		return
	_hand_attach = BoneAttachment3D.new()
	_hand_attach.name = "HandR"
	_hand_attach.bone_name = HAND_BONE
	_skeleton.add_child(_hand_attach)
	ball_attach = Marker3D.new()
	ball_attach.name = "BallAttach"
	# Palm-ish offset in hand-local space (metres after model scale).
	ball_attach.position = Vector3(0.02, 0.02, 0.08)
	_hand_attach.add_child(ball_attach)


func uses_skeleton() -> bool:
	return _skeleton != null


func skeleton() -> Skeleton3D:
	return _skeleton


func animation_player() -> AnimationPlayer:
	return _anim


func hand_node() -> Node3D:
	return _hand_attach


func apply_kit_tint(kit: Color) -> void:
	if _body_mesh == null:
		return
	if _kit_mat == null:
		_kit_mat = StandardMaterial3D.new()
		_kit_mat.roughness = 0.62
		_kit_mat.metallic = 0.0
	# Keep value so shading still reads; push hue toward team kit.
	_kit_mat.albedo_color = kit.lerp(Color(0.75, 0.7, 0.65), 0.35)
	_body_mesh.material_override = _kit_mat


## Primary locomotion driver. `delta` enables landing / catch countdown.
## `sprinting` / `carrying` / `dribbling` refine gait; success stays with simulation.
func set_locomotion(
	speed: float,
	airborne: bool,
	force_idle: bool = false,
	sprinting: bool = false,
	carrying: bool = false,
	delta: float = 0.016,
	dribbling: bool = false
) -> void:
	if _anim == null:
		return
	if force_idle:
		_clear_action_overlays()
		_was_airborne = false
		_set_playback(1.0)
		_play(ANIM_IDLE, 0.2)
		_gait = "Idle"
		return

	# Catch settle owns the silhouette briefly (interruptible by throw/air).
	if _catch_overlay_t > 0.0 and not airborne:
		_catch_overlay_t = maxf(0.0, _catch_overlay_t - maxf(delta, 0.0))
		_gait = "Catch"
		if _catch_overlay_t > 0.0:
			return
		# Catch finished — fall through.

	# Airborne → Jump; edge into landing recovery on touchdown.
	if airborne:
		_landing_t = 0.0
		_catch_overlay_t = 0.0
		_throw_overlay_active = false
		_was_airborne = true
		_set_playback(1.0)
		_play(ANIM_JUMP, 0.08)
		_gait = "Jump"
		return

	if _was_airborne:
		_was_airborne = false
		_begin_landing()
	if _landing_t > 0.0:
		_landing_t = maxf(0.0, _landing_t - maxf(delta, 0.0))
		_gait = "Land"
		if _landing_t > 0.0:
			return
		# Recovery finished — fall through to grounded gait.

	_throw_overlay_active = false
	_throw_phase = PHASE_IDLE
	var gait := gait_for_speed(speed, sprinting)
	if dribbling and gait != "Idle":
		_gait = "Dribble"
	else:
		_gait = gait
	# Dribble uses free-hand Walk/Run (ball is bouncing — not Carry clips).
	var use_carry := carrying and not dribbling
	match gait:
		"Walk":
			_set_playback(WALK_PLAYBACK)
			_play(_pick_walk(use_carry), _blend_for("Walk"))
		"Run":
			_set_playback(RUN_PLAYBACK)
			_play(_pick_run(use_carry), _blend_for("Run"))
		"Sprint":
			_set_playback(SPRINT_PLAYBACK)
			_play(_pick_run(use_carry), _blend_for("Sprint"))
		_:
			# Standstill stays Idle (Walk_Carry in-place broke smoke re-pickup timing on llvmpipe).
			_set_playback(1.0)
			_play(ANIM_IDLE, _blend_for("Idle"))


## Visual-only throw/pass cue (ANM-007). Does not gate craft success.
## Prefer sync_throw_overlay() so release seeks match ThrowMotion phases.
func play_throw_overlay(restart: bool = false) -> void:
	sync_throw_overlay(PHASE_RELEASE, restart, false)


## Sync Shoot_OneHanded to ThrowMotion phase. `phase` uses PHASE_* constants.
## Restart seeks the phase window; same-phase keeps playback without restarting.
func sync_throw_overlay(phase: int, restart: bool = false, is_pass: bool = false) -> void:
	if _anim == null or not _anim.has_animation(ANIM_SHOOT):
		return
	_landing_t = 0.0
	_was_airborne = false
	_catch_overlay_t = 0.0
	_throw_overlay_active = true
	_gait = "Throw"
	var seek_frac := THROW_SEEK_RELEASE
	var playback := THROW_RELEASE_PLAYBACK
	match phase:
		PHASE_CHARGE:
			seek_frac = THROW_SEEK_CHARGE
			playback = THROW_CHARGE_PLAYBACK
		PHASE_WINDUP:
			seek_frac = THROW_SEEK_WINDUP
			playback = 0.85 if is_pass else 0.95
		PHASE_RELEASE:
			seek_frac = THROW_SEEK_RELEASE
			playback = THROW_RELEASE_PLAYBACK
		PHASE_FOLLOW:
			seek_frac = THROW_SEEK_FOLLOW
			playback = THROW_FOLLOW_PLAYBACK
		PHASE_LAND:
			seek_frac = THROW_SEEK_LAND
			playback = 0.7
		_:
			seek_frac = THROW_SEEK_RELEASE
			playback = THROW_RELEASE_PLAYBACK
	_set_playback(playback)
	var phase_changed := _throw_phase != phase
	_throw_phase = phase
	if restart or _current_clip != ANIM_SHOOT or not _anim.is_playing() or phase_changed:
		_play(ANIM_SHOOT, 0.1 if restart or phase_changed else 0.06)
		_seek_clip_frac(ANIM_SHOOT, seek_frac)
		# Charge holds near early frames with slow playback (no per-frame seek).
		if phase == PHASE_CHARGE:
			_set_playback(THROW_CHARGE_PLAYBACK)


## Catch gather overlay (PickUp). Interruptible by throw / airborne / force_idle.
func play_catch_overlay(restart: bool = true) -> void:
	if _anim == null:
		return
	_landing_t = 0.0
	_was_airborne = false
	_throw_overlay_active = false
	_throw_phase = PHASE_IDLE
	_catch_overlay_t = CATCH_OVERLAY_S
	_gait = "Catch"
	_set_playback(CATCH_PLAYBACK)
	if has_catch_clip():
		if restart or _current_clip != ANIM_CATCH or not _anim.is_playing():
			_play(ANIM_CATCH, 0.1)
			_seek_clip_frac(ANIM_CATCH, 0.15)
	else:
		# Fallback: brief Idle hold so catch still owns gait for smoke / timing.
		_play(ANIM_IDLE, 0.12)


func clear_catch_overlay() -> void:
	_catch_overlay_t = 0.0


func play_sit() -> void:
	if _anim == null or not _anim.has_animation(ANIM_SIT):
		_clear_action_overlays()
		_play(ANIM_IDLE, 0.2)
		_gait = "Idle"
		return
	_clear_action_overlays()
	_was_airborne = false
	_set_playback(1.0)
	_play(ANIM_SIT, 0.22)
	_gait = "Sit"


func gait_for_speed(speed: float, sprinting: bool = false) -> String:
	if sprinting or speed >= SPEED_SPRINT:
		return "Sprint"
	if speed >= SPEED_RUN:
		return "Run"
	if speed >= SPEED_WALK:
		return "Walk"
	return "Idle"


func current_gait() -> String:
	return _gait


func landing_recovery_active() -> bool:
	return _landing_t > 0.0


func catch_overlay_active() -> bool:
	return _catch_overlay_t > 0.0


func throw_overlay_active() -> bool:
	return _throw_overlay_active


func current_throw_phase() -> int:
	return _throw_phase


## When true, Player skips modular throw pose application (skinned covers silhouette).
func covers_throw_pose() -> bool:
	return has_throw_overlay_clip() and _throw_overlay_active


## When true, Player skips modular catch plant flash on arms (skinned covers gather).
func covers_catch_pose() -> bool:
	return has_catch_clip() and _catch_overlay_t > 0.0


func has_throw_overlay_clip() -> bool:
	return _anim != null and _anim.has_animation(ANIM_SHOOT)


func has_catch_clip() -> bool:
	return _anim != null and _anim.has_animation(ANIM_CATCH)


func has_carry_clips() -> bool:
	if _anim == null:
		return false
	return _anim.has_animation(ANIM_WALK_CARRY) or _anim.has_animation(ANIM_RUN_CARRY)


## Pack has no GK dive / ready clips (Death/Defeat/Roll are not used).
func has_gk_dive_clip() -> bool:
	return false


func has_gk_ready_clip() -> bool:
	return false


func _begin_landing() -> void:
	_landing_t = LANDING_RECOVERY_S
	_gait = "Land"
	if _anim != null and _anim.has_animation(ANIM_JUMP):
		# Seek Jump into landing frames even if Jump was already playing in-air.
		_current_clip = ANIM_JUMP
		_anim.play(ANIM_JUMP, 0.06)
		var length := _anim.get_animation(ANIM_JUMP).length
		_anim.seek(clampf(JUMP_LAND_SEEK, 0.0, 1.0) * length, true)
		_anim.speed_scale = 0.55
	else:
		_set_playback(1.0)
		_play(ANIM_IDLE, 0.12)


func _pick_walk(carrying: bool) -> String:
	if carrying and _anim.has_animation(ANIM_WALK_CARRY):
		return ANIM_WALK_CARRY
	if _anim.has_animation(ANIM_WALK):
		return ANIM_WALK
	return ANIM_RUN if _anim.has_animation(ANIM_RUN) else ANIM_IDLE


func _pick_run(carrying: bool) -> String:
	if carrying and _anim.has_animation(ANIM_RUN_CARRY):
		return ANIM_RUN_CARRY
	if _anim.has_animation(ANIM_RUN):
		return ANIM_RUN
	return ANIM_WALK if _anim.has_animation(ANIM_WALK) else ANIM_IDLE


func _blend_for(gait: String) -> float:
	# Softer idle↔walk, snappier into sprint / out of jump recovery.
	match gait:
		"Idle":
			return 0.22
		"Walk":
			return 0.2
		"Run":
			return 0.16
		"Sprint":
			return 0.1
		_:
			return _blend_s


func _set_playback(scale: float) -> void:
	if _anim:
		_anim.speed_scale = scale


func _play(clip: String, custom_blend: float = -1.0) -> void:
	if _anim == null or clip.is_empty():
		return
	if not _anim.has_animation(clip):
		return
	if _current_clip == clip and _anim.is_playing():
		return
	var blend := _blend_s if custom_blend < 0.0 else custom_blend
	_current_clip = clip
	_anim.play(clip, blend)


func _seek_clip_frac(clip: String, frac: float) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	var length := _anim.get_animation(clip).length
	_anim.seek(clampf(frac, 0.0, 1.0) * length, true)


func _clear_action_overlays() -> void:
	_landing_t = 0.0
	_catch_overlay_t = 0.0
	_throw_overlay_active = false
	_throw_phase = PHASE_IDLE


func current_clip() -> String:
	return _current_clip


func play_clip(clip: String, custom_blend: float = -1.0) -> void:
	_play(clip, custom_blend)


func has_locomotion_clips() -> bool:
	if _anim == null:
		return false
	return _anim.has_animation(ANIM_IDLE) and (
		_anim.has_animation(ANIM_RUN) or _anim.has_animation(ANIM_WALK)
	) and _anim.has_animation(ANIM_JUMP)


## GFX-M2 readiness: walk+run bands, jump landing path, HandR still Fist.R.
func has_m2_locomotion() -> bool:
	if not has_locomotion_clips():
		return false
	# Need both Walk and Run so jog vs run is selectable (sprint = Run + speed_scale).
	return _anim.has_animation(ANIM_WALK) and _anim.has_animation(ANIM_RUN)


## GFX-M3 readiness: throw overlay + catch gather + carry/dribble distinction.
func has_m3_actions() -> bool:
	if not has_m2_locomotion():
		return false
	if not has_throw_overlay_clip():
		return false
	if not has_catch_clip():
		return false
	return has_carry_clips()
