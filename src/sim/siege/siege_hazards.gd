class_name SiegeHazards
extends RefCounted
## Ground traps, spreading fire and the powder store.

const SLOW_TICKS: int = SimWorld.TICK_RATE * 2


static func update(world: SimWorld, siege: SiegeBattle) -> void:
	for trap: SiegeTrap in siege.traps.values():
		_trap(world, siege, trap)
	for trap in siege.works.traps:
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
	if trap.spent:
		return
	var profile := trap.profile
	var nearby := siege.scratch
	nearby.clear()
	var reach_sq := profile.reach * profile.reach
	world.grid.query_radius(trap.position, profile.reach, nearby)
	var crowd := 0
	for unit in nearby:
		if unit.team != 1 or unit.z > 0.0 or not unit.is_alive():
			continue
		var distance := unit.pos.distance_squared_to(trap.position)
		if distance > reach_sq:
			continue
		var sapper := unit.def.has_tag(&"sapper")
		if _disarm(world, siege, trap, unit, sapper, distance):
			return
		crowd += int(not sapper)
	if profile.mode == &"ward":
		return
	if world.front != null and world.front.weather == "winter" and profile.mode == &"moat":
		return
	if profile.mode == &"mine":
		if crowd >= siege.catalog.number("mine_crowd"):
			_detonate(world, siege, trap)
		return
	var triggered := false
	for unit in nearby:
		if unit.team != 1 or unit.z > 0.0 or not unit.is_alive() or unit.def.has_tag(&"sapper"):
			continue
		if unit.pos.distance_squared_to(trap.position) > reach_sq:
			continue
		slow(world, unit, profile.speed, SLOW_TICKS)
		if world.tick < trap.ready_at:
			continue
		triggered = true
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
			if engine.active() and engine.pos.distance_squared_to(trap.position) <= reach_sq:
				engine.slow_until = world.tick + 2


static func _disarm(
	world: SimWorld,
	siege: SiegeBattle,
	trap: SiegeTrap,
	unit: SimUnit,
	sapper: bool,
	distance: float
) -> bool:
	if unit.cooldown_ticks > 0 or unit.def.flyer or unit.withdrawing:
		return false
	var squad := world.get_squad(unit.squad_id)
	if squad.routed or unit.engaged_ticks > 0:
		return false
	var mode := trap.profile.mode
	if not sapper and (unit.def.is_ranged() or mode in [&"moat", &"mine", &"ward"]):
		return false
	var reach := unit.def.radius + unit.def.attack_range
	if distance > reach * reach:
		return false
	var factor := siege.catalog.number("sapper_trap_damage") if sapper else 1.0
	if sapper and trap.profile.wood:
		ignite_trap(world, siege, trap)
	unit.cooldown_ticks = unit.def.attack_interval_ticks
	trap.damage(maxi(1, roundi(unit.def.damage * factor)))
	if trap.spent:
		if mode == &"moat":
			siege.message("Sappers filled in a moat")
		else:
			siege.message("A trap was destroyed")
	return trap.spent


static func _detonate(world: SimWorld, siege: SiegeBattle, trap: SiegeTrap) -> void:
	if world.tick < trap.ready_at:
		return
	if not BattleSupplies.charge_powder(world, world.db.rules.economy.powder_per_mine):
		return
	trap.damage(trap.hp)
	var reach := trap.profile.reach
	for unit in siege.scratch:
		if unit.def.has_tag(&"sapper") or not unit.is_alive():
			continue
		if unit.pos.distance_squared_to(trap.position) + unit.z * unit.z <= reach * reach:
			Combat.apply_damage(world, unit, trap.profile.damage, trap.position)
	ignite_near(world, siege, trap.position, reach)
	siege.message("Mine detonated: %s", [WallNames.of(siege.fortress, trap.section)])


static func ignite_near(world: SimWorld, siege: SiegeBattle, point: Vector2, radius: float) -> void:
	for machine in siege.machines:
		if machine.pos.distance_to(point) <= radius:
			ignite_engine(world, siege, machine)
	for trap: SiegeTrap in siege.traps.values():
		if trap.position.distance_to(point) <= radius:
			ignite_trap(world, siege, trap)
	for trap in siege.works.traps:
		if trap.position.distance_squared_to(point) <= radius * radius:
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
	var wall := siege.fortress
	for gate in wall.gates:
		if not siege.west_support_v2 and gate.index != wall.gate_index:
			continue
		if (
			gate.hp > 0
			and gate.heat_until <= world.tick
			and wall.center(gate).distance_to(point) <= radius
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
	if not trap.spent and trap.profile.wood and trap.heat_until <= world.tick:
		trap.heat_until = _ends(world, siege)
		if trap.profile.mode == &"tar":
			siege.message(
				"Tar burning: %s", [WallNames.of(siege.fortress, trap.section)], trap.section
			)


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
			WallTowerWorks.clear_for(siege, tower)
	for trap: SiegeTrap in siege.traps.values():
		if not trap.spent and trap.heat_until > world.tick:
			sources.append(trap.position)
			trap.damage(damage)
	for trap in siege.works.traps:
		if not trap.spent and trap.heat_until > world.tick:
			sources.append(trap.position)
			trap.damage(damage)
	var wall := siege.fortress
	for gate in wall.gates:
		if not siege.west_support_v2 and gate.index != wall.gate_index:
			continue
		if gate.hp > 0 and gate.heat_until > world.tick:
			sources.append(wall.center(gate))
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
	sources.append(siege.powder_position)
	damage_powder(world, siege, fire_damage * 2)


static func damage_powder(world: SimWorld, siege: SiegeBattle, amount: int) -> void:
	if siege.powder_hp == 0:
		return
	siege.powder_hp = maxi(0, siege.powder_hp - amount)
	if siege.powder_hp > 0:
		return
	if world.assault_player != null:
		world.assault_player.defender_powder = 0
	elif world.supplies != null:
		world.supplies.lose_warehouse()
	elif world.commander != null and world.commander.camp != null:
		world.commander.camp.powder = 0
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
