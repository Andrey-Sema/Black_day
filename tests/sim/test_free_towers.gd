extends TestCase
## Towers stand anywhere along the wall (SiegeTower.site), not only in the middle of a section.

const ACTION := SiegeCommand.Action

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_towers_stand_anywhere_on_the_wall_but_keep_their_distance() -> void:
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var siege := world.siege
	var section := siege.fortress.segments[1]
	var low := roundi(section.band.x) + 10
	var high := low + SiegeBattle.TOWER_SPACING
	var upper := siege.fortress.section_at(high).index
	_order(world, ACTION.BUILD_TOWER, section.index, &"arrow", low)
	_order(world, ACTION.BUILD_TOWER, upper, &"cannon", high)
	assert_eq(siege.towers.size(), 2, "two towers a spacing apart")
	assert_eq(siege.towers[low].point(siege.fortress), Vector2(siege.fortress.x, low))
	var near := siege.fortress.section_at(high - 20).index
	_order(world, ACTION.BUILD_TOWER, near, &"flame", high - 20)
	assert_eq(siege.towers.size(), 2, "too close to the cannon tower")
	assert_eq(siege.tower_blocker(high - 20), SiegeBattle.TOO_CLOSE)
	assert_true(SiegeBattle.TOWER_SPACING < 128, "closer than a wall section (0.18.0)")
	_order(world, ACTION.UPGRADE_POWER, upper, &"", high)
	assert_eq(siege.towers[high].level, 2, "the upgrade reaches the tower at the spot")
	assert_eq(siege.towers[low].level, 1)
	assert_empty(world.validate())
	siege.damage_wall(world, section, section.hp)
	assert_true(siege.towers_on(section.index).all(func(t: SiegeTower) -> bool: return t.hp == 0))
	assert_false(siege.tower_blocker(low).is_empty(), "nothing is built on a breach")


func test_neighbouring_towers_stand_in_two_lines_clear_of_the_wall() -> void:
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var siege := world.siege
	var wall := siege.fortress
	for section in wall.segments:
		siege.build_tower(section.index, &"cannon")
	assert_eq(siege.towers.size(), wall.segments.size(), "a tower on every section")
	var sites: Array = siege.towers.keys()
	sites.sort()
	var widest := 104.0  # the broadest tower picture (TowerArt, the gun tower)
	for i in sites.size():
		var site: int = sites[i]
		var foot := MarchFortress.tower_foot(siege, site)
		var line := BattleSpace.project(Vector2(wall.x, site)).x
		assert_true(line - foot.x >= wall.half_width + widest * 0.5, "clear of the rampart")
		assert_eq(TowerLines.row(sites, site), i % 2, "neighbours alternate lines")
		assert_eq(TowerLines.of(siege, siege.towers[site]), i % 2)
		assert_true(MarchFortress.pick_tower(siege, foot) == siege.towers[site])
	var lone := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	lone.build_tower(0, &"arrow")
	lone.build_tower(wall.segments.size() - 1, &"arrow")
	for site: int in lone.towers.keys():
		assert_eq(TowerLines.row(lone.towers.keys(), site), 0, "far apart: both in the first")


func test_the_second_line_reaches_ten_percent_further() -> void:
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	siege.build_tower(1, &"arrow")
	siege.build_tower(2, &"arrow")
	var first := siege.tower_on(1)
	var second := siege.tower_on(2)
	var bonus := siege.catalog.number("second_line_reach_percent")
	assert_eq(bonus, 10.0)
	assert_eq(TowerLines.of(siege, second), 1)
	assert_near(TowerLines.reach(siege, first), first.profile.reach, 0.01)
	assert_near(TowerLines.reach(siege, second), second.profile.reach * 1.1, 0.01)
	siege.tower_reach = 20  # the keep's and the doctrines' bonus adds up with it
	assert_near(TowerLines.reach(siege, second), second.profile.reach * 1.3, 0.01)
	var field := siege.works.build_tower(Vector2(400.0, 300.0), &"arrow")
	assert_true(field != null)
	assert_eq(TowerLines.of(siege, field), 0, "a field tower has no second line")


func test_a_tower_shoots_from_where_it_stands() -> void:
	var world := SimWorld.new(db, 6, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var siege := world.siege
	var wall := siege.fortress
	var site := roundi(wall.segments[0].band.x) + 50
	siege.build_tower(0, &"arrow", site)
	var target := world.spawn_squad(&"militia", 1, Vector2(wall.x + 160.0, site), Vector2.LEFT)
	world.spawn_squad(&"militia", 0, Vector2(300.0, 300.0), Vector2.RIGHT)
	for i in SimWorld.TICK_RATE * 2:
		world.step()
		if not siege.shots.is_empty():
			break
	assert_false(siege.shots.is_empty(), "the tower fired")
	assert_eq(siege.shots[0].origin, Vector2(wall.x, site))
	assert_true(target != null)


func test_campaign_towers_go_where_the_player_clicked_and_survive_a_save() -> void:
	var state := CampaignState.start(db, 7, 1, 0)
	CampaignSupplyFixture.stock(db, state)
	var field := CampaignFort.field_for(db, state.fort)
	var wall := SiegeFortress.new(db.siege, field)
	var section := wall.segments[2]
	var site := roundi(section.band.x) + 41
	assert_eq(CampaignFort.change(state, db, ACTION.BUILD_TOWER, section.index, &"arrow", site), "")
	assert_eq(
		CampaignFort.change(state, db, ACTION.BUILD_TOWER, section.index, &"arrow", site - 30),
		"Towers need room: this spot is too close to another tower."
	)
	assert_eq(
		CampaignFort.change(state, db, ACTION.BUILD_TOWER, 3, &"arrow", site),
		"Choose a wall section."
	)
	assert_eq(CampaignFort.change(state, db, ACTION.UPGRADE_RANGE, section.index, &"", site), "")
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null, "the save loads")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(copy, db))
	var tower: SiegeTower = world.siege.towers.get(site)
	assert_true(tower != null, "the tower stands at the clicked spot")
	assert_eq(tower.level, 2)
	assert_eq(tower.section, section.index)
	var replay := CampaignBattle.scenario(copy, db)
	var again := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_eq(again.checksum(), world.checksum(), "towers come back in the same order")


func test_old_saves_put_their_towers_in_the_middle_of_the_section() -> void:
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var fort := CampaignFort.snapshot(siege)
	fort["towers"] = {"1": {"kind": "arrow", "level": 1, "branch": 0, "hp": 100}}
	CampaignFort.restore(siege, fort)
	var tower := siege.tower_on(1)
	assert_true(tower != null)
	assert_eq(tower.site, SiegeBattle.default_site(siege.fortress.segments[1]))
	var bad := {"kind": "arrow", "level": 1, "branch": 0, "hp": 100, "site": 99999}
	assert_eq(CampaignFort.site_of(siege.fortress, "99999", bad), -1)
	assert_eq(CampaignFort.site_of(siege.fortress, "12", {"kind": "arrow"}), -1)


func test_tower_spots_replay_and_are_checked() -> void:
	var world := SimWorld.new(db, 8, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var command := SiegeCommand.create(1, ACTION.BUILD_TOWER, 1, [], &"arrow")
	command.spot = roundi(world.siege.fortress.segments[1].band.x) + 60
	var copy := SiegeCommand.from_dict(command.to_dict())
	assert_eq(copy.spot, command.spot)
	assert_eq(copy.validate(world), "")
	copy.target = 3
	assert_eq(copy.validate(world), "tower site outside the wall section")
	var old := SiegeCommand.create(1, ACTION.BUILD_TOWER, 1, [], &"arrow")
	assert_false(old.to_dict().has("spot"), "replays without a spot stay as they were")
	assert_eq(SiegeCommand.from_dict(old.to_dict()).spot, -1)


func _order(
	world: SimWorld, action: SiegeCommand.Action, section: int, profile: StringName, spot: int
) -> void:
	var command := SiegeCommand.create(world.tick + 1, action, section, [], profile)
	command.spot = spot
	assert_eq(command.validate(world), "")
	command.apply(world)
