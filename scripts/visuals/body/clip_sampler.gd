extends RefCounted
class_name ClipSampler

## Samples skeleton bone tracks from an Animation without playing it, and
## analyses in-place locomotion clips (authored ground speed + right-foot
## touchdown phase) so blends can be phase-synced and speed-matched.
## Assumes the rig faces +Z in skeleton space (true for CHR_Player_Base).

const ANALYSIS_SAMPLES := 64
## Foot height above the clip's lowest foot point that still counts as contact
## (skeleton units; ≈ 5 cm on the metric-scaled Quaternius rig).
const CONTACT_BAND := 0.06

## Animation instance id → { bone_name: { "pos": track, "rot": track } }
static var _track_cache: Dictionary = {}
## Animation instance id → analysis Dictionary (see analyze_gait).
static var _gait_cache: Dictionary = {}


static func tracks_for(anim: Animation) -> Dictionary:
	var key := anim.get_instance_id()
	if _track_cache.has(key):
		return _track_cache[key]
	var map := {}
	for i in anim.get_track_count():
		var bone := str(anim.track_get_path(i).get_concatenated_subnames())
		if bone.is_empty():
			continue
		var entry: Dictionary = map.get(bone, {})
		match anim.track_get_type(i):
			Animation.TYPE_POSITION_3D:
				entry["pos"] = i
			Animation.TYPE_ROTATION_3D:
				entry["rot"] = i
		map[bone] = entry
	_track_cache[key] = map
	return map


## Local bone pose at `time` (falls back to rest for missing tracks).
static func sample_local(anim: Animation, skeleton: Skeleton3D, bone: int, time: float) -> Transform3D:
	var rest := skeleton.get_bone_rest(bone)
	var entry: Dictionary = tracks_for(anim).get(skeleton.get_bone_name(bone), {})
	var pos := rest.origin
	var rot := rest.basis.get_rotation_quaternion()
	if entry.has("pos"):
		pos = anim.position_track_interpolate(int(entry["pos"]), time)
	if entry.has("rot"):
		rot = anim.rotation_track_interpolate(int(entry["rot"]), time)
	return Transform3D(Basis(rot), pos)


static func sample_global(anim: Animation, skeleton: Skeleton3D, bone: int, time: float) -> Transform3D:
	var xf := sample_local(anim, skeleton, bone, time)
	var parent := skeleton.get_bone_parent(bone)
	while parent >= 0:
		xf = sample_local(anim, skeleton, parent, time) * xf
		parent = skeleton.get_bone_parent(parent)
	return xf


## Returns { "speed": skeleton units/s, "touchdown": 0..1, "length": s }.
## speed = mean backward travel of whichever foot is planted (in-place clip ⇒
## the ground speed the clip was authored for).
static func analyze_gait(anim: Animation, skeleton: Skeleton3D) -> Dictionary:
	var key := anim.get_instance_id()
	if _gait_cache.has(key):
		return _gait_cache[key]
	var feet := [skeleton.find_bone("Foot.L"), skeleton.find_bone("Foot.R")]
	var result := {"speed": 0.0, "touchdown": 0.0, "length": anim.length}
	if feet[0] < 0 or feet[1] < 0 or anim.length <= 0.0:
		_gait_cache[key] = result
		return result
	var dt := anim.length / float(ANALYSIS_SAMPLES)
	var ys := [PackedFloat32Array(), PackedFloat32Array()]
	var zs := [PackedFloat32Array(), PackedFloat32Array()]
	var floor_y := INF
	for i in ANALYSIS_SAMPLES:
		for side in 2:
			var o := sample_global(anim, skeleton, feet[side], dt * i).origin
			ys[side].append(o.y)
			zs[side].append(o.z)
			floor_y = minf(floor_y, o.y)
	var travel := 0.0
	var planted_time := 0.0
	var touchdown := -1
	for side in 2:
		for i in ANALYSIS_SAMPLES:
			var j := (i + 1) % ANALYSIS_SAMPLES
			var here: bool = ys[side][i] - floor_y < CONTACT_BAND
			var next: bool = ys[side][j] - floor_y < CONTACT_BAND
			if here and next:
				travel += zs[side][i] - zs[side][j]
				planted_time += dt
			var prev: bool = ys[side][(i - 1 + ANALYSIS_SAMPLES) % ANALYSIS_SAMPLES] - floor_y < CONTACT_BAND
			if side == 1 and touchdown < 0 and here and not prev:
				touchdown = i
	if planted_time > 0.0:
		result["speed"] = maxf(0.0, travel / planted_time)
	result["touchdown"] = float(maxi(touchdown, 0)) / float(ANALYSIS_SAMPLES)
	_gait_cache[key] = result
	return result
