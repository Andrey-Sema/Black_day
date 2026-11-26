extends TestCase
## Soak test: many random battles, invariants checked every tick, battles must end.

const SEEDS: int = 6
const MAX_TICKS: int = SimWorld.TICK_RATE * 240


func test_random_battles_keep_invariants_and_finish() -> void:
	var db := load_db()
	var ids: Array = db.units.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var total_ticks := 0
	var total_usec := 0
	for rng_seed in SEEDS:
		var rng := RandomNumberGenerator.new()
		rng.seed = rng_seed
		var world := BattleSetup.open_field(
			db, rng_seed, _random_army(rng, ids), _random_army(rng, ids)
		)
		var started := Time.get_ticks_usec()
		while world.get_winner() == SimWorld.NO_WINNER and world.tick < MAX_TICKS:
			world.step()
			var problems := world.validate()
			if not problems.is_empty():
				fail("seed %d tick %d: %s" % [rng_seed, world.tick, problems[0]])
				return
		total_usec += Time.get_ticks_usec() - started
		total_ticks += world.tick
		assert_true(world.tick < MAX_TICKS, "seed %d battle did not finish" % rng_seed)
	print("    soak: %d ticks, avg %.3f ms/tick" % [total_ticks, total_usec / 1000.0 / total_ticks])


func _random_army(rng: RandomNumberGenerator, ids: Array) -> Dictionary:
	var army: Dictionary = {}
	for i in 4:
		var id: StringName = ids[rng.randi_range(0, ids.size() - 1)]
		army[id] = DataConvert.to_int(army.get(id, 0)) + rng.randi_range(2, 10)
	return army
