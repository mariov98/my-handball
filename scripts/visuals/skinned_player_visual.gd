extends Node3D
class_name SkinnedPlayerVisual

## Reusable GFX-M1/M2 player visual: Quaternius CC0 humanoid (glTF) with
## Skeleton3D + AnimationPlayer. Scale target: 1 unit = 1 m, standing ≈ 1.90 m.
## Ball attach lives on Fist.R via a BoneAttachment3D named HandR.
## GFX-M2: landing recovery, Walk/Run/Sprint gait from speed, carry variants,
## smoother transition blends. Optional Shoot_OneHanded overlay is visual-only
## (ANM-007 — simulation still owns throw/pass/shot success).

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
var _gait: String = "Idle" ## Idle | Walk | Run | Sprint | Jump | Land | Throw | Sit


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


## Primary locomotion driver. `delta` enables landing recovery countdown.
## `sprinting` / `carrying` refine gait; success of actions stays with simulation.
func set_locomotion(
	speed: float,
	airborne: bool,
	force_idle: bool = false,
	sprinting: bool = false,
	carrying: bool = false,
	delta: float = 0.016
) -> void:
	if _anim == null:
		return
	if force_idle:
		_landing_t = 0.0
		_was_airborne = false
		_throw_overlay_active = false
		_set_playback(1.0)
		_play(ANIM_IDLE, 0.2)
		_gait = "Idle"
		return

	# Airborne → Jump; edge into landing recovery on touchdown.
	if airborne:
		_landing_t = 0.0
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
	var gait := gait_for_speed(speed, sprinting)
	_gait = gait
	match gait:
		"Walk":
			_set_playback(WALK_PLAYBACK)
			_play(_pick_walk(carrying), _blend_for("Walk"))
		"Run":
			_set_playback(RUN_PLAYBACK)
			_play(_pick_run(carrying), _blend_for("Run"))
		"Sprint":
			_set_playback(SPRINT_PLAYBACK)
			_play(_pick_run(carrying), _blend_for("Sprint"))
		_:
			_set_playback(1.0)
			_play(ANIM_IDLE, _blend_for("Idle"))


## Visual-only throw/pass cue (ANM-007). Does not gate craft success.
func play_throw_overlay(restart: bool = false) -> void:
	if _anim == null or not _anim.has_animation(ANIM_SHOOT):
		return
	_landing_t = 0.0
	_was_airborne = false
	_throw_overlay_active = true
	_gait = "Throw"
	_set_playback(1.05)
	if restart or _current_clip != ANIM_SHOOT or not _anim.is_playing():
		_play(ANIM_SHOOT, 0.12)


func play_sit() -> void:
	if _anim == null or not _anim.has_animation(ANIM_SIT):
		_play(ANIM_IDLE, 0.2)
		_gait = "Idle"
		return
	_landing_t = 0.0
	_was_airborne = false
	_throw_overlay_active = false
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


func has_throw_overlay_clip() -> bool:
	return _anim != null and _anim.has_animation(ANIM_SHOOT)


func has_carry_clips() -> bool:
	if _anim == null:
		return false
	return _anim.has_animation(ANIM_WALK_CARRY) or _anim.has_animation(ANIM_RUN_CARRY)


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
