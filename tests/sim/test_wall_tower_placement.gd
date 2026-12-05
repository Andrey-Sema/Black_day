extends TestCase
## Checks real construction click routing and paid preparation without advancing a siege.


func _ready_case() -> Array:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 19, AssaultDirector.Difficulty.RECRUIT, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	return [db, state, world]


func test_clicking_the_walk_replaces_only_that_section_and_persists_the_bastion() -> void:
	var fixture := _ready_case()
	var db: GameDB = fixture[0]
	var state: CampaignState = fixture[1]
	var world: SimWorld = fixture[2]
	var siege := world.siege
	var section := siege.fortress.segments[1]
	var pointer := BattleSpace.project(siege.fortress.center(section), siege.fortress.height)
	var requests := SiegeRequests.new()
	requests.placing.arm(SiegeCommand.Action.BUILD_TOWER, &"arrow")
	assert_true(requests.place(world, pointer))
	assert_eq(requests.pending[0].operation, SiegeCommand.Action.BUILD_WALL_TOWER)
	assert_false(requests.pending[0].point.is_finite())
	var other := requests.placing.command(world, BattleSpace.project(Vector2(700, 800)))
	assert_eq(other.operation, SiegeCommand.Action.BUILD_TOWER)
	assert_true(other.point.is_finite())
	var flow := CampaignFlow.new()
	flow.state = state
	flow.db = db
	var before := state.gold
	assert_true(requests.flush(world, flow, true, Callable()))
	assert_eq(flow.notice, "")
	var price := db.siege.towers[&"arrow"].cost + roundi(db.siege.number("wall_tower_extra_cost"))
	assert_eq(before - state.gold, price)
	assert_empty(state.audit())
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	if restored == null:
		fail("paid bastions must survive a signed checkpoint")
		return
	var rebuilt := BattleSetup.from_replay(db, CampaignBattle.scenario(restored, db))
	var changed := rebuilt.siege.fortress.segments[section.index]
	assert_eq(changed.tower_profile, &"arrow")
	assert_eq(changed.hp, section.hp + db.siege.towers[&"arrow"].hp)
	assert_eq(rebuilt.siege.works.rampart_capacity(changed), 0)
	assert_true(rebuilt.siege.tower_on(changed.index) != null)
	assert_eq(
		MarchFortress.tower_foot(rebuilt.siege, SiegeBattle.default_site(changed)),
		BattleSpace.project(rebuilt.siege.fortress.center(changed)),
		"the tower sits in the masonry instead of behind it"
	)
	rebuilt.siege.damage_wall(rebuilt, changed, changed.hp)
	assert_eq(changed.hp, 0)
	assert_eq(changed.tower_profile, &"")
	assert_eq(rebuilt.siege.tower_on(changed.index).hp, 0)


func test_wall_tower_cannot_replace_gate_heavy_tower_or_a_posted_squad() -> void:
	var fixture := _ready_case()
	var db: GameDB = fixture[0]
	var state: CampaignState = fixture[1]
	var world: SimWorld = fixture[2]
	var siege := world.siege
	var gate := siege.fortress.gate_index
	var before := state.gold
	var action := SiegeCommand.Action.BUILD_WALL_TOWER
	assert_false(CampaignFort.change(state, db, action, gate, &"arrow").is_empty())
	assert_false(CampaignFort.change(state, db, action, 1, &"ballista").is_empty())
	for row in state.roster:
		if db.get_unit(StringName(str(row["kind"]))).has_tag(&"infantry"):
			row[CampaignDeployment.WALL] = 1
			break
	assert_false(CampaignFort.change(state, db, action, 1, &"arrow").is_empty())
	assert_eq(state.gold, before)


func test_integrated_tower_fires_from_masonry_and_redirects_a_ladder() -> void:
	var fixture := _ready_case()
	var db: GameDB = fixture[0]
	var state: CampaignState = fixture[1]
	var action := SiegeCommand.Action.BUILD_WALL_TOWER
	assert_eq(CampaignFort.change(state, db, action, 1, &"arrow"), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	var occupied := siege.fortress.segments[1]
	var attacker := siege.fortress.face(occupied, 1, 85.0)
	world.spawn_squad(&"swordsman", 1, attacker, Vector2.LEFT)
	var tower := siege.tower_on(occupied.index)
	SiegeWarfare._tower(world, siege, tower)
	assert_eq(siege.shots.size(), 1)
	if not siege.shots.is_empty():
		assert_eq(siege.shots[0].origin, siege.fortress.center(occupied))
		assert_eq(siege.shots[0].elevation, siege.fortress.height)
	var ladder := siege.add_machine(&"ladder", occupied.index, attacker)
	var target := WallTowerWorks.retarget_access(world, siege, ladder, occupied)
	assert_true(target != null and target.index != occupied.index)
	assert_eq(target.index, ladder.target_section)
	var before := state.gold
	var quote := CampaignDemolition.quote_tower(state, db, occupied.index, tower.site)
	assert_eq(CampaignDemolition.wall_tower(state, db, occupied.index, tower.site), "")
	assert_eq(state.gold - before, quote)
	var after := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(after.siege.fortress.segments[occupied.index].tower_profile, &"")
	assert_empty(state.audit())
