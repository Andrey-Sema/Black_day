class_name MonetizationProbe
extends RefCounted
## Clocks, the cheat-tool switch and a record of the signals of PurchaseService and
## RewardedAdService for tests. The services hold callables of this object, not of the test:
## a lambda over the test's own fields would keep the test and the service alive in a cycle.

var now: float = 0.0
var unix: int = 1700000000
var clean: bool = true
var granted: Array[String] = []
var refusals: Array[String] = []
var cancelled: Array[String] = []
var rewards: Array[int] = []
var closed: Array[bool] = []


func time() -> float:
	return now


func unix_time() -> int:
	return unix


func is_clean() -> bool:
	return clean


func on_granted(product_id: String, _grant: Dictionary) -> void:
	granted.append(product_id)


func on_failed(product_id: String, reason: String) -> void:
	refusals.append(product_id + ":" + reason)


func on_cancelled(product_id: String) -> void:
	cancelled.append(product_id)


func on_rewarded(_placement: String, grant: Dictionary) -> void:
	rewards.append(DataConvert.to_int(grant.get("amount")))


func on_finished(_placement: String, watched: bool) -> void:
	closed.append(watched)


func on_refused(_placement: String, reason: String) -> void:
	refusals.append(reason)
