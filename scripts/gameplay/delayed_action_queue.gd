extends RefCounted
class_name DelayedActionQueue

## Owns Delayed ActionRequest outcomes (Arch §7 / CTRL-008 peel).
## Queue + tick drain when context allows + interrupt/clear.
## Zero feel change: normal play does not auto-enqueue — Delayed still flashes
## HUD via ActionPipeline.action_evaluated only. Callers may enqueue explicitly
## (smoke / future paths). On drain success, invokes host callbacks — does not
## duplicate ShotPassOrchestration / ActionPipeline craft.

## Pending Delayed ActionResults (FIFO).
var _pending: Array = []
## Optional Callable(result: ActionResult, context: Dictionary) -> bool
## Return true when the deferred intent was resolved (entry drained).
## Return false to keep waiting (context not ready yet).
var on_drain: Callable = Callable()
## Optional Callable(result: ActionResult) when interrupt/clear drops entries.
var on_interrupt: Callable = Callable()


func size() -> int:
	return _pending.size()


func is_empty() -> bool:
	return _pending.is_empty()


## Enqueue a Delayed ActionResult (or a request wrapped as Delayed).
## Returns false when nothing was queued (null / non-Delayed).
func enqueue(item) -> bool:
	var result := _as_delayed_result(item)
	if result == null:
		return false
	_pending.append(result)
	return true


## Drain head when context allows. Returns drained count this tick.
## `context` is forwarded to `on_drain` (match_live, allow_drain, …).
## When `on_drain` is unset, entries stay queued (no silent craft).
func tick(delta: float, context: Dictionary = {}) -> int:
	var _unused := delta
	if _pending.is_empty():
		return 0
	# Gate: host can keep the queue parked (default for zero feel).
	if not bool(context.get("allow_drain", true)):
		return 0
	if not bool(context.get("match_live", true)):
		return 0
	if not on_drain.is_valid():
		return 0
	var drained := 0
	# Drain at most one head per tick — avoids burst craft if many stack.
	var head: ActionResult = _pending[0]
	var ok: Variant = on_drain.call(head, context)
	if bool(ok):
		_pending.remove_at(0)
		drained = 1
	return drained


## Drop all pending Delayed entries (pass-cancels-charge / lose ball / etc.).
## Invokes on_interrupt per dropped entry when set.
func interrupt(reason_code: String = "interrupted") -> int:
	var n := _pending.size()
	if n == 0:
		return 0
	var dropped: Array = _pending.duplicate()
	_pending.clear()
	if on_interrupt.is_valid():
		for item in dropped:
			var r: ActionResult = item as ActionResult
			if r == null:
				continue
			if reason_code != "" and (r.reason_code == "" or r.status == ActionResult.Status.DELAYED):
				# Preserve original delay reason; mark interrupt via status only when wrapping.
				pass
			on_interrupt.call(r)
	return n


## Alias for interrupt — clear the queue without inventing new semantics.
func clear(reason_code: String = "cleared") -> int:
	return interrupt(reason_code)


func _as_delayed_result(item) -> ActionResult:
	if item == null:
		return null
	if item is ActionResult:
		var r: ActionResult = item
		if r.status != ActionResult.Status.DELAYED:
			return null
		if r.request == null:
			return null
		return r
	if item is ActionRequest:
		return ActionResult.delayed(item as ActionRequest, "deferred", "Queued for later")
	return null
