extends TestCase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_counters_weak_sections_and_bounded_budget() -> void:
	var shot := _setup({"archer": 3})
	var horse := _setup({"gendarme": 3})
	var weak := shot.siege.fortress.segments[0]
	weak.hp = 150
	shot.step()
	horse.step()
	assert_eq(shot.commander.main_section, weak.index)
	assert_true(_has_enemy(shot, &"pavise"))
	assert_true(_has_enemy(horse, &"pikeman"))
	assert_true("pavises" in " ".join(shot.drain_diagnostics()))
	assert_true(shot.commander.spent <= shot.commander.budget)


func test_morale_withdrawal_support_and_fear() -> void:
	var world := _setup({"militia": 1})
	var line := world.squads[0]
	var banner := world.spawn_squad(&"standard", 0, line.anchor + Vector2(0, 80), Vector2.RIGHT)
	var dread := world.spawn_squad(&"wight", 1, line.anchor + Vector2(-90, 0), Vector2.RIGHT)
	var hurt := line.members[0]
	hurt.hp = 12
	world.morale.assess(world, line)
	assert_true(hurt.withdrawing)
	assert_true(not line.routed)
	assert_true(line.resolve > 50)
	banner.anchor += Vector2(-300, 0)
	line.shock = 55
	world.morale.assess(world, line)
	assert_true(line.routed)
	dread.shock = 55
	world.morale.assess(world, dread)
	assert_false(dread.routed)


func test_oath_and_raid_settings_round_trip() -> void:
	var original := BattleSetup.commander_replay(33, 2, 7, true)
	var copied := Replay.from_json(original.to_json())
	var a := BattleSetup.from_replay(db, original)
	var b := BattleSetup.from_replay(db, copied)
	for i in 250:
		a.step()
		b.step()
	assert_eq(a.checksum(), b.checksum())
	assert_true(a.commander.raid)
	assert_eq(a.commander.oaths, 7)
	assert_true(a.commander.waves == 1 and a.commander.smoke_until > 0)


## One hundred seeded AI sieges finish with their invariants, in eight parts so that parallel
## test runs share them out (tools/run_tests.sh --jobs).
func test_ai_sieges_seeds_00_to_11() -> void:
	_sieges(0, 12)


func test_ai_sieges_seeds_12_to_24() -> void:
	_sieges(12, 25)


func test_ai_sieges_seeds_25_to_36() -> void:
	_sieges(25, 37)


func test_ai_sieges_seeds_37_to_49() -> void:
	_sieges(37, 50)


func test_ai_sieges_seeds_50_to_61() -> void:
	_sieges(50, 62)


func test_ai_sieges_seeds_62_to_74() -> void:
	_sieges(62, 75)


func test_ai_sieges_seeds_75_to_86() -> void:
	_sieges(75, 87)


func test_ai_sieges_seeds_87_to_99() -> void:
	_sieges(87, 100)


func _sieges(first: int, end: int) -> void:
	for seed_value in range(first, end):
		var replay := BattleSetup.commander_replay(seed_value, seed_value % 3, seed_value % 8)
		replay.setup["left"] = {"archer": 1, "pikeman": 1, "gendarme": 1}
		var world := BattleSetup.from_replay(db, replay)
		for i in world.siege.assault_end:
			world.step()
			if i % 100 == 0:
				assert_empty(world.validate(), "seed %d tick %d" % [seed_value, i])
			if world.get_winner() != SimWorld.NO_WINNER:
				break
		assert_true(world.get_winner() != SimWorld.NO_WINNER, "seed %d stalled" % seed_value)
		assert_true(world.commander.spent <= world.commander.budget, "seed %d budget" % seed_value)
		assert_true(world.commander.waves >= 2 or world.get_winner() == 1)


func _setup(left: Dictionary) -> SimWorld:
	var replay := BattleSetup.commander_replay(11, 1, 0)
	replay.setup["left"] = left
	return BattleSetup.from_replay(db, replay)


static func _has_enemy(world: SimWorld, kind: StringName) -> bool:
	for squad in world.squads:
		if squad.team == 1 and squad.def.id == kind:
			return true
	return false
