extends TestCase
## Squad and soldier behaviour that keeps the army responsive: no squad stuck at a shut gate,
## no soldier walking on while he is cut down, wall shooters busy against engines.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _siege_world() -> SimWorld:
	var world := SimWorld.new(db, 31, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	return world


func test_a_squad_ordered_through_a_shut_wall_gives_up_and_says_why() -> void:
	var world := _siege_world()
	var wall := world.siege.fortress
	var section := wall.segments[1]
	world.spawn_squad(&"militia", 1, Vector2(2800, 600), Vector2.LEFT)
	var squad := world.spawn_squad(&"swordsman", 0, wall.face(section, 0, 100), Vector2.RIGHT)
	var outside := wall.face(section, 1, 300)
	assert_true(world.queue_command(MoveCommand.create(1, PackedInt32Array([squad.id]), outside)))
	for i in SimWorld.TICK_RATE * 8:
		world.step()
	assert_eq(squad.order, SimSquad.Order.NONE, "the squad no longer marches into the wall")
	assert_eq(squad.mode, SimSquad.Mode.HOLD)
	assert_true("open the gate" in " ".join(world.siege.warning_log), "the player is told why")


func test_soldiers_on_the_march_strike_back_when_attacked() -> void:
	var world := BattleSetup.open_field(db, 5, {}, {})
	var marching := world.spawn_squad(&"swordsman", 0, Vector2(900, 320), Vector2.RIGHT)
	var raiders := world.spawn_squad(&"militia", 1, Vector2(940, 320), Vector2.LEFT)
	raiders.stance = SimSquad.Stance.AGGRESSIVE
	var far := Vector2(200, 320)
	assert_true(world.queue_command(MoveCommand.create(1, PackedInt32Array([marching.id]), far)))
	var blows := 0
	for i in SimWorld.TICK_RATE * 6:
		world.step()
		for event in world.events:
			if event.type == SimEvent.Type.HIT and event.source_team == 0:
				blows += 1
	assert_true(blows > 0, "attacked marchers hit back")


func test_wall_shooters_fire_on_engines_when_no_soldier_is_in_reach() -> void:
	var world := _siege_world()
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	world.spawn_squad(&"militia", 1, Vector2(3000, 40), Vector2.LEFT)
	var archers := world.spawn_squad(&"crossbowman", 0, wall.face(gate, 0, 60), Vector2.RIGHT)
	archers.stance = SimSquad.Stance.HOLD_GROUND
	world.siege.mount(world, archers, gate)
	var ram := world.siege.add_machine(&"ram", gate.index, wall.face(gate, 1, 220))
	for i in SimWorld.TICK_RATE * 8:
		world.step()
	assert_true(ram.hp < ram.profile.hp or not ram.active(), "the idle shooters hit the ram")
	assert_empty(world.validate())


func _route(world: SimWorld, squad: SimSquad, resolve: int) -> void:
	squad.resolve = resolve
	BattleMorale._route(world, squad)


func test_fugitives_turn_their_backs_on_the_enemy() -> void:
	var world := BattleSetup.open_field(db, 6, {}, {})
	world.morale = BattleMorale.new()
	var squad := world.spawn_squad(&"spearman", 1, Vector2(1400, 320), Vector2.LEFT)
	world.spawn_squad(&"swordsman", 0, Vector2(300, 320), Vector2.RIGHT)
	_route(world, squad, 20)
	assert_true(squad.routed)
	assert_eq(squad.facing, Vector2.RIGHT, "an attacker flees facing away from the defenders")
	world.step()
	assert_true(squad.members[0].pos.x > 1400.0 - 1.0, "and runs away")
	assert_empty(world.validate())


func test_a_routed_squad_rallies_unless_it_broke_for_good() -> void:
	var world := BattleSetup.open_field(db, 7, {}, {})
	world.morale = BattleMorale.new()
	var troops := db.rules.troops
	world.spawn_squad(&"swordsman", 0, Vector2(200, 320), Vector2.RIGHT)
	world.spawn_squad(&"spearman", 1, Vector2(2200, 600), Vector2.LEFT)  # its side still fights
	var wavering := world.spawn_squad(&"spearman", 1, Vector2(1200, 200), Vector2.LEFT)
	var broken := world.spawn_squad(&"spearman", 1, Vector2(1200, 450), Vector2.LEFT)
	_route(world, wavering, 20)
	_route(world, broken, troops.broken_resolve)
	assert_false(wavering.broken)
	assert_true(broken.broken, "a squad that broke below the threshold is gone for good")
	for i in troops.rally_ticks + SimWorld.TICK_RATE * 2:
		world.step()
	assert_false(wavering.routed, "the wavering squad rallied")
	assert_eq(wavering.rallies, 1)
	assert_true(broken.routed, "the broken squad keeps running")
	wavering.rallies = troops.rally_limit
	_route(world, wavering, 20)
	assert_false(BattleMorale.may_rally(world, wavering), "rallies are limited")


## A rout that ends the battle must not be undone by rallying just before the five seconds
## run out: rally_seconds (4 s) is shorter, and the fleeing army used to turn round in time.
func test_a_whole_army_in_flight_does_not_rally_before_it_loses() -> void:
	var world := BattleSetup.open_field(db, 8, {}, {})
	world.morale = BattleMorale.new()
	world.spawn_squad(&"swordsman", 0, Vector2(200, 320), Vector2.RIGHT)
	var fleeing: Array[SimSquad] = []
	for y: float in [200.0, 450.0]:
		fleeing.append(world.spawn_squad(&"spearman", 1, Vector2(1200, y), Vector2.LEFT))
	for squad in fleeing:
		_route(world, squad, 20)
	assert_true(db.rules.troops.rally_ticks < SimWorld.ROUT_VICTORY_TICKS, "the race is real")
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < SimWorld.TICK_RATE * 10:
		world.step()
		for squad in fleeing:
			assert_true(squad.routed or not squad.is_alive(), "no rally at %d" % world.tick)
	assert_eq(world.get_winner(), 0, "the army that fled lost")
	assert_true(world.tick <= SimWorld.ROUT_VICTORY_TICKS + SimWorld.TICK_RATE, "in about 5 s")
	assert_empty(world.validate())


func test_the_defenders_win_five_seconds_after_every_attacker_flees() -> void:
	var world := _siege_world()
	world.morale = BattleMorale.new()
	var wall := world.siege.fortress
	world.spawn_squad(&"swordsman", 0, wall.face(wall.segments[1], 0, 100), Vector2.RIGHT)
	var attackers: Array[SimSquad] = []
	for y: float in [200.0, 400.0]:
		attackers.append(world.spawn_squad(&"militia", 1, Vector2(1500, y), Vector2.LEFT))
	for squad in attackers:
		_route(world, squad, db.rules.troops.broken_resolve)
	var ended := -1
	for i in SimWorld.TICK_RATE * 8:
		world.step()
		if world.get_winner() != SimWorld.NO_WINNER:
			ended = world.tick
			break
	assert_eq(world.get_winner(), 0, "the fleeing attackers lost")
	assert_true(ended >= SimWorld.ROUT_VICTORY_TICKS, "after five seconds of flight")
	assert_true(world.alive_count(1) > 0, "not after the last fugitive left the field")


func test_cached_broad_phase_preserves_exact_ties_and_uses_live_enemy_state() -> void:
	var world := SimWorld.new(db, 31, BattleSetup.FIELD)
	var own := world.spawn_squad(&"swordsman", 0, Vector2(500, 320), Vector2.RIGHT, 1).members[0]
	var low := world.spawn_squad(&"swordsman", 1, Vector2(530, 320), Vector2.LEFT, 1).members[0]
	var high := world.spawn_squad(&"swordsman", 1, Vector2(470, 320), Vector2.LEFT, 1).members[0]
	world.grid.opponent_cache_enabled = true
	world.grid.opponent_cache_profile = true
	var scratch: Array[SimUnit] = []
	assert_eq(
		UnitAI._nearest_in_grid_reference(world, own, 42.0, scratch),
		low,
		"lower ID wins even though the other enemy's cell is scanned first"
	)
	var before := low.grid_cell
	low.pos += Vector2(8, 0)
	world.grid.move(low)
	assert_eq(low.grid_cell, before)
	assert_eq(UnitAI._nearest_in_grid_reference(world, own, 42.0, scratch), high)
	high.state = SimUnit.State.DEAD
	assert_eq(UnitAI._nearest_in_grid_reference(world, own, 42.0, scratch), low)
	assert_eq(world.grid.opponent_cache_hits, 2, "movement within a cell and death keep live refs")


func test_cached_broad_phase_matches_every_tick_in_a_live_field_battle() -> void:
	var a := _cache_parity_world()
	var b := _cache_parity_world()
	b.grid.opponent_cache_enabled = true
	b.grid.opponent_cache_profile = true
	for i in 180:
		if i == 80:
			a.spawn_squad(&"gendarme", 0, Vector2(710, 255), Vector2.RIGHT)
			b.spawn_squad(&"gendarme", 0, Vector2(710, 255), Vector2.RIGHT)
		a.step()
		b.step()
		if a.checksum() != b.checksum() or a.events.size() != b.events.size():
			fail("candidate cache diverged at tick %d" % a.tick)
			return
		for j in a.units.size():
			if a.units[j].target_id != b.units[j].target_id:
				fail(
					(
						"candidate cache changed target at tick %d for unit %d"
						% [a.tick, a.units[j].id]
					)
				)
				return
	assert_true(b.grid.opponent_cache_hits > 0 and b.grid.opponent_cache_misses > 0)
	assert_true(b.grid.opponent_cache_resets > 2, "reinforcement and moving combatants")
	assert_empty(b.validate())


func _cache_parity_world() -> SimWorld:
	var world := BattleSetup.open_field(db, 31, {}, {})
	for i in 4:
		var y := 200.0 + 55.0 * i
		world.spawn_squad(&"swordsman", 0, Vector2(950, y), Vector2.RIGHT)
		world.spawn_squad(&"militia", 1, Vector2(1090, y), Vector2.LEFT)
	world.set_team_advance(0, 1)
	world.set_team_advance(1, -1)
	return world


func test_cached_broad_phase_rechecks_wall_height_after_a_cache_hit() -> void:
	var world := _siege_world()
	var own := world.spawn_squad(&"swordsman", 0, Vector2(500, 320), Vector2.RIGHT, 1).members[0]
	var foe := world.spawn_squad(&"swordsman", 1, Vector2(530, 320), Vector2.LEFT, 1).members[0]
	world.grid.opponent_cache_enabled = true
	world.grid.opponent_cache_profile = true
	var scratch: Array[SimUnit] = []
	assert_eq(UnitAI._nearest_in_grid_reference(world, own, 42.0, scratch), foe)
	foe.z = world.siege.fortress.height
	assert_eq(UnitAI._nearest_in_grid_reference(world, own, 42.0, scratch), null)
	foe.z = 0.0
	assert_eq(UnitAI._nearest_in_grid_reference(world, own, 42.0, scratch), foe)
	assert_eq(world.grid.opponent_cache_hits, 2, "line/height validity is never cached")
