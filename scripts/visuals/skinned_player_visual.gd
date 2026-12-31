extends Node3D
class_name SkinnedPlayerVisual

## Reusable GFX-M1→M5 player visual: Quaternius CC0 humanoid (glTF) with
## Skeleton3D + AnimationPlayer. Scale target: 1 unit = 1 m, standing ≈ 1.90 m.
## Ball attach lives on Fist.R via a BoneAttachment3D named HandR.
## GFX-M2: landing recovery, Walk/Run/Sprint gait, carry variants.
## GFX-M3: catch / pass / shoot / dribble synced to gameplay events; throw overlay
## seeks Shoot_OneHanded to craft phases. ANM-007 — simulation owns success.
## GFX-M5: Shirt/Pants surface tint + jersey numbers (Label3D on Torso).
## GFX-R1: SkeletonModifier3D layers after the AnimationPlayer — phase-synced
## Walk/Run blend with upper/lower split, balance lean + stagger + head look,
## foot planting IK, and hand–ball IK (scripts/visuals/body/).
## GFX-R2: fabric / skin / hair PBR maps; kit colour stays on albedo.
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

## Quaternius Casual_Male Body ArrayMesh surface indices (no albedo textures).
const SURF_SKIN := 0
const SURF_SHIRT := 1
const SURF_PANTS := 2
const SURF_BELT := 3
const SURF_FACE := 4
const SURF_HAIR := 5

var _model: Node3D
var _skeleton: Skeleton3D
var _anim: AnimationPlayer
var _body_mesh: MeshInstance3D
var _hand_attach: BoneAttachment3D
var ball_attach: Marker3D
var _shirt_mat: ORMMaterial3D
var _pants_mat: ORMMaterial3D
var _belt_mat: ORMMaterial3D
var _kit_color: Color = Color(0.12, 0.42, 0.92)
var _shorts_color: Color = Color(0.08, 0.22, 0.55)
var _jersey_number: int = 0
var _number_back: Label3D
var _number_chest: Label3D
var _current_clip: String = ""
var _blend_s: float = 0.18
var _was_airborne: bool = false
var _landing_t: float = 0.0
var _throw_overlay_active: bool = false
var _catch_overlay_t: float = 0.0
var _throw_phase: int = PHASE_IDLE
var _gait: String = "Idle" ## Idle | Walk | Run | Sprint | Jump | Land | Throw | Catch | Dribble | Sit
var _force_idle: bool = false
var _use_carry: bool = false
## Foot bone height above the mesh sole / Idle foot bone height (skeleton units).
var _sole_offset: float = 0.04
var _stand_foot_y: float = 0.02
## Mesh instance id → lowest bind-pose vertex y (shared CHR mesh across the roster).
static var _lowest_vertex_cache: Dictionary = {}
var _locomotion_layer: LocomotionBlendLayer
var _balance_layer: BalanceLayer
var _foot_plant: FootPlantIK
var _hand_ik: HandBallIK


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
	_apply_body_pbr()
	if _anim:
		_anim.active = true
		_play(ANIM_IDLE, 0.0)
		_gait = "Idle"


## Scales so the Idle head bone sits at TARGET_HEAD_Y and Idle soles sit on y=0.
## (Planting the Foot bone itself at 0 left soles ~6 cm under the court.)
func _apply_metric_scale() -> void:
	if _skeleton == null:
		return
	var head_idx := _skeleton.find_bone("Head")
	var foot_idx := _skeleton.find_bone("Foot.L")
	if head_idx < 0 or foot_idx < 0:
		_model.scale = Vector3.ONE * 0.57
		return
	var head_y := _skeleton.get_bone_global_pose(head_idx).origin.y
	_stand_foot_y = _skeleton.get_bone_global_pose(foot_idx).origin.y
	if _anim and _anim.has_animation(ANIM_IDLE):
		var idle := _anim.get_animation(ANIM_IDLE)
		head_y = ClipSampler.sample_global(idle, _skeleton, head_idx, 0.0).origin.y
		_stand_foot_y = ClipSampler.sample_global(idle, _skeleton, foot_idx, 0.0).origin.y
	_sole_offset = _measure_sole_offset(foot_idx)
	var sole_y := _stand_foot_y - _sole_offset
	var s := TARGET_HEAD_Y / maxf(head_y - sole_y, 0.01)
	_model.scale = Vector3.ONE * s
	_model.position.y = -sole_y * s


## Foot bone height above the lowest bind-pose vertex (skeleton units).
func _measure_sole_offset(foot_idx: int) -> float:
	if _body_mesh == null or _body_mesh.mesh == null or _body_mesh.skin == null:
		return _sole_offset
	var skin := _body_mesh.skin
	var foot_bind_y := INF
	for i in skin.get_bind_count():
		if skin.get_bind_name(i) == _skeleton.get_bone_name(foot_idx):
			foot_bind_y = skin.get_bind_pose(i).affine_inverse().origin.y
			break
	if foot_bind_y == INF:
		return _sole_offset
	var mesh := _body_mesh.mesh
	var key := mesh.get_instance_id()
	if not _lowest_vertex_cache.has(key):
		var lowest := INF
		for surf in mesh.get_surface_count():
			for v in mesh.surface_get_arrays(surf)[Mesh.ARRAY_VERTEX]:
				lowest = minf(lowest, v.y)
		_lowest_vertex_cache[key] = lowest
	var lowest_y: float = _lowest_vertex_cache[key]
	if lowest_y == INF:
		return _sole_offset
	return maxf(0.0, foot_bind_y - lowest_y)


## Skeletal post-animation layers, in order: locomotion blend → balance →
## foot plant → hand–ball IK (hands solve against the final pelvis height).
func install_body_layers(motion: BodyMotion) -> void:
	if _skeleton == null or _anim == null or _locomotion_layer != null:
		return
	_locomotion_layer = LocomotionBlendLayer.new()
	_locomotion_layer.name = "LocomotionBlendLayer"
	_locomotion_layer.configure(self, _anim, motion)
	_skeleton.add_child(_locomotion_layer)
	_balance_layer = BalanceLayer.new()
	_balance_layer.name = "BalanceLayer"
	_balance_layer.configure(self, motion)
	_skeleton.add_child(_balance_layer)
	_foot_plant = FootPlantIK.new()
	_foot_plant.name = "FootPlantIK"
	_foot_plant.configure(motion, _sole_offset, _stand_foot_y)
	_skeleton.add_child(_foot_plant)
	_hand_ik = HandBallIK.new()
	_hand_ik.name = "HandBallIK"
	_hand_ik.configure(self, motion)
	_skeleton.add_child(_hand_ik)


func locomotion_layer() -> LocomotionBlendLayer:
	return _locomotion_layer


func balance_layer() -> BalanceLayer:
	return _balance_layer


func foot_plant() -> FootPlantIK:
	return _foot_plant


func hand_ik() -> HandBallIK:
	return _hand_ik


func sole_offset() -> float:
	return _sole_offset


func locomotion_forced_idle() -> bool:
	return _force_idle


func locomotion_uses_carry() -> bool:
	return _use_carry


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


## Skin / face / hair keep authored colours; add procedural PBR maps only.
func _apply_body_pbr() -> void:
	if _body_mesh == null or _body_mesh.mesh == null:
		return
	_override_surface_pbr(SURF_SKIN, false)
	_override_surface_pbr(SURF_FACE, false)
	_override_surface_pbr(SURF_HAIR, true)


func _override_surface_pbr(surface: int, is_hair: bool) -> void:
	if surface < 0 or surface >= _body_mesh.get_surface_override_material_count():
		return
	var src := _body_mesh.get_active_material(surface)
	var col := Color(0.82, 0.62, 0.48) if not is_hair else Color(0.12, 0.09, 0.07)
	if src is BaseMaterial3D:
		col = (src as BaseMaterial3D).albedo_color
	var mat := PbrLibrary.hair(col) if is_hair else PbrLibrary.skin(col)
	_body_mesh.set_surface_override_material(surface, mat)


## Home/Away kit colours on Shirt/Pants surfaces (Skin/Face/Hair untouched).
## `shorts` empty → darkened primary. Keeps skeleton / clips / HandR intact.
func apply_kit_tint(kit: Color, shorts: Color = Color(0, 0, 0, 0)) -> void:
	if _body_mesh == null:
		return
	_kit_color = kit
	if shorts.a <= 0.001:
		_shorts_color = kit.darkened(0.18)
	else:
		_shorts_color = shorts
	if _shirt_mat == null:
		_shirt_mat = PbrLibrary.fabric(Color.WHITE, 1.0)
	if _pants_mat == null:
		_pants_mat = PbrLibrary.fabric(Color.WHITE, 1.05)
	if _belt_mat == null:
		_belt_mat = PbrLibrary.leather(Color.WHITE)
	# Prefer saturated team hue; slight fabric wash so lighting still reads.
	_shirt_mat.albedo_color = kit.lerp(Color(0.88, 0.86, 0.82), 0.12)
	_pants_mat.albedo_color = _shorts_color.lerp(Color(0.55, 0.52, 0.48), 0.18)
	_belt_mat.albedo_color = _shorts_color.darkened(0.35)
	# Surface overrides — never whole-mesh material_override (that painted skin).
	_body_mesh.material_override = null
	_body_mesh.set_surface_override_material(SURF_SHIRT, _shirt_mat)
	_body_mesh.set_surface_override_material(SURF_PANTS, _pants_mat)
	_body_mesh.set_surface_override_material(SURF_BELT, _belt_mat)
	_refresh_number_contrast()


func set_jersey_number(number: int) -> void:
	_jersey_number = maxi(0, number)
	_ensure_number_labels()
	var txt := str(_jersey_number) if _jersey_number > 0 else ""
	if _number_back:
		_number_back.text = txt
	if _number_chest:
		_number_chest.text = txt
	_refresh_number_contrast()
	_sync_number_transforms()


func jersey_number() -> int:
	return _jersey_number


func kit_color() -> Color:
	return _kit_color


func shirt_albedo() -> Color:
	if _shirt_mat:
		return _shirt_mat.albedo_color
	return _kit_color


func shirt_has_pbr() -> bool:
	return (
		_shirt_mat != null
		and _shirt_mat.albedo_texture != null
		and _shirt_mat.orm_texture != null
		and _shirt_mat.normal_enabled
	)


func has_jersey_number() -> bool:
	return (
		_jersey_number > 0
		and _number_back != null
		and not _number_back.text.strip_edges().is_empty()
	)


func number_back_label() -> Label3D:
	return _number_back


func _ensure_number_labels() -> void:
	if _number_back != null and is_instance_valid(_number_back):
		return
	# Labels live on this node (unscaled), not under the metric-scaled glTF,
	# so court-readable size is independent of CHR pack scale.
	_number_back = _make_number_label("JerseyNumberBack")
	_number_back.font_size = 140
	add_child(_number_back)

	_number_chest = _make_number_label("JerseyNumberChest")
	_number_chest.font_size = 88
	add_child(_number_chest)
	_sync_number_transforms()


func _make_number_label(node_name: String) -> Label3D:
	var label := Label3D.new()
	label.name = node_name
	# Fixed to body facing (not full billboard) so back/chest read as kit print.
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.pixel_size = 0.0065
	label.outline_size = 16
	label.modulate = Color(0.98, 0.98, 0.98)
	label.outline_modulate = Color(0.05, 0.06, 0.08, 0.9)
	label.no_depth_test = false
	label.render_priority = 4
	label.shaded = false
	label.double_sided = true
	return label


## Keep numbers on Torso in this node's local space (metres).
func _sync_number_transforms() -> void:
	if _number_back == null and _number_chest == null:
		return
	var torso_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.15, 0.0))
	if _skeleton != null and _model != null:
		var bone_name := "Torso"
		if _skeleton.find_bone(bone_name) < 0:
			bone_name = "Abdomen"
		if _skeleton.find_bone(bone_name) < 0:
			bone_name = "Hips"
		var bone_idx := _skeleton.find_bone(bone_name)
		if bone_idx >= 0:
			# Skeleton pose → model local → SkinnedPlayerVisual local.
			var skel_pose := _skeleton.get_bone_global_pose(bone_idx)
			torso_xf = _model.transform * _skeleton.transform * skel_pose
	var origin := torso_xf.origin
	# Model rests facing −Z; back number sits behind the jersey, chest in front.
	var forward := -torso_xf.basis.z.normalized()
	var up := torso_xf.basis.y.normalized()
	if up.length_squared() < 0.01:
		up = Vector3.UP
	if forward.length_squared() < 0.01:
		forward = Vector3(0, 0, -1)
	if _number_back:
		_number_back.position = origin + up * 0.05 - forward * 0.17
		_number_back.rotation = Vector3(0.0, PI, 0.0)
	if _number_chest:
		_number_chest.position = origin + up * 0.01 + forward * 0.15
		_number_chest.rotation = Vector3.ZERO


func _refresh_number_contrast() -> void:
	if _number_back == null and _number_chest == null:
		return
	var lum := _kit_color.r * 0.299 + _kit_color.g * 0.587 + _kit_color.b * 0.114
	var fill: Color
	var outline: Color
	if lum > 0.55:
		fill = Color(0.08, 0.09, 0.12)
		outline = Color(0.95, 0.95, 0.97, 0.75)
	else:
		fill = Color(0.98, 0.98, 0.99)
		outline = Color(0.05, 0.06, 0.08, 0.9)
	for label in [_number_back, _number_chest]:
		if label == null:
			continue
		label.modulate = fill
		label.outline_modulate = outline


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
	_sync_number_transforms()
	_force_idle = force_idle
	_use_carry = carrying and not dribbling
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
	_force_idle = true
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
