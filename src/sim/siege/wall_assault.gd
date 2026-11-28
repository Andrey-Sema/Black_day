class_name WallAssault
extends RefCounted
## Every attacker can strike the wall with the weapon it has: a foot soldier hacks at the wall
## section in front of him, a shooter shoots at it. Only when there is nobody to fight
## (UnitAI calls this where the soldier would otherwise stand idle), and for
## siege.json wall_strike_damage (0.15) of his damage, so walls fall to engines, not to swords.
## Riders and flyers do not strike walls; nor does anyone on the wall walk.

## A soldier strikes from this close to the wall's face, on top of his weapon's reach (px).
const MELEE_SLACK: float = 6.0


## Strikes the wall section in front of [param unit] if it is in reach. True when the soldier
## struck or is readying the next blow (he then stays where he is).
static func strike(world: SimWorld, unit: SimUnit, squad: SimSquad) -> bool:
	var siege := world.siege
	if (
		siege == null
		or unit.team != 1
		or unit.z != 0.0
		or unit.withdrawing
		or unit.def.flyer
		or unit.def.has_tag(&"cavalry")
		or squad.routed
	):
		return false
	var wall := siege.fortress
	if wall.side(unit.pos) < 0.0:
		return _strike_keep(world, unit)  # inside: the castle is the goal, not the wall
	var section := wall.section_at(unit.pos.y)
	if section.hp == 0 or section.captured:
		return false
	var reach := unit.def.attack_range + unit.def.radius
	reach += MELEE_SLACK if not unit.def.is_ranged() else 0.0
	if unit.pos.x - (wall.x + wall.half_width) > reach:
		return false
	unit.state = SimUnit.State.ATTACKING
	if unit.cooldown_ticks > 0:
		return true
	unit.cooldown_ticks = unit.def.attack_interval_ticks
	var amount := maxi(1, roundi(unit.def.damage * siege.catalog.number("wall_strike_damage")))
	siege.damage_wall(world, section, amount)
	_show_blow(world, unit, Vector2(wall.x + wall.half_width, unit.pos.y))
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
