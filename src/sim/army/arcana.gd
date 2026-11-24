class_name Arcana
extends RefCounted

const WARD_RANGE: float = 132.0
const HEAL_RANGE: float = 145.0
const HEAL_INTERVAL: int = SimWorld.TICK_RATE * 3
const CURSE_TIME: int = SimWorld.TICK_RATE * 6


static func warded(world: SimWorld, unit: SimUnit) -> bool:
	if unit.def.has_tag(&"hunter"):
		return true
	if world.siege != null and unit.team == 0:
		for trap: SiegeTrap in world.siege.traps.values():
			if (
				trap.profile.mode == &"ward"
				and not trap.spent
				and trap.position.distance_squared_to(unit.pos) <= trap.profile.reach ** 2
			):
				return true
	for squad in world.squads:
		if (
			squad.team == unit.team
			and squad.def.has_tag(&"hunter")
			and not squad.routed
			and squad.anchor.distance_squared_to(unit.pos) <= WARD_RANGE ** 2
		):
			return true
	return false


static func damage(world: SimWorld, shot: SimProjectile, victim: SimUnit, value: int) -> int:
	if not shot.shooter_def.has_tag(&"mage"):
		return value
	if warded(world, victim):
		return maxi(1, roundi(value * 0.45))
	return value


static func impact(world: SimWorld, shot: SimProjectile, victim: SimUnit) -> void:
	var def := shot.shooter_def
	if def.has_tag(&"magic_fire") or def.has_tag(&"grenade"):
		_splash(world, shot, victim)
	if victim == null or not victim.is_alive() or not def.has_tag(&"mage") or warded(world, victim):
		return
	if def.has_tag(&"magic_frost"):
		SiegeHazards.slow(world, victim, 0.55, SimWorld.TICK_RATE * 3)
	if def.has_tag(&"magic_curse") and not victim.def.has_tag(&"undead"):
		victim.cursed_until = world.tick + CURSE_TIME
		var squad := world.get_squad(victim.squad_id)
		squad.shock = mini(55, squad.shock + 18)


static func _splash(world: SimWorld, shot: SimProjectile, victim: SimUnit) -> void:
	var grenade := shot.shooter_def.has_tag(&"grenade")
	var radius := 46.0 if grenade else 37.0
	var nearby: Array[SimUnit] = []
	world.grid.query_radius(shot.target, radius, nearby)
	for other in nearby:
		if other == victim or other.team == shot.team or other.z != shot.target_height:
			continue
		if other.pos.distance_squared_to(shot.target) > radius * radius:
			continue
		if (
			world.siege != null
			and world.siege.fortress.blocks_line(shot.target, other.pos, other.z)
		):
			continue
		var amount := 16 if grenade else (5 if warded(world, other) else 11)
		Combat.apply_damage(world, other, amount, shot.target)
	if grenade:
		var impact_event := SimEvent.new()
		impact_event.type = SimEvent.Type.IMPACT
		impact_event.to = shot.target
		impact_event.target_z = shot.target_height
		world.events.append(impact_event)


static func heal(world: SimWorld, squad: SimSquad) -> void:
	if not squad.def.has_tag(&"magic_heal") or squad.routed or squad.support_ready > world.tick:
		return
	var target: SimUnit
	for unit in world.units:
		if (
			not unit.is_alive()
			or unit.team != squad.team
			or unit.hp >= unit.def.max_hp
			or unit.def.has_tag(&"undead")
		):
			continue
		if (
			unit.z != squad.members[0].z
			or unit.pos.distance_squared_to(squad.anchor) > HEAL_RANGE ** 2
		):
			continue
		if target == null or unit.hp * target.def.max_hp < target.hp * unit.def.max_hp:
			target = unit
	if target == null or not spend(world, squad.team, 3):
		return
	target.hp = mini(target.def.max_hp, target.hp + 23)
	target.cursed_until = 0
	if target.hp * 2 >= target.def.max_hp:
		target.withdrawing = false
	squad.support_ready = world.tick + HEAL_INTERVAL


static func spend(world: SimWorld, team: int, amount: int) -> bool:
	return team != 0 or world.supplies == null or world.supplies.spend_mana(amount)
