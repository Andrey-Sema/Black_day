extends RefCounted
## Extra placements for a failed late-day rehearsal. All posts are the ordinary preparation
## move, never a mutation of the C++ view or a new combat order.

const DAY = preload("res://tools/act1_defense_bot.gd").CampaignDay


static func protect_general(db: GameDB, state: CampaignState) -> bool:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for row: Dictionary in state.roster:
		if str(row["kind"]) != "captain" or DataConvert.to_int(row.get("fit")) < 1:
			continue
		var id := DataConvert.to_int(row["id"])
		var deployed := DataConvert.to_int(world.supplies.deployment.get(id, -1))
		var squad := world.get_squad(deployed)
		if squad == null:
			return false
		var point := _protected_point(world, squad)
		if not point.is_finite():
			return false
		return CampaignDeployment.post(state, db, PackedInt32Array([id]), point).is_empty()
	return false


## Among legal courtyard posts, prefer distance from existing physical openings. The shared
## ground planner quotes the position without changing the preview or the roster.
static func _protected_point(world: SimWorld, general: SimSquad) -> Vector2:
	var siege := world.siege
	var wall := siege.fortress
	var choice := Vector2.INF
	if wall.ring == null:
		return choice
	var court := wall.courtyard_bounds().grow(-CampaignDeployment.WALL_CLEARANCE)
	if not court.has_area():
		return choice
	var holes: Array[Vector2] = []
	for piece: SiegeSegment in DAY._sections(wall):
		if piece.passable():
			holes.append(wall.center(piece))
	var best := -1.0
	for across: float in [0.25, 0.5, 0.75]:
		for along: float in [0.25, 0.5, 0.75]:
			var requested := court.position + Vector2(court.size.x * across, court.size.y * along)
			var at := DefenderGround.find(
				world, general, requested, CampaignDeployment.muster_clearance(world)
			)
			if (
				not at.is_finite()
				or not court.has_point(at)
				or at.distance_squared_to(siege.keep.point) < siege.keep.radius * siege.keep.radius
			):
				continue
			var near_edge := minf(
				minf(at.x - court.position.x, court.end.x - at.x),
				minf(at.y - court.position.y, court.end.y - at.y)
			)
			var score := near_edge * near_edge
			if not holes.is_empty():
				score = INF
				for opening: Vector2 in holes:
					score = minf(score, at.distance_squared_to(opening))
			if score > best:
				best = score
				choice = at
	return choice


## Keep deliberate ground orders and standing posts. Independent sides of the
## castle need firing coverage even when one breach dominates the damage list.
static func fill_wall_posts(db: GameDB, state: CampaignState) -> int:
	var siege := DAY._morning(db, state)
	var wall := siege.fortress
	var wings := _approaches(siege)
	var added := 0
	for row: Dictionary in state.roster:
		var def := db.get_unit(StringName(str(row["kind"])))
		var fit := DataConvert.to_int(row.get("fit"))
		if (
			def == null
			or not def.is_ranged()
			or not def.has_tag(&"infantry")
			or fit <= 0
			or row.has(CampaignDeployment.SPOT)
		):
			continue
		if _good_post(wall, row, def):
			var section := wall.segment(CampaignDeployment.wall_of(row, wall, def))
			wings[_approach(wall, section)].shooters += fit
			continue
	for row: Dictionary in state.roster:
		var def := db.get_unit(StringName(str(row["kind"])))
		var fit := DataConvert.to_int(row.get("fit"))
		if (
			def == null
			or not def.is_ranged()
			or not def.has_tag(&"infantry")
			or fit <= 0
			or row.has(CampaignDeployment.SPOT)
			or _good_post(wall, row, def)
		):
			continue
		if _spread_post(db, state, wall, wings, row, def, fit):
			added += 1
	return added


class Approach:
	var id := 0
	var shooters := 0
	## The smallest squad this side had no room for: the placement tries the whole side at once,
	## so nobody as large looks for a post here again.
	var refused := 1 << 30
	var points: Array[SiegeSegment] = []


static func _spread_post(
	db: GameDB,
	state: CampaignState,
	wall: SiegeFortress,
	wings: Array[Approach],
	row: Dictionary,
	def: UnitDef,
	fit: int
) -> bool:
	var order: Array[Approach] = []
	for lane: Approach in wings:
		if not lane.points.is_empty():
			order.append(lane)
	order.sort_custom(
		func(a: Approach, b: Approach) -> bool:
			var left := a.shooters * b.points.size()
			var right := b.shooters * a.points.size()
			return a.id < b.id if left == right else left < right
	)
	var ids := PackedInt32Array([DataConvert.to_int(row["id"])])
	for lane: Approach in order:
		if fit >= lane.refused:
			continue
		var segment := lane.points[0]
		var notice := CampaignDeployment.post(state, db, ids, wall.center(segment), segment.index)
		if notice.is_empty():
			var held := wall.segment(CampaignDeployment.wall_of(row, wall, def))
			wings[_approach(wall, held)].shooters += fit
			return true
		lane.refused = fit
	return false


static func _approaches(siege: SiegeBattle) -> Array[Approach]:
	var wall := siege.fortress
	var wings: Array[Approach] = []
	var aims: Dictionary[int, Vector2] = {}
	var sections := DAY._sections(wall)
	for id in 4 if wall.ring != null and wall.west_field else 1:
		var wing := Approach.new()
		wing.id = id
		wings.append(wing)
	for section: SiegeSegment in DAY.exposed_sections(siege):
		var id := _approach(wall, section)
		if not aims.has(id):
			aims[id] = wall.center(section)
	for section: SiegeSegment in sections:
		if not section.passable() and not section.captured and not section.dismantled:
			wings[_approach(wall, section)].points.append(section)
	for wing: Approach in wings:
		var fallback := (
			wall.center(wall.segments[wall.gate_index]) if wing.id == 0 else siege.keep.point
		)
		var focus: Vector2 = aims.get(wing.id, fallback)
		wing.points.sort_custom(
			func(a: SiegeSegment, b: SiegeSegment) -> bool:
				var x := wall.center(a).distance_squared_to(focus)
				var y := wall.center(b).distance_squared_to(focus)
				return a.index < b.index if is_equal_approx(x, y) else x < y
		)
	return wings


static func _approach(wall: SiegeFortress, section: SiegeSegment) -> int:
	if wall.ring == null or not wall.west_field or section.index < wall.segments.size():
		return 0
	return 1 + wall.ring.run_of(section)


static func _good_post(wall: SiegeFortress, row: Dictionary, def: UnitDef) -> bool:
	var index := CampaignDeployment.wall_of(row, wall, def)
	if index < 0:
		return false
	var segment := wall.segment(index)
	return segment != null and not segment.passable() and not segment.captured
