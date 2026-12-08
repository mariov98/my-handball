extends RefCounted
class_name ActionPipeline

## Contextual action pipeline (Arch §7 / TEC-005):
## Input → Context Resolver → Action Request → Validator → (caller) Resolver.
## MatchController owns one instance; Player AI uses evaluate() for the same gate.
## DelayedActionQueue is optional — Delayed still flashes HUD by default; auto
## enqueue is off so pass/shoot timing is unchanged (Arch §7 peel).

signal action_evaluated(result: ActionResult)

## Last human-facing result (for lite CTRL-008 feedback).
var last_result: ActionResult = null
## Optional Delayed queue (MatchController owns; wired for thin ticks).
var delayed_queue: DelayedActionQueue = null
## Off by default — zero feel. Smoke / future paths may enable briefly.
var auto_enqueue_delayed: bool = false


## Full evaluate path. Caller executes craft only when `result.should_execute()`.
func evaluate(intent: int, player: Player, world: Dictionary = {}) -> ActionResult:
	var req := ActionContextResolver.resolve(intent, player, world)
	var result := ActionValidator.validate(req)
	last_result = result
	# Delayed stays HUD-only unless auto_enqueue_delayed is explicitly on.
	if (
		auto_enqueue_delayed
		and delayed_queue != null
		and result != null
		and result.status == ActionResult.Status.DELAYED
	):
		delayed_queue.enqueue(result)
	action_evaluated.emit(result)
	return result


## Convenience for AI / Player without building a world dict by hand.
func evaluate_for_player(
	intent: int,
	player: Player,
	ball: Ball,
	match_live: bool = true,
	source: int = ActionRequest.Source.AI,
	extra: Dictionary = {}
) -> ActionResult:
	var world := {
		"match_live": match_live,
		"ball": ball,
		"source": source,
		"charging": bool(extra.get("charging", false)),
		"sim_time_s": float(extra.get("sim_time_s", 0.0)),
		"direction": extra.get("direction", Vector3.ZERO),
		"strength": float(extra.get("strength", 1.0)),
		"target": extra.get("target", null),
	}
	return evaluate(intent, player, world)


## Static gate for callers that don't hold a pipeline instance (AI paths).
static func gate(
	intent: int,
	player: Player,
	ball: Ball,
	match_live: bool = true,
	source: int = ActionRequest.Source.AI,
	extra: Dictionary = {}
) -> ActionResult:
	var pipe := ActionPipeline.new()
	return pipe.evaluate_for_player(intent, player, ball, match_live, source, extra)
