extends RefCounted
class_name BodyContact

## Momentum exchange when two player capsules collide with real closing speed.
## move_and_slide already stops interpenetration; this adds the physics the
## slide drops: the heavier / faster body carries through and the other is
## shoved, per a low-restitution impulse along the contact normal:
##   j = (1 + e) · v_close / (1/m₁ + 1/m₂)
## A set (slow, grounded) body braces and counts as heavier. Each pair resolves
## at most once per cooldown so both players' slide reports don't double-apply.
## Fouls stay with FoulDetector; this only changes velocities and feeds the
## visual stagger (BodyMotion impulses).

const RESTITUTION := 0.15
## Closing speeds below this are ordinary jostling — left to the slide.
const MIN_CLOSING_SPEED := 1.2
const MAX_DELTA_V := 2.2
const BRACE_SPEED := 1.0
const BRACE_MASS_SCALE := 1.6
const PAIR_COOLDOWN_MS := 250

static var _last_pair_ms: Dictionary = {}
## Contacts resolved since launch (smoke / profiling).
static var resolved_total: int = 0


## Call right after move_and_slide with the velocity the body had before it.
## Returns the number of contacts resolved this tick.
static func resolve(body: Player, pre_slide_velocity: Vector3) -> int:
	var resolved := 0
	for i in body.get_slide_collision_count():
		var col := body.get_slide_collision(i)
		var other := col.get_collider() as Player
		if other == null or other == body or other.on_bench or other.excluded:
			continue
		var n := col.get_normal()
		n.y = 0.0
		if n.length_squared() < 1e-4:
			continue
		n = n.normalized()
		var v1 := Vector3(pre_slide_velocity.x, 0.0, pre_slide_velocity.z)
		var v2 := Vector3(other.velocity.x, 0.0, other.velocity.z)
		var closing := -(v1 - v2).dot(n)
		if closing < MIN_CLOSING_SPEED or not _claim_pair(body, other):
			continue
		var m1 := _effective_mass(body, v1)
		var m2 := _effective_mass(other, v2)
		var j := (1.0 + RESTITUTION) * closing / (1.0 / m1 + 1.0 / m2)
		var v1n_after := v1.dot(n) + minf(j / m1, MAX_DELTA_V)
		body.velocity -= n * body.velocity.dot(n)
		body.velocity += n * v1n_after
		other.velocity -= n * minf(j / m2, MAX_DELTA_V)
		body.receive_body_impulse(n * j)
		other.receive_body_impulse(-n * j)
		resolved += 1
	resolved_total += resolved
	return resolved


static func impulse_magnitude(m1: float, m2: float, closing: float) -> float:
	return (1.0 + RESTITUTION) * closing / (1.0 / m1 + 1.0 / m2)


static func _effective_mass(p: Player, planar_velocity: Vector3) -> float:
	var m := p.body_mass_kg()
	if p.is_on_floor() and planar_velocity.length() < BRACE_SPEED:
		m *= BRACE_MASS_SCALE
	return m


static func _claim_pair(a: Player, b: Player) -> bool:
	var lo := mini(a.get_instance_id(), b.get_instance_id())
	var hi := maxi(a.get_instance_id(), b.get_instance_id())
	var key := "%d:%d" % [lo, hi]
	var now := Time.get_ticks_msec()
	if now - int(_last_pair_ms.get(key, -PAIR_COOLDOWN_MS)) < PAIR_COOLDOWN_MS:
		return false
	_last_pair_ms[key] = now
	return true
