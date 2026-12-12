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
		var stale := _stale_rows(native)
		if stale != "":
			fail("mirror out of date at tick %d: %s" % [native.tick, stale])
			return batch
		if native.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(native.units.size(), reference.units.size())
	return batch


## What the mirror holds against the units, as the next query would see it: every position,
## and the soldier fields of every soldier GDScript has not marked since (those are sent
## again at the next gather).
static func _stale_rows(world: SimWorld) -> String:
	var mirror := world.grid.target_mirror
	if mirror == null:
		return ""
	if not mirror.flush():  # moves wait in the queue until the next query
		return "the mirror refused the queued moves"
	for unit in world.units:
		if not unit.in_grid:
			continue
		var row := mirror.body(unit.id)
		if row.size() != 15:
			return "unit %d not mirrored" % unit.id
		if Vector2(row[0], row[1]) != unit.pos:
			return "unit %d position" % unit.id
		if row[2] == 0.0 or unit.soldier_dirty:
			continue
		var fields: Array[float] = [
			unit.cooldown_ticks,
			unit.engaged_ticks,
			unit.target_id,
			unit.slot_index,
			unit.retarget_phase,
			1 if unit.withdrawing else 0,
			unit.slow_factor,
			unit.slow_until,
			unit.blocked_ticks,
			unit.blocked_gap,
			unit.flank_until,
			unit.flank_side,
		]
		for k in fields.size():
			if fields[k] != row[3 + k]:
				return (
					"unit %d field %d: %s in the mirror, %s in GDScript"
					% [unit.id, k, row[3 + k], fields[k]]
				)
	return ""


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


## Random and hostile input never crashes the kernel (the CI job runs this under ASan and
## UBSan): it refuses the call or answers in the documented shape.
func test_kernel_survives_random_input() -> void:
	if not _native():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 9, {&"militia": 1, &"archer": 1}, {&"militia": 1})
	for i in 30:
		world.step()
	var mirror := world.grid.target_mirror
	var batch := world.soldier_batch
	assert_true(mirror != null and batch != null and mirror.flush())
	var squad := world.squads[0]
	batch._gather(world, squad, false, true)
	var good := batch._input.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var nasty := [NAN, INF, -INF, 1e300, -1e300, 9.3e18, -9.3e18, 2.5, -1.0, 0.0, 65537.0]
	var answered := 0
	for round in 400:
		var input := good.duplicate()
		for k in rng.randi_range(1, 6):
			var at := rng.randi_range(0, input.size() - 1)
			input[at] = nasty[rng.randi_range(0, nasty.size() - 1)]
		var start := rng.randi_range(-1, squad.members.size() + 1)
		var result := mirror.soldiers(input, start)
		if result.size() < SoldierBatch.RESULT_HEADER:
			continue
		var stop := int(result[SoldierBatch.RESULT_STOP])
		var rows := int(result[SoldierBatch.RESULT_ROWS])
		if stop == -1:
			continue
		answered += 1
		assert_true(stop >= start and stop <= squad.members.size(), "stop in range")
		assert_eq(result.size(), SoldierBatch.RESULT_HEADER + rows * SoldierBatch.OUT_STRIDE)
	assert_true(answered > 0, "some inputs still run")
	# Garbage lengths and an empty array.
	assert_eq(int(mirror.soldiers(PackedFloat64Array(), 0)[SoldierBatch.RESULT_STOP]), -1)
	var cut := good.slice(0, good.size() - 1)
	assert_eq(int(mirror.soldiers(cut, 0)[SoldierBatch.RESULT_STOP]), -1)
