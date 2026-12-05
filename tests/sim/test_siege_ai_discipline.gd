extends TestCase
## The siege AI of 0.19.0 (docs/AI_AUDIT.md): the attackers weigh a way round the player's
## field walls by where they died and where traps wait, and break through instead of filing
## into a killing ground; an engine that makes no headway no longer holds the foot; the waves
## answer the keep (rams for field walls, crossbows and pavises for many shooters); riders
## draw the wall's fire.

const FIELD := BattleSetup.FIELD

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 23, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege


func test_attackers_break_through_rather_than_file_into_a_graveyard() -> void:
	var wall := _siege.fortress
	var middle := wall.segments[wall.gate_index].center()
	var x := wall.x + 420.0
	var top := _siege.fortress.bounds.position.y
	for i in 4:  # a second wall across the approach with a gap at its lower end
		_siege.works.build_wall(Vector2(x, top + 64.0 + i * 128.0), false)
	assert_eq(_siege.works.walls.size(), 4)
	var origin := Vector2(x + 300.0, middle)
	var goal := Vector2(wall.x + 60.0, middle)
	var calm := _siege.works.detour(origin, goal, 12.0, _siege.danger)
	assert_true(calm.y > top + 4.0 * 128.0, "with no dead yet the wave goes round: %s" % calm)
	for i in 40:  # the gap turned into a graveyard
		_world.corpses.append(SimCorpse.new(calm + Vector2(i % 5, i / 5) * 6.0, null, 1, 0))
	_world.tick = DangerMap.REFRESH
	_siege.danger.refresh(_world, _siege)
	var wary := _siege.works.detour(origin, goal, 12.0, _siege.danger)
	assert_true(absf(wary.y - middle) < 1.0, "straight at the wall: %s" % wary)
	assert_true(wary.x > x and wary.x < origin.x, "it stops at the wall's face: %s" % wary)
	assert_eq(_siege.works.detour(origin, goal, 12.0), calm, "the defenders still go round")


func test_an_engine_whose_crew_fled_holds_nobody() -> void:
	var ladder := _siege.add_machine(&"ladder", 1, Vector2(2600, 500))
	var crew := LadderCrew.attach(_world, ladder)
	assert_true(crew != null and ladder.carried())
	assert_false(SiegeOrders._stalled(_world, ladder))
	crew.routed = true
	assert_true(SiegeOrders._stalled(_world, ladder), "the crew fled with it")
	var ram := _siege.add_machine(&"ram", 2, Vector2(2600, 700))
	ram.moved_at = 0
	_world.tick = SiegeOrders.STALL_TICKS + 1
	assert_true(SiegeOrders._stalled(_world, ram), "stuck for longer than the patience")


func test_the_foot_shields_a_ram_breaking_a_wall_and_waits_for_the_breach() -> void:
	var wall := _siege.fortress
	var top := wall.bounds.position.y
	var x := wall.x + 500.0
	for i in 5:  # the player's wall closes the whole field
		_siege.works.build_wall(Vector2(x, top + 64.0 + i * 128.0), false)
	assert_eq(_siege.works.walls.size(), 5)
	var lane := wall.gate_index
	var y := wall.segments[lane].center()
	_world.spawn_squad(&"swordsman", 0, Vector2(wall.x - 200.0, y), Vector2.RIGHT)  # the garrison
	var ram := _siege.add_machine(&"ram", lane, Vector2(x + 260.0, y))
	# The foot sets out behind the ram (60 px: 120 before the enemy marched slower, 0.20.0).
	var foot := _world.spawn_squad(&"swordsman", 1, Vector2(x + 320.0, y), Vector2.LEFT)
	foot.assault_lane = lane
	var face := x + _db.siege.number("field_wall_thickness") * 0.5
	var shielded := false
	var second := 0
	while _siege.works.walls.size() == 5 and second < 40:
		for tick in SimWorld.TICK_RATE:
			_world.step()
		second += 1
		if _siege.works.walls.size() < 5:
			break  # the breach is open
		assert_true(foot.anchor.x > face, "the foot waits outside the works at %d s" % second)
		if ram.pos.x - face < 40.0:  # battering: the foot stands just ahead of it
			shielded = foot.anchor.x < ram.pos.x and foot.anchor.distance_to(ram.pos) < 140.0
	assert_true(shielded, "the foot shielded the ram: %s %s" % [foot.anchor, ram.pos])
	assert_true(_siege.works.walls.size() < 5, "the ram broke a piece of the wall")
	for i in 6 * SimWorld.TICK_RATE:
		_world.step()
	assert_true(foot.anchor.x < face, "through the breach: %s" % foot.anchor)
	assert_empty(_world.validate())


func test_waves_answer_the_keep_harder_on_harder_settings() -> void:
	var threat := Vector2i(40, 0)
	var recruit := AssaultDirector.new(_db.rules.director, 0, 0, false)
	var veteran := AssaultDirector.new(_db.rules.director, 1, 0, false)
	var oathbound := AssaultDirector.new(_db.rules.director, 2, 0, false)
	assert_true(EnemyAdaptation.counters(_world, recruit, threat).is_empty())
	var mild := EnemyAdaptation.counters(_world, veteran, threat)
	var hard := EnemyAdaptation.counters(_world, oathbound, threat)
	assert_true(mild.has(&"crossbowman") and mild.has(&"pavise"))
	assert_true(hard.size() > mild.size())
	var wall := _siege.fortress
	for i in 6:  # two short walls of three pieces before the keep
		_siege.works.build_wall(
			Vector2(
				wall.x + 400.0 + 200.0 * (i / 3), wall.bounds.position.y + 64.0 + 128.0 * (i % 3)
			),
			false
		)
	assert_eq(_siege.works.walls.size(), 6)
	oathbound.budget = 99999
	var rams := EnemyAdaptation.breakers(_world, oathbound, 99999)
	var expected := mini(
		_db.rules.stratagems.breaker_engines[2], 6 / _db.rules.stratagems.breaker_walls
	)
	assert_eq(rams, expected)
	assert_eq(EnemyAdaptation.breakers(_world, recruit, 99999), 0)


func test_riders_with_no_way_in_ride_back_and_forth_in_bow_range() -> void:
	var wall := _siege.fortress
	_world.spawn_squad(&"archer", 0, Vector2(wall.x - 150.0, 600), Vector2.RIGHT)
	var riders := _world.spawn_squad(&"gendarme", 1, Vector2(wall.x + 700.0, 600), Vector2.LEFT)
	riders.assault_lane = wall.gate_index
	var rules := _db.rules.director
	var ys: Array[float] = []
	for second in 16:
		for tick in SimWorld.TICK_RATE:
			_world.step()
		ys.append(riders.anchor.y)
	var low := ys.min() as float
	var high := ys.max() as float
	assert_true(
		high - low > rules.decoy_sweep, "they sweep across the lane: %.0f..%.0f" % [low, high]
	)
	assert_true(absf(riders.anchor.x - (wall.x + rules.decoy_distance)) < 80.0, "in bow range")
	assert_empty(_world.validate())


func test_recent_observed_losses_move_the_next_wave_to_another_lane() -> void:
	var director := AssaultDirector.new(_db.rules.director, 1, 0, false)
	var before := director.weakest(_world, -1)
	var wall := _siege.fortress
	var point := wall.face(wall.segments[before], 1, 160.0)
	for i in 40:
		_world.corpses.append(SimCorpse.new(point, null, 1, _world.tick))
	director.observe_wave_losses(_world)
	assert_true(AssaultIntel.pressure(director.recent_lane_losses, before) > 0)
	assert_true(director.weakest(_world, -1) != before)
	_world.tick += AssaultIntel.LOSS_WINDOW + 1
	director.observe_wave_losses(_world)
	assert_eq(director.weakest(_world, -1), before, "old casualties do not poison a lane forever")


func test_ladder_queue_does_not_reserve_another_climb_and_releases_routed_climber() -> void:
	var wall := _siege.fortress
	var section := wall.segments[0]
	var ladder := _siege.add_machine(&"ladder", section.index, wall.face(section, 1, 4.0))
	ladder.state = SiegeMachine.State.ACCESS
	var first := _world.spawn_squad(&"swordsman", 1, ladder.pos, Vector2.LEFT)
	var second := _world.spawn_squad(&"swordsman", 1, ladder.pos, Vector2.LEFT)
	var entry := wall.face(section, 1, first.def.radius + 4.0)
	first.anchor = entry
	second.anchor = entry
	first.mode = SimSquad.Mode.ADVANCE
	first.climb_machine = ladder.id
	first.climb_at = SimWorld.TICK_RATE
	SiegeOrders.prepare(_world, second)
	assert_eq(second.climb_machine, -1, "arriving in the queue is not climbing")
	assert_eq(second.wall_section, -1)
	first.routed = true
	_world.tick = SimWorld.TICK_RATE
	SiegeOrders.prepare(_world, second)
	assert_eq(second.climb_machine, ladder.id, "a routed squad cannot block the ladder")
	assert_true(second.climb_at > _world.tick, "the new climber needs the full climb time")
	_world.tick = second.climb_at
	SiegeOrders.prepare(_world, second)
	assert_eq(second.wall_section, section.index)


func test_stalled_foot_avoids_recent_losses_without_player_field_works() -> void:
	var wall := _siege.fortress
	var section := wall.segments[wall.gate_index]
	var face := wall.face(section, 1, 25.0)
	var stalled := _world.spawn_squad(&"swordsman", 1, face + Vector2.RIGHT * 50.0, Vector2.LEFT)
	for unit: SimUnit in stalled.members:
		unit.still_ticks = SiegeThreats.FOOT_STALL
	assert_true(_siege.works.is_empty())
	_world.tick = 2 * SimWorld.TICK_RATE - stalled.id % SimWorld.TICK_RATE
	assert_eq(SiegeThreats.recover_foot_lane(_world, stalled), section)
	var position := wall.face(section, 1, stalled.def.radius + 2.0)
	for i in 20:
		_world.corpses.append(SimCorpse.new(position, null, 1, _world.tick))
	_siege.step(_world)
	var response := SiegeThreats.recover_foot_lane(_world, stalled)
	assert_true(response != section, "do not feed the nearby lane that killed the first wave")
	_world.tick += 1
	assert_eq(SiegeThreats.recover_foot_lane(_world, stalled), response, "keep a chosen detour")
	_world.tick += AssaultIntel.LOSS_WINDOW + SimWorld.TICK_RATE - 1
	_siege.step(_world)
	assert_eq(SiegeThreats.recover_foot_lane(_world, stalled), section, "let stale losses expire")


func test_an_unaffordable_second_front_does_not_send_an_unsupported_screen() -> void:
	var director := AssaultDirector.new(_db.rules.director, 1, 0, false)
	var lane := _siege.fortress.gate_index
	var cost: int = director.rules.engine_cost["ram"]
	cost += _db.get_unit(&"rondashier").cost_gold
	cost += _db.get_unit(&"crossbowman").cost_gold
	director._contest_flank(_world, lane, cost - 1, &"rondashier", &"crossbowman")
	assert_eq(director.spent, 0, "hold the gold when a complete front cannot be bought")
	assert_true(_siege.machines.is_empty())
	assert_true(_world.squads.is_empty())
	director._contest_flank(_world, lane, cost, &"rondashier", &"crossbowman")
	assert_eq(director.spent, cost)
	assert_eq(_siege.machines.size(), 1)
	assert_eq(_world.squads.size(), 2)


func test_second_front_avoids_adjacent_castle_modules() -> void:
	var bounds := _db.siege.march_field()
	var world := SimWorld.new(_db, 23, bounds)
	world.siege = SiegeBattle.new(_db.siege, bounds)
	var director := AssaultDirector.new(_db.rules.director, 1, 0, false)
	var wall := world.siege.fortress
	director.main_section = wall.gate_index
	var next := wall.segments[wall.gate_index + 1]
	next.hp = 0
	assert_eq(director.weakest(world, director.main_section), next.index)
	var alternate := director.alternate_front(world)
	assert_true(alternate >= 0)
	assert_true(
		(
			absf(wall.segments[alternate].center() - wall.segments[wall.gate_index].center())
			>= AssaultDirector.MIN_FRONT_SEPARATION
		)
	)


func test_assault_scouts_and_next_day_intel_ignore_hidden_courtyard_troops() -> void:
	var wall := _siege.fortress
	var gate := wall.segments[wall.gate_index]
	var director := AssaultDirector.new(_db.rules.director, 1, 0, false)
	var before := director._observed_threat(_world)
	var memory := AssaultIntel.observe(_world, {})
	_world.spawn_squad(&"crossbowman", 0, wall.face(gate, 0, 145.0), Vector2.RIGHT)
	var hidden := AssaultIntel.observe(_world, {})
	assert_eq(director._observed_threat(_world), before)
	assert_eq(hidden.troops, memory.troops)
	assert_eq(hidden.lanes, memory.lanes)
	_world.spawn_squad(&"crossbowman", 0, wall.face(gate, 1, 145.0), Vector2.RIGHT)
	assert_true(director._observed_threat(_world).x > before.x)
	assert_true(AssaultIntel.observe(_world, {}).troops.x > before.x)


func test_repeated_nonlethal_fire_can_redirect_an_advancing_squad() -> void:
	var wall := _siege.fortress
	var section := wall.segments[wall.gate_index]
	var face := wall.face(section, 1, 20.0)
	var squad := _world.spawn_squad(&"swordsman", 1, face + Vector2.RIGHT * 140.0, Vector2.LEFT)
	_world.tick = 2 * SimWorld.TICK_RATE - squad.id % SimWorld.TICK_RATE
	assert_eq(SiegeThreats.recover_foot_lane(_world, squad), section)
	var source := wall.face(section, 0, 150.0)
	for unit in squad.members:
		unit.pos = face
		Combat.apply_damage(_world, unit, unit.hp / 3, source)
	assert_true(_world.corpses.is_empty(), "no losses to pre-empt the new fire signal")
	_siege.danger.refresh(_world, _siege)
	var safer := SiegeThreats.recover_foot_lane(_world, squad)
	assert_true(safer != section, "answer sustained fire before reaching a full stop")
	_world.tick += 1
	assert_eq(SiegeThreats.recover_foot_lane(_world, squad), safer, "hold a selected detour")
