extends TestCase
## The versioned staging strip for fresh western assaults.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_first_and_last_western_waves_spawn_outside_tower_range() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	var director := world.commander
	var post := wall.ring.rear_section_at(world.siege.keep.point.y)
	world.siege.build_tower(post.index, &"catapult")
	var tower := world.siege.tower_on(post.index)
	var tower_reach := tower.reach(db.siege)
	var tower_point := tower.point(wall)
	# Use the actual Western wave purchase path, but isolate arrival from previous combat.
	director.west_budget = 7000
	director.wave_count = 3
	var before := 0
	for wave: int in [1, 3]:
		director.waves = wave
		before = world.squads.size()
		WestAssault.send(world, director)
		assert_true(world.squads.size() > before, "wave %d sends infantry" % wave)
		for unit_squad: SimSquad in world.squads.slice(before):
			assert_true(wall.west_section(unit_squad.assault_lane))
			assert_true(unit_squad.anchor.x < wall.ring.rear_x - 770.0)
			assert_true(unit_squad.anchor.x > world.bounds.position.x)
			for unit in unit_squad.members:
				assert_true(world.bounds.has_point(unit.pos))
				assert_true(unit.pos.distance_to(tower_point) > tower_reach)
	var west_engines := 0
	for engine in world.siege.machines:
		if wall.west_section(engine.target_section):
			west_engines += 1
			assert_true(engine.pos.x < wall.ring.rear_x - 770.0)
			assert_true(engine.pos.distance_to(tower_point) > tower_reach)
	assert_true(west_engines > 0, "the western assault also sends siege engines")


func test_western_corner_entry_preserves_distinct_squad_slots() -> void:
	var world := SimWorld.new(db, 1907, db.siege.march_field(true, true))
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var lane := world.siege.fortress.ring.rear_sections()[0]
	var first := WestAssault.entry(world, lane, 0, -195.0)
	var second := WestAssault.entry(world, lane, 0, -130.0)
	assert_true(world.bounds.has_point(first) and world.bounds.has_point(second))
	assert_near(second.y - first.y, 65.0, 0.01)
	assert_eq(world.siege.works.blocker(FieldWorks.WALL, first), "Too close to the field edge.")
