extends RefCounted
class_name ActionResult

## Outcome of Action Validator / pipeline (Arch §7.2 / CTRL-008).

enum Status {
	ACCEPTED,
	REJECTED,
	DELAYED,
	INTERRUPTED,
}

var status: int = Status.REJECTED
var reason_code: String = ""
var reason: String = ""
var request: ActionRequest = null


func is_accepted() -> bool:
	return status == Status.ACCEPTED


## True when the caller should run the gameplay craft path (not a silent NOOP).
func should_execute() -> bool:
	if status != Status.ACCEPTED or request == null:
		return false
	return request.resolved_kind != ActionRequest.Kind.NOOP


static func accepted(req: ActionRequest, reason_code: String = "ok", reason: String = "") -> ActionResult:
	var r := ActionResult.new()
	r.status = Status.ACCEPTED
	r.request = req
	r.reason_code = reason_code
	r.reason = reason
	return r


static func rejected(req: ActionRequest, reason_code: String, reason: String = "") -> ActionResult:
	var r := ActionResult.new()
	r.status = Status.REJECTED
	r.request = req
	r.reason_code = reason_code
	r.reason = reason if not reason.is_empty() else reason_code
	return r


static func delayed(req: ActionRequest, reason_code: String, reason: String = "") -> ActionResult:
	var r := ActionResult.new()
	r.status = Status.DELAYED
	r.request = req
	r.reason_code = reason_code
	r.reason = reason if not reason.is_empty() else reason_code
	return r


static func interrupted(req: ActionRequest, reason_code: String, reason: String = "") -> ActionResult:
	var r := ActionResult.new()
	r.status = Status.INTERRUPTED
	r.request = req
	r.reason_code = reason_code
	r.reason = reason if not reason.is_empty() else reason_code
	return r


static func status_name(status: int) -> String:
	match status:
		Status.ACCEPTED:
			return "Accepted"
		Status.REJECTED:
			return "Rejected"
		Status.DELAYED:
			return "Delayed"
		Status.INTERRUPTED:
			return "Interrupted"
	return "Unknown"
