extends TestCase
## Scripted siege presentation is measured on genuine positions mirrored by the C++ owner.
## The fixture's counts, formation bodies and arrival ticks are independent of game balance.

const SIEGE := "union_siege"
const SIDE_NAMES: Array[String] = ["east", "north", "south"]
const SIDE_FACING: Array[Vector2] = [Vector2.LEFT, Vector2.DOWN, Vector2.UP]
const TROOP: StringName = &"crossbowman"
const FILES := 6
const COUNT := 14
const BODY_RADIUS := 11.0
const SECOND_TROOP: StringName = &"rondashier"
const TIER_PRICE := 210
const SECOND_PRICE := 220
const CATAPULT_PRICE := 320
const BALLISTA_PRICE := 180

var db: GameDB
var _generation := 600


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	# Fresh per-test catalogue; do not change the shipping balance to test the geometry.
	var unit := db.get_unit(TROOP)
	unit.squad_size = FILES
	unit.ranks = 1
	unit.radius = BODY_RADIUS
	unit.cost_gold = TIER_PRICE
	var next := db.get_unit(SECOND_TROOP)
	next.squad_size = 8
	next.ranks = 2
	next.radius = 12.0
	next.cost_gold = SECOND_PRICE
	db.siege.machines[&"catapult"].cost = CATAPULT_PRICE
	db.siege.machines[&"ballista"].cost = BALLISTA_PRICE
	db.rules.director.engine_cost["catapult"] = CATAPULT_PRICE
	db.rules.director.engine_cost["ballista"] = BALLISTA_PRICE


static func _row_count(row: Dictionary) -> int:
	var men := DataConvert.to_int(row["men"])
	match str(row["kind"]):
		"crossbowman":
			return men / FILES
		"rondashier":
			return men / 8
		_:
			return men


static func _row_price(row: Dictionary) -> int:
	match str(row["kind"]):
		"crossbowman":
			return TIER_PRICE
		"rondashier":
			return SECOND_PRICE
		"catapult":
			return CATAPULT_PRICE
		"ballista":
			return BALLISTA_PRICE
	return 0


func _open(rows: Array[Dictionary], crowd: int = 700) -> SimRunner:
	if not NativeBridge.available():
		return null
	var calendar: Array = (db.story.nodes[SIEGE]["calendar"] as Array).duplicate()
	var budget := 0
	for row: Dictionary in rows:
		budget += _row_price(row) * _row_count(row)
	var day := {
		"day": 8,
		"clock": 120,
		"vanguard": 0,
		"crowd": crowd,
		"marches": rows,
		"exact_script": {"budget": budget, "min_tier": 3, "max_tier": 5},
	}
	calendar[-1] = day
	db.story.nodes[SIEGE]["calendar"] = calendar
	var profile := StoryProfile.new()
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass
	var state := profile.prepare(db, SIEGE)
	ChallengeLevel.choose(state, -1)
	while state.day < 8:
		SceneCalendar.rest(state)
		state.advance()
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	_generation += 1
	var runner := SimRunner.new(world, false)
	var taken := runner.begin_defense(state, _generation)
	assert_true(taken, SimRoute.refusal(world, true))
	return runner if taken else null


func _tick(runner: SimRunner, ticks: int) -> bool:
	runner.start(ticks)
	runner.collect()
	var valid := runner.live.stopped.is_empty() and runner.last_tick_count == ticks
	assert_true(valid, runner.live.stopped)
	return valid


func _side(world: SimWorld, point: Vector2) -> int:
	var fort := world.siege.fortress
	if point.x > fort.x + 500.0:
		return 0
	if point.y < fort.yard.position.y - 300.0:
		return 1
	if point.y > fort.yard.end.y + 300.0:
		return 2
	return -1


func _squads(world: SimWorld, kind: StringName, side: int) -> Array[SimSquad]:
	var found: Array[SimSquad] = []
	for squad: SimSquad in world.squads:
		if squad.team == 1 and squad.def.id == kind and _side(world, squad.anchor) == side:
			found.append(squad)
	return found


## Separation is based on actual body centers and radii, not nominal squad anchor lines.
func _worst_clearance(squads: Array[SimSquad]) -> float:
	var margin := INF
	for i in squads.size():
		for j in range(i + 1, squads.size()):
			for a: SimUnit in squads[i].members:
				for b: SimUnit in squads[j].members:
					margin = minf(margin, a.pos.distance_to(b.pos) - a.def.radius - b.def.radius)
	return margin


func _check_first_ranks(world: SimWorld, squads: Array[SimSquad], side: int) -> void:
	var direction := SIDE_FACING[side]
	var across := Vector2(-direction.y, direction.x)
	var low := INF
	var high := -INF
	var presentation := BattleSnapshot.new()
	presentation.capture(world, BattleSpace.PROJECTION * world.bounds.grow(100.0))
	for squad: SimSquad in squads:
		assert_true(squad.facing.dot(direction) > 0.9, SIDE_NAMES[side] + " wrong facing")
		for unit: SimUnit in squad.members:
			assert_true(world.bounds.grow(-unit.def.radius + 0.5).has_point(unit.pos))
			var mark := presentation.ids.find(unit.id)
			assert_true(mark >= 0, "native fighter is present in the rendered mark feed")
			if mark >= 0:
				assert_near(
					presentation.mark_position(mark, 1.0).distance_to(
						BattleSpace.project(unit.pos)
					),
					0.0,
					0.01,
					"projected foot at the authoritative position"
				)
		var lateral := squad.anchor.dot(across)
		low = minf(low, lateral)
		high = maxf(high, lateral)
	var margin := _worst_clearance(squads)
	print(
		(
			"scripted %s t%d: squads=%d frontage=%.2f px body clearance=%.2f px"
			% [SIDE_NAMES[side], world.tick, squads.size(), high - low, margin]
		)
	)
	assert_true(margin >= -0.5, "%s body overlap %.2f px" % [SIDE_NAMES[side], -margin])
	# Seven broad files are intended; allow the owner to reduce count on tight ground,
	# but never collapse the detachment into a single lane or a tiny point.
	assert_true(
		high - low >= 3.0 * (FILES - 1) * BODY_RADIUS * 2.4,
		"%s narrow frontage %.2f" % [SIDE_NAMES[side], high - low]
	)


func test_ordered_scripted_columns_enter_three_edges_as_separated_broad_ranks() -> void:
	var rows: Array[Dictionary] = []
	for side: String in SIDE_NAMES:
		rows.append({"at": 1, "from": side, "kind": str(TROOP), "men": COUNT * FILES})
	var runner := _open(rows)
	if runner == null:
		return
	var checked := PackedInt32Array()
	for _pulse in 80:
		if not _tick(runner, 5):
			return
		for side in SIDE_NAMES.size():
			var squads := _squads(runner.world, TROOP, side)
			if squads.size() >= 7 and side not in checked:
				_check_first_ranks(runner.world, squads, side)
				checked.append(side)
		if checked.size() == 3:
			break
	assert_eq(checked.size(), 3, "all three sides must form actual visible ranks")
	if checked.size() != 3:
		return
	var initial: Dictionary[int, Vector2] = {}
	for side in SIDE_NAMES.size():
		for squad: SimSquad in _squads(runner.world, TROOP, side):
			initial[squad.id] = squad.anchor
	var departure := runner.world.tick
	# The later frames are actual native movement, not re-painted birth poses.
	for target: int in [departure + 40, departure + 80]:
		while runner.world.tick < target:
			if not _tick(runner, 5):
				return
		for side in SIDE_NAMES.size():
			var squads := _squads(runner.world, TROOP, side)
			assert_eq(squads.size(), COUNT)
			_check_first_ranks(runner.world, squads, side)
			for squad: SimSquad in squads:
				assert_true(initial.has(squad.id), "no replacement squad in the moving detachment")
				if initial.has(squad.id):
					var advance := (squad.anchor - initial[squad.id]).dot(SIDE_FACING[side])
					assert_true(advance > 1.0, "formation actually advances toward its own wall")
	assert_true(runner.world.cpp_ticks > 0)


## Every snapshot is an authoritative receipt: blocked rows never charge phantom squads,
## and later rows cannot overtake the earlier scripted wave on that side.
func _ledger(
	world: SimWorld, rows: Array[Dictionary], previous: PackedInt64Array
) -> PackedInt64Array:
	var script := world.siege.scripted
	var landed := script.get("plan_deployed") as PackedInt64Array
	assert_eq(landed.size(), rows.size())
	if landed.size() != rows.size():
		return landed
	var paid := 0
	for i in rows.size():
		assert_true(landed[i] >= previous[i] and landed[i] <= _row_count(rows[i]))
		if landed[i] > previous[i]:
			assert_true(world.tick >= DataConvert.to_int(rows[i]["at"]) * SimWorld.TICK_RATE)
			for j in i:
				if rows[j]["from"] == rows[i]["from"]:
					assert_eq(landed[j], _row_count(rows[j]), "same-side order did not overtake")
		paid += landed[i] * _row_price(rows[i])
	assert_eq(script.get("plan_paid"), paid, "pay only actually deployed actor or engine rows")
	return landed


func _all_landed(rows: Array[Dictionary], counts: PackedInt64Array) -> bool:
	if counts.size() != rows.size():
		return false
	for i in rows.size():
		if counts[i] != _row_count(rows[i]):
			return false
	return true


## Verify new objects at the first observed native tick, not after ordinary combat movement.
func _check_landings(world: SimWorld, known_squads: Dictionary, known_machines: Dictionary) -> void:
	var troops: Array[SimSquad] = []
	var machines: Array[SiegeMachine] = []
	for squad: SimSquad in world.squads:
		if squad.team == 1 and squad.def.id in [TROOP, SECOND_TROOP] and squad.is_alive():
			troops.append(squad)
	for machine: SiegeMachine in world.siege.machines:
		if machine.profile.id in [&"catapult", &"ballista"] and machine.active():
			machines.append(machine)
	for i in troops.size():
		var squad := troops[i]
		for j in range(i + 1, troops.size()):
			var other := troops[j]
			if known_squads.has(squad.id) and known_squads.has(other.id):
				continue
			var margin := _worst_clearance([squad, other])
			assert_true(
				margin >= -0.5,
				"new column overlaps live squad at tick %d: %.2f px" % [world.tick, margin]
			)
	for i in machines.size():
		var machine := machines[i]
		for j in range(i + 1, machines.size()):
			var other := machines[j]
			if known_machines.has(machine.id) and known_machines.has(other.id):
				continue
			assert_true(
				machine.pos.distance_to(other.pos) >= 64.0, "new engine overlaps another engine"
			)
		for squad: SimSquad in troops:
			if known_machines.has(machine.id) and known_squads.has(squad.id):
				continue
			for unit: SimUnit in squad.members:
				assert_true(
					machine.pos.distance_to(unit.pos) >= 28.0 + unit.def.radius,
					"new engine or troop overlaps the machine ground center"
				)
	for squad: SimSquad in troops:
		known_squads[squad.id] = true
	for machine: SiegeMachine in machines:
		known_machines[machine.id] = true


func _check_machine_rows(world: SimWorld) -> void:
	var counts := {}
	for machine: SiegeMachine in world.siege.machines:
		var kind := machine.profile.id
		if kind not in [&"catapult", &"ballista"]:
			continue
		var section := world.siege.fortress.segment(machine.target_section)
		assert_true(section != null)
		if section == null:
			continue
		var direction := -world.siege.fortress.outward(section)
		var side := SIDE_FACING.find(direction)
		assert_true(side >= 0, "no machine attacks from the evacuation road")
		if side < 0:
			continue
		var key := "%s/%s" % [SIDE_NAMES[side], kind]
		counts[key] = DataConvert.to_int(counts.get(key, 0)) + 1
		assert_true(world.bounds.has_point(machine.pos))
	for side: String in SIDE_NAMES:
		for kind: String in ["catapult", "ballista"]:
			var key := "%s/%s" % [side, kind]
			assert_eq(counts.get(key, 0), 3, key)
	print("actual scripted siege engines=", counts)


func test_exact_script_deploys_ordered_artillery_and_infantry_without_phantom_charges() -> void:
	var rows: Array[Dictionary] = []
	# Three stone throwers at the head, two broad infantry batches, then three bolt
	# throwers on each side. Deliberately overlapping due times exercise queuing.
	for side: String in SIDE_NAMES:
		rows.append({"at": 1, "from": side, "kind": "catapult", "men": 3})
	for side: String in SIDE_NAMES:
		rows.append({"at": 2, "from": side, "kind": str(TROOP), "men": COUNT * FILES})
	for side: String in SIDE_NAMES:
		rows.append({"at": 3, "from": side, "kind": str(SECOND_TROOP), "men": COUNT * 8})
	for side: String in SIDE_NAMES:
		rows.append({"at": 4, "from": side, "kind": "ballista", "men": 3})
	var runner := _open(rows)
	if runner == null:
		return
	var previous := PackedInt64Array()
	previous.resize(rows.size())
	previous.fill(0)
	var known_squads := {}
	var known_machines := {}
	for _pulse in 480:
		if not _tick(runner, 5):
			return
		var world := runner.world
		var landed := _ledger(world, rows, previous)
		if landed.size() != rows.size():
			return
		if previous != landed:
			_check_landings(world, known_squads, known_machines)
		previous = landed
		if _all_landed(rows, landed):
			break
	assert_true(
		_all_landed(rows, previous),
		"authored rows still pending after 120 seconds: " + str(previous)
	)
	var world := runner.world
	_check_machine_rows(world)
	var expected := (
		3 * (3 * CATAPULT_PRICE + COUNT * TIER_PRICE + COUNT * SECOND_PRICE + 3 * BALLISTA_PRICE)
	)
	assert_eq(world.siege.scripted.get("plan_paid"), expected)
	assert_true(world.cpp_ticks > 0)


func test_exact_script_crowd_wait_preserves_every_unlanded_charge() -> void:
	var rows: Array[Dictionary] = []
	for side: String in SIDE_NAMES:
		rows.append({"at": 1, "from": side, "kind": str(TROOP), "men": COUNT * FILES})
	var runner := _open(rows, 100)
	if runner == null:
		return
	var paid_counts := PackedInt64Array([0, 0, 0])
	for _pulse in 80:
		if not _tick(runner, 5):
			return
		paid_counts = _ledger(runner.world, rows, paid_counts)
		if paid_counts.size() != rows.size():
			return
	var units := 0
	for squad: SimSquad in runner.world.squads:
		if squad.team == 1:
			units += squad.members.size()
	assert_eq(units, 96, "sixteen complete six-body squads fit in a crowd of 100")
	assert_false(_all_landed(rows, paid_counts), "unlanded squads still wait")
	assert_eq(runner.world.siege.scripted.get("plan_paid"), 16 * TIER_PRICE)
	var before := paid_counts
	for _pulse in 20:
		if not _tick(runner, 5):
			return
	assert_eq(_ledger(runner.world, rows, before), before, "waiting on crowded edge never spends")
