extends RefCounted
class_name UtilityEvaluator

## Utility AI foundation (Arch §8.6 / AI-001–002 / TEC-006).
## Scores a pass/shoot/move/mark candidate subset from match context.
## Highest score wins; callers still run ActionPipeline validation before craft.
## No adaptive profiles (AI-009 deferred).
## Duck-types player nodes — no Player class_name dep (avoids load cycles).

enum Candidate {
	PASS,
	SHOOT,
	MOVE,
	MARK,
}

## Tunable weights — keep close to existing heuristic priorities (feel-safe).
const W_SHOT_LANE := 3.4
const W_SHOT_DIST := 2.2
const W_SHOT_PRESSURE := -1.8
const W_SHOT_FORCE := 2.8
const W_SHOT_NINE := 1.7
const W_SHOT_CREASE := 2.2
const W_SHOT_BELT := 1.5
const W_SHOT_ATTR := 0.6

const W_PASS_BASE := 1.0
const W_PASS_FORWARD := 2.0
const W_PASS_SIDE := 1.6
const W_PASS_OPEN := 3.4
const W_PASS_PRESSURE := 2.4
const W_PASS_CIRCULATE := 1.5
const W_PASS_FORCE := 2.4
const W_PASS_MAN := 0.8
const W_PASS_ATTR := 0.5
const W_PASS_NO_TARGET := -99.0
## Contested dump penalty when a clearer lane should be preferred (R4.6a).
const W_PASS_CONTESTED := -2.4

const W_MOVE_BASE := 1.2
const W_MOVE_FAR := 1.0
const W_MOVE_FORCE_PEN := -3.2
const W_MOVE_OPEN_SHOT_PEN := -1.8

const W_MARK_BASE := 2.0
const W_MARK_CLOSE := 1.5
const W_MARK_HELP := 0.8
const W_MARK_NONE := -4.0

## Minimum winning margin vs runner-up; below this → treat as inconclusive (fallback).
const SCORE_MARGIN_MIN := 0.05


static func _finite(x: float) -> bool:
	return not (is_inf(x) or is_nan(x))


static func candidate_name(kind: int) -> String:
	match kind:
		Candidate.PASS:
			return "PASS"
		Candidate.SHOOT:
			return "SHOOT"
		Candidate.MOVE:
			return "MOVE"
		Candidate.MARK:
			return "MARK"
	return "UNKNOWN"


## Build carrier context from the live AI snapshot (AI-002).
## `player` / `pass_target` are CharacterBody3D (Player) — duck-typed.
static func carrier_context(
	player: CharacterBody3D,
	dist: float,
	under_pressure: bool,
	shot_lane: float,
	pass_target: CharacterBody3D,
	forward_pass: bool,
	side_outlet: bool,
	force_release: bool,
	step_warn: bool,
	nine_m: bool,
	open_shot: bool,
	crease_look: bool,
	belt_look: bool,
	facing_man: bool,
	shoot_cd: float,
	pass_cd: float
) -> Dictionary:
	var shoot_attr := 50
	var pass_attr := 50
	if player != null and player.get("definition") != null:
		var def: Variant = player.get("definition")
		if def != null:
			shoot_attr = int(def.get("shooting"))
			pass_attr = int(def.get("passing"))
	return {
		"dist": dist,
		"under_pressure": under_pressure,
		"shot_lane": shot_lane,
		"has_pass_target": pass_target != null,
		"pass_target": pass_target,
		"forward_pass": forward_pass,
		"side_outlet": side_outlet,
		"force_release": force_release,
		"step_warn": step_warn,
		"nine_m": nine_m,
		"open_shot": open_shot,
		"crease_look": crease_look,
		"belt_look": belt_look,
		"facing_man": facing_man,
		"shoot_ready": shoot_cd <= 0.0,
		"pass_ready": pass_cd <= 0.0,
		"shoot_attr": shoot_attr,
		"pass_attr": pass_attr,
	}


## Defensive mark context (subset for MARK vs hold-MOVE).
static func mark_context(
	has_mark: bool,
	mark_dist: float,
	has_help: bool,
	marking_carrier: bool
) -> Dictionary:
	return {
		"has_mark": has_mark,
		"mark_dist": mark_dist,
		"has_help": has_help,
		"marking_carrier": marking_carrier,
	}


static func score_shoot(ctx: Dictionary) -> float:
	if not bool(ctx.get("shoot_ready", true)):
		return -INF
	var dist := float(ctx.get("dist", 99.0))
	var lane := float(ctx.get("shot_lane", 0.0))
	var score := 0.0
	# Prefer the shooting belt / crease; punish deep holds.
	if dist <= 6.5:
		score += W_SHOT_DIST * 1.35
	elif dist <= 10.5:
		score += W_SHOT_DIST * (1.0 - (dist - 6.5) / 8.0)
	elif dist <= 14.0:
		score += W_SHOT_DIST * 0.25
	else:
		score -= 1.6
	score += W_SHOT_LANE * clampf(lane, 0.0, 1.0)
	if bool(ctx.get("under_pressure", false)):
		score += W_SHOT_PRESSURE
		if lane >= 0.52:
			score += 1.2
	if bool(ctx.get("open_shot", false)):
		score += 2.4
	if bool(ctx.get("nine_m", false)):
		score += W_SHOT_NINE
	if bool(ctx.get("crease_look", false)):
		score += W_SHOT_CREASE
	if bool(ctx.get("belt_look", false)):
		score += W_SHOT_BELT
	if bool(ctx.get("force_release", false)):
		score += W_SHOT_FORCE
		if not bool(ctx.get("has_pass_target", false)):
			score += 1.2
		elif not bool(ctx.get("forward_pass", false)) and not bool(ctx.get("side_outlet", false)):
			score += 1.0
	var attr := float(ctx.get("shoot_attr", 50))
	score += W_SHOT_ATTR * ((attr - 50.0) / 50.0)
	return score


static func score_pass(ctx: Dictionary) -> float:
	if not bool(ctx.get("pass_ready", true)):
		return -INF
	if not bool(ctx.get("has_pass_target", false)):
		return W_PASS_NO_TARGET
	var score := W_PASS_BASE
	var openness := float(ctx.get("pass_openness", float(ctx.get("shot_lane", 0.5))))
	if ctx.has("pass_openness"):
		openness = float(ctx["pass_openness"])
	score += W_PASS_OPEN * clampf(openness, 0.0, 1.0)
	# Prefer clear lanes; punish contested dumps so AI finds the open outlet (R4.6a).
	if openness < 0.35:
		score += W_PASS_CONTESTED
	elif openness >= 0.7:
		score += 1.0
	if bool(ctx.get("forward_pass", false)):
		score += W_PASS_FORWARD
	if bool(ctx.get("side_outlet", false)):
		score += W_PASS_SIDE
	if bool(ctx.get("under_pressure", false)):
		if bool(ctx.get("forward_pass", false)) or bool(ctx.get("side_outlet", false)):
			score += W_PASS_PRESSURE
		else:
			score -= 1.4
	if bool(ctx.get("force_release", false)) and (
		bool(ctx.get("forward_pass", false)) or bool(ctx.get("side_outlet", false))
	):
		score += W_PASS_FORCE
	if bool(ctx.get("step_warn", false)) and bool(ctx.get("under_pressure", false)):
		score += 1.0
	var dist := float(ctx.get("dist", 0.0))
	if dist > 11.5 and bool(ctx.get("forward_pass", false)):
		score += W_PASS_CIRCULATE
	if bool(ctx.get("facing_man", false)) and bool(ctx.get("under_pressure", false)):
		score += W_PASS_MAN
	# Don't dump when a clear shot is on.
	if bool(ctx.get("open_shot", false)) and dist <= 11.0:
		score -= 2.4
	if bool(ctx.get("crease_look", false)) and float(ctx.get("shot_lane", 0.0)) >= 0.4:
		score -= 1.2
	if bool(ctx.get("belt_look", false)):
		score -= 0.8
	var attr := float(ctx.get("pass_attr", 50))
	score += W_PASS_ATTR * ((attr - 50.0) / 50.0)
	return score


static func score_move(ctx: Dictionary) -> float:
	var score := W_MOVE_BASE
	var dist := float(ctx.get("dist", 0.0))
	if dist > 11.5:
		score += W_MOVE_FAR
	if bool(ctx.get("force_release", false)):
		score += W_MOVE_FORCE_PEN
	if bool(ctx.get("open_shot", false)):
		score += W_MOVE_OPEN_SHOT_PEN
	if bool(ctx.get("under_pressure", false)) and not bool(ctx.get("force_release", false)):
		score += 0.35
	return score


static func score_mark(ctx: Dictionary) -> float:
	if not bool(ctx.get("has_mark", false)):
		return W_MARK_NONE
	var score := W_MARK_BASE
	var d := float(ctx.get("mark_dist", 99.0))
	if d <= 3.5:
		score += W_MARK_CLOSE
	elif d <= 6.0:
		score += W_MARK_CLOSE * 0.5
	if bool(ctx.get("has_help", false)):
		score += W_MARK_HELP
	if bool(ctx.get("marking_carrier", false)):
		score += 1.2
	return score


## Score all carrier candidates. Returns {kind→score} (finite only).
static func score_carrier_candidates(ctx: Dictionary) -> Dictionary:
	if ctx.is_empty():
		return {}
	var out := {}
	var shoot_s := score_shoot(ctx)
	var pass_s := score_pass(ctx)
	var move_s := score_move(ctx)
	if _finite(shoot_s):
		out[Candidate.SHOOT] = shoot_s
	if _finite(pass_s):
		out[Candidate.PASS] = pass_s
	if _finite(move_s):
		out[Candidate.MOVE] = move_s
	return out


## Pick best carrier action. `{ok, kind, score, scores}` — ok=false → caller falls back.
static func pick_carrier_action(ctx: Dictionary) -> Dictionary:
	var scores := score_carrier_candidates(ctx)
	if scores.is_empty():
		return {"ok": false, "reason": "empty_scores"}
	var best_kind := -1
	var best_score := -INF
	var second := -INF
	for k in scores.keys():
		var s := float(scores[k])
		if s > best_score:
			second = best_score
			best_score = s
			best_kind = int(k)
		elif s > second:
			second = s
	if best_kind < 0 or not _finite(best_score):
		return {"ok": false, "reason": "no_finite_winner", "scores": scores}
	# Inconclusive near-ties → safe fallback to legacy heuristic.
	if _finite(second) and (best_score - second) < SCORE_MARGIN_MIN:
		return {
			"ok": false,
			"reason": "margin",
			"kind": best_kind,
			"score": best_score,
			"scores": scores,
		}
	return {
		"ok": true,
		"kind": best_kind,
		"score": best_score,
		"scores": scores,
		"pass_target": ctx.get("pass_target", null),
	}


## Pick MARK vs MOVE for defenders.
static func pick_mark_action(ctx: Dictionary) -> Dictionary:
	var mark_s := score_mark(ctx)
	var move_s := 0.6 if bool(ctx.get("has_mark", false)) else 1.4
	if not _finite(mark_s):
		return {"ok": false, "reason": "bad_mark_score"}
	var kind := Candidate.MARK if mark_s >= move_s else Candidate.MOVE
	return {
		"ok": true,
		"kind": kind,
		"score": mark_s if kind == Candidate.MARK else move_s,
		"scores": {Candidate.MARK: mark_s, Candidate.MOVE: move_s},
	}
