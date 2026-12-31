extends TestCase
## A purchased tower is still a real fortification at zero HP.
const A := SiegeCommand.Action
const Proof = preload("res://tools/act1_defense_replay.gd")

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.director.siege_seconds = 0  # timed by the older term (test_siege_clock has the new one)


func _state() -> CampaignState:
	var state := CampaignState.start(db, 19, AssaultDirector.Difficulty.VETERAN, 0)
	CampaignSupplyFixture.stock(db, state)
	return state


func _world(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_wall_ruin_rebuild_surcharge_and_demolition_are_atomic() -> void:
	var state := _state()
	assert_eq(CampaignFort.change(state, db, A.BUILD_TOWER, 1, &"arrow"), "")
	var tower := _world(state).siege.tower_on(1)
	assert_true(tower != null)
	if tower == null:
		return
	var site := tower.site
	assert_eq(CampaignFort.change(state, db, A.UPGRADE_RANGE, 1, &"", site), "")
	var world := _world(state)
	tower = world.siege.towers.get(site)
	var kind := tower.profile.id
	tower.hp = 0
	state.fort = CampaignFort.snapshot(world.siege)
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null:
		fail("signed ruin was rejected")
		return
	world = _world(state)
	tower = world.siege.towers.get(site)
	if tower == null:
		fail("saved tower was discarded")
		return
	assert_eq(tower.hp, 0)
	assert_eq(tower.profile.id, kind)
	assert_eq(tower.level, 2)
	assert_eq(tower.branch, SiegeTower.Branch.RANGE)
	assert_true(not world.siege.tower_blocker(site).is_empty())
	var gold := state.gold
	assert_false(CampaignFort.change(state, db, A.BUILD_TOWER, 1, &"arrow", site).is_empty())
	assert_false(CampaignFort.change(state, db, A.UPGRADE_RANGE, 1, &"", site).is_empty())
	assert_eq(state.gold, gold)
	var repair := CampaignTowerRepair.price(state)
	assert_eq(CampaignTowerRepair.price(state, tower), repair + 40)
	assert_eq(CampaignFort.change(state, db, A.REPAIR_TOWER, 1, &"", site), "")
	assert_eq(state.gold, gold - repair - 40)
	tower = _world(state).siege.towers.get(site)
	assert_true(tower.hp > 0)
	var before := state.gold
	assert_eq(CampaignFort.change(state, db, A.REPAIR_TOWER, 1, &"", site), "")
	assert_eq(state.gold, before - repair)
	world = _world(state)
	tower = world.siege.towers.get(site)
	tower.hp = 0
	state.fort = CampaignFort.snapshot(world.siege)
	before = state.gold
	assert_eq(CampaignFort.change(state, db, A.REPAIR_TOWER, 1, &"", site), "")
	assert_eq(state.gold, before - repair - 40, "a new complete destruction incurs a new surcharge")
	world = _world(state)
	tower = world.siege.towers.get(site)
	tower.hp = 0
	state.fort = CampaignFort.snapshot(world.siege)
	state.pay("fort", state.gold - 1)
	var unchanged := CampaignCodec.encode(state)
	assert_false(CampaignFort.change(state, db, A.REPAIR_TOWER, 1, &"", site).is_empty())
	assert_false(CampaignDemolition.wall_tower(state, db, 1, site).is_empty())
	assert_eq(CampaignCodec.encode(state), unchanged, "no gold or work changes on refused work")
	state.earn("assault", 100)
	assert_eq(CampaignDemolition.quote_tower(state, db, 1, site), -100)
	assert_eq(CampaignDemolition.wall_tower(state, db, 1, site), "")
	assert_eq(state.gold, 1)
	assert_false(_world(state).siege.towers.has(site))
	assert_false(CampaignDemolition.wall_tower(state, db, 1, site).is_empty())
	assert_eq(state.gold, 1)
	assert_empty(state.audit())


func test_field_ruin_is_not_solid_and_has_one_persistent_identity() -> void:
	var state := _state()
	var world := _world(state)
	var works := world.siege.works
	var spot := Vector2(600, 450)
	var tower := works.build_tower(spot, &"arrow")
	if tower == null:
		fail("fixture must have an available field footprint")
		return
	var site := tower.site
	assert_true(works.damage_tower(tower, tower.hp))
	assert_eq(works.towers.size(), 1)
	assert_eq(works.tower_at(spot, 0.0, true), tower)
	assert_eq(works.tower_at(spot, 0.0), null)
	assert_false(works.solids().has(works.tower_rect(tower)))
	assert_false(works.blocker(FieldWorks.TOWER, spot).is_empty())
	assert_empty(world.validate())
	state.fort = CampaignFort.snapshot(world.siege)
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null:
		fail("field ruin must survive the signed campaign")
		return
	world = _world(state)
	tower = world.siege.works.tower_at(spot, 0.0, true)
	if tower == null:
		fail("field ruin must survive load")
		return
	assert_eq(tower.site, site)
	assert_eq(tower.hp, 0)
	var before := state.gold
	var cost := CampaignTowerRepair.price(state) + 40
	assert_eq(CampaignFort.change(state, db, A.REPAIR_TOWER, -1, &"", -1, spot), "")
	assert_eq(state.gold, before - cost)
	world = _world(state)
	tower = world.siege.works.tower_at(spot)
	assert_eq(tower.site, site)
	assert_true(tower.hp > 0)
	assert_eq(world.siege.works.towers.size(), 1)
	assert_true(world.siege.works.damage_tower(tower, tower.hp))
	state.fort = CampaignFort.snapshot(world.siege)
	before = state.gold
	assert_eq(CampaignDemolition.work(state, db, spot), "")
	assert_eq(state.gold, before - 100)
	assert_eq(_world(state).siege.works.tower_at(spot, 0.0, true), null)
	assert_empty(state.audit())


## The route fast path must not wake up just because a paid wreck still occupies a plot.
func test_retained_ruin_does_not_count_as_a_combat_obstruction() -> void:
	var fort := _world(_state()).siege.fortress
	var works := FieldWorks.new(db.siege, fort)
	var spot := Vector2(600, 450)
	assert_true(works.is_empty())
	var tower := works.build_tower(spot, &"arrow")
	if tower == null:
		fail("test requires a valid detached position")
		return
	assert_false(works.is_empty())
	assert_true(works.solids().has(works.tower_rect(tower)))
	assert_true(works.damage_tower(tower, tower.hp))
	assert_true(works.is_empty(), "ruin is not a route obstruction")
	assert_true(works.solids().is_empty())
	assert_eq(works.tower_at(spot, 0.0, true), tower)
	assert_false(works.blocker(FieldWorks.TOWER, spot).is_empty())


func test_native_owner_admits_an_inert_purchased_tower_after_signed_reload() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := StoryProfile.new().prepare(db, "raven_keep")
	StoryBot.prepare(db, state, true)
	var ready := CampaignFort.saved_battle(db, state.fort)
	var section := ready.fortress.gate_index - 3
	assert_eq(StoryBot.buy_tower(db, state, section, &"ballista", 0), "")
	ready = CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(ready, state.fort)
	var site := WallTowerWorks.platform_site(ready.fortress, section)
	var tower: SiegeTower = ready.towers.get(site)
	if tower == null:
		fail("paid test tower is absent")
		return
	tower.hp = 0
	state.fort = CampaignFort.snapshot(ready)
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null or not CampaignBattle.begin(state, false):
		fail("the signed morning did not open")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 75501):
		fail("owner refused a legitimately purchased inert tower")
		return
	var start: SiegeTower = world.siege.towers.get(site)
	assert_eq(start.hp, 0)
	for _batch in 20:
		runner.start(40)
		runner.collect()
		assert_eq(world.cpp_ticks, world.tick)
		assert_eq(start.hp, 0)
		assert_eq(start.ready_at, 0, "zero HP never fires")
	assert_empty(world.validate())
	assert_eq(Proof.verify(state, replay, world, 75502), "")


## The scripted player raises yesterday's ruin instead of asking for a new tower beside it.
func test_the_bot_rebuilds_a_ruined_tower() -> void:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	StoryBot.prepare(db, state, true)
	var siege := CampaignFort.saved_battle(db, state.fort)
	var section := siege.fortress.gate_index - 3
	assert_eq(StoryBot.buy_tower(db, state, section, &"ballista", 0), "")
	siege = CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	var site := WallTowerWorks.platform_site(siege.fortress, section)
	var tower: SiegeTower = siege.towers.get(site)
	tower.hp = 0
	state.fort = CampaignFort.snapshot(siege)
	state.earn("assault", 1000)
	var before := state.gold
	assert_eq(StoryBot.buy_tower(db, state, section, &"cannon", 0), "")
	assert_true(state.gold < before, "the masons are paid")
	siege = CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	tower = siege.towers.get(site)
	assert_eq(tower.profile.id, &"ballista", "the same tower stands again")
	assert_eq(tower.hp, tower.max_hp(siege.catalog))
	assert_empty(state.audit())


func test_native_raven_battle_destroyed_towers_survive_settlement() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := StoryProfile.new().prepare(db, "raven_keep")
	StoryBot.prepare(db, state, true)
	var siege := CampaignFort.saved_battle(db, state.fort)
	var section := siege.fortress.gate_index - 3
	assert_eq(StoryBot.buy_tower(db, state, section, &"ballista", 0), "")
	var site := WallTowerWorks.platform_site(siege.fortress, section)
	var rows: Dictionary = state.fort["towers"]
	var row: Dictionary = rows[str(site)]
	row["hp"] = 1  # legitimate damaged paid tower, not a zero-HP admission test
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null or not CampaignBattle.begin(state, false):
		fail("signed damaged morning must open")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 75503):
		fail("C++ must own this genuine battle")
		return
	var fell := false
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < world.siege.assault_end + 300:
		runner.start(50)
		runner.collect()
		if world.cpp_failed or not runner.live.stopped.is_empty() or world.cpp_ticks != world.tick:
			fail("owner stopped while attacking the paid tower")
			return
		var tower: SiegeTower = world.siege.towers.get(site)
		if tower == null:
			fail("owner dropped the tower identity")
			return
		if tower.hp == 0 and not fell:
			fell = true
			assert_eq(tower.profile.id, &"ballista")
			assert_empty(world.validate())
			assert_eq(Proof.verify(state, replay, world, 75504), "", "signed Continue at zero HP")
	assert_true(fell, "actual native artillery destroys the purchased tower")
	_assert_settled_native_ruin(state, world, runner, site)


func _assert_settled_native_ruin(
	state: CampaignState, world: SimWorld, runner: SimRunner, site: int
) -> void:
	assert_eq(runner.live.winner, 0, "genuine victory carries the ruin into the night")
	assert_true(runner.live.settle(state, world))
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null:
		fail("settled, signed ruin must reload")
		return
	var saved := _world(state).siege
	var wreck: SiegeTower = saved.towers.get(site)
	if wreck == null:
		fail("native settlement discarded the purchased tower")
		return
	assert_eq(wreck.hp, 0)
	assert_eq(wreck.profile.id, &"ballista")
	assert_eq(wreck.site, site)
	assert_empty(state.audit())
