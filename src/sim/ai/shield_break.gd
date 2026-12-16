class_name ShieldBreak
extends RefCounted
## One free response to a joined line of player-built walls on a visible approach.

const PAIR_UNAVAILABLE: int = -2
const PAIR_NONE: int = -1
const PAIR_DIVISOR: int = 1025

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
	var scout := _native_scout()
	var lane := _scouted_lane(works, director, scout)
	if lane == null:
		return
	for kind in ENGINES:
		if not siege.catalog.machines.has(kind):
			return

	director.shield_break_fired = true
	var wall := siege.fortress
	var west := wall.west_section(lane.index)
	var plan := native_placement(world, director, lane, scout)
	if plan.size() != 11:
		plan = _reference_placement(world, director, lane, west)
	for row in ENGINES.size():
		var slot := row * 3
		var entry := Vector2(plan[slot], plan[slot + 1])
		var engine := siege.add_machine(ENGINES[row], lane.index, entry, true)
		engine.march_x = plan[slot + 2]
		engine.march_speed = director.rules.march_speed
	var lead := Vector2(plan[9], plan[10])
	director.free_squad(world, &"sapper", lane.index, lead)
	AssaultDirector.announce(world, NOTICE, [lane.index + 1])


static func _reference_placement(
	world: SimWorld, director: AssaultDirector, lane: SiegeSegment, west: bool
) -> PackedFloat64Array:
	var wall := world.siege.fortress
	var plan := PackedFloat64Array()
	for row in ENGINES.size():
		var distance := EnemyAdaptation.BREAKER_DISTANCE + row * WestAssault.ENTRY_SPACING
		var march := wall.face(lane, 1, distance)
		var entry := (
			WestAssault.entry(world, lane, row + 1, 0.0) if west else director._entry(world, march)
		)
		if not west:
			entry.x = maxf(wall.x + wall.half_width, entry.x - row * WestAssault.ENTRY_SPACING)
		plan.append_array(PackedFloat64Array([entry.x, entry.y, march.x]))
	var lead := (
		WestAssault.entry(world, lane, 0, 0.0)
		if west
		else wall.face(lane, 1, EnemyAdaptation.SAPPER_LEAD)
	)
	plan.append_array(PackedFloat64Array([lead.x, lead.y]))
	return plan


static func native_placement(
	world: SimWorld, director: AssaultDirector, lane: SiegeSegment, scout: Object
) -> PackedFloat64Array:
	if scout == null or not scout.has_method(&"shield_break_placement"):
		return PackedFloat64Array()
	var wall := world.siege.fortress
	var inputs := PackedFloat64Array(
		[
			world.bounds.position.x,
			world.bounds.position.y,
			world.bounds.end.x,
			world.bounds.end.y,
			wall.x,
			wall.center(lane).x,
			lane.center(),
			wall.half_width,
			AssaultDirector.REINFORCE_MARGIN,
			AssaultDirector.SPAWN_DEPTH,
			director.rules.approach_distance,
			WestAssault.SPAWN_MARGIN,
			WestAssault.ENTRY_SPACING * WestAssault.SLOT_ANGLES[-1],
			WestAssault.ENTRY_SPACING,
			EnemyAdaptation.BREAKER_DISTANCE,
			EnemyAdaptation.SAPPER_LEAD
		]
	)
	var result: Variant = scout.call(
		&"shield_break_placement", inputs, wall.west_section(lane.index), wall.west_march
	)
	return result as PackedFloat64Array if result is PackedFloat64Array else PackedFloat64Array()


## Current native helper calculation for a battle still owned by SimWorld.
static func _native_scout() -> RefCounted:
	if not NativeBridge.enabled or not ClassDB.class_exists(&"NativeSiegeSession"):
		return null
	return ClassDB.instantiate(&"NativeSiegeSession") as RefCounted


static func _scouted_lane(
	works: FieldWorks, director: AssaultDirector, scout: Object
) -> SiegeSegment:
	if scout == null or not scout.has_method(&"shield_break_pair"):
		return _line_lane(works)
	var pair := native_pair(works, director, scout)
	if pair == PAIR_NONE:
		return null
	if pair < 0:
		return _line_lane(works)
	var i := pair / PAIR_DIVISOR
	var j := pair % PAIR_DIVISOR
	if i >= j or j >= works.walls.size():
		return _line_lane(works)
	var a := works.walls[i]
	var b := works.walls[j]
	var wall := works.fortress
	var y := (a.center.y + b.center.y) * 0.5
	return wall.ring.rear_section_at(y) if a.center.x < wall.x else wall.section_at(y)


static func field_rows(works: FieldWorks) -> PackedFloat64Array:
	var rows := PackedFloat64Array()
	for piece in works.walls:
		var area := works.wall_rect(piece)
		rows.append_array(
			PackedFloat64Array(
				[
					piece.id,
					piece.center.x,
					piece.center.y,
					area.position.x,
					area.position.y,
					area.size.x,
					area.size.y,
					piece.hp,
					piece.max_hp,
					piece.level,
					int(piece.across)
				]
			)
		)
	return rows


static func native_pair(works: FieldWorks, director: AssaultDirector, scout: Object) -> int:
	var wall := works.fortress
	var rear := wall.ring.rear_x if wall.west_field else 0.0
	var result: Variant = scout.call(
		&"shield_break_pair",
		field_rows(works),
		director.shield_break_enabled,
		director.shield_break_fired,
		director.raid,
		director.waves,
		wall.x,
		rear,
		wall.west_field,
		FieldWorks.SEALED_GAP
	)
	return DataConvert.to_int(result, PAIR_UNAVAILABLE) if result is int else PAIR_UNAVAILABLE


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
