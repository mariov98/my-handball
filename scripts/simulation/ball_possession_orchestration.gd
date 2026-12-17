extends RefCounted
class_name BallPossessionOrchestration

## Ball give / clear / desync possession ownership peeled from MatchController
## (Arch §11 / R9.3). Owns carrier wiring + sticky-catch ignore resets + MatchPlayState
## possession flags for give/take/clear paths. Reuses thin BallState / MatchPlayState;
## ControlHandoff / AiConfigure / HUD / camera stay on the host. Does not rewrite Ball
## physics contracts (try_pickup / release ignore windows stay on Ball). Zero feel.
## Team control stays.

## Host is MatchController — roster helpers, rules callbacks, control/HUD stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


## Reliable restart/kickoff possession — never leave a free ball after a whistle.
## Clears sticky-catch ignore so Area/try_pickup cannot race the intended taker.
func give_ball_to(taker: Player) -> void:
	if taker == null or _host == null:
		return
	var ball: Ball = _host.get("ball") as Ball
	if ball == null:
		return
	if ball.carrier and ball.carrier != taker:
		ball.carrier.has_ball = false
		ball.carrier.dribbling = false
	ball.carrier = null
	ball._last_carrier = null
	ball._ignore_carrier_until = 0.0
	ball.freeze = false
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.global_position = taker.ball_attach.global_position
	if not ball.try_pickup(taker):
		# Force attach if Area/ignore timing races under load.
		ball.carrier = taker
		ball.freeze = true
		ball.collision_layer = 0
		ball.collision_mask = 0
		ball.global_position = taker.ball_attach.global_position
		ball.picked_up.emit(taker)
	taker.has_ball = true
	taker.dribbling = false
	var play_state: MatchPlayState = _host.get("play_state") as MatchPlayState
	if play_state:
		play_state.set_possession(taker)
	if taker.has_method("_ai_reset_possession_tracking"):
		taker._ai_reset_possession_tracking()


## Drop every carrier flag + restore free-ball collision. Clears sticky ignore.
func clear_possession() -> void:
	if _host == null:
		return
	var ball: Ball = _host.get("ball") as Ball
	if ball == null:
		return
	if ball.carrier:
		ball.carrier.has_ball = false
		ball.carrier.dribbling = false
	ball.carrier = null
	ball._last_carrier = null
	ball._ignore_carrier_until = 0.0
	ball.freeze = false
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.collision_layer = 4
	ball.collision_mask = 1 | 2
	for p in _all_players():
		p.has_ball = false
		p.dribbling = false
	var play_state: MatchPlayState = _host.get("play_state") as MatchPlayState
	if play_state:
		play_state.clear_possession_refs()


## MatchPlayState bookkeeping on natural Area / sticky pickup (host keeps rules/control/HUD).
func note_pickup(player: Player) -> void:
	if player == null or _host == null:
		return
	var play_state: MatchPlayState = _host.get("play_state") as MatchPlayState
	if play_state:
		play_state.set_possession(player)


## MatchPlayState bookkeeping on release (host keeps shot/pass event + HUD side effects).
func note_release() -> void:
	if _host == null:
		return
	var play_state: MatchPlayState = _host.get("play_state") as MatchPlayState
	if play_state:
		play_state.clear_possession_refs()


## has_ball / carrier mismatches leave the match with no usable control.
func fix_carrier_desync() -> void:
	if _host == null:
		return
	var ball: Ball = _host.get("ball") as Ball
	if ball == null:
		return
	# Ball thinks it has a carrier that disagrees / is gone.
	if ball.carrier != null:
		var c: Player = ball.carrier
		if not is_instance_valid(c) or c.excluded or c.on_bench:
			clear_possession()
			return
		if not c.has_ball:
			c.has_ball = true
			c.dribbling = false
		# Clear stray has_ball on others.
		for p in _all_players():
			if p != c and p.has_ball:
				p.has_ball = false
				p.dribbling = false
		return
	# Orphan has_ball with no carrier — drop the flag; free-ball chase resumes.
	for p in _all_players():
		if p.has_ball:
			p.has_ball = false
			p.dribbling = false


func _all_players() -> Array[Player]:
	if _host != null and _host.has_method("_all_players"):
		return _host.call("_all_players") as Array[Player]
	return [] as Array[Player]
