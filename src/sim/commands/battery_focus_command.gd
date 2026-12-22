class_name BatteryFocusCommand
extends SimCommand
## The live native owner prioritizes one ordinary shot at the selected hostile gun.

const HEAVY: Array[StringName] = [&"ball", &"splash", &"skewer", &"catapult"]
const ARTILLERY: Array[StringName] = [&"lob", &"bolt", &"ball"]

var site: int
var engine_id: int


static func create(at: int, tower_site: int, engine: int) -> BatteryFocusCommand:
	var command := BatteryFocusCommand.new()
	command.tick = at
	command.site = tower_site
	command.engine_id = engine
	return command


func get_kind() -> String:
	return "battery_focus"


static func can_order(world: SimWorld, tower: SiegeTower) -> bool:
	if (
		world.cpp_generation == 0
		or world.cpp_failed
		or world.attacker_controlled
		or world.siege == null
		or world.siege.phase != SiegeBattle.Phase.ASSAULT
		or world.commander == null
		or world.commander.raid
		or tower == null
		or tower.site < 0
		or tower.hp <= 0
		or tower.on_field()
		or tower.ring_turret
		or tower.profile.mode not in HEAVY
	):
		return false
	var wall := world.siege.fortress.segment(tower.section)
	return wall != null and not wall.captured


static func artillery(machine: SiegeMachine) -> bool:
	return (
		machine != null
		and machine.hp > 0
		and machine.active()
		and not machine.carried()
		and machine.profile.mode in ARTILLERY
	)


func validate(world: SimWorld) -> String:
	var siege := world.siege
	if siege == null or not can_order(world, siege.towers.get(site) as SiegeTower):
		return "Select an operating wall gun."
	if not artillery(siege.get_machine(engine_id)):
		return "Select a hostile siege gun."
	return ""


func to_dict() -> Dictionary:
	return {"type": get_kind(), "tick": tick, "site": site, "engine": engine_id}


static func from_dict(data: Dictionary) -> BatteryFocusCommand:
	return create(
		DataConvert.to_int(data.get("tick")),
		DataConvert.to_int(data.get("site"), -1),
		DataConvert.to_int(data.get("engine"), -1)
	)
