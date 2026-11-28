class_name SiegeHazards
extends RefCounted
## Ground traps, spreading fire and the powder store.

const SLOW_TICKS: int = SimWorld.TICK_RATE * 2


static func update(world: SimWorld, siege: SiegeBattle) -> void:
	for trap: SiegeTrap in siege.traps.values():
		_trap(world, siege, trap)
	if world.tick % SimWorld.TICK_RATE == 0:
		_fire(world, siege)


static func slow(world: SimWorld, unit: SimUnit, factor: float, duration: int) -> void:
	if unit.slow_until <= world.tick:
		unit.slow_factor = factor
	else:
		unit.slow_factor = minf(unit.slow_factor, factor)
	unit.slow_until = maxi(unit.slow_until, world.tick + duration)


static func _trap(world: SimWorld, siege: SiegeBattle, trap: SiegeTrap) -> void:
	if trap.spent or trap.profile.mode == &"ward":
		return
	var profile := trap.profile
	if world.front != null and world.front.weather == "winter" and profile.mode == &"moat":
		return
	if profile.mode == &"mine" and world.supplies != null:
		if world.supplies.powder < world.supplies.costs.powder_per_mine:
			return
	if profile.mode == &"mine" and _crowd(world, trap) < siege.catalog.number("mine_crowd"):
		return  # waits for a crowd: one blast on a lone scout wasted the mine
	var triggered := false
	for unit in world.units:
		if unit.team == 0 or unit.z > 0.0 or not unit.is_alive():
			continue
		if unit.pos.distance_squared_to(trap.position) > profile.reach * profile.reach:
			continue
		slow(world, unit, profile.speed, SLOW_TICKS)
		if world.tick < trap.ready_at:
			continue
		triggered = true
		if profile.mode == &"mine":
			if (
				world.supplies != null
				and not world.supplies.spend_powder(world.supplies.costs.powder_per_mine)
			):
				return
			trap.spent = true
			blast(world, trap.position, profile.reach, profile.damage)
			ignite_near(world, siege, trap.position, profile.reach)
			siege.message("Mine detonated at section %d", [trap.section + 1])
			return
		var damage := profile.damage
		if profile.mode == &"stakes" and unit.def.has_tag(&"cavalry"):
			damage *= 2
		if trap.heat_until > world.tick:
			damage += roundi(siege.catalog.number("fire_damage"))
		if damage > 0:
			Combat.apply_damage(world, unit, damage, trap.position)
	if triggered:
		trap.ready_at = world.tick + profile.period
	if profile.speed < 0.8:
		for engine in siege.machines:
			if engine.active() and engine.pos.distance_to(trap.position) <= profile.reach:
				engine.slow_until = world.tick + 2


## Attackers on the ground within reach of [param trap].
static func _crowd(world: SimWorld, trap: SiegeTrap) -> int:
	var count := 0
	var reach_sq := trap.profile.reach * trap.profile.reach
	for unit in world.units:
		if unit.team != 0 and unit.z <= 0.0 and unit.is_alive():
			if unit.pos.distance_squared_to(trap.position) <= reach_sq:
				count += 1
	return count


static func ignite_near(world: SimWorld, siege: SiegeBattle, point: Vector2, radius: float) -> void:
	for machine in siege.machines:
		if machine.pos.distance_to(point) <= radius:
			ignite_engine(world, siege, machine)
	for trap: SiegeTrap in siege.traps.values():
		if trap.position.distance_to(point) <= radius:
			ignite_trap(world, siege, trap)
	for tower: SiegeTower in siege.towers.values():
		var position := tower.point(siege.fortress)
		if (
			tower.hp > 0
			and tower.profile.wood
			and tower.heat_until <= world.tick
			and position.distance_to(point) <= radius
		):
			tower.heat_until = _ends(world, siege)
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	if (
		gate.hp > 0
		and gate.heat_until <= world.tick
		and siege.fortress.center(gate).distance_to(point) <= radius
	):
		gate.heat_until = _ends(world, siege)
	if (
		siege.powder_hp > 0
		and siege.powder_heat <= world.tick
		and siege.powder_position.distance_to(point) <= radius
	):
		siege.powder_heat = _ends(world, siege)
		siege.message("Powder store is burning")


static func ignite_engine(world: SimWorld, siege: SiegeBattle, machine: SiegeMachine) -> void:
	if machine.active() and machine.profile.wood and machine.heat_until <= world.tick:
		machine.heat_until = _ends(world, siege)
		siege.message("%s set alight", [machine.profile.title])


static func ignite_trap(world: SimWorld, siege: SiegeBattle, trap: SiegeTrap) -> void:
	if not trap.spent and trap.profile.mode == &"tar" and trap.heat_until <= world.tick:
		trap.heat_until = _ends(world, siege)
		siege.message("Tar burning at section %d", [trap.section + 1])


static func _ends(world: SimWorld, siege: SiegeBattle) -> int:
	return world.tick + roundi(siege.catalog.number("fire_seconds") * SimWorld.TICK_RATE)


static func _fire(world: SimWorld, siege: SiegeBattle) -> void:
	var sources: Array[Vector2] = []
	var damage := roundi(siege.catalog.number("fire_damage"))
	for machine in siege.machines:
		if machine.active() and machine.heat_until > world.tick:
			sources.append(machine.pos)
			machine.damage(damage)
	for tower: SiegeTower in siege.towers.values():
		if tower.hp > 0 and tower.heat_until > world.tick:
			sources.append(tower.point(siege.fortress))
			tower.hp = maxi(0, tower.hp - damage)
	for trap: SiegeTrap in siege.traps.values():
		if trap.heat_until > world.tick:
			sources.append(trap.position)
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	if gate.hp > 0 and gate.heat_until > world.tick:
		sources.append(siege.fortress.center(gate))
		siege.damage_wall(world, gate, damage)
	_powder(world, siege, damage, sources)
	var reach := siege.catalog.number("fire_reach")
	_stray_spark(world, siege, sources, reach)
	for point in sources:
		ignite_near(world, siege, point, reach)


## A fire beyond the reach where fire always spreads, but within misfortune.spark_reach of the
## powder store, may still send a spark into it (a misfortune).
static func _stray_spark(
	world: SimWorld, siege: SiegeBattle, sources: Array[Vector2], reach: float
) -> void:
	if siege.powder_hp <= 0 or siege.powder_heat > world.tick:
		return
	var rules := world.db.rules.misfortune
	for point in sources:
		var distance := point.distance_to(siege.powder_position)
		if distance > reach and distance <= rules.spark_reach:
			if Misfortune.strikes(world, Misfortune.Kind.SPARK, rules.spark_chance):
				siege.powder_heat = _ends(world, siege)
				siege.message("A stray spark: the powder store is burning")
			return


static func _powder(
	world: SimWorld, siege: SiegeBattle, fire_damage: int, sources: Array[Vector2]
) -> void:
	if siege.powder_hp <= 0 or siege.powder_heat <= world.tick:
		return
	siege.powder_hp = maxi(0, siege.powder_hp - fire_damage * 2)
	sources.append(siege.powder_position)
	if siege.powder_hp > 0:
		return
	if world.supplies != null:
		world.supplies.lose_warehouse()
	var radius := siege.catalog.number("powder_reach")
	var damage := roundi(siege.catalog.number("powder_damage"))
	blast(world, siege.powder_position, radius, damage)
	for machine in siege.machines:
		if machine.pos.distance_to(siege.powder_position) <= radius:
			machine.damage(damage)
	for section in siege.fortress.segments:
		if siege.fortress.center(section).distance_to(siege.powder_position) <= radius:
			siege.damage_wall(world, section, damage)
	ignite_near(world, siege, siege.powder_position, radius)
	siege.message("Powder store exploded")


static func blast(world: SimWorld, center: Vector2, radius: float, damage: int) -> void:
	for unit in world.units:
		if unit.pos.distance_squared_to(center) + unit.z * unit.z <= radius * radius:
			Combat.apply_damage(world, unit, damage, center)
