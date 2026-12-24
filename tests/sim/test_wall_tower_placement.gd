extends TestCase
## Checks real construction click routing and paid preparation without advancing a siege.


func _ready_case() -> Array:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 19, AssaultDirector.Difficulty.RECRUIT, 0)
	CampaignSupplyFixture.stock(db, state)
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
	assert_false(CampaignFort.change(state, db, action, 1, &"catapult").is_empty())
	for row in state.roster:
		if db.get_unit(StringName(str(row["kind"]))).has_tag(&"infantry"):
			row[CampaignDeployment.WALL] = 1
			break
	assert_false(CampaignFort.change(state, db, action, 1, &"arrow").is_empty())
	assert_eq(state.gold, before)


## The user's rule (24.12.2026): bows, crossbows, the cannon and the ballista go into a wall,
## every other tower stands on the ground.
func test_only_four_kinds_of_tower_go_into_a_wall() -> void:
	var fixture := _ready_case()
	var db: GameDB = fixture[0]
	var siege := (fixture[2] as SimWorld).siege
	var allowed: Array[StringName] = []
	for kind: StringName in db.siege.towers:
		if WallTowerWorks.blocker(siege, 1, kind).is_empty():
			allowed.append(kind)
		elif kind != SiegeCatalog.RETIRED_FROST_TOWER:
			assert_eq(
				WallTowerWorks.blocker(siege, 1, kind), "This tower stands only on the ground."
			)
	allowed.sort_custom(func(a: StringName, b: StringName) -> bool: return str(a) < str(b))
	assert_eq(allowed, [&"arrow", &"ballista", &"cannon", &"crossbow"] as Array[StringName])
	var state: CampaignState = fixture[1]
	state.earn("assault", 2000)
	var action := SiegeCommand.Action.BUILD_WALL_TOWER
	assert_eq(CampaignFort.change(state, db, action, 1, &"ballista"), "")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	if loaded == null:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	assert_eq(world.siege.fortress.segments[1].tower_profile, &"ballista")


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


func test_west_bastion_round_trips_with_health_aim_and_upgrade() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 23, AssaultDirector.Difficulty.RECRUIT, 0)
	CampaignSupplyFixture.commission(db, state)
	CampaignSupplyFixture.stock(db, state)
	state.fort["west_field"] = true
	state.earn("assault", 1300)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(siege, state.fort)
	var west: SiegeSegment
	for piece in siege.fortress.ring.pieces:
		if siege.fortress.west_section(piece.index) and not piece.gate:
			west = piece
			if piece.band.x > siege.fortress.bounds.position.y + SiegeBattle.TOWER_MARGIN:
				break
	assert_true(west != null)
	if west == null:
		return
	var site := CampaignWallTower.saved_center(siege, west)
	assert_true(site != SiegeBattle.wall_site_along(site), "west and east sites cannot collide")
	var ordinary_wall_hp := west.max_hp
	var placed := CampaignFort.change(
		state, db, SiegeCommand.Action.BUILD_WALL_TOWER, west.index, &"cannon"
	)
	assert_eq(placed, "")
	if not placed.is_empty():
		return
	assert_eq(CampaignTowerAim.turn(state, db, SiegeCommand.AIM_RIGHT, site, Vector2.INF), "")
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_RANGE, west.index, &"", site), ""
	)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null, "signed checkpoint keeps the western bastion")
	if loaded == null:
		return
	var restored := SiegeBattle.new(db.siege, CampaignFort.field_for(db, loaded.fort))
	CampaignFort.restore(restored, loaded.fort)
	var rebuilt := restored.fortress.segment(west.index)
	var tower := restored.tower_on(west.index, site)
	assert_true(tower != null)
	if tower == null:
		return
	assert_eq(tower.site, site)
	assert_eq(tower.level, 2)
	assert_true(tower.aim != 0)
	assert_eq(rebuilt.tower_profile, &"cannon")
	assert_eq(rebuilt.hp, ordinary_wall_hp + db.siege.towers[&"cannon"].hp)
	assert_eq(
		CampaignDemolition.wall_tower(loaded, db, west.index, site),
		"",
		"demolition recognizes the encoded western slot"
	)
	assert_empty(loaded.audit())


func test_rebuild_uses_the_east_bastion_flag_and_its_discounted_price() -> void:
	var fixture := _ready_case()
	var db: GameDB = fixture[0]
	var state: CampaignState = fixture[1]
	var world: SimWorld = fixture[2]
	var action := SiegeCommand.Action.BUILD_WALL_TOWER
	var section := world.siege.fortress.segments[1]
	var site := CampaignWallTower.saved_center(world.siege, section)
	var before := state.fort.duplicate(true)
	assert_eq(CampaignFort.change(state, db, action, section.index, &"arrow"), "")
	var snapshot := CampaignFort.plan_of(state.fort)
	var plans: Dictionary = snapshot["towers"]
	var row: Dictionary = plans[str(site)]
	assert_true(DataConvert.to_bool(row.get("in_wall")))
	state.fort_plan = {"towers": {str(site): row}}
	state.fort = before
	state.doctrine["castle"] = 4
	var quote := WorkPermit.fortification_cost(state, db.siege, action, &"arrow")
	state.pay("fort", state.gold - quote)
	var stock := state.metal
	assert_eq(CampaignFort.rebuild(state, db), "Fortified as before for %d gold." % quote)
	assert_eq(state.gold, 0)
	assert_eq(state.metal, stock - 1)
	var result := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var rebuilt := result.siege.fortress.segment(section.index)
	assert_eq(rebuilt.tower_profile, &"arrow")
	assert_eq(rebuilt.hp, section.hp + db.siege.towers[&"arrow"].hp)
	assert_eq(result.siege.works.rampart_capacity(rebuilt), 0)
	assert_empty(state.audit())
