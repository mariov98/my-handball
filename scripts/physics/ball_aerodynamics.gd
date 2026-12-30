extends RefCounted
class_name BallAerodynamics

## Free-flight forces on the handball (BALL-GFX-003 / high-fidelity ball physics).
## - Quadratic drag: F = ½ ρ C_d A |v| v
## - Magnus lift:    F = ½ ρ C_L A |v|² (ω̂ × v̂), C_L from spin ratio S = r|ω⊥| / |v|
## - Spin decay from air torque, and rolling resistance on the court.
## Uses the ball's real mass (0.45 kg, IHF size 3 range) and its collision radius
## (0.12 m — enlarged from the regulation ~0.095 m for readability), so drag at
## shot speed stays close to the previous hand-tuned flight feel. World gravity
## stays at the project's gameplay value (18 m/s²); aerodynamics don't touch it.

const AIR_DENSITY := 1.204
const DRAG_COEFFICIENT := 0.47
## C_L ≈ LIFT_SLOPE × S, capped (smooth-sphere range for S < ~0.3).
const LIFT_SLOPE := 1.0
const MAX_LIFT_COEFFICIENT := 0.3
## Fraction of spin lost per second in flight.
const SPIN_DECAY_PER_S := 0.35
## Rolling resistance coefficient (synthetic / PU ball on sports floor).
const ROLLING_RESISTANCE := 0.03
## Below this speed the ball is treated as resting (no aero work).
const MIN_AERO_SPEED := 0.4


static func cross_section(radius: float) -> float:
	return PI * radius * radius


## Drag acceleration (m/s²) for a velocity.
static func drag_accel(velocity: Vector3, mass: float, radius: float) -> Vector3:
	var speed := velocity.length()
	if speed < 1e-4:
		return Vector3.ZERO
	var k := 0.5 * AIR_DENSITY * DRAG_COEFFICIENT * cross_section(radius) / mass
	return -velocity * speed * k


## Magnus acceleration (m/s²) from spin; backspin on a forward throw lifts.
static func magnus_accel(velocity: Vector3, spin: Vector3, mass: float, radius: float) -> Vector3:
	var speed := velocity.length()
	var spin_rate := spin.length()
	if speed < 1e-3 or spin_rate < 1e-3:
		return Vector3.ZERO
	var v_hat := velocity / speed
	var side := spin.cross(v_hat)
	var spin_perp := side.length()
	if spin_perp < 1e-4:
		return Vector3.ZERO
	var spin_ratio := radius * spin_perp / speed
	var c_l := minf(LIFT_SLOPE * spin_ratio, MAX_LIFT_COEFFICIENT)
	var force := 0.5 * AIR_DENSITY * c_l * cross_section(radius) * speed * speed
	return side / spin_perp * (force / mass)


## Spin for a release: backspin from the overhand wrist snap plus a little
## rifle spin along the throw (`dir` is normalised).
static func release_spin(dir: Vector3, backspin_rad_s: float, rifle_rad_s: float) -> Vector3:
	var axis := dir.cross(Vector3.UP)
	if axis.length_squared() < 0.01:
		axis = Vector3.RIGHT
	return axis.normalized() * backspin_rad_s + dir * rifle_rad_s


## Advances a free ball one physics step. Returns [velocity, angular_velocity].
static func step(
	velocity: Vector3, spin: Vector3, mass: float, radius: float, on_floor: bool, gravity: float, delta: float
) -> Array:
	if velocity.length() < MIN_AERO_SPEED:
		return [velocity, spin]
	var accel := drag_accel(velocity, mass, radius)
	if on_floor:
		var planar := Vector3(velocity.x, 0.0, velocity.z)
		var planar_speed := planar.length()
		if planar_speed > 1e-3:
			var roll_decel := minf(ROLLING_RESISTANCE * gravity, planar_speed / maxf(delta, 1e-4))
			accel -= planar / planar_speed * roll_decel
	else:
		accel += magnus_accel(velocity, spin, mass, radius)
		spin *= maxf(0.0, 1.0 - SPIN_DECAY_PER_S * delta)
	return [velocity + accel * delta, spin]
