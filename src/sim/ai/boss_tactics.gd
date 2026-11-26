class_name BossTactics
extends RefCounted
## What makes a boss more than a large unit. Stateless; state lives on the boss squad
## ([member SimSquad.enraged], [member SimSquad.ability_ready]); numbers come from the
## "bosses" section of data/rules.json.
##   enrage — once below enrage_hp_percent: faster attacks and a roar that shocks nearby
##            enemy squads; a necromancer boss also raises a burst of the fallen;
##   breath — units tagged "breath" scorch a line every breath_seconds, hitting everyone on it
##            and setting wooden works alight.


static func update(world: SimWorld) -> void:
	for squad in world.squads:
		if not squad.def.has_tag(&"boss") or squad.routed or squad.members.is_empty():
			continue
		if not squad.enraged and _wounded(world, squad):
			enrage(world, squad)
		if squad.def.has_tag(&"breath") and world.tick >= squad.ability_ready:
			breathe(world, squad)


## Attack interval of [param unit] in ticks, shortened while its boss squad is enraged.
static func attack_interval(world: SimWorld, unit: SimUnit, squad: SimSquad) -> int:
	var base := unit.def.attack_interval_ticks
	if not squad.enraged:
		return base
	return maxi(1, roundi(base * world.db.rules.bosses.enrage_attack_factor))


static func _wounded(world: SimWorld, squad: SimSquad) -> bool:
	var leader := squad.members[0]
	return leader.hp * 100 <= leader.def.max_hp * world.db.rules.bosses.enrage_hp_percent


static func enrage(world: SimWorld, squad: SimSquad) -> void:
	var rules := world.db.rules.bosses
	squad.enraged = true
	for other in world.squads:
		if other.team == squad.team or other.routed:
			continue
		if other.anchor.distance_squared_to(squad.anchor) <= rules.enrage_shock_range ** 2:
			other.shock += rules.enrage_shock
	if squad.def.has_tag(&"necromancer") and world.front != null:
		_raise_burst(world, squad, rules.raise_burst)
	_announce(world, "The enemy champion is enraged")


static func _raise_burst(world: SimWorld, squad: SimSquad, count: int) -> void:
	var reach := world.db.rules.front.raise_range
	var raised := 0
	var i := 0
	while i < world.corpses.size() and raised < count:
		var body := world.corpses[i]
		if (
			not body.def.has_tag(&"raised")
			and body.pos.distance_squared_to(squad.anchor) <= reach ** 2
		):
			world.front.raise_corpse(world, squad, i)
			raised += 1
		else:
			i += 1


## Scorches a line towards the nearest enemy in reach. Returns false when nobody is in reach.
static func breathe(world: SimWorld, squad: SimSquad) -> bool:
	var rules := world.db.rules.bosses
	var dragon := squad.members[0]
	var target := _nearest_enemy(world, dragon, rules.breath_range)
	if target == null:
		return false
	squad.ability_ready = world.tick + rules.breath_ticks
	var direction := (target.pos - dragon.pos).normalized()
	if direction == Vector2.ZERO:
		direction = squad.facing
	var end := world.clamp_to_field(dragon.pos + direction * rules.breath_range)
	var half_width := rules.breath_width * 0.5
	var victims: Array[SimUnit] = []
	for unit in world.units:
		if unit.team == dragon.team or not unit.is_alive():
			continue
		var closest := Geometry2D.get_closest_point_to_segment(unit.pos, dragon.pos, end)
		if closest.distance_to(unit.pos) <= half_width + unit.def.radius:
			victims.append(unit)
	var magic := world.db.rules.magic
	for unit in victims:
		var damage := rules.breath_damage
		if Arcana.warded(world, unit):
			damage = maxi(1, roundi(damage * magic.ward_damage_factor))
		Combat.apply_damage(world, unit, damage, dragon.pos)
	if world.siege != null:
		SiegeHazards.ignite_near(world, world.siege, target.pos, rules.breath_width)
	var event := SimEvent.new()
	event.type = SimEvent.Type.BREATH
	event.source_id = dragon.id
	event.source_team = dragon.team
	event.from = dragon.pos
	event.to = end
	event.amount = victims.size()
	world.events.append(event)
	_announce(world, "The dragon breathes fire")
	return true


static func _nearest_enemy(world: SimWorld, from: SimUnit, reach: float) -> SimUnit:
	var best: SimUnit = null
	var best_distance := reach * reach
	for unit in world.units:
		if unit.team == from.team or not unit.is_alive():
			continue
		var distance := unit.pos.distance_squared_to(from.pos)
		if (
			distance < best_distance
			or (distance == best_distance and best != null and unit.id < best.id)
		):
			best = unit
			best_distance = distance
	return best


static func _announce(world: SimWorld, text: String) -> void:
	if world.siege != null:
		world.siege.message(text)
