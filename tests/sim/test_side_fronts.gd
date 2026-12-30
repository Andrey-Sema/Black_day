extends TestCase
## Columns against the northern and the southern wall (rules.json director.side_front_*,
## native/src/battle_sides.cpp): from the second day on a wave's second front comes at one of
## the side walls, raises its ladder there and gets into the castle, and the siege director
## sends it to a weaker place when the garrison gathers before it.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Mornings = preload("res://tests/sim/test_session_defense_day2.gd")
const COMES := "The enemy comes from another side"
const ROUND := "A column goes round the castle"
const LADDER_UP := SiegeMachine.State.ACCESS


class Battle:
	var world: SimWorld
	var runner: SimRunner
	var seen: int = 0
	var arrived: int = -1  ## tick a side column was announced
	var turned: int = -1  ## tick one was sent round the castle

	func run(ticks: int) -> void:
		for i in ticks / 20:
			runner.start(20)
			runner.collect()
			for k in range(seen, world.siege.warning_log.size()):
				var said := str(world.siege.warning_log[k])
				if said.begins_with(COMES) and arrived < 0:
					arrived = world.tick
				elif said.begins_with(ROUND) and turned < 0:
					turned = world.tick
			seen = world.siege.warning_log.size()
			if over():
				return

	func over() -> bool:
		return runner.live.winner != SimWorld.NO_WINNER or not runner.live.stopped.is_empty()

	## The side column's ladder, or null.
	func ladder() -> SiegeMachine:
		for machine in world.siege.machines:
			var piece := world.siege.fortress.segment(machine.target_section)
			if piece != null and machine.active() and beside(piece):
				return machine
		return null

	func beside(piece: SiegeSegment) -> bool:
		return (
			world.siege.fortress.ring.run_of(piece) in [SiegeRing.TOP, SiegeRing.BOTTOM]
			and piece.index >= world.siege.fortress.segments.size()
		)


## The second morning of [param scene] on the C++ owner.
func _second_day(
	scene: String, change: Callable = Callable(), wear: Callable = Callable()
) -> Battle:
	var mornings := Mornings.new()
	var story: StoryProfile = mornings._second_morning(Lean.load_db(), scene)
	assert_true(story != null)
	var db := Lean.release_0417(GameDB.load_default(SimWorld.TICK_RATE))
	if change.is_valid():
		change.call(db)
	StoryBot.prepare(db, story.battle)
	if wear.is_valid():
		wear.call(db, story.battle)
	assert_true(CampaignBattle.begin(story.battle, false))
	var battle := Battle.new()
	battle.world = BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))
	battle.runner = SimRunner.new(battle.world)
	assert_true(battle.runner.begin_defense(story.battle, 81))
	return battle


func test_a_column_comes_at_a_side_wall_and_gets_into_the_castle() -> void:
	var battle := _second_day("cinder_yard")
	battle.run(1700)
	assert_true(battle.arrived > 0)
	var ladder := battle.ladder()
	assert_true(ladder != null)
	if ladder == null:
		return
	var ring := battle.world.siege.fortress.ring
	var north := ladder.pos.y < ring.yard.position.y
	assert_true(north or ladder.pos.y > ring.yard.end.y, "it stands outside the side wall")
	var column: Array[SimSquad] = []
	for squad in battle.world.squads:
		var y := squad.anchor.y
		var out := y < ring.yard.position.y if north else y > ring.yard.end.y
		if squad.team == 1 and out and not squad.members.is_empty():
			column.append(squad)
	assert_true(column.size() >= 3, "%d squads" % column.size())
	battle.run(2700)
	assert_eq(battle.runner.live.stopped, "")
	var inside := 0
	for squad in column:
		if not squad.members.is_empty() and ring.yard.has_point(squad.anchor):
			inside += 1
	assert_true(inside > 0, "nobody of the column got in")


## The last piece of both side walls before the eastern corner is worn down, so the column
## gathers right across from that corner: half of a squad stands east of the wall's line, on
## open ground. The core took that for masonry and stopped the battle.
func test_a_column_gathers_at_the_eastern_corner() -> void:
	var wear := func(db: GameDB, state: CampaignState) -> void:
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var ring := world.siege.fortress.ring
		var health: Array = state.fort["perimeter"]
		for run: int in [SiegeRing.TOP, SiegeRing.BOTTOM]:
			var last := -1
			for i in ring.pieces.size():
				var piece := ring.pieces[i]
				if ring.run_of(piece) != run or piece.gate or piece.closed:
					continue
				if last < 0 or piece.center() > ring.pieces[last].center():
					last = i
			health[last] = 1
	var battle := _second_day("cinder_yard", Callable(), wear)
	battle.run(1700)
	assert_eq(battle.runner.live.stopped, "")
	assert_true(battle.arrived > 0)
	var ladder := battle.ladder()
	assert_true(ladder != null)
	if ladder == null:
		return
	var aim := battle.world.siege.fortress.segment(ladder.target_section)
	assert_true(aim.center() > 1000.0, "the ladder goes to %f" % aim.center())


func test_the_director_sends_the_column_away_from_a_wall_that_fills_up() -> void:
	# A column that brings a ram stays on its side of the castle.
	var light := func(db: GameDB) -> void: db.rules.director.side_front_rams = 0
	var battle := _second_day("raven_keep", light)
	while battle.arrived < 0 and battle.world.tick < 2000 and not battle.over():
		battle.run(20)
	var ladder := battle.ladder()
	assert_true(ladder != null)
	if ladder == null:
		return
	var from := ladder.target_section
	var fortress := battle.world.siege.fortress
	var at := from - 3
	for squad in battle.world.squads:
		if squad.team != 0 or not squad.def.is_ranged():
			continue
		while at <= from + 3 and (fortress.segment(at).closed or fortress.segment(at).gate):
			at += 1
		if at > from + 3:
			break
		var order := SiegeCommand.create(
			battle.world.tick + 1, SiegeCommand.Action.MOUNT, at, [squad.id]
		)
		assert_true(battle.runner.live.queue(battle.world, order))
		battle.run(20)
		at += 1
	battle.run(670)
	assert_true(battle.turned > 0, "it kept to section %d" % from)
	assert_true(ladder.target_section != from)
	battle.run(5000)
	assert_eq(battle.runner.live.stopped, "")
	var north := fortress.ring.run_of(fortress.segment(from)) == SiegeRing.TOP
	var y := ladder.pos.y
	var across := y > fortress.ring.yard.end.y if north else y < fortress.ring.yard.position.y
	assert_true(across, "the ladder is at %s" % ladder.pos)


## The heavy engines of the side column (every one but its ladder).
func _heavy(battle: Battle) -> Array[SiegeMachine]:
	var found: Array[SiegeMachine] = []
	for machine in battle.world.siege.machines:
		var piece := battle.world.siege.fortress.segment(machine.target_section)
		if piece != null and battle.beside(piece) and machine.profile.id != &"ladder":
			found.append(machine)
	return found


## Runs until the column's engine has struck the side wall; the health the wall lost.
func _engine_strikes(field: String, kind: StringName) -> void:
	var arm := func(db: GameDB) -> void:
		db.rules.director.side_front_rams = 0
		db.rules.director.set(field, 1)
		db.rules.director.side_front_wave = 2
		# The act's one catapult comes with the opening wave: leave room for the column's.
		db.rules.director.story_catapult_cap[0] = 4
	var battle := _second_day("cinder_yard", arm)
	while battle.arrived < 0 and battle.world.tick < 2000 and not battle.over():
		battle.run(20)
	var engines := _heavy(battle)
	assert_eq(engines.size(), 1)
	if engines.is_empty():
		return
	var engine := engines[0]
	assert_eq(engine.profile.id, kind)
	var ring := battle.world.siege.fortress.ring
	var run := ring.run_of(battle.world.siege.fortress.segment(engine.target_section))
	var before := _run_health(ring, run)
	var from := engine.pos
	for i in 240:
		battle.run(20)
		if battle.over() or not engine.active() or engine.shots >= 3:
			break
		var out := (
			engine.pos.y < ring.yard.position.y
			if run == SiegeRing.TOP
			else (engine.pos.y > ring.yard.end.y)
		)
		assert_true(out, "the engine is at %s" % engine.pos)
	battle.run(60)
	assert_eq(battle.runner.live.stopped, "")
	assert_true(engine.pos.distance_to(from) > 100.0, "it never set out")
	assert_true(engine.shots >= 3, "%d strikes, at %s" % [engine.shots, engine.pos])
	assert_true(_run_health(ring, run) < before, "the wall is whole")


func _run_health(ring: SiegeRing, run: int) -> int:
	var sum := 0
	for piece in ring.pieces:
		if ring.run_of(piece) == run:
			sum += piece.hp
	return sum


func test_a_ram_of_the_column_batters_the_side_wall() -> void:
	_engine_strikes("side_front_rams", &"ram")


## The foot squads of a side column with a ram 26 seconds after its arrival, well before its
## ladder stands: how many go on to the wall (x) and how many out of the towers' reach (y).
func _column_with_ram(battle: Battle) -> Vector2i:
	while battle.arrived < 0 and battle.world.tick < 2000 and not battle.over():
		battle.run(20)
	battle.run(530)
	var fortress := battle.world.siege.fortress
	var count := Vector2i.ZERO
	for squad in battle.world.squads:
		var side := CastleSides.of_field(fortress, squad.anchor)
		if squad.team != 1 or side not in [CastleSides.NORTH, CastleSides.SOUTH]:
			continue
		if squad.def.is_ranged() or squad.members.is_empty() or squad.routed:
			continue
		var ladder := battle.ladder()
		if ladder == null or squad.anchor.distance_to(ladder.pos) < 1.0:
			continue  # its bearers
		var gap := absf(
			(
				squad.anchor.y
				- fortress.center(CastleSides.section_near(fortress, side, squad.anchor)).y
			)
		)
		if gap > 400.0:
			count.y += 1
		elif gap < 370.0:
			count.x += 1
	return count


## [param share] percent of the column waits for its ram, for [param patience] ticks at most.
func _with_ram(share: int, patience: int) -> Battle:
	var arm := func(db: GameDB) -> void:
		db.rules.director.side_front_rams = 1
		db.rules.director.side_front_wait_percent = share
		db.rules.director.side_front_wait_ticks = patience
	return _second_day("cinder_yard", arm)


func test_a_part_of_the_column_waits_for_its_ram_out_of_reach() -> void:
	var battle := _with_ram(60, 2500)
	var count := _column_with_ram(battle)
	assert_true(count.x >= 1 and count.y >= 2, "gone on and waiting: %s" % count)
	battle.run(2700)
	assert_eq(battle.runner.live.stopped, "")
	var yard := battle.world.siege.fortress.ring.yard
	assert_true(
		battle.world.squads.any(
			func(s: SimSquad) -> bool: return s.team == 1 and yard.has_point(s.anchor)
		),
		"nobody went in"
	)


func test_nobody_waits_for_the_ram_longer_than_the_rules_say() -> void:
	var patient := _column_with_ram(_with_ram(100, 2500))
	assert_eq(patient.x, 0, "all wait: %s" % patient)
	var hasty := _column_with_ram(_with_ram(100, 65))
	assert_true(hasty.x >= 3 and hasty.y <= 1, "the patience is over: %s" % hasty)


func test_a_catapult_of_the_column_shoots_at_its_own_side() -> void:
	_engine_strikes("side_front_catapults", &"catapult")


func _hardy(db: GameDB) -> void:
	var captain: UnitDef = db.units[&"captain"]
	captain.max_hp = 60000
	captain.speed *= 2.0


## A morning with the western gates open; its captain outlives any fight and rides fast.
func _sally(scene: String) -> Battle:
	var arm := func(db: GameDB) -> void:
		db.rules.director.side_front_rams = 1
		_hardy(db)
	var battle := _second_day(scene, arm)
	battle.run(20)
	var wall := battle.world.siege.fortress
	for piece in wall.ring.pieces:
		if piece.gate and piece.hp > 0 and wall.west_section(piece.index):
			var open := SiegeCommand.create(
				battle.world.tick + 1, SiegeCommand.Action.OPEN_GATE, piece.index
			)
			assert_true(battle.runner.queue_command(open))
			battle.run(20)
	return battle


func _captain(battle: Battle) -> SimSquad:
	for squad in battle.world.squads:
		if squad.team == 0 and squad.def.id == &"captain":
			return squad
	return null


func _send(battle: Battle, squad: SimSquad, to: Vector2) -> bool:
	var ids := PackedInt32Array([squad.id])
	return battle.runner.queue_command(MoveCommand.create(battle.world.tick + 1, ids, to))


func _rides(battle: Battle, squad: SimSquad, to: Vector2) -> void:
	assert_true(_send(battle, squad, to), "refused: %s" % to)
	for i in 200:
		battle.run(20)
		if battle.over() or squad.anchor.distance_to(to) < 20.0:
			break
	assert_eq(battle.runner.live.stopped, "")
	assert_true(squad.anchor.distance_to(to) < 20.0, "%s instead of %s" % [squad.anchor, to])


func _rides_round(scene: String) -> void:
	var battle := _sally(scene)
	var captain := _captain(battle)
	var yard := battle.world.siege.fortress.ring.yard
	var home := captain.anchor.round()
	_rides(battle, captain, Vector2(400, yard.position.y - 200).round())
	_rides(battle, captain, Vector2(400, yard.end.y + 200).round())
	_comes_home(battle, captain, home)


## Into the yard: the exact spot may be taken by then.
func _comes_home(battle: Battle, squad: SimSquad, to: Vector2) -> void:
	assert_true(_send(battle, squad, to), "refused: %s" % to)
	var yard := battle.world.siege.fortress.courtyard_bounds()
	for i in 200:
		battle.run(20)
		if battle.over() or yard.has_point(squad.anchor):
			break
	assert_eq(battle.runner.live.stopped, "")
	assert_true(yard.has_point(squad.anchor), "still out at %s" % squad.anchor)


func test_a_squad_rides_out_north_then_south_and_comes_home() -> void:
	_rides_round("raven_keep")


func test_a_squad_rides_round_the_river_castle() -> void:
	_rides_round("linden_gate")


## The Act 1 bot once pulled the men out of a breach they were plugging.
func test_a_squad_before_a_breach_of_the_west_wall_is_not_on_a_sally() -> void:
	var battle := _sally("linden_gate")
	var ring := battle.world.siege.fortress.ring
	var fallen: SiegeSegment
	for piece in ring.rear_sections():
		if piece.hp <= 0:
			fallen = piece
	assert_true(fallen != null)
	var captain := _captain(battle)
	var home := captain.anchor.round()
	_rides(battle, captain, Vector2(400, ring.yard.position.y - 200).round())
	# South of its middle: beside a corner module the corner's own stonework is in the way.
	_rides(battle, captain, (ring.center(fallen) + Vector2(-60, 28)).round())
	assert_false(_send(battle, captain, home))


func _side_gate(battle: Battle, north: bool) -> SiegeSegment:
	var ring := battle.world.siege.fortress.ring
	for gate in battle.world.siege.fortress.side_gates:
		if (ring.run_of(gate) == SiegeRing.TOP) == north:
			return gate
	return null


func _order_gate(battle: Battle, gate: SiegeSegment, action: SiegeCommand.Action) -> bool:
	var order := SiegeCommand.create(battle.world.tick + 1, action, gate.index)
	var taken := battle.runner.queue_command(order)
	battle.run(20)
	return taken


## Every castle has a gate in the middle of its northern and of its southern wall, shut at first.
func test_the_castles_have_gates_north_and_south() -> void:
	for scene: String in ["raven_keep", "salt_road", "white_mill", "linden_gate", "cinder_yard"]:
		var battle := _second_day(scene)
		for north: bool in [true, false]:
			var gate := _side_gate(battle, north)
			assert_true(gate != null and gate.gate and not gate.passable(), scene)


## With the western gates shut the way out is the gate of that very wall, and nobody rides round
## the castle.
func test_a_squad_rides_through_the_side_gate() -> void:
	for north: bool in [true, false]:
		var battle := _second_day("raven_keep", _hardy)
		battle.run(20)
		var gate := _side_gate(battle, north)
		var ring := battle.world.siege.fortress.ring
		var out := ring.center(gate) + ring.outward(gate) * 150.0
		var captain := _captain(battle)
		var home := captain.anchor.round()
		assert_true(_order_gate(battle, gate, SiegeCommand.Action.OPEN_GATE))
		assert_true(gate.passable())
		var west := captain.anchor.x
		assert_true(_send(battle, captain, out.round()))
		for i in 40:
			battle.run(20)
			west = minf(west, captain.anchor.x)
			if captain.anchor.distance_to(out) < 8.0:
				break
		assert_true(captain.anchor.distance_to(out) < 8.0, "stopped at %s" % captain.anchor)
		assert_true(west > ring.rear_x, "went round the castle")
		_comes_home(battle, captain, home)
		assert_true(_order_gate(battle, gate, SiegeCommand.Action.CLOSE_GATE))
		assert_false(gate.passable())


## A weak side gate draws the column's ram, and the men come in through the broken gate.
func test_the_column_rams_a_side_gate_and_storms_in() -> void:
	var soon := func(db: GameDB) -> void: db.rules.director.side_front_wave = 2
	# The middle modules of the northern and of the southern wall (25, 26 and 25 modules a wall).
	var wear := func(_db: GameDB, state: CampaignState) -> void:
		var health: Array = state.fort["perimeter"]
		health[12] = 300
		health[25 + 26 + 12] = 300
	var battle := _second_day("cinder_yard", soon, wear)
	var target: SiegeSegment
	while target == null and battle.world.tick < 2000 and not battle.over():
		battle.run(20)
		for engine in _heavy(battle):
			target = battle.world.siege.fortress.segment(engine.target_section)
			assert_eq(engine.profile.id, &"ram")
	assert_true(target in battle.world.siege.fortress.side_gates, "the ram goes elsewhere")
	if target == null:
		return
	_enemy_comes_in(battle, target)
	assert_eq(target.hp, 0, "the gate stands")


func _enemy_comes_in(battle: Battle, gate: SiegeSegment) -> void:
	var yard := battle.world.siege.fortress.ring.yard
	var ring := battle.world.siege.fortress.ring
	var inside := false
	for i in 200:
		battle.run(20)
		for squad in battle.world.squads:
			if squad.team == 1 and squad.is_alive() and yard.has_point(squad.anchor):
				inside = inside or squad.anchor.distance_to(ring.center(gate)) < 320.0
		if inside or battle.over():
			break
	assert_eq(battle.runner.live.stopped, "")
	assert_true(inside, "nobody came in")


## A side gate left open needs no ram: the column walks in.
func test_the_column_walks_in_by_an_open_side_gate() -> void:
	var soon := func(db: GameDB) -> void: db.rules.director.side_front_wave = 2
	var battle := _second_day("cinder_yard", soon)
	battle.run(20)
	for north: bool in [true, false]:
		assert_true(_order_gate(battle, _side_gate(battle, north), SiegeCommand.Action.OPEN_GATE))
	while battle.arrived < 0 and battle.world.tick < 2000 and not battle.over():
		battle.run(20)
	assert_true(battle.arrived >= 0)
	var ring := battle.world.siege.fortress.ring
	var inside := false
	for i in 240:
		battle.run(20)
		for squad in battle.world.squads:
			if squad.team == 1 and squad.is_alive() and ring.yard.has_point(squad.anchor):
				for gate in battle.world.siege.fortress.side_gates:
					inside = inside or squad.anchor.distance_to(ring.center(gate)) < 320.0
		if inside or battle.over():
			break
	assert_eq(battle.runner.live.stopped, "")
	assert_true(inside, "nobody came in")


func test_a_sortie_breaks_the_ram_of_the_side_column_and_returns() -> void:
	var battle := _sally("cinder_yard")
	while _heavy(battle).is_empty() and battle.world.tick < 2000 and not battle.over():
		battle.run(20)
	var rams := _heavy(battle)
	assert_eq(rams.size(), 1)
	if rams.is_empty():
		return
	var ram := rams[0]
	var captain := _captain(battle)
	var strike := SiegeCommand.create(
		battle.world.tick + 1,
		SiegeCommand.Action.ATTACK_ENGINE,
		ram.id,
		PackedInt32Array([captain.id])
	)
	assert_true(battle.runner.queue_command(strike))
	for i in 240:
		battle.run(20)
		if battle.over() or not ram.active():
			break
	assert_eq(battle.runner.live.stopped, "")
	assert_false(ram.active(), "the ram has %d left" % ram.hp)
	var home := battle.world.siege.fortress.courtyard_bounds().get_center().round()
	_comes_home(battle, captain, home)


## On a day without side columns the gates serve the garrison all the same.
func test_the_side_gate_serves_without_side_columns() -> void:
	var calm := func(db: GameDB) -> void:
		db.rules.director.side_front_day = 0
		_hardy(db)
	var battle := _second_day("raven_keep", calm)
	battle.run(20)
	var gate := _side_gate(battle, true)
	assert_true(_order_gate(battle, gate, SiegeCommand.Action.OPEN_GATE))
	var ring := battle.world.siege.fortress.ring
	var captain := _captain(battle)
	var home := captain.anchor.round()
	_rides(battle, captain, (ring.center(gate) + Vector2(0, -150)).round())
	_comes_home(battle, captain, home)


func test_the_shipped_rules_bring_one_ram_and_no_catapult_to_the_side_walls() -> void:
	var battle := _second_day("cinder_yard")
	battle.run(1700)
	assert_true(battle.arrived > 0)
	var engines := _heavy(battle)
	assert_eq(engines.size(), 1)
	assert_true(engines.is_empty() or engines[0].profile.id == &"ram")


func test_day_zero_in_the_rules_keeps_the_side_walls_quiet() -> void:
	var off := func(db: GameDB) -> void: db.rules.director.side_front_day = 0
	var battle := _second_day("cinder_yard", off)
	battle.run(1700)
	assert_eq(battle.arrived, -1)
	assert_true(battle.ladder() == null)


func test_the_first_day_keeps_to_two_fronts() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryProfile.new()
	story.completed = Mornings.new()._completed_before(db, "cinder_yard")
	story.prepare(db, "cinder_yard")
	assert_true(CampaignBattle.begin(story.battle, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))
	assert_eq(world.commander.camp_day, 1)
	assert_false(preload("res://src/sim/siege/siege_session_sides.gd").due(world))
