class_name WallAssault
extends RefCounted
## Every attacker can strike the wall with the weapon it has: a foot soldier hacks at the wall
## section in front of him, a shooter shoots at it. Only when there is nobody to fight
## (UnitAI calls this where the soldier would otherwise stand idle), and for
## siege.json wall_strike_damage of his damage, so walls fall to engines, not to swords.
## Expedition riders need an explicit wall order; flyers and wall walkers never strike.

## A soldier strikes from this close to the wall's face, on top of his weapon's reach (px).
const MELEE_SLACK: float = 6.0


static func approach_rider(world: SimWorld, squad: SimSquad) -> bool:
	var wall := world.siege.fortress
	if rider_order(world, squad):
		var chosen := wall.section_at(squad.order_point.y)
		if chosen.passable() or chosen.captured:
			squad.finish_order()
			return true
		# A normal move suppresses the soldier AI until it arrives. A wall is not
		# walkable: change the explicit click to a fighting approach instead.
		squad.order = SimSquad.Order.ATTACK_MOVE
		var post := wall.face(chosen, 1, squad.def.radius + MELEE_SLACK)
		squad.mode = SimSquad.Mode.ENGAGE
		SquadAI.move_for_siege(world, squad, post, MELEE_SLACK)
		return true
	return false


static func rider_order(world: SimWorld, squad: SimSquad) -> bool:
	if world.assault_player == null or world.assault_player.director == null:
		return false
	var wall := world.siege.fortress
	return (
		squad.team == 1
		and squad.def.has_tag(&"cavalry")
		and not squad.def.flyer
		and squad.order in [SimSquad.Order.MOVE, SimSquad.Order.ATTACK_MOVE]
		and squad.anchor.x >= wall.x
		and absf(squad.order_point.x - wall.x) <= wall.half_width + squad.def.radius
	)


## Strikes the wall section in front of [param unit] if it is in reach. True when the soldier
## struck or is readying the next blow (he then stays where he is).
static func strike(world: SimWorld, unit: SimUnit, squad: SimSquad, slot: Vector2) -> bool:
	var siege := world.siege
	if (
		siege == null
		or unit.team != 1
		or unit.z != 0.0
		or unit.withdrawing
		or unit.def.flyer
		or squad.routed
	):
		return false
	var wall := siege.fortress
	if unit.def.has_tag(&"cavalry"):
		if not rider_order(world, squad):
			return false
		var chosen := wall.section_at(squad.order_point.y)
		var face := Vector2(
			wall.x + wall.half_width, clampf(unit.pos.y, chosen.band.x, chosen.band.y)
		)
		var gap := unit.def.attack_range + unit.def.radius + MELEE_SLACK
		if chosen.passable() or chosen.captured or unit.pos.distance_to(face) > gap:
			return false
		return _strike_masonry(world, siege, unit, chosen, face)
	var reach := unit.def.attack_range + unit.def.radius
	reach += MELEE_SLACK if not unit.def.is_ranged() else 0.0
	if wall.ring != null and wall.ring.outside(unit.pos):
		return _strike_ring(world, siege, unit, reach, slot)
	if _strike_building(world, siege, unit):
		return true
	if wall.side(unit.pos) < 0.0:
		return _strike_keep(world, unit)  # inside: the castle is the goal, not the wall
	var section := wall.section_at(unit.pos.y)
	if section.hp == 0 or section.captured or unit.pos.x - (wall.x + wall.half_width) > reach:
		return false
	if section.passable() or goes_in(wall, unit, slot):
		return false
	return _strike_masonry(
		world, siege, unit, section, Vector2(wall.x + wall.half_width, unit.pos.y)
	)


## Whether the place of [param unit] in the rank ([param slot]) is already behind the wall and
## the wall stands open on his side. He walks in then: a man hacking at the stone beside a gate
## plugs it for everyone behind him.
static func goes_in(wall: SiegeFortress, unit: SimUnit, slot: Vector2) -> bool:
	if slot.x >= wall.x or (wall.ring != null and wall.ring.outside(slot)):
		return false
	return wall.nearest_passage(unit.pos, slot, unit.def.radius) != null


static func _strike_ring(
	world: SimWorld, siege: SiegeBattle, unit: SimUnit, reach: float, slot: Vector2
) -> bool:
	var ring := siege.fortress.ring
	var section := ring.nearby_wall(unit.pos, reach)
	return (
		section != null
		and not goes_in(siege.fortress, unit, slot)
		and _strike_masonry(world, siege, unit, section, ring.closest_face(section, unit.pos))
	)


static func _strike_masonry(
	world: SimWorld, siege: SiegeBattle, unit: SimUnit, section: SiegeSegment, face: Vector2
) -> bool:
	unit.state = SimUnit.State.ATTACKING
	if unit.cooldown_ticks > 0:
		return true
	unit.cooldown_ticks = unit.def.attack_interval_ticks
	var rate := "rider_wall_strike_damage" if unit.def.has_tag(&"cavalry") else "wall_strike_damage"
	var amount := maxi(1, roundi(unit.def.damage * siege.catalog.number(rate)))
	siege.damage_wall(world, section, amount)
	_show_blow(world, unit, face)
	return true


static func _strike_building(world: SimWorld, siege: SiegeBattle, unit: SimUnit) -> bool:
	var side := siege.fortress.side(unit.pos)
	var same_side := siege.powder_hp > 0 and side == siege.fortress.side(siege.powder_position)
	if siege.works.buildings.is_empty() and not same_side:
		return false
	var reach := unit.def.attack_range + unit.def.radius + SiegeBuilding.SIZE.x * 0.5
	var best := reach * reach
	var target: SiegeBuilding
	for building in siege.works.buildings:
		var distance := unit.pos.distance_squared_to(building.point)
		if building.hp > 0 and distance < best and siege.fortress.side(building.point) == side:
			best = distance
			target = building
	var store := same_side and unit.pos.distance_squared_to(siege.powder_position) < best
	if target == null and not store:
		return false
	unit.state = SimUnit.State.ATTACKING
	if unit.cooldown_ticks > 0:
		return true
	unit.cooldown_ticks = unit.def.attack_interval_ticks
	if store:
		SiegeHazards.damage_powder(world, siege, unit.def.damage)
		_show_blow(world, unit, siege.powder_position)
	else:
		target.hp = maxi(0, target.hp - unit.def.damage)
		_show_blow(world, unit, target.point)
		if target.hp == 0:
			siege.message("%s was destroyed", [target.kind.capitalize()])
	return true


## Inside the walls with nobody to fight: strike the castle in reach with the full weapon.
static func _strike_keep(world: SimWorld, unit: SimUnit) -> bool:
	var keep := world.siege.keep
	var reach := unit.def.attack_range + unit.def.radius + keep.radius + MELEE_SLACK
	if keep.destroyed or unit.pos.distance_to(keep.point) > reach:
		return false
	unit.state = SimUnit.State.ATTACKING
	if unit.cooldown_ticks > 0:
		return true
	unit.cooldown_ticks = unit.def.attack_interval_ticks
	keep.damage(world, unit.def.damage)
	_show_blow(world, unit, keep.point)
	return true


## The swing or shot animation and its sound (no target soldier: target_id stays -1).
static func _show_blow(world: SimWorld, unit: SimUnit, at: Vector2) -> void:
	var blow := SimEvent.new()
	blow.type = SimEvent.Type.FIRE if unit.def.is_ranged() else SimEvent.Type.SWING
	blow.ranged = unit.def.is_ranged()
	blow.source_id = unit.id
	blow.source_team = unit.team
	blow.projectile_kind = unit.def.projectile
	blow.from = unit.pos
	blow.to = at
	world.events.append(blow)
