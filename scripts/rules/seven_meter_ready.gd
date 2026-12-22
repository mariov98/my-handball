extends RefCounted
class_name SevenMeterReady

## Wave 4 / R3.11: approx 7 m ready-window tick peeled from MatchController
## (Arch §14 / R9.3). MatchPlayState still holds seven_m_live / timer /
## award_team flags. RestartOrchestration still arms after RULE_RESTART
## goes LIVE. CompetitionRuleset still owns the ready limit. Zero feel
## change — same stall → goal throw, charging pause, and clear-on-lost-ball
## as prior MatchController math. Team control stays.

## Host is MatchController — ball / charge / ruleset / LIVE state stay there.
var _host: Node


func bind(host: Node) -> void:
	_host = host


func clear() -> void:
	if _host == null:
		return
	var play_state = _host.get("play_state")
	if play_state != null and play_state.has_method("clear_seven_m_ready"):
		play_state.clear_seven_m_ready()
		return
	_host.set("_seven_m_live", false)
	_host.set("_seven_m_timer", 0.0)


## Approx ready limit on 7 m — stall → goal throw to defense.
func tick(delta: float) -> void:
	if _host == null:
		return
	var live: bool = bool(_host.get("_seven_m_live"))
	var match_state = _host.get("match_state")
	if not live or match_state != MatchController.MatchState.LIVE:
		return
	var timer: float = float(_host.get("_seven_m_timer")) + delta
	_host.set("_seven_m_timer", timer)
	var award_team: int = int(_host.get("_seven_m_award_team"))
	var ball: Ball = _host.get("ball") as Ball
	# Shot / pass / lost ball clears the window.
	if ball == null or ball.carrier == null or ball.carrier.team_id != award_team:
		clear()
		return
	if bool(_host.get("_charging")):
		return
	var rs: CompetitionRuleset = _host.get("competition_ruleset") as CompetitionRuleset
	var seven_limit := (
		rs.seven_m_ready_limit_s if rs else HandballRules.SEVEN_M_READY_LIMIT_S
	)
	if timer < seven_limit:
		return
	clear()
	var defend := 1 - award_team
	var spot := Vector3(0.0, 0.0, -16.8 if defend == 0 else 16.8)
	var rules: HandballRules = _host.get("rules") as HandballRules
	if rules == null:
		return
	# Clear contact-foul warrants so the restart isn't treated as a personal foul.
	rules.last_fouler = null
	rules.last_foul_warrants_exclusion = false
	rules.last_foul_warrants_red = false
	rules.last_foul_kind = ""
	rules.rule_violation.emit(
		"goal_throw",
		"7 m — time expired",
		defend,
		spot
	)
