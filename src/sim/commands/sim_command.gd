class_name SimCommand
extends RefCounted
## A player or AI order, applied by the simulation at a precise tick ("Command" pattern).
## Every input goes through commands so battles can be replayed exactly from seed + commands.
## SimWorld.queue_command() calls validate() and rejects bad commands with a diagnostic.

var tick: int = 0
## The tick the world took the order in and its place among all orders taken (-1: not
## taken). An order is checked when it is queued, so a re-play (BattleWitness) queues each
## one at the same tick, in the same order, to have it pass the same checks.
var queued_at: int = -1
var queued_order: int = -1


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
	var kind := str(data.get("type", ""))
	var command: SimCommand
	match kind:
		"move":
			command = MoveCommand.from_dict(data)
		"form_line":
			command = FormLineCommand.from_dict(data)
		"attack":
			command = AttackCommand.from_dict(data)
		"attack_move":
			command = AttackMoveCommand.from_dict(data)
		"retreat":
			command = RetreatCommand.from_dict(data)
		"sortie":
			command = SortieCommand.from_dict(data)
		"set_formation":
			command = SetFormationCommand.from_dict(data)
		"set_stance":
			command = SetStanceCommand.from_dict(data)
		"set_fire_mode":
			command = SetFireModeCommand.from_dict(data)
		"hero":
			command = HeroCommand.from_dict(data)
		"siege":
			command = SiegeCommand.from_dict(data)
		"endless":
			command = EndlessCommand.from_dict(data)
		"story_assault":
			command = AssaultPlayerCommand.from_dict(data)
		"raid_hire":
			command = RaidHireCommand.from_dict(data)
		"battery_focus":
			command = BatteryFocusCommand.from_dict(data)
		"trial":
			command = TestCommand.from_dict(data)
	return command
