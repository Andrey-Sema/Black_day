class_name ShieldBreak
extends RefCounted
## One free response to a joined line of player-built walls on a visible approach.

const REPLAY_FLAG: String = "shield_break_v1"
const NOTICE: String = "Pry the Shield! Enemy siege engines and sappers advance on section %d"
const ENGINES: Array[StringName] = [&"ram", &"ballista", &"ballista"]


## Old journals retain the previous wall damage as well as their original reinforcements.
static func full_wall_damage(world: SimWorld, unit: SimUnit) -> bool:
	return (
		unit.team == 1
		and world.commander != null
		and world.commander.shield_break_enabled
		and unit.def.has_tag(&"sapper")
	)


static func field_damage(world: SimWorld, unit: SimUnit) -> int:
	if full_wall_damage(world, unit):
		return unit.def.damage
	var share := world.siege.catalog.number("field_wall_strike_damage")
	return maxi(1, roundi(unit.def.damage * share))


## Native session header flags: army balance (bit 0) and raw sapper wall damage (bit 1).
static func session_flags(world: SimWorld, army_balance: bool) -> int:
	var full_sappers := world.commander != null and world.commander.shield_break_enabled
	return int(army_balance) | (int(full_sappers) << 1)


static func update(world: SimWorld, director: AssaultDirector) -> void:
	if not director.shield_break_enabled or director.shield_break_fired or director.raid:
		return
	if director.waves == 0:
		return
	var siege := world.siege
	var works := siege.works
	if director.shield_break_revision == works.revision:
		return
	director.shield_break_revision = works.revision
	if works.walls.size() < 2 or not world.db.has_unit(&"sapper"):
		return
	var lane := _line_lane(works)
	if lane == null:
		return
	for kind in ENGINES:
		if not siege.catalog.machines.has(kind):
			return

	director.shield_break_fired = true
	var wall := siege.fortress
	var west := wall.west_section(lane.index)
	for row in ENGINES.size():
		var distance := EnemyAdaptation.BREAKER_DISTANCE + row * WestAssault.ENTRY_SPACING
		var march := wall.face(lane, 1, distance)
		var entry := (
			WestAssault.entry(world, lane, row + 1, 0.0) if west else director._entry(world, march)
		)
		if not west:
			entry.x = maxf(wall.x + wall.half_width, entry.x - row * WestAssault.ENTRY_SPACING)
		var engine := siege.add_machine(ENGINES[row], lane.index, entry, true)
		engine.march_x = march.x
		engine.march_speed = director.rules.march_speed
	var lead := (
		WestAssault.entry(world, lane, 0, 0.0)
		if west
		else wall.face(lane, 1, EnemyAdaptation.SAPPER_LEAD)
	)
	director.free_squad(world, &"sapper", lane.index, lead)
	AssaultDirector.announce(world, NOTICE, [lane.index + 1])


## Pick the first joined pair in construction order. Authored masonry and hidden work inside
## the keep are not scouted. Only compare pieces on the same exterior approach.
static func _line_lane(works: FieldWorks) -> SiegeSegment:
	var wall := works.fortress
	for i in works.walls.size():
		var a := works.walls[i]
		if a.hp <= 0 or not wall.open_approach(a.center):
			continue
		var west := a.center.x < wall.x
		var area := works.wall_rect(a).grow(FieldWorks.SEALED_GAP)
		for j in range(i + 1, works.walls.size()):
			var b := works.walls[j]
			if (
				b.hp <= 0
				or not wall.open_approach(b.center)
				or (b.center.x < wall.x) != west
				or not area.intersects(works.wall_rect(b), true)
			):
				continue
			var y := (a.center.y + b.center.y) * 0.5
			return wall.ring.rear_section_at(y) if west else wall.section_at(y)
	return null
