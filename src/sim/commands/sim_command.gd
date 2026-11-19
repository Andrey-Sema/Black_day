class_name SimCommand
extends RefCounted
## A player or AI order, applied by the simulation at a precise tick ("Command" pattern).
## Every input goes through commands so battles can be replayed exactly from seed + commands.

var tick: int = 0


func apply(_world: SimWorld) -> void:
	assert(false, "SimCommand.apply must be overridden")


func to_dict() -> Dictionary:
	assert(false, "SimCommand.to_dict must be overridden")
	return {}


static func from_dict(data: Dictionary) -> SimCommand:
	var kind: String = data.get("type", "")
	match kind:
		"move":
			return MoveCommand.from_dict(data)
	push_error("unknown command type '%s'" % kind)
	return null
