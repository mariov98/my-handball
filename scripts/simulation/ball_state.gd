extends RefCounted
class_name BallState

## Thin possession facade over existing Ball.carrier authority (Arch §11).
## Does not rewrite physics — Free / Held / InFlight mirrors of carrier + freeze.

enum Mode { FREE, HELD, IN_FLIGHT }

var _ball: Ball = null


func bind(ball: Ball) -> void:
	_ball = ball


func ball() -> Ball:
	return _ball


func mode() -> Mode:
	if _ball == null or not is_instance_valid(_ball):
		return Mode.FREE
	if _ball.carrier != null and is_instance_valid(_ball.carrier):
		return Mode.HELD
	if _ball.freeze:
		return Mode.FREE
	if _ball.linear_velocity.length_squared() > 0.25:
		return Mode.IN_FLIGHT
	return Mode.FREE


func is_held() -> bool:
	return mode() == Mode.HELD


func is_free() -> bool:
	return mode() == Mode.FREE


func is_in_flight() -> bool:
	return mode() == Mode.IN_FLIGHT


func carrier() -> Player:
	if _ball == null or not is_instance_valid(_ball):
		return null
	return _ball.carrier


func mode_label() -> String:
	match mode():
		Mode.HELD:
			return "Held"
		Mode.IN_FLIGHT:
			return "InFlight"
		_:
			return "Free"
