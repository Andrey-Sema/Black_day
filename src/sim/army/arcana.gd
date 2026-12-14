class_name Arcana
extends RefCounted
## Spells, wards and grenades. Numbers come from the "magic" section of data/rules.json.
## Mages need no mana (it is gone from the game). Every mage squad surges now and then: for a
## moment each of its shots flies several bolts and its life mage heals several soldiers.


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
		for trap in world.siege.works.traps:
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
			and squad.anchor.distance_squared_to(unit.pos) <= world.db.rules.magic.ward_range ** 2
		):
			return true
	return false


static func damage(world: SimWorld, shot: SimProjectile, victim: SimUnit, value: int) -> int:
	if not shot.shooter_def.has_tag(&"mage"):
		return value
	if warded(world, victim):
		return maxi(1, roundi(value * world.db.rules.magic.ward_damage_factor))
	return value


static func impact(world: SimWorld, shot: SimProjectile, victim: SimUnit) -> void:
	var def := shot.shooter_def
	if def.has_tag(&"magic_fire") or def.has_tag(&"grenade") or def.has_tag(&"mage"):
		_splash(world, shot, victim)
	if victim == null or not victim.is_alive() or not def.has_tag(&"mage") or warded(world, victim):
		return
	var rules := world.db.rules.magic
	if def.has_tag(&"magic_frost"):
		SiegeHazards.slow(world, victim, rules.frost_slow, rules.frost_ticks)
	if def.has_tag(&"magic_curse") and not victim.def.has_tag(&"undead"):
		victim.cursed_until = world.tick + rules.curse_ticks
		var squad := world.get_squad(victim.squad_id)
		if squad != null:
			squad.shock = mini(rules.curse_shock_cap, squad.shock + rules.curse_shock)


static func _splash(world: SimWorld, shot: SimProjectile, victim: SimUnit) -> void:
	var rules := world.db.rules.magic
	var grenade := shot.shooter_def.has_tag(&"grenade")
	var fire := shot.shooter_def.has_tag(&"magic_fire")
	var patriarch := shot.shooter_def.has_tag(&"patriarch") and not world.db.legacy_patriarch
	var radius := rules.grenade_splash_radius if grenade else rules.fire_splash_radius
	if not grenade and not fire:
		radius = rules.mage_splash_radius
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
		var amount := rules.grenade_splash_damage
		if fire:
			amount = rules.fire_splash_warded if warded(world, other) else rules.fire_splash_damage
			if patriarch:
				amount = maxi(
					1, roundi(amount * world.db.rules.orders.patriarch_splash_percent / 100.0)
				)
		elif not grenade:
			amount = rules.mage_splash_warded if warded(world, other) else rules.mage_splash_damage
		if shot.school_shot_percent > 0:
			amount = roundi(amount * (100 + shot.school_shot_percent) / 100.0)
		Combat.apply_damage(world, other, amount, shot.target, shot.school_kill_gold)
	if grenade:
		var impact_event := SimEvent.new()
		impact_event.type = SimEvent.Type.IMPACT
		impact_event.to = shot.target
		impact_event.target_z = shot.target_height
		world.events.append(impact_event)


static func heal(world: SimWorld, squad: SimSquad) -> void:
	if not squad.def.has_tag(&"magic_heal") or squad.routed or squad.support_ready > world.tick:
		return
	var rules := world.db.rules.magic
	var healed := 0
	for patient in surge_count(world, squad):
		var target := most_wounded(world, squad)
		if target == null:
			break
		target.hp = mini(target.max_hp, target.hp + rules.heal_amount)
		target.cursed_until = 0
		if target.hp * 2 >= target.max_hp:
			target.withdrawing = false
		healed += 1
	if healed > 0:
		squad.support_ready = world.tick + rules.heal_interval_ticks


## The soldier of [param squad]'s side in its healing reach with the smallest share of health
## ([param skip]: soldiers already tended this action).
static func most_wounded(world: SimWorld, squad: SimSquad, skip: Array[SimUnit] = []) -> SimUnit:
	var rules := world.db.rules.magic
	var target: SimUnit
	for unit in world.units:
		if (
			not unit.is_alive()
			or unit.team != squad.team
			or unit.hp >= unit.max_hp
			or unit.def.has_tag(&"undead")
			or unit in skip
		):
			continue
		if (
			unit.z != squad.members[0].z
			or unit.pos.distance_squared_to(squad.anchor) > rules.heal_range ** 2
		):
			continue
		if target == null or unit.hp * target.max_hp < target.hp * unit.max_hp:
			target = unit
	return target


## Keeps the surge clock of a mage squad: the first surge comes surge_min..surge_max after the
## squad is first seen, then again as long after each surge (SimWorld.rng: replays agree).
static func surge(world: SimWorld, squad: SimSquad) -> void:
	if (
		not squad.def.has_tag(&"mage")
		or squad.def.has_tag(&"patriarch")  # his volleys are steady (HolyOrders)
		or squad.routed
		or squad.members.is_empty()
	):
		return
	var rules := world.db.rules.magic
	if squad.surge_at == 0 or world.tick >= squad.surge_at:
		if squad.surge_at != 0:
			squad.surge_until = world.tick + rules.surge_window_ticks
			world.report("Magic: team %d %s surges" % [squad.team, squad.def.id])
		var wait := world.rng.randi_range(rules.surge_min_ticks, rules.surge_max_ticks)
		squad.surge_at = world.tick + maxi(1, wait)


## How many bolts a shot of [param shooter] launches (several while its squad surges; the
## Patriarch's volley).
static func shots(world: SimWorld, shooter: SimUnit) -> int:
	if not shooter.def.has_tag(&"mage"):
		return 1
	if shooter.def.has_tag(&"patriarch"):
		return world.db.rules.orders.patriarch_volley
	return surge_count(world, world.get_squad(shooter.squad_id))


static func surge_count(world: SimWorld, squad: SimSquad) -> int:
	if squad != null and squad.surge_until > world.tick:
		return world.db.rules.magic.surge_shots
	return 1
