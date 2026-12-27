extends TestCase
## The garrison marches where the player tells it, on every side of the castle and on every day
## (playtest 0.37.5: "Order unavailable in this simulation" for squads before the front wall and
## for every march to the northern, southern and western fields of a first day).


class Battle:
	var world: SimWorld
	var runner: SimRunner
	var rider: SimSquad

	func run(ticks: int) -> void:
		for i in ticks / 20:
			runner.start(20)
			runner.collect()
			if not runner.live.stopped.is_empty():
				return

	func send(to: Vector2, kind: Script = MoveCommand) -> bool:
		var ids := PackedInt32Array([rider.id])
		var order: SimCommand = kind.call("create", world.tick + 1, ids, to)
		return runner.queue_command(order)

	func gate(open: bool) -> bool:
		var action := SiegeCommand.Action.OPEN_GATE if open else SiegeCommand.Action.CLOSE_GATE
		var taken := false
		for piece in world.siege.fortress.segments:
			if piece.gate and piece.hp > 0:
				var order := SiegeCommand.create(world.tick + 1, action, piece.index)
				taken = runner.queue_command(order) or taken
		run(20)
		return taken


## The first morning of [param scene]; its captain rides fast and outlives any fight.
func _first_day(scene: String) -> Battle:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var captain: UnitDef = db.units[&"captain"]
	captain.max_hp = 60000
	captain.speed *= 3.0
	db.siege.rules["wall_hp"] = 60000.0
	db.siege.rules["keep_hp"] = 60000.0  # the ride round takes longer than a storm
	db.siege.rules["keep_hold_seconds"] = 300.0
	var state := TrialPowers.open_scene(db, scene, StoryFlow.TRIAL_PROFILE).battle
	CampaignLedger.mark_trial(state)
	assert_true(CampaignBattle.begin(state, false))
	var battle := Battle.new()
	battle.world = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	battle.runner = SimRunner.new(battle.world, false)
	assert_true(battle.runner.begin_defense(state, 5), SiegeRefusal.text())
	for squad in battle.world.squads:
		if squad.team == 0 and squad.def.id == &"captain":
			battle.rider = squad
	battle.run(20)
	return battle


func _rides(battle: Battle, to: Vector2, seconds: int = 100) -> void:
	var from := battle.rider.anchor
	assert_true(battle.send(to), "refused: %s to %s" % [from, to])
	for i in seconds:
		battle.run(20)
		if battle.rider.anchor.distance_to(to) < 8.0:
			break
	assert_eq(battle.runner.live.stopped, "")
	assert_eq(
		battle.runner.live.winner, SimWorld.NO_WINNER, "the battle ended at %d" % battle.world.tick
	)
	var at := battle.rider.anchor
	assert_true(at.distance_to(to) < 8.0, "%s to %s: stopped at %s" % [from, to, at])


## Out by the front gate and over the northern or the southern field to the western one.
func _half_round(scene: String, north: bool) -> Battle:
	var battle := _first_day(scene)
	var wall := battle.world.siege.fortress
	var yard := wall.ring.yard
	var y := roundf(yard.position.y - 240 if north else yard.end.y + 240)
	assert_true(battle.gate(true))
	_rides(battle, Vector2(wall.x + 420, 200))
	_rides(battle, Vector2(wall.x + 500, y))
	_rides(battle, Vector2(wall.x - 300, y))
	_rides(battle, Vector2(roundf(wall.ring.rear_x) - 330, 900))
	return battle


func test_a_squad_rides_round_the_river_castle_on_the_first_day() -> void:
	_half_round("linden_gate", true)


func test_a_squad_rides_round_the_white_mill_on_the_first_day() -> void:
	_half_round("white_mill", false)


func test_a_squad_comes_home_from_the_field_beside_the_castle() -> void:
	var battle := _first_day("linden_gate")
	var wall := battle.world.siege.fortress
	var home := battle.rider.anchor.round()
	assert_true(battle.gate(true))
	_rides(battle, Vector2(wall.x - 300, roundf(wall.ring.yard.end.y) + 200))
	assert_true(battle.send(home))
	battle.run(1100)
	assert_true(wall.courtyard_bounds().has_point(battle.rider.anchor), str(battle.rider.anchor))


## With the gates shut behind it the squad comes to the gate, waits and goes in when it opens.
func test_a_squad_waits_before_the_shut_gate_and_comes_home() -> void:
	var battle := _first_day("linden_gate")
	var wall := battle.world.siege.fortress
	var home := battle.rider.anchor.round()
	assert_true(battle.gate(true))
	_rides(battle, Vector2(wall.x + 420, 200))
	assert_true(battle.gate(false))
	assert_true(battle.send(home), "a shut gate refuses the way home")
	battle.run(500)
	assert_true(battle.rider.anchor.x > wall.x, "through a shut gate")
	assert_true(battle.rider.anchor.x < wall.x + 120.0, "waits at %s" % battle.rider.anchor)
	assert_true(battle.gate(true))
	battle.run(1000)
	assert_eq(battle.runner.live.stopped, "")
	var yard := wall.courtyard_bounds()
	assert_true(yard.has_point(battle.rider.anchor), "still at %s" % battle.rider.anchor)


## A click past the edge of the map sends the squad to the edge, as FormationPlan always did.
func test_a_click_off_the_map_leads_to_its_edge() -> void:
	var battle := _first_day("linden_gate")
	var wall := battle.world.siege.fortress
	assert_true(battle.gate(true))
	_rides(battle, Vector2(wall.x + 420, 200))
	assert_true(battle.send(Vector2(90000, 200)))
	battle.run(1900)
	assert_eq(battle.runner.live.stopped, "")
	var edge := battle.world.bounds.end.x
	assert_true(battle.rider.anchor.x > wall.x + 420.0, str(battle.rider.anchor))
	assert_true(battle.rider.anchor.x <= edge, str(battle.rider.anchor))
	assert_empty(battle.world.validate())


## Attack-move, a drawn front line and a whole selection work in the field like a plain march.
func test_every_kind_of_march_is_taken_in_the_field() -> void:
	var battle := _first_day("linden_gate")
	var wall := battle.world.siege.fortress
	assert_true(battle.gate(true))
	_rides(battle, Vector2(wall.x + 420, 200))
	var to := Vector2(wall.x + 500.5, 640.25)
	assert_true(battle.send(to, AttackMoveCommand), "attack-move")
	battle.run(20)
	assert_true(battle.send(to + Vector2(0, -200), RetreatCommand), "retreat")
	battle.run(20)
	var group := PackedInt32Array()
	for squad in battle.world.squads:
		if squad.team == 0 and squad.wall_section < 0 and not squad.autonomous_guard:
			group.append(squad.id)
	assert_true(group.size() > 2)
	var tick := battle.world.tick + 1
	assert_true(battle.runner.queue_command(MoveCommand.create(tick, group, to)), "group")
	battle.run(20)
	var line := FormLineCommand.create(
		battle.world.tick + 1, group, to + Vector2(0, -150), to + Vector2(0, 150), false, true
	)
	assert_true(battle.runner.queue_command(line), "front line")
	battle.run(320)
	assert_eq(battle.runner.live.stopped, "")


## From behind shut walls nobody can go out: that order is refused, whatever the side.
func test_shut_gates_keep_the_garrison_in() -> void:
	var battle := _first_day("linden_gate")
	battle.gate(false)
	assert_false(battle.send(Vector2(battle.world.siege.fortress.x + 420, 200)))
