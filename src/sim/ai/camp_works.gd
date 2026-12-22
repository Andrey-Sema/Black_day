class_name CampWorks
extends RefCounted
## What the attackers' camp (EnemyCamp) does in battle: its structures on the field, the
## tents' free squads, the drill a tent, the smithy and the guild lend the attackers' squads,
## the palisade stakes and the camp infirmary.

## Buildings stand this far behind the tents, stakes this far before them (px).
const BUILDING_DEPTH: float = 170.0
const STAKE_DEPTH: float = 120.0


## Puts the camp's tents, buildings and stakes on the field.
static func pitch(world: SimWorld, camp: EnemyCamp, rules: CampRules) -> void:
	var siege := world.siege
	var wall := siege.fortress
	var x := minf(wall.x + rules.distance, world.bounds.end.x - 120.0)
	camp.tent_ids.clear()
	camp.building_ids.clear()
	camp.stake_points.clear()
	for i in camp.tents.size():
		var at := Vector2(x, _row_y(world, i, camp.tents.size()))
		var tent := siege.add_machine(&"tent", wall.section_at(at.y).index, at)
		var level := DataConvert.to_int(camp.tents[i]["level"])
		tent.max_hp = rules.tent_hp * (100 + (level - 1) * rules.tent_level_hp_percent) / 100
		tent.hp = tent.max_hp
		tent.troop_percent = rules.tent_troop_percent
		camp.tent_ids.append(tent.id)
	for i in camp.buildings.size():
		var at := Vector2(x + BUILDING_DEPTH, _row_y(world, i, camp.buildings.size()))
		at = world.clamp_to_field(at)
		var works := siege.add_machine(&"camp_works", wall.section_at(at.y).index, at)
		works.max_hp = rules.building_hp
		works.hp = works.max_hp
		camp.building_ids.append(works.id)
	for i in camp.stakes:
		var at := Vector2(x - STAKE_DEPTH, _row_y(world, i, camp.stakes))
		camp.stake_points.append(world.clamp_to_field(at))


static func _row_y(world: SimWorld, index: int, count: int) -> float:
	var top := world.siege.fortress.bounds.position.y + 80.0
	var height := world.siege.fortress.bounds.size.y - 160.0
	return top + height * (index + 1) / float(count + 1)


## Every tent sends its free squad (its branch, tier level + 1) with the first wave.
static func muster(world: SimWorld, camp: EnemyCamp, director: AssaultDirector) -> void:
	for i in mini(camp.tents.size(), camp.tent_ids.size()):
		var machine := world.siege.get_machine(camp.tent_ids[i])
		if machine == null or not machine.active():
			continue
		var branch := StringName(str(camp.tents[i]["branch"]))
		var kinds := EnemyCamp.tent_kinds(branch, world.db)
		var level := clampi(DataConvert.to_int(camp.tents[i]["level"]), 1, kinds.size())
		var kind: StringName = kinds[level - 1]
		if world.db.has_unit(kind):
			director.free_squad(world, kind, director.main_section, machine.pos)


## The drill the camp lends a newly hired attacking [param squad].
static func equip(world: SimWorld, squad: SimSquad) -> void:
	var camp := world.camp
	if camp == null or not camp.opened or squad.team != 1:
		return
	var rules := world.db.rules.camp
	var level := camp.tent_level(world, squad.def.branch)
	if level > 0:
		var drill := SquadDrill.ensure(squad)
		var extra := (level - 1) * rules.tent_level_percent
		drill.damage_percent += rules.tent_damage_percent + extra
		drill.guard_percent += rules.tent_guard_percent + extra
	if camp.has_building(world, "smithy"):
		SquadDrill.ensure(squad).armor += rules.smithy_armor
	if squad.def.has_tag(&"mage") and camp.has_building(world, "guild"):
		SquadDrill.ensure(squad).damage_percent += rules.guild_magic_percent


static func update(world: SimWorld, camp: EnemyCamp) -> void:
	if not camp.pitched():
		return
	camp.watch(world)
	var rules := world.db.rules.camp
	if not camp.stake_points.is_empty() and world.tick % rules.stake_ticks == 0:
		_stakes(world, camp, rules)
	if not camp.opened:
		return  # asleep: nobody tends the attackers' wounded
	if world.tick % rules.infirmary_ticks == 0 and camp.has_building(world, "infirmary"):
		for unit in world.units:
			if unit.team == 1 and unit.is_alive() and unit.engaged_ticks == 0:
				unit.hp = mini(unit.max_hp, unit.hp + 1)


## Defenders by a palisade stake are hurt and slowed (half as hard as the keep's own stakes).
static func _stakes(world: SimWorld, camp: EnemyCamp, rules: CampRules) -> void:
	var reach_sq := rules.stake_reach * rules.stake_reach
	for unit in world.units:
		if unit.team != 0 or not unit.is_alive() or unit.z > 0.0:
			continue
		for point in camp.stake_points:
			if unit.pos.distance_squared_to(point) <= reach_sq:
				Combat.apply_damage(world, unit, rules.stake_damage, point)
				SiegeHazards.slow(world, unit, rules.stake_slow, rules.stake_ticks)
				break


## Veterans of the march: every attacking squad of a story mission, by its challenge
## ([param level] 0..2, -1: none; camp.vigor_*).
## [param scenes]: story scenes won before (camp.escalation_*).
static func harden(world: SimWorld, squad: SimSquad, level: int, scenes: int = 0) -> void:
	var rules := world.db.rules.camp
	if level < 0:
		return
	level = mini(level, rules.vigor_damage_percent.size() - 1)
	var damage := rules.vigor_damage_percent[level] + scenes * rules.escalation_damage[level] / 10
	var guard := rules.vigor_guard_percent[level] + scenes * rules.escalation_guard[level] / 10
	if squad.team != 1 or (damage == 0 and guard == 0):
		return
	var drill := SquadDrill.ensure(squad)
	drill.damage_percent += damage
	drill.guard_percent += guard


## Camp barracks: attackers rally this many more times.
static func rallies(world: SimWorld, squad: SimSquad) -> int:
	if squad.team != 1 or world.camp == null or not world.camp.has_building(world, "barracks"):
		return 0
	return world.db.rules.camp.barracks_rallies
