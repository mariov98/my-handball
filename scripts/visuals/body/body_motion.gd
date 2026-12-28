extends RefCounted
class_name BodyMotion

## Per-player motion snapshot written by Player each physics tick and read by the
## skeletal layers (locomotion blend, balance, foot plant, hand-ball IK).
## Visual-only (ANM-007): nothing here feeds back into simulation outcomes.

const PIVOT_NONE := -1
const PIVOT_LEFT := 0
const PIVOT_RIGHT := 1

## Low-pass time constant for planar acceleration (raw lerp accel spikes per tick).
const ACCEL_SMOOTH_S := 0.12

var planar_velocity: Vector3 = Vector3.ZERO
## Smoothed planar acceleration (world, m/s²).
var planar_accel: Vector3 = Vector3.ZERO
var speed: float = 0.0
var grounded: bool = true
var has_ball: bool = false
var dribbling: bool = false
var pivot_foot: int = PIVOT_NONE
var mass_kg: float = 82.0

var ball_position: Vector3 = Vector3.ZERO
var ball_velocity: Vector3 = Vector3.ZERO
var ball_known: bool = false
## Seconds until a free / passed ball reaches the chest; INF when not incoming.
var ball_time_to_contact: float = INF
## True while this player's own hand owns the ball (held, not dribbling).
var ball_in_own_hand: bool = false

## Planar impulses (N·s, world) from body contact; drained by BalanceLayer.
var _pending_impulse: Vector3 = Vector3.ZERO
var _prev_velocity: Vector3 = Vector3.ZERO
var _has_prev: bool = false


func update_kinematics(velocity: Vector3, on_floor: bool, delta: float) -> void:
	var planar := Vector3(velocity.x, 0.0, velocity.z)
	if _has_prev and delta > 0.0:
		var raw := (planar - _prev_velocity) / delta
		var k := 1.0 - exp(-delta / ACCEL_SMOOTH_S)
		planar_accel = planar_accel.lerp(raw, k)
	_prev_velocity = planar
	_has_prev = true
	planar_velocity = planar
	speed = planar.length()
	grounded = on_floor


func update_ball(pos: Vector3, vel: Vector3, chest: Vector3, own_vel: Vector3, incoming: bool) -> void:
	ball_known = true
	ball_position = pos
	ball_velocity = vel
	ball_time_to_contact = INF
	if not incoming:
		return
	var rel := pos - chest
	var dist := rel.length()
	if dist < 0.01:
		ball_time_to_contact = 0.0
		return
	var closing := -(vel - own_vel).dot(rel / dist)
	if closing > 0.5:
		ball_time_to_contact = dist / closing


func clear_ball() -> void:
	ball_known = false
	ball_time_to_contact = INF


func add_impulse(impulse: Vector3) -> void:
	_pending_impulse += Vector3(impulse.x, 0.0, impulse.z)


func take_impulse() -> Vector3:
	var out := _pending_impulse
	_pending_impulse = Vector3.ZERO
	return out


func reset() -> void:
	planar_velocity = Vector3.ZERO
	planar_accel = Vector3.ZERO
	speed = 0.0
	_pending_impulse = Vector3.ZERO
	_has_prev = false
