extends TestCase
## The siege AI of 0.19.0, second part (docs/AI_AUDIT.md): the foot waits for its engines out
## of the towers' reach and then comes in just ahead of them; sappers come for many traps; the
## next day's waves shun the lane where they died.

const FIELD := BattleSetup.FIELD

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 31, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege


func test_the_foot_waits_out_of_the_towers_reach_then_shields_its_engine() -> void:
	var wall := _siege.fortress
	_siege.towers.clear()
	var lane := wall.gate_index
	var y := wall.segments[lane].center()
	_siege.build_tower(lane, &"mortar")
	var line_x := wall.x + _db.rules.director.wait_distance
	var safe := EngineRoute.out_of_reach(_siege, y, line_x)
	assert_true(safe > line_x + 100.0, "the mortar reaches past the old waiting line: %.0f" % safe)
	_world.spawn_squad(&"swordsman", 0, Vector2(wall.x - 200.0, y), Vector2.RIGHT)
	var ram := _siege.add_machine(&"ram", lane, Vector2(wall.x + 1300.0, y))
	var foot := _world.spawn_squad(&"swordsman", 1, Vector2(wall.x + 1000.0, y), Vector2.LEFT)
	foot.assault_lane = lane
	var waited := false
	var shielded := false
	for second in 80:  # 50 s before the enemy and its engines went 30% slower (0.20.0)
		for tick in SimWorld.TICK_RATE:
			_world.step()
		if ram.state != SiegeMachine.State.APPROACH:
			break
		if ram.pos.x > safe + 120.0 and second >= 4:
			assert_true(foot.anchor.x > safe - 20.0, "out of reach at %d s: %s" % [second, foot])
			waited = waited or absf(foot.anchor.x - safe) < 40.0
		elif ram.pos.x < safe - 60.0:
			shielded = shielded or (foot.anchor.x < ram.pos.x and ram.pos.x - foot.anchor.x < 120.0)
	assert_true(waited, "the foot stood at the edge of the mortar's reach")
	assert_true(shielded, "then came in just ahead of the ram")
	assert_empty(_world.validate())


func test_without_towers_the_foot_keeps_the_old_waiting_line() -> void:
	_siege.towers.clear()
	var wall := _siege.fortress
	var line_x := wall.x + _db.rules.director.wait_distance
	assert_eq(EngineRoute.out_of_reach(_siege, 300.0, line_x), line_x)


func test_many_traps_bring_sappers_on_harder_settings() -> void:
	var wall := _siege.fortress
	var y := wall.segments[1].center()
	for i in 6:
		var trap := _siege.works.build_trap(Vector2(wall.x + 300.0 + 90.0 * i, y), &"stakes")
		assert_true(trap != null, "trap %d" % i)
	var oathbound := AssaultDirector.new(_db.rules.director, 2, 0, false)
	oathbound.budget = 99999
	var came := EnemyAdaptation.sappers(_world, oathbound, 99999)
	assert_eq(
		came, mini(_db.rules.stratagems.sapper_squads[2], 6 / _db.rules.stratagems.sapper_traps)
	)
	var sappers := 0
	for squad in _world.squads:
		if squad.team == 1 and squad.def.has_tag(&"sapper"):
			sappers += 1
			assert_eq(squad.assault_lane, wall.section_at(y).index, "sent where the traps are")
	assert_eq(sappers, came)
	var recruit := AssaultDirector.new(_db.rules.director, 0, 0, false)
	recruit.budget = 99999
	assert_eq(EnemyAdaptation.sappers(_world, recruit, 99999), 0, "recruits bring none")


func test_the_next_day_shuns_yesterdays_graveyard() -> void:
	var wall := _siege.fortress
	var deadly := wall.gate_index
	var calm := (deadly + 2) % wall.segments.size()
	var y := wall.segments[deadly].center()
	for i in 30:
		_world.corpses.append(SimCorpse.new(Vector2(wall.x + 300.0 + i * 4.0, y), null, 1, 0))
	_world.corpses.append(SimCorpse.new(Vector2(wall.x - 80.0, y), null, 1, 0))  # inside
	var intel := AssaultIntel.observe(_world, {})
	assert_true(
		intel.lane_weight(deadly) <= -AssaultIntel.LOSS_WEIGHT + 1,
		"all the dead lay there: %s" % intel.lanes
	)
	assert_true(intel.lane_weight(calm) > intel.lane_weight(deadly))
	var copy := AssaultIntel.read(intel.write(), wall.segments.size())
	assert_eq(copy.lane_weight(deadly), intel.lane_weight(deadly), "remembered overnight")
	var director := AssaultDirector.new(_db.rules.director, 1, 0, false)
	director.intel = AssaultIntel.read({"lanes": []}, 0)
	var plain := director.weakest(_world, -1)
	for corpse in _world.corpses:
		corpse.pos.y = wall.segments[plain].center()
	director.intel = AssaultIntel.observe(_world, {})
	assert_true(director.weakest(_world, -1) != plain, "the next wave goes elsewhere")


func test_a_few_dead_teach_nothing() -> void:
	var wall := _siege.fortress
	for i in AssaultIntel.MIN_DEAD - 1:
		_world.corpses.append(
			SimCorpse.new(Vector2(wall.x + 300.0, wall.segments[0].center()), null, 1, 0)
		)
	var intel := AssaultIntel.observe(_world, {})
	for index in wall.segments.size():
		assert_true(intel.lane_weight(index) >= -AssaultIntel.MAX_STATION_WEIGHT)


func test_unseen_traps_do_not_inform_the_frontage_or_the_sappers() -> void:
	var wall := _siege.fortress
	var gate := wall.segments[wall.gate_index]
	var mine_at := wall.face(gate, 1, 250.0)
	var stakes_at := wall.face(gate, 1, 445.0)
	assert_true(_siege.works.build_trap(mine_at, &"mine") != null)
	var stakes := _siege.works.build_trap(stakes_at, &"stakes")
	assert_true(stakes != null)
	_siege.danger.refresh(_world, _siege)
	assert_eq(_siege.danger.at(mine_at), 0)
	assert_true(_siege.danger.at(stakes_at) > 0)
	assert_eq(EnemyAdaptation.nearby_trap(_siege, mine_at, 75.0), null)
	assert_eq(EnemyAdaptation.nearby_trap(_siege, stakes_at, 75.0), stakes)
	_world.corpses.append(SimCorpse.new(mine_at, null, 1, _world.tick))
	_world.tick += DangerMap.REFRESH
	_siege.danger.refresh(_world, _siege)
	assert_eq(_siege.danger.at(mine_at), DangerMap.DEATH, "remember the observed loss")
	_world.tick += AssaultIntel.LOSS_WINDOW
	_siege.danger.refresh(_world, _siege)
	assert_eq(_siege.danger.at(mine_at), 0, "old losses expire")
