class_name DefenseReview
extends RefCounted
## A read-only estimate of the player's fortifications. Surveys only the approaches that
## exist on this map. Does not consult enemy orders, units, wave plans, or the random stream.

enum Issue {
	OPEN_GATE, BREACH, CAPTURED, CRITICAL_STONE, CRACKED_STONE, DEAD_GROUND, NO_FOOT, NO_POWDER
}

## Advisory thresholds, not combat rules. Sample the approach clear of the wall's foot.
const INNER_DISTANCE: float = 70.0
const OUTER_DISTANCE: float = 180.0
const GUARD_DISTANCE: float = 160.0
const MIN_FOOT: int = 4
const REPORT_RISK: int = 26
## Extra obstacles can make one bay less attractive, never erase an opening.
const FIELD_SCREEN_RELIEF: int = 12
const TRAP_RELIEF: int = 5


class Finding:
	var most_at_risk: int = -1
	var west: bool
	var issues: Array[Issue] = []
	var score: int = 0


class Gun:
	var tower: SiegeTower
	var origin: Vector2
	var reach_sq: float
	var dry: bool


class Shooter:
	var unit: SimUnit
	var reach_sq: float


static func inspect(world: SimWorld) -> Finding:
	var best := Finding.new()
	var siege := world.siege
	if siege == null or world.attacker_controlled:
		return best
	var guns := _guns(world, siege)
	var stock := BattleSupplies.powder_stock(world)
	var shooters: Array[Shooter] = []
	var guards: Array[SimUnit] = []
	for squad in world.squads:
		if (
			squad.team != 0
			or squad.routed
			or squad.broken
			or squad.order == SimSquad.Order.RETREAT
			or squad.mode == SimSquad.Mode.RETREAT
		):
			continue
		var ranged := squad.def.is_ranged()
		var can_shoot := (
			squad.fire_mode != SimSquad.FireMode.HOLD_FIRE
			and (
				squad.def.projectile != UnitDef.Projectile.BULLET
				or stock < 0
				or stock >= world.db.rules.economy.powder_per_shot
			)
		)
		var reach := squad.attack_range() + squad.def.radius
		for unit in squad.members:
			if not unit.is_alive() or unit.withdrawing:
				continue
			if ranged and can_shoot:
				var shooter := Shooter.new()
				shooter.unit = unit
				shooter.reach_sq = reach * reach
				shooters.append(shooter)
			elif not ranged and squad.def.has_tag(&"infantry") and unit.z <= 0.0:
				guards.append(unit)
	var wall := siege.fortress
	var sections: Array[SiegeSegment] = wall.segments.duplicate()
	if wall.west_field:
		sections.append_array(wall.ring.rear_sections())
	var field_walls: Array[Rect2] = []
	for piece in siege.works.walls:
		if piece.hp > 0:
			field_walls.append(siege.works.wall_rect(piece))
	var traps: Array[SiegeTrap] = siege.works.traps.duplicate()
	traps.append_array(siege.traps.values())
	for section in sections:
		var lane := _lane(wall, section, guns, shooters, guards)
		lane.score -= _screen_relief(wall, section, field_walls, traps)
		if best.most_at_risk < 0 or lane.score > best.score:
			best = lane
	return best


static func _guns(world: SimWorld, siege: SiegeBattle) -> Array[Gun]:
	var result: Array[Gun] = []
	var towers: Array[SiegeTower] = []
	towers.assign(siege.towers.values())
	towers.append_array(siege.works.towers)
	var stock := BattleSupplies.powder_stock(world)
	for tower in towers:
		if tower.hp <= 0 or tower.profile.mode in TowerSupport.MODES:
			continue
		if not tower.on_field():
			var section := siege.fortress.segment(tower.section)
			if section == null or section.captured or section.hp <= 0:
				continue
		var gun := Gun.new()
		gun.tower = tower
		gun.origin = tower.point(siege.fortress)
		var aura := TowerSupport.spotting(siege, tower)
		var reach := TowerLines.reach(siege, tower) * (1.0 + aura.y)
		gun.reach_sq = reach * reach
		gun.dry = stock >= 0 and stock < tower.powder_cost(world.db.rules.economy)
		result.append(gun)
	return result


static func _lane(
	wall: SiegeFortress,
	section: SiegeSegment,
	guns: Array[Gun],
	shooters: Array[Shooter],
	guards: Array[SimUnit],
) -> Finding:
	var lane := Finding.new()
	lane.most_at_risk = section.index
	lane.west = wall.west_section(section.index)
	if section.hp <= 0:
		_add(lane, Issue.BREACH, 70)
	elif section.passable():
		_add(lane, Issue.OPEN_GATE, 68)
	elif section.captured:
		_add(lane, Issue.CAPTURED, 48)
	elif section.state() == SiegeSegment.State.CRITICAL:
		_add(lane, Issue.CRITICAL_STONE, 37)
	elif section.state() == SiegeSegment.State.DAMAGED:
		_add(lane, Issue.CRACKED_STONE, 21)
	var inward := wall.face(section, 0, 32.0)
	var foot := 0
	for unit in guards:
		if (
			unit.pos.distance_squared_to(inward) <= GUARD_DISTANCE * GUARD_DISTANCE
			and not wall.blocks_line(unit.pos, inward, unit.z)
		):
			foot += 1
			if foot >= MIN_FOOT:
				break
	# An unguarded gate or breach is more serious than an empty stretch of intact masonry.
	var guard_issue := foot < MIN_FOOT
	if guard_issue and (section.gate or section.hp <= 0 or section.captured):
		_add(lane, Issue.NO_FOOT, 29)
	var inner := _fire_at(wall, wall.face(section, 1, INNER_DISTANCE), guns, shooters)
	var outer := _fire_at(wall, wall.face(section, 1, OUTER_DISTANCE), guns, shooters)
	if inner == 0 or outer == 0:
		_add(lane, Issue.DEAD_GROUND, 33 if inner == 0 and outer == 0 else 26)
	elif inner == 1 or outer == 1:
		_add(lane, Issue.NO_POWDER, 33 if inner == 1 and outer == 1 else 26)
	if guard_issue and not lane.issues.has(Issue.NO_FOOT):
		_add(lane, Issue.NO_FOOT, 10)
	if section.gate:
		lane.score += 4
	return lane


## A field obstacle on the direct approach reduces exposure; this is not a path search.
static func _screen_relief(
	wall: SiegeFortress, section: SiegeSegment, field_walls: Array[Rect2], traps: Array[SiegeTrap]
) -> int:
	var lip := wall.face(section, 1, 0.0)
	var approach := wall.face(section, 1, OUTER_DISTANCE)
	var relief := 0
	for obstacle in field_walls:
		if FieldWorks._entry(obstacle, approach, lip) >= 0.0:
			relief = FIELD_SCREEN_RELIEF
			break
	for trap in traps:
		if trap.spent or trap.hp <= 0 or not wall.open_approach(trap.position):
			continue
		var nearest := Geometry2D.get_closest_point_to_segment(trap.position, lip, approach)
		var reach := trap.profile.reach
		if nearest.distance_squared_to(trap.position) <= reach * reach:
			return relief + TRAP_RELIEF
	return relief


## 0 = nothing covers the sample, 1 = only a dry gun points here, 2 = live coverage.
static func _fire_at(
	wall: SiegeFortress, point: Vector2, guns: Array[Gun], shooters: Array[Shooter]
) -> int:
	var dry_gun := false
	for gun in guns:
		if (
			gun.origin.distance_squared_to(point) > gun.reach_sq
			or not gun.tower.covers(gun.origin, point)
		):
			continue
		if not gun.dry:
			return 2
		dry_gun = true
	for shooter in shooters:
		if (
			shooter.unit.pos.distance_squared_to(point) <= shooter.reach_sq
			and not wall.blocks_line(shooter.unit.pos, point, shooter.unit.z)
		):
			return 2
	return 1 if dry_gun else 0


static func _add(lane: Finding, issue: Issue, points: int) -> void:
	lane.score += points
	lane.issues.append(issue)
