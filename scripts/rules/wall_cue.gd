extends RefCounted
class_name WallCue

## R3.1: 3 m wall presentation bookkeeping (HUD pip + floor ring).
## Peeled from MatchController — zero feel change; visuals only.

const HUD_TEXT := "3 m wall"
const RING_Y := 0.018

var active: bool = false
var spot: Vector3 = Vector3.ZERO
var gap: float = 3.2
var award_team: int = 0

var _ring: MeshInstance3D
var _mat: StandardMaterial3D
var _parent: Node3D
var _hud: CanvasLayer


func bind(parent: Node3D, hud: CanvasLayer = null) -> void:
	_parent = parent
	_hud = hud


func set_hud(hud: CanvasLayer) -> void:
	_hud = hud


## Show HUD + floor ring while defenders must observe ~3 m (forming / until throw).
func begin(at: Vector3, wall_gap: float, awarding_team_id: int) -> void:
	active = true
	spot = Vector3(at.x, 0.0, at.z)
	gap = maxf(wall_gap, 0.5)
	award_team = awarding_team_id
	_ensure_ring()
	if _ring != null and is_instance_valid(_ring):
		_ring.visible = true
		_ring.global_position = Vector3(spot.x, RING_Y, spot.z)
		_ring.global_rotation = Vector3.ZERO
		_apply_ring_radius(gap)
	_refresh_hud()


func clear() -> void:
	active = false
	award_team = 0
	if _ring != null and is_instance_valid(_ring):
		_ring.visible = false
	_refresh_hud()


## Clear when the restart throw leaves the awarding team (or play leaves the set piece).
## match_state ordinals must match MatchController / MatchSimulation MatchState.
func tick(match_state: int, live_state: int, restart_state: int, ball: Ball) -> void:
	if not active:
		return
	if match_state != live_state and match_state != restart_state:
		clear()
		return
	if match_state == restart_state:
		return
	# LIVE: keep cue until the awarding side releases / loses the ball.
	if ball == null or ball.carrier == null or ball.carrier.team_id != award_team:
		clear()


func is_ring_visible() -> bool:
	return (
		_ring != null
		and is_instance_valid(_ring)
		and _ring.visible
	)


func _refresh_hud() -> void:
	if _hud == null or not _hud.has_method("set_wall_cue"):
		return
	if active:
		_hud.set_wall_cue(true, HUD_TEXT)
	else:
		_hud.set_wall_cue(false)


func _ensure_ring() -> void:
	if _ring != null and is_instance_valid(_ring):
		return
	if _parent == null or not is_instance_valid(_parent):
		return
	_ring = MeshInstance3D.new()
	_ring.name = "ThreeMeterWallCue"
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.55, 0.82, 1.0, 0.42)
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.emission_enabled = true
	_mat.emission = Color(0.45, 0.75, 1.0)
	_mat.emission_energy_multiplier = 0.35
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring.material_override = _mat
	_ring.visible = false
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent.add_child(_ring)
	_apply_ring_radius(gap)


func _apply_ring_radius(wall_gap: float) -> void:
	if _ring == null or not is_instance_valid(_ring):
		return
	var torus := TorusMesh.new()
	var half_w := 0.05
	torus.inner_radius = maxf(0.2, wall_gap - half_w)
	torus.outer_radius = wall_gap + half_w
	torus.rings = 12
	torus.ring_segments = 48
	_ring.mesh = torus
