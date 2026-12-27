extends TestCase
## A side wave that attacks the northern and the southern wall at once (rules.json
## director.side_front_pair_*, send_sides in native/src/battle_defense_plan.cpp).
const Fronts = preload("res://tests/sim/test_side_fronts.gd")
const Rules = preload("res://src/sim/siege/siege_session_sides.gd")
const COMES := "The enemy comes from another side"


## The second morning of Cinder Yard; from which day both walls are attacked is the test's.
func _day(pair_day: int, change: Callable = Callable()) -> Fronts.Battle:
	var fronts := Fronts.new()
	return fronts._second_day(
		"cinder_yard",
		func(db: GameDB) -> void:
			db.rules.director.side_front_pair_day = pair_day
			if change.is_valid():
				change.call(db)
	)


## Runs until the second wave is on the field.
func _to_the_side_wave(battle: Fronts.Battle) -> void:
	while battle.world.commander.waves < 2 and battle.world.tick < 2000 and not battle.over():
		battle.run(20)


## The attackers' squads that stand north and south of the castle.
func _columns(world: SimWorld) -> Array[PackedInt32Array]:
	var yard := world.siege.fortress.ring.yard
	var north := PackedInt32Array()
	var south := PackedInt32Array()
	for squad in world.squads:
		if squad.team != 1 or squad.members.is_empty() or squad.anchor.x > yard.end.x:
			continue
		if squad.anchor.y < yard.position.y:
			north.append(squad.id)
		elif squad.anchor.y > yard.end.y:
			south.append(squad.id)
	return [north, south]


func _said(world: SimWorld) -> int:
	var count := 0
	for line in world.siege.warning_log:
		count += int(str(line).begins_with(COMES))
	return count


func test_one_wave_storms_both_walls_and_gets_in_from_each() -> void:
	var battle := _day(2)
	var world := battle.world
	assert_eq(SideForecast.second(world, 1), SideForecast.Second.NORTH_AND_SOUTH)
	assert_true("north and south" in SideText.plan(world))
	assert_true(SideForecast.both_walls(world))
	var before := world.commander.west_spent
	_to_the_side_wave(battle)
	battle.run(40)
	assert_eq(_said(world), 2, "one warning for each column")
	var columns := _columns(world)
	assert_true(columns[0].size() >= 3, "%d squads in the north" % columns[0].size())
	assert_true(columns[1].size() >= 3, "%d squads in the south" % columns[1].size())
	assert_true(world.commander.west_spent > before)
	assert_true(world.commander.west_spent <= world.commander.west_budget)
	var seen := PackedInt32Array()
	for column in SideForecast.columns(world):
		seen.append(column.side)
	assert_true(CastleSides.NORTH in seen and CastleSides.SOUTH in seen)
	var inside: Array[bool] = [false, false]
	var yard := world.siege.fortress.ring.yard
	while world.tick < 5200 and not (inside[0] and inside[1]) and not battle.over():
		battle.run(20)
		for side in 2:
			for id in columns[side]:
				var squad := world.get_squad(id)
				if squad != null and not squad.members.is_empty() and yard.has_point(squad.anchor):
					inside[side] = true
	assert_eq(battle.runner.live.stopped, "")
	assert_true(inside[0], "nobody got in over the northern wall")
	assert_true(inside[1], "nobody got in over the southern wall")
	assert_empty(world.validate())


## The other wall has a column of its own: neither goes round the castle to it.
func test_the_two_columns_keep_to_their_walls() -> void:
	var battle := _day(2, func(db: GameDB) -> void: db.rules.director.side_front_rams = 0)
	_to_the_side_wave(battle)
	battle.run(900)
	assert_eq(_said(battle.world), 2)
	assert_eq(battle.turned, -1)
	assert_eq(battle.runner.live.stopped, "")


func test_a_thin_purse_sends_one_column() -> void:
	var battle := _day(2, func(db: GameDB) -> void: db.rules.director.side_front_pair_squads = 12)
	var world := battle.world
	assert_eq(SideForecast.second(world, 1), SideForecast.Second.NORTH_OR_SOUTH)
	_to_the_side_wave(battle)
	battle.run(40)
	assert_eq(_said(world), 1)
	var columns := _columns(world)
	assert_true(columns[0].is_empty() != columns[1].is_empty(), "one wall only")


## Both columns together cost what one would: no third purse.
func test_two_columns_spend_the_gold_of_one() -> void:
	var one := _day(0)
	var both := _day(2)
	_to_the_side_wave(one)
	_to_the_side_wave(both)
	var single := one.world.commander.west_spent
	assert_true(
		absi(both.world.commander.west_spent - single) <= 250,
		"%d against %d" % [both.world.commander.west_spent, single]
	)


func test_the_shipped_rules_open_both_walls_on_the_third_day() -> void:
	var battle := _day(GameDB.load_default(SimWorld.TICK_RATE).rules.director.side_front_pair_day)
	var world := battle.world
	assert_eq(Rules.pair_squads(world), 0, "one wall on the second day")
	world.commander.camp_day = 3
	assert_true(Rules.pair_squads(world) > 0)
	assert_eq(SideForecast.second(world, 1), SideForecast.Second.NORTH_AND_SOUTH)
