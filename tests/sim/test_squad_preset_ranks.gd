extends TestCase
## A big garrison's layout (SquadPreset): past MAX_ROW squads each row folds into ranks no
## wider than ROW_SPAN, so 45 squads in a courtyard get a layout instead of a refusal; a small
## selection keeps its one row.


func _courtyard(squads: int) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.completed = preload("res://tools/act1_route.gd").predecessors(db.story, "white_mill")
	var state := profile.prepare(db, "white_mill")
	var kinds: Array[StringName] = [&"militia", &"archer", &"pikeman", &"swordsman"]
	var index := 0
	while state.roster.size() < squads:
		state.reinforce(db.get_unit(kinds[index % kinds.size()]))
		index += 1
	assert_true(CampaignBattle.begin(state, false))
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func _yard_squads(world: SimWorld) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and Selection.can_pick(squad) and squad.wall_section < 0:
			ids.append(squad.id)
	return ids


func _center(world: SimWorld, ids: PackedInt32Array) -> Vector2:
	var sum := Vector2.ZERO
	for id in ids:
		sum += world.get_squad(id).anchor
	return sum / ids.size()


func test_forty_five_squads_fold_their_rows_into_ranks_in_the_courtyard() -> void:
	var world := _courtyard(45)
	var ids := _yard_squads(world)
	assert_eq(ids.size(), 45)
	var point := _center(world, ids) + Vector2(150.0, 0.0)
	var moves := SquadPreset.commands(world, ids, 0, point, false)
	assert_eq(moves.size(), 45, "Shielded line places all 45")
	var across := Vector2.DOWN  # facing is to the right: a rank runs down the screen
	var by_rank: Dictionary[int, PackedFloat32Array] = {}
	for move in moves:
		var depth := roundi(move.point.x)
		var spans: PackedFloat32Array = by_rank.get(depth, PackedFloat32Array())
		spans.append(move.point.dot(across))
		by_rank[depth] = spans
	assert_true(by_rank.size() > 3, "more ranks than roles")
	for depth: int in by_rank:
		var spans := by_rank[depth]
		assert_true(
			spans.size() <= SquadPreset.MAX_ROW, "rank %d: %d squads" % [depth, spans.size()]
		)


func test_a_small_selection_keeps_one_row_per_role() -> void:
	var world := _courtyard(16)
	var ids := _yard_squads(world).slice(0, SquadPreset.MAX_ROW)
	var point := _center(world, ids) + Vector2(150.0, 0.0)
	var moves := SquadPreset.commands(world, ids, 0, point, false)
	assert_eq(moves.size(), ids.size())
	var depths: Dictionary[int, bool] = {}
	for move in moves:
		depths[roundi(move.point.x)] = true
	assert_true(depths.size() <= 2, "foot in front, shooters behind: %d rows" % depths.size())
