extends TestCase
## The forecast by sides (SideForecast, SideText) against what the C++ owner then does.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Mornings = preload("res://tests/sim/test_session_defense_day2.gd")
## How far the promised share of a wave's gold may miss the spent one, in points.
const MISS: int = 8


## The second morning of [param scene], ready to be fought.
func _second_day(scene: String) -> StoryProfile:
	var mornings := Mornings.new()
	var story: StoryProfile = mornings._second_morning(Lean.load_db(), scene)
	assert_true(story != null)
	StoryBot.prepare(GameDB.load_default(SimWorld.TICK_RATE), story.battle)
	return story


func _world(story: StoryProfile) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	return BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))


func test_every_wave_comes_where_it_was_foretold() -> void:
	var story := _second_day("cinder_yard")
	var morning := SideText.plan(_world(story))
	assert_eq(morning.split("\n").size(), 3, "a line for every wave")
	assert_true("north or south" in morning.split("\n")[1], morning)
	assert_true(CampaignBattle.begin(story.battle, false))
	var world := _world(story)
	var runner := SimRunner.new(world)
	assert_true(runner.begin_defense(story.battle, 81))
	var d := world.commander
	var said := Vector2i(SideForecast.second(world, 0), SideForecast.share(world))
	var kinds: Array[int] = []
	var east := 0
	var other := 0
	var waves := 0
	while waves < 3 and world.tick < 3000 and runner.live.stopped.is_empty():
		var before := _sides(world)
		runner.start(1)
		runner.collect()
		if d.waves > waves:
			waves = d.waves
			var bought := d.west_spent - other
			var share := 100 * bought / maxi(1, bought + d.spent - east)
			assert_true(absi(share - said.y) <= MISS, "%d%%, not %d%%" % [share, said.y])
			_came(world, said.x, before)
			kinds.append(said.x)
			east = d.spent
			other = d.west_spent
		said = Vector2i(SideForecast.second(world, d.waves), SideForecast.share(world))
	assert_eq(runner.live.stopped, "")
	var west := int(SideForecast.Second.WEST)
	assert_eq(kinds, [west, int(SideForecast.Second.NORTH_OR_SOUTH), west] as Array[int])
	assert_true(SideForecast.expected(world).is_empty(), "no wave is left")
	assert_true(SideText.battle(world).begins_with("The last wave is on the field"))


func _sides(world: SimWorld) -> PackedInt32Array:
	var men := PackedInt32Array([0, 0, 0, 0])
	for column in SideForecast.columns(world):
		men[column.side] = column.men
	return men


## The wave's second column stands on one of the fields [param second] names, and on no other.
func _came(world: SimWorld, second: int, before: PackedInt32Array) -> void:
	var now := _sides(world)
	var grown: Array[int] = []
	for side in CastleSides.COUNT:
		if now[side] > before[side]:
			grown.append(side)
	assert_eq(grown.size(), 1, "new men at %s" % [grown])
	if second == SideForecast.Second.WEST:
		assert_true(CastleSides.WEST in grown)
	else:
		assert_true(CastleSides.NORTH in grown or CastleSides.SOUTH in grown)
		for column in SideForecast.columns(world):
			if column.side in grown:
				var wall := world.siege.fortress
				assert_eq(CastleSides.of_section(wall, column.section.index), column.side)


func test_the_first_day_and_quiet_rules_foretell_the_west_only() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryProfile.new()
	story.completed = Mornings.new()._completed_before(db, "cinder_yard")
	story.prepare(db, "cinder_yard")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))
	for index in world.commander.wave_count:
		assert_eq(SideForecast.second(world, index), SideForecast.Second.WEST)
	assert_eq(SideForecast.expected(world), PackedInt32Array([CastleSides.WEST]))
	assert_false("north" in SideText.plan(world))


func test_a_field_without_a_castle_ring_has_no_sides() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 17, {&"pikeman": 1}, {&"archer": 1})
	assert_false(SideForecast.known(world))
	assert_eq(SideText.plan(world), "")
	assert_eq(SideText.battle(world), "")
	assert_true(SideForecast.columns(world).is_empty())


func test_the_minimap_marks_the_walls_the_enemy_comes_to() -> void:
	var story := _second_day("cinder_yard")
	var world := _world(story)
	var map := Minimap.new()
	tree.root.add_child(map)
	map.update_map(world, world.bounds, [])
	assert_eq(map._arrow_kinds.size(), 3, "the morning shows the second columns of all waves")
	assert_eq(map._arrow_kinds[0], Minimap.Arrow.EXPECTED, "the western column")
	assert_eq(map._arrows[1], Vector2.LEFT)
	world.commander.waves = 1
	world.tick += 1
	world.cpp_generation = 7
	map.update_map(world, world.bounds, [])
	var both := PackedInt32Array([Minimap.Arrow.POSSIBLE, Minimap.Arrow.POSSIBLE])
	assert_eq(map._arrow_kinds, both, "north or south")
	var ring := world.siege.fortress.ring
	var foe := world.spawn_squad(
		&"swordsman", 1, Vector2(400.0, ring.yard.position.y - 300.0), Vector2.DOWN
	)
	world.tick += 1
	map.update_map(world, world.bounds, [])
	assert_eq(map._arrow_kinds[0], Minimap.Arrow.COLUMN)
	assert_eq(map._arrows[1], Vector2.UP)
	assert_eq(map._arrow_kinds.size(), 2, "the south may still be next")
	assert_eq(SideForecast.columns(world)[0].men, foe.members.size())
	foe.routed = true
	assert_true(SideForecast.columns(world).is_empty(), "a fleeing column threatens nothing")
	map.free()
