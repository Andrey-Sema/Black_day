extends TestCase
## Sector towers (0.21.0, a playtest: a second wall lined with catapults and ballistas held
## every assault): ballista, catapult, cannon and bombard towers fire only into a sector the
## player turns; bow, crossbow, arcane and mortar towers still shoot all round. The attackers
## read the sectors: a tower facing away does not guard an approach, a field tower hidden in the
## courtyard is not counted before it shows itself, and two ways through one gap are one front.

const ACTION := SiegeCommand.Action
const FIELD := BattleSetup.FIELD

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress
var _query: Array[SimUnit] = []


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 41, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege
	_wall = _siege.fortress


func test_only_engine_towers_have_a_sector_and_artillery_hits_softer_and_slower() -> void:
	for kind: StringName in [&"ballista", &"catapult", &"cannon", &"bombard"]:
		var profile: SiegeProfile = _db.siege.towers[kind]
		assert_true(profile.arc > 0.0 and profile.arc < 180.0, "%s fires into a sector" % kind)
	# 0.21.0 playtest follow-up: every artillery sector 15% narrower than first drafted.
	var arcs := {&"ballista": 51.0, &"catapult": 85.0, &"cannon": 68.0, &"bombard": 59.5}
	for kind: StringName in arcs:
		assert_eq(_db.siege.towers[kind].arc, DataConvert.to_float(arcs[kind]), "%s arc" % kind)
	for kind: StringName in [&"arrow", &"crossbow", &"arquebus", &"arcane", &"mortar", &"tar"]:
		assert_eq(_db.siege.towers[kind].arc, 0.0, "%s shoots all round" % kind)
	# 0.21.0: artillery towers lost a tenth of their damage and reload 1.2 s slower.
	var expected := {
		&"ballista": [57, 4.45],
		&"catapult": [76, 6.92],
		&"cannon": [42, 4.94],
		&"mortar": [27, 4.94]
	}
	for kind: StringName in expected:
		var profile: SiegeProfile = _db.siege.towers[kind]
		assert_eq(profile.damage, expected[kind][0])
		var seconds := DataConvert.to_float(expected[kind][1])
		assert_eq(profile.period, roundi(seconds * SimWorld.TICK_RATE))


func test_a_ballista_is_blind_beside_it_while_a_bow_tower_is_not() -> void:
	var section := _wall.segments[3]
	var point := _wall.center(section)
	var ballista := SiegeTower.new(section.index, _db.siege.towers[&"ballista"], roundi(point.y))
	var flank := _squad(&"militia", point + Vector2(70, 160))
	var none := _pick(point, ballista, &"skewer")
	assert_true(
		none.unit == null and none.machine == null, "the foot beside it is in its blind zone"
	)
	var bow := TowerTargeting.pick(_world, _siege, point, 365.0, &"rapid", 0.0, _query, &"arrow")
	assert_eq(bow.unit.squad_id, flank.id, "a bow tower shoots all round")
	var ahead := _squad(&"militia", point + Vector2(320, 30))
	assert_eq(_pick(point, ballista, &"skewer").unit.squad_id, ahead.id, "straight ahead it hits")
	ballista.aim = 60
	assert_eq(
		_pick(point, ballista, &"skewer").unit.squad_id, flank.id, "turned, it sees the flank"
	)
	var ram := _siege.add_machine(&"ram", 2, point + Vector2(150, -170))
	ram.state = SiegeMachine.State.WORK
	assert_true(_pick(point, ballista, &"skewer").machine == null, "the ram is behind its sector")
	ballista.aim = -60
	assert_eq(_pick(point, ballista, &"skewer").machine, ram)


func test_the_player_turns_a_sector_within_its_limits_and_the_shot_waits() -> void:
	var section := _wall.segments[2]
	var site := roundi(section.center())
	_siege.build_tower(section.index, &"catapult", site)
	_siege.build_tower(4, &"arrow")
	var catapult: SiegeTower = _siege.towers[site]
	var turn := SiegeCommand.create(1, ACTION.AIM_TOWER, section.index, [], SiegeCommand.AIM_RIGHT)
	turn.spot = site
	assert_eq(turn.validate(_world), "")
	turn.apply(_world)
	assert_eq(catapult.aim, 15)
	assert_true(catapult.ready_at >= _world.tick + SimWorld.TICK_RATE, "turning holds the shot")
	for i in 10:
		turn.apply(_world)
	assert_eq(catapult.aim, 60, "a wall tower cannot turn into its own courtyard")
	var bow := SiegeCommand.create(1, ACTION.AIM_TOWER, 4, [], SiegeCommand.AIM_LEFT)
	bow.spot = _siege.tower_on(4).site
	assert_eq(bow.validate(_world), "this tower shoots all round")
	var field := _siege.works.build_tower(Vector2(_wall.x + 260.0, 600.0), &"cannon")
	var spin := SiegeCommand.create(1, ACTION.AIM_TOWER, -1, [], SiegeCommand.AIM_LEFT)
	spin.point = field.ground
	assert_eq(spin.validate(_world), "")
	for i in 13:
		spin.apply(_world)
	assert_eq(field.aim, 165, "a field tower turns all round: %d" % field.aim)
	var copy := SiegeCommand.from_dict(spin.to_dict())
	assert_eq(copy.profile, SiegeCommand.AIM_LEFT)
	assert_eq(copy.operation, ACTION.AIM_TOWER)


func test_the_campaign_keeps_a_turned_tower_turned() -> void:
	var state := CampaignState.start(_db, 75, 0, 0)
	CampaignSupplyFixture.stock(_db, state)
	var at := Vector2(610, 325)
	assert_eq(CampaignFort.change(state, _db, ACTION.BUILD_TOWER, -1, &"ballista", -1, at), "")
	assert_eq(CampaignTowerAim.turn(state, _db, &"right", -1, at), "")
	assert_eq(CampaignTowerAim.turn(state, _db, &"right", -1, at), "")
	var gold := state.gold
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var tower := world.siege.works.tower_at(at, 0.0)
	assert_eq(tower.aim, 30, "the battle sees the turn made in the morning")
	assert_eq(state.gold, gold, "turning is free")
	assert_true(state.audit().is_empty())
	var bow_at := Vector2(610, 455)
	assert_eq(CampaignFort.change(state, _db, ACTION.BUILD_TOWER, -1, &"arrow", -1, bow_at), "")
	var refused := CampaignTowerAim.turn(state, _db, &"left", -1, bow_at)
	assert_eq(refused, "This tower shoots all round.")


func test_attackers_count_only_seen_towers_that_can_fire_on_the_approach() -> void:
	var section := _wall.segments[1]
	var hidden := _siege.works.build_tower(Vector2(_wall.x - 230.0, 230.0), &"arrow")
	assert_true(hidden != null, "a tower in the courtyard")
	assert_eq(AttackPlan.crossfire(_siege, section), 0.0, "a courtyard tower is not seen")
	var ballista := _siege.works.build_tower(Vector2(_wall.x + 200.0, 450.0), &"ballista")
	assert_true(ballista != null, "a ballista out on the field")
	if ballista == null:
		return
	ballista.aim = 75
	assert_eq(AttackPlan.crossfire(_siege, section), 0.0, "it faces away from this approach")
	ballista.aim = -75
	assert_true(AttackPlan.crossfire(_siege, section) > 0.0, "turned on it, it guards it")


func test_a_ram_escort_waits_in_a_sector_towers_blind_zone() -> void:
	var y := _wall.segments[1].center()
	var line_x := _wall.x + 100.0
	var cannon := _siege.works.build_tower(Vector2(_wall.x + 150.0, y + 260.0), &"cannon")
	assert_true(cannon != null, "a cannon out on the field")
	if cannon == null:
		return
	var facing := EngineRoute.out_of_reach(_siege, y, line_x)
	assert_true(facing > line_x + 200.0, "facing the field it covers the lane: %s" % facing)
	cannon.aim = 90
	var aside := EngineRoute.out_of_reach(_siege, y, line_x)
	assert_eq(aside, line_x, "facing down the field it leaves the lane")


func test_two_lanes_through_one_gap_are_one_front_until_they_cut_their_own_way() -> void:
	var march := BattleSetup.endless_replay(47, 1, 0)
	var world := BattleSetup.from_replay(_db, march)
	var siege := world.siege
	var director := world.commander
	assert_true(director != null)
	if director == null:
		return
	assert_false(AssaultGaps.shared(world, 1, 3), "no works: every lane has its own way")
	assert_eq(PlaytestDoubleWall.stage(siege), "")
	var wall := siege.fortress
	director.main_section = 1
	var checked := 0
	for lane in range(2, wall.segments.size()):
		if not AssaultGaps.shared(world, director.main_section, lane):
			continue
		var point := world.clamp_to_field(wall.face(wall.segments[lane], 1, 600.0))
		var squad := director.free_squad(world, &"militia", lane, point)
		assert_true(squad.cut_through, "a second front behind the same gap cuts its own way")
		squad.anchor = point
		var target := wall.face(wall.segments[lane], 1, 10.0)
		squad.cut_through = false
		var round_way := siege.anchor_goal(squad, target)
		if absf(round_way.y - point.y) < 1.0:
			continue  # far from the gap the attackers break through anyway (DangerMap)
		squad.cut_through = true
		var goal := siege.anchor_goal(squad, target)
		assert_true(absf(goal.y - point.y) < 1.0, "straight at the outer wall: %s" % goal)
		assert_true(goal.x > wall.x + PlaytestDoubleWall.OUTER_OFFSET, "it stops at its face")
		checked += 1
	assert_true(checked > 0, "some lane near the gap would have filed through it")


func test_an_enemy_catapult_does_not_fear_a_tower_facing_away() -> void:
	var section := _wall.segments[3]
	var site := roundi(section.center())
	_siege.build_tower(section.index, &"ballista", site)
	var ballista: SiegeTower = _siege.towers[site]
	var catapult := _siege.add_machine(&"catapult", 4, _wall.face(_wall.segments[4], 1, 380.0))
	var from := catapult.pos
	var near_ballista := from.distance_to(ballista.point(_wall))
	ballista.aim = 0
	var facing := EngineAim._score(_siege, ballista, near_ballista, from)
	ballista.aim = -60
	var away := EngineAim._score(_siege, ballista, near_ballista, from)
	assert_true(away > facing, "a ballista facing away is no threat to it")


func _pick(point: Vector2, tower: SiegeTower, mode: StringName) -> TowerTargeting.Choice:
	return TowerTargeting.pick(
		_world,
		_siege,
		point,
		tower.reach(_siege.catalog),
		mode,
		tower.profile.splash,
		_query,
		tower.profile.id,
		tower
	)


func _squad(kind: StringName, point: Vector2) -> SimSquad:
	var squad := _world.spawn_squad(kind, 1, point, Vector2.LEFT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	return squad
