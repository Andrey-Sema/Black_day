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
				world, general, requested, CampaignDeployment.well_footprint(world)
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


## Keep deliberate ground orders and good wall posts. Offer remaining fit infantry shooters
## all actually usable ramparts; the shared posting command owns exact capacity checks.
static func fill_wall_posts(db: GameDB, state: CampaignState) -> int:
	var siege := DAY._morning(db, state)
	var wall := siege.fortress
	var points: Array[SiegeSegment] = []
	for segment: SiegeSegment in DAY._sections(wall):
		if not segment.passable() and not segment.captured and not segment.dismantled:
			points.append(segment)
	var target := wall.center(wall.segments[wall.gate_index])
	var threats := DAY.exposed_sections(siege)
	if not threats.is_empty():
		target = wall.center(threats[0])
	points.sort_custom(
		func(a: SiegeSegment, b: SiegeSegment) -> bool:
			var x := wall.center(a).distance_squared_to(target)
			var y := wall.center(b).distance_squared_to(target)
			return a.index < b.index if is_equal_approx(x, y) else x < y
	)
	var added := 0
	for row: Dictionary in state.roster:
		var def := db.get_unit(StringName(str(row["kind"])))
		if (
			def == null
			or not def.is_ranged()
			or not def.has_tag(&"infantry")
			or DataConvert.to_int(row.get("fit")) <= 0
			or row.has(CampaignDeployment.SPOT)
			or _good_post(wall, row, def)
		):
			continue
		var ids := PackedInt32Array([DataConvert.to_int(row["id"])])
		for segment: SiegeSegment in points:
			if (
				CampaignDeployment
				. post(state, db, ids, wall.center(segment), segment.index)
				. is_empty()
			):
				added += 1
				break
	return added


static func _good_post(wall: SiegeFortress, row: Dictionary, def: UnitDef) -> bool:
	var index := CampaignDeployment.wall_of(row, wall, def)
	if index < 0:
		return false
	var segment := wall.segment(index)
	return segment != null and not segment.passable() and not segment.captured
