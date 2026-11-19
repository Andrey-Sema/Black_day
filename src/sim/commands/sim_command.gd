class_name SimCommand
extends RefCounted
## A player or AI order, applied by the simulation at a precise tick ("Command" pattern).
## Every input goes through commands so battles can be replayed exactly from seed + commands.
## SimWorld.queue_command() calls validate() and rejects bad commands with a diagnostic.

var tick: int = 0


func get_kind() -> String:
	return "command"


## Empty string when the command is well-formed, otherwise a human-readable reason.
func validate(_world: SimWorld) -> String:
	return ""


func apply(_world: SimWorld) -> void:
	push_error("SimCommand.apply not overridden in %s" % get_kind())


func to_dict() -> Dictionary:
	push_error("SimCommand.to_dict not overridden in %s" % get_kind())
	return {}


## Returns null for unknown or malformed data (the caller reports it).
static func from_dict(data: Dictionary) -> SimCommand:
	var kind: String = data.get("type", "")
	match kind:
		"move":
			return MoveCommand.from_dict(data)
	push_error("unknown command type '%s'" % kind)
	return null
