extends Node3D
class_name SkinnedPlayerVisual

## Reusable GFX-M1/M2 player visual: Quaternius CC0 humanoid (glTF) with
## Skeleton3D + AnimationPlayer. Scale target: 1 unit = 1 m, standing ≈ 1.90 m.
## Ball attach lives on Fist.R via a BoneAttachment3D named HandR.

const CHARACTER_SCENE := "res://assets/characters/CHR_Player_Base.glb"
const TARGET_HEAD_Y := 1.78 ## Matches modular Head rest height under VISUAL_HEIGHT_M.
const HAND_BONE := "Fist.R"
const ANIM_IDLE := "Idle"
const ANIM_RUN := "Run"
const ANIM_JUMP := "Jump"
const ANIM_WALK := "Walk"

var _model: Node3D
var _skeleton: Skeleton3D
var _anim: AnimationPlayer
var _body_mesh: MeshInstance3D
var _hand_attach: BoneAttachment3D
var ball_attach: Marker3D
var _kit_mat: StandardMaterial3D
var _current_clip: String = ""
var _blend_s: float = 0.18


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


func set_locomotion(speed: float, airborne: bool, force_idle: bool = false) -> void:
	if _anim == null:
		return
	if force_idle:
		_play(ANIM_IDLE)
		return
	if airborne:
		_play(ANIM_JUMP)
		return
	if speed > 5.5 and _anim.has_animation(ANIM_RUN):
		_play(ANIM_RUN)
	elif speed > 0.8 and _anim.has_animation(ANIM_WALK):
		_play(ANIM_WALK)
	elif speed > 0.8:
		_play(ANIM_RUN)
	else:
		_play(ANIM_IDLE)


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
