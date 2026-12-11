class_name AssaultPlayerCommand
extends SimCommand
## Expedition orders: engines are parked until commanded; a hire spends only the field purse.

enum Action { ADVANCE, HOLD, HIRE, BUY_ENGINE, BUILD_CAMP }

var action: int
var engine_id: int = -1
var section: int = -1
var kind: StringName
var point: Vector2 = Vector2.INF


static func order_engine(p_tick: int, id: int, target_section: int) -> AssaultPlayerCommand:
	var command := _create(p_tick, Action.ADVANCE)
	command.engine_id = id
	command.section = target_section
	return command


static func hold_engine(p_tick: int, id: int) -> AssaultPlayerCommand:
	var command := _create(p_tick, Action.HOLD)
	command.engine_id = id
	return command


static func hire(p_tick: int, unit_id: StringName) -> AssaultPlayerCommand:
	var command := _create(p_tick, Action.HIRE)
	command.kind = unit_id
	return command


static func hire_engine(p_tick: int, engine_type: StringName) -> AssaultPlayerCommand:
	var command := _create(p_tick, Action.BUY_ENGINE)
	command.kind = engine_type
	return command


static func build_camp(p_tick: int, building: StringName, at: Vector2) -> AssaultPlayerCommand:
	var command := _create(p_tick, Action.BUILD_CAMP)
	command.kind = building
	command.point = at
	return command


static func _create(p_tick: int, p_action: int) -> AssaultPlayerCommand:
	var command := AssaultPlayerCommand.new()
	command.tick = p_tick
	command.action = p_action
	return command


func get_kind() -> String:
	return "story_assault"


func validate(world: SimWorld) -> String:
	var assault := world.assault_player
	if assault == null or world.get_winner() != SimWorld.NO_WINNER:
		return "requires a running story assault"
	match action:
		Action.HIRE:
			var quote: int = assault.offers.get(kind, -1)
			var capped := HolyOrders.field_refusal(world, 1, kind)  # the player storms as team 1
			if not capped.is_empty():
				return capped
			return _afford(assault, quote, assault.room_left(), "no affordable room for this squad")
		Action.BUY_ENGINE:
			var price: int = assault.engine_offers.get(kind, -1)
			return _afford(
				assault, price, assault.engine_room(world), "no affordable room for this engine"
			)
		Action.BUILD_CAMP:
			return assault.field_camp.blocker(world, kind, point)
	return _validate_engine(world)


static func _afford(assault: StoryAssault, price: int, room: int, refusal: String) -> String:
	return refusal if price < 1 or price > assault.gold_left() or room <= 0 else ""


func _validate_engine(world: SimWorld) -> String:
	if action not in [Action.ADVANCE, Action.HOLD]:
		return "unknown assault action"
	var machine := world.siege.get_machine(engine_id)
	if (
		machine == null
		or not machine.active()
		or machine.profile.mode == &"camp"
		or machine.state == SiegeMachine.State.ACCESS
	):
		return "engine cannot take orders"
	if action == Action.HOLD:
		return ""
	var wall := world.siege.fortress
	var target := wall.segment(section)
	if target == null or section >= wall.segments.size() or target.hp <= 0:
		return "choose an intact front wall section"
	if machine.profile.mode == &"access" and target.tower_profile != &"":
		return "choose a wall without a tower for access"
	return ""


func apply(world: SimWorld) -> void:
	if not validate(world).is_empty():
		return  # two orders in one tick may compete for room or money
	if action == Action.HIRE:
		world.assault_player.buy(world, kind)
		return
	if action == Action.BUY_ENGINE:
		world.assault_player.buy_engine(world, kind)
		return
	if action == Action.BUILD_CAMP:
		world.assault_player.field_camp.build(world, kind, point)
		return
	var machine := world.siege.get_machine(engine_id)
	if action == Action.HOLD:
		machine.player_ordered = false
		return
	if not machine.player_ordered or machine.target_section != section:
		if machine.target_section != section:
			machine.state = SiegeMachine.State.APPROACH
			machine.aim_site = SiegeMachine.NO_AIM
			machine.aim_moves = 0
			machine.waypoint = Vector2.INF
		machine.target_section = section
		machine.player_ordered = true
		machine.moved_at = world.tick


func to_dict() -> Dictionary:
	var data := {
		"type": get_kind(),
		"tick": tick,
		"action": action,
		"engine": engine_id,
		"section": section,
		"unit": String(kind),
	}
	if point.is_finite():
		data["point"] = [point.x, point.y]
	return data


static func from_dict(data: Dictionary) -> AssaultPlayerCommand:
	var command := _create(
		SquadCommand.read_int(data.get("tick"), 0), SquadCommand.read_int(data.get("action"))
	)
	command.engine_id = SquadCommand.read_int(data.get("engine"))
	command.section = SquadCommand.read_int(data.get("section"))
	command.kind = StringName(str(data.get("unit", "")))
	command.point = SquadCommand.read_point(data.get("point"))
	return command
