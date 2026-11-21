class_name SiegeTask
extends RefCounted
## A squad's persistent wall, engineering or engine-interception order.

var operation: SiegeCommand.Action
var target: int
var ready_at: int = 0


func _init(kind: SiegeCommand.Action, id: int) -> void:
	operation = kind
	target = id
