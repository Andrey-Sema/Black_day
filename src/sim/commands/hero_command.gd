class_name HeroCommand
extends SimCommand

const REACH: float = 148.0
const GUARD_TICKS: int = SimWorld.TICK_RATE * 6

var squad_id: int


static func create(at: int, id: int) -> HeroCommand:
	var command := HeroCommand.new()
	command.tick = at
	command.squad_id = id
	return command


func get_kind() -> String:
	return "hero"


func validate(world: SimWorld) -> String:
	var squad := world.get_squad(squad_id)
	if squad == null or squad.team != 0 or not squad.def.has_tag(&"hero"):
		return "select a living defender hero"
	if squad.routed or squad.support_ready > world.tick:
		return "hero unavailable"
	return ""


func apply(world: SimWorld) -> void:
	if not validate(world).is_empty():
		return
	var hero := world.get_squad(squad_id)
	var caster := hero.members[0]
	var rate := 12 if hero.hero_gear == 3 else 18
	hero.support_ready = world.tick + rate * SimWorld.TICK_RATE
	if hero.def.has_tag(&"hero_smite"):
		_smite(world, caster, hero.hero_level)
	else:
		_support(world, hero)
	world.report("Hero: %s uses %s" % [hero.def.id, ability(hero.def)])


static func _support(world: SimWorld, hero: SimSquad) -> void:
	for allied in world.squads:
		if allied.team != hero.team or allied.wall_section != hero.wall_section:
			continue
		if allied.anchor.distance_squared_to(hero.anchor) > REACH ** 2:
			continue
		if hero.def.has_tag(&"hero_guard"):
			allied.guard_until = world.tick + GUARD_TICKS + hero.hero_level * 10
		else:
			allied.shock = 0
			allied.rally_until = world.tick + GUARD_TICKS


static func _smite(world: SimWorld, caster: SimUnit, level: int) -> void:
	for enemy in world.units:
		if enemy.team == caster.team or enemy.z != caster.z:
			continue
		if enemy.pos.distance_squared_to(caster.pos) > REACH ** 2:
			continue
		if not Combat.melee_possible(world, caster, enemy):
			continue
		var amount := 24 + level * 4
		Combat.apply_damage(
			world, enemy, amount / 2 if Arcana.warded(world, enemy) else amount, caster.pos
		)


static func ability(def: UnitDef) -> String:
	if def.has_tag(&"hero_smite"):
		return "Judgment"
	if def.has_tag(&"hero_guard"):
		return "Shield line"
	return "Rally"


func to_dict() -> Dictionary:
	return {"type": get_kind(), "tick": tick, "squad_id": squad_id}


static func from_dict(data: Dictionary) -> HeroCommand:
	return create(DataConvert.to_int(data.get("tick")), DataConvert.to_int(data.get("squad_id")))
