extends TestCase
## The squad kernel (SoldierBatch, NativeTargets.soldiers) against the GDScript reference
## (UnitAI): the same battle, tick for tick, bit for bit (criteria P1 and P3).

const ARMY := {
	&"militia": 2,
	&"swordsman": 1,
	&"pikeman": 2,
	&"halberdier": 1,
	&"archer": 2,
	&"arquebusier": 1,
	&"gendarme": 1,
	&"scout_rider": 1,
}
const TICKS: int = 700


func _native() -> bool:
	return NativeBridge.enabled and ClassDB.class_exists(TargetMirror.CLASS)


## The same world twice: one with the kernel, one with UnitAI for every soldier.
func _pair(build: Callable) -> Array[SimWorld]:
	var old := SoldierBatch.enabled
	SoldierBatch.enabled = true
	var native: SimWorld = build.call()
	SoldierBatch.enabled = false
	var reference: SimWorld = build.call()
	SoldierBatch.enabled = old
	return [native, reference]


func _compare(worlds: Array[SimWorld], ticks: int, orders: Callable = Callable()) -> SoldierBatch:
	var native := worlds[0]
	var reference := worlds[1]
	assert_true(native.soldier_batch != null, "kernel present")
	assert_true(reference.soldier_batch == null, "reference has none")
	var batch := native.soldier_batch
	for i in ticks:
		if orders.is_valid():
			orders.call(native)
			orders.call(reference)
		native.step()
		reference.step()
		if native.checksum() != reference.checksum():
			fail("kernel battle differs at tick %d" % native.tick)
			return batch
		if native.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(native.units.size(), reference.units.size())
	return batch


func test_open_field_matches_reference_every_tick() -> void:
	if not _native():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var worlds := _pair(func() -> SimWorld: return BattleSetup.open_field(db, 211, ARMY, ARMY))
	var batch := _compare(worlds, TICKS)
	assert_true(batch.stepped > 1000, "the kernel stepped soldiers (%d)" % batch.stepped)
	assert_true(batch.handed_back > 0, "blows went back to GDScript (%d)" % batch.handed_back)


## Morale: fugitives and wounded men falling back (handed back), routed squads (not taken),
## the saboteur bonus in the search.
func test_morale_battle_matches_reference_every_tick() -> void:
	if not _native():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var left := {&"militia": 3, &"saboteur": 1, &"archer": 1, &"gendarme": 1}
	var right := {&"militia": 2, &"pikeman": 2, &"crossbowman": 1, &"scout_rider": 1}
	var build := func() -> SimWorld:
		var world := BattleSetup.open_field(db, 47, left, right)
		world.morale = BattleMorale.new()
		return world
	var batch := _compare(_pair(build), TICKS)
	assert_true(batch.stepped > 1000, "the kernel stepped soldiers (%d)" % batch.stepped)


## Orders and stances: holding ground, a retreat (marching, fleeing), volleys, a focused
## attack (not taken), an attack-move.
func test_orders_and_stances_match_reference_every_tick() -> void:
	if not _native():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var build := func() -> SimWorld: return BattleSetup.open_field(db, 5, ARMY, ARMY, 900.0)
	var orders := func(world: SimWorld) -> void:
		var blue := PackedInt32Array()
		var red := PackedInt32Array()
		for squad in world.squads:
			(blue if squad.team == 0 else red).append(squad.id)
		match world.tick:
			10:
				world.queue_command(
					SetStanceCommand.create(
						world.tick + 1, blue.slice(0, 3), SimSquad.Stance.HOLD_GROUND
					)
				)
				world.queue_command(
					SetFireModeCommand.create(world.tick + 1, red, SimSquad.FireMode.VOLLEY)
				)
			200:
				world.queue_command(AttackCommand.create(world.tick + 1, blue.slice(3, 5), red[0]))
			320:
				world.queue_command(
					RetreatCommand.create(world.tick + 1, red.slice(1, 4), Vector2(1500, 500))
				)
			380:
				world.queue_command(
					AttackMoveCommand.create(world.tick + 1, blue.slice(5, 8), Vector2(1400, 520))
				)
	var batch := _compare(_pair(build), 600, orders)
	assert_true(batch.stepped > 1000, "the kernel stepped soldiers (%d)" % batch.stepped)


func test_siege_world_retires_the_kernel() -> void:
	if not _native():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := BattleSetup.commander_replay(23, AssaultDirector.Difficulty.VETERAN, 0)
	var world := BattleSetup.from_replay(db, siege)
	world.step()
	assert_true(world.soldier_batch == null, "no squad kernel in a siege")
	if not TargetMirror.enabled:
		assert_true(world.grid.target_mirror == null, "and no mirror to keep up")
	var old := TargetMirror.enabled
	TargetMirror.enabled = true
	var searching := BattleSetup.from_replay(db, siege)
	TargetMirror.enabled = old
	searching.step()
	assert_true(searching.soldier_batch == null)
	assert_true(searching.grid.target_mirror != null, "per-soldier search keeps its mirror")


## A refused or broken kernel answer leaves the squad to the reference.
func test_kernel_rejects_invalid_input() -> void:
	if not _native():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 3, {&"militia": 1}, {&"militia": 1})
	var mirror := world.grid.target_mirror
	assert_true(mirror != null and mirror.flush())
	var result := mirror.soldiers(PackedFloat64Array([1.0, 2.0]), 0)
	assert_eq(int(result[SoldierBatch.RESULT_STOP]), -1, "short input")
	var squad := world.squads[0]
	var batch := world.soldier_batch
	batch._gather(world, squad, false, false)
	var input := batch._input.duplicate()
	input[SoldierBatch.COUNT] = squad.members.size() + 1
	result = mirror.soldiers(input, 0)
	assert_eq(int(result[SoldierBatch.RESULT_STOP]), -1, "count does not match the size")
	result = mirror.soldiers(batch._input, squad.members.size() + 1)
	assert_eq(int(result[SoldierBatch.RESULT_STOP]), -1, "start past the end")
	input = batch._input.duplicate()
	input[SoldierBatch.FILES] = 0
	result = mirror.soldiers(input, 0)
	assert_eq(int(result[SoldierBatch.RESULT_STOP]), -1, "no files")
	result = mirror.soldiers(batch._input, 0)
	assert_eq(int(result[SoldierBatch.RESULT_STOP]), squad.members.size(), "valid input runs")


func test_kernel_hands_back_soldiers_off_the_mirror() -> void:
	if not _native():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 3, {&"militia": 1}, {&"militia": 1})
	var squad := world.squads[0]
	var batch := world.soldier_batch
	var mirror := world.grid.target_mirror
	world.grid.remove(squad.members[2])
	assert_true(mirror.flush())
	batch._gather(world, squad, false, false)
	var result := mirror.soldiers(batch._input, 0)
	assert_eq(int(result[SoldierBatch.RESULT_STOP]), 2, "stops before the soldier off the grid")
	result = mirror.soldiers(batch._input, 3)
	assert_eq(int(result[SoldierBatch.RESULT_STOP]), squad.members.size(), "and goes on after him")
