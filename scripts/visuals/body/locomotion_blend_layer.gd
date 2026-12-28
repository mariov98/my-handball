extends SkeletonModifier3D
class_name LocomotionBlendLayer

## Phase-synced Walk ↔ Run blend driven by real planar speed (ANM-006).
## AnimationPlayer still picks the headline clip (and keeps crossfades for
## Idle / Jump / Throw / Catch); this layer overrides bone poses afterwards:
## - Locomotion gaits: whole body = Walk/Run blended at one shared gait phase.
## - Throw / Catch overlays: legs keep the locomotion blend, upper body plays
##   the action clip (upper/lower body separation).
## Cadence is speed-matched from each clip's analysed stride so feet don't skate.

const LOWER_BONES := [
	"Body_2", "UpperLeg.L", "LowerLeg.L", "Foot.L", "PoleTarget.L",
	"UpperLeg.R", "LowerLeg.R", "Foot.R", "PoleTarget.R",
]
## Planar speed (m/s) where the layer starts / reaches full weight.
const WEIGHT_SPEED_START := 0.25
const WEIGHT_SPEED_FULL := 0.9
## Sprint cadence cap relative to the Run clip's authored cadence.
const MAX_CADENCE_SCALE := 2.3
const BLEND_IN_RATE := 7.0
const BLEND_OUT_RATE := 9.0

enum Mode { OFF, FULL, LEGS }

var _visual: SkinnedPlayerVisual
var _anim: AnimationPlayer
var _motion: BodyMotion
var _lower_set: Dictionary = {}
var _phase: float = 0.0
var _upper_w: float = 0.0
var _lower_w: float = 0.0
var _run_blend: float = 0.0
var _mode: int = Mode.OFF


func configure(visual: SkinnedPlayerVisual, anim: AnimationPlayer, motion: BodyMotion) -> void:
	_visual = visual
	_anim = anim
	_motion = motion
	for bone_name in LOWER_BONES:
		_lower_set[bone_name] = true


func phase() -> float:
	return _phase


func lower_weight() -> float:
	return _lower_w


func upper_weight() -> float:
	return _upper_w


func run_blend() -> float:
	return _run_blend


func mode() -> int:
	return _mode


## Authored ground speeds (m/s) of the active walk / run clips.
func authored_speeds() -> Vector2:
	var sk := get_skeleton()
	var clips := _clips()
	if sk == null or clips.is_empty():
		return Vector2.ZERO
	var s := _skeleton_scale(sk)
	return Vector2(
		float(ClipSampler.analyze_gait(clips[0], sk)["speed"]) * s,
		float(ClipSampler.analyze_gait(clips[1], sk)["speed"]) * s
	)


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _visual == null or _anim == null or _motion == null:
		return
	var dt := get_process_delta_time()
	var clips := _clips()
	if clips.is_empty():
		return
	var walk: Animation = clips[0]
	var run: Animation = clips[1]
	var gw := ClipSampler.analyze_gait(walk, sk)
	var gr := ClipSampler.analyze_gait(run, sk)

	var forward_speed := _forward_speed(sk)
	_mode = _mode_for_gait(_visual.current_gait())
	var w := smoothstep(WEIGHT_SPEED_START, WEIGHT_SPEED_FULL, forward_speed)
	var upper_target := w if _mode == Mode.FULL else 0.0
	var lower_target := w if _mode != Mode.OFF else 0.0
	_upper_w = _approach(_upper_w, upper_target, dt)
	_lower_w = _approach(_lower_w, lower_target, dt)
	_advance_phase(forward_speed, gw, gr, _skeleton_scale(sk), dt)
	if _upper_w <= 0.001 and _lower_w <= 0.001:
		return

	var t_walk := fposmod(_phase + float(gw["touchdown"]), 1.0) * walk.length
	var t_run := fposmod(_phase + float(gr["touchdown"]), 1.0) * run.length
	for bone_name in ClipSampler.tracks_for(walk).keys():
		var bone := sk.find_bone(bone_name)
		if bone < 0:
			continue
		var weight := _lower_w if _lower_set.has(bone_name) else _upper_w
		if weight <= 0.001:
			continue
		var pw := ClipSampler.sample_local(walk, sk, bone, t_walk)
		var pr := ClipSampler.sample_local(run, sk, bone, t_run)
		var pos := pw.origin.lerp(pr.origin, _run_blend)
		var rot := pw.basis.get_rotation_quaternion().slerp(
			pr.basis.get_rotation_quaternion(), _run_blend
		)
		sk.set_bone_pose_position(bone, sk.get_bone_pose_position(bone).lerp(pos, weight))
		sk.set_bone_pose_rotation(bone, sk.get_bone_pose_rotation(bone).slerp(rot, weight))


func _advance_phase(speed: float, gw: Dictionary, gr: Dictionary, scale: float, dt: float) -> void:
	var v_walk := float(gw["speed"]) * scale
	var v_run := float(gr["speed"]) * scale
	if v_run <= v_walk + 0.01:
		v_run = v_walk + 0.01
	_run_blend = clampf((speed - v_walk) / (v_run - v_walk), 0.0, 1.0)
	var stride_walk := maxf(v_walk * float(gw["length"]), 0.2)
	var stride_run := maxf(v_run * float(gr["length"]), 0.2)
	var stride := lerpf(stride_walk, stride_run, _run_blend)
	var cadence := speed / stride
	var max_cadence := MAX_CADENCE_SCALE / maxf(float(gr["length"]), 0.05)
	_phase = fposmod(_phase + minf(cadence, max_cadence) * dt, 1.0)


## Speed along the body's facing; strafing uses the AnimationPlayer pose
## because the pack has no lateral / backpedal clips.
func _forward_speed(sk: Skeleton3D) -> float:
	var fwd := sk.global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		return 0.0
	return maxf(0.0, _motion.planar_velocity.dot(fwd.normalized()))


func _mode_for_gait(gait: String) -> int:
	if _visual.locomotion_forced_idle():
		return Mode.OFF
	match gait:
		"Idle", "Walk", "Run", "Sprint", "Dribble":
			return Mode.FULL
		"Throw", "Catch":
			return Mode.LEGS
	return Mode.OFF


func _clips() -> Array:
	var carry := _visual.locomotion_uses_carry()
	var walk_name := SkinnedPlayerVisual.ANIM_WALK_CARRY if carry else SkinnedPlayerVisual.ANIM_WALK
	var run_name := SkinnedPlayerVisual.ANIM_RUN_CARRY if carry else SkinnedPlayerVisual.ANIM_RUN
	if not _anim.has_animation(walk_name) or not _anim.has_animation(run_name):
		walk_name = SkinnedPlayerVisual.ANIM_WALK
		run_name = SkinnedPlayerVisual.ANIM_RUN
	if not _anim.has_animation(walk_name) or not _anim.has_animation(run_name):
		return []
	return [_anim.get_animation(walk_name), _anim.get_animation(run_name)]


func _approach(current: float, target: float, dt: float) -> float:
	var rate := BLEND_IN_RATE if target > current else BLEND_OUT_RATE
	return move_toward(current, target, rate * dt)


static func _skeleton_scale(sk: Skeleton3D) -> float:
	return sk.global_basis.get_scale().x
