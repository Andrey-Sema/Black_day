class_name HeroCommand
extends SimCommand
## Active hero ability. Reach, cooldowns and power come from the "heroes" section of rules.json.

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
	if (
		squad == null
		or squad.team != (1 if world.assault_player != null else 0)
		or not squad.def.has_tag(&"hero")
	):
		return "select a living defender hero"
	if squad.routed or squad.support_ready > world.tick:
		return "hero unavailable"
	return ""


func apply(world: SimWorld) -> void:
	if not validate(world).is_empty():
		return
	var hero := world.get_squad(squad_id)
	var caster := hero.members[0]
	hero.support_ready = world.tick + cooldown_ticks(world, hero)
	if hero.def.has_tag(&"hero_smite"):
		_smite(world, caster, hero.hero_level)
	else:
		_support(world, hero)
	world.report("Hero: %s uses %s" % [hero.def.id, ability(hero.def)])


## The native opening supports only the unambiguous, authored captain ability.
static func is_captain_rally(def: UnitDef) -> bool:
	return (
		def.id == &"captain"
		and def.has_tag(&"hero")
		and def.has_tag(&"hero_rally")
		and not def.has_tag(&"hero_smite")
		and not def.has_tag(&"hero_guard")
	)


static func cooldown_ticks(world: SimWorld, hero: SimSquad) -> int:
	var rules := world.db.rules.heroes
	var sealed := hero.hero_gear == HeroProgress.Gear.SEAL
	var cooldown := rules.seal_cooldown_ticks if sealed else rules.ability_cooldown_ticks
	cooldown = HeroProgress.cooldown(world.db.rules.progress, hero.hero_level, cooldown)
	return DoctrineDrill.cooldown(world, hero, cooldown)


static func _support(world: SimWorld, hero: SimSquad) -> void:
	var rules := world.db.rules.heroes
	var rallies := not hero.def.has_tag(&"hero_guard") and world.morale != null
	for allied in world.squads:
		if allied.team != hero.team:
			continue
		if allied.routed:
			# Rally calls back fugitives in reach at once, whatever level they run on.
			var point := BattleMorale.gathering_point(allied)
			if rallies and point.distance_squared_to(hero.anchor) <= rules.reach ** 2:
				if BattleMorale.may_rally(world, allied):
					BattleMorale.rally(world, allied)
			continue
		if allied.wall_section != hero.wall_section:
			continue
		if allied.anchor.distance_squared_to(hero.anchor) > rules.reach ** 2:
			continue
		if hero.def.has_tag(&"hero_guard"):
			allied.guard_until = (
				world.tick + rules.guard_ticks + hero.hero_level * rules.guard_per_level_ticks
			)
		else:
			allied.shock = 0
			allied.rally_until = world.tick + rules.guard_ticks


static func _smite(world: SimWorld, caster: SimUnit, level: int) -> void:
	var rules := world.db.rules.heroes
	var amount := rules.smite_damage + level * rules.smite_per_level
	var warded_amount := roundi(amount * rules.smite_warded_share)
	for enemy in world.units:
		if enemy.team == caster.team or enemy.z != caster.z:
			continue
		if enemy.pos.distance_squared_to(caster.pos) > rules.reach ** 2:
			continue
		if not Combat.melee_possible(world, caster, enemy):
			continue
		var dealt := warded_amount if Arcana.warded(world, enemy) else amount
		Combat.apply_damage(world, enemy, dealt, caster.pos)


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
