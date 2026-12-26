extends TestCase
## The scenes before the campaign (docs/tasks/PROLOGUE.md): their order and Bruno's exercise,
## the days without a battle, the battle written out by the clock on the C++ owner and the three
## ways the second siege ends.

const DRILL: String = "bruno_drill"
const GANG: String = "gang_hunt"
const CARAVAN: String = "caravan"
const SIEGE: String = "union_siege"

var db: GameDB
var _generation: int = 0


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_exercise_is_offered_first_and_can_be_refused() -> void:
	var profile := StoryProfile.new()
	assert_eq(profile.prologue_scene(db.story), DRILL)
	assert_false(profile.available(db.story, SIEGE))
	assert_false(profile.decline(db.story, SIEGE), "only the scene on offer can be refused")
	assert_true(profile.decline(db.story, DRILL))
	assert_true(profile.decline(db.story, GANG))
	assert_true(profile.decline(db.story, CARAVAN))
	assert_eq(profile.prologue_scene(db.story), SIEGE)
	assert_false(profile.decline(db.story, SIEGE), "a real siege cannot be refused")
	assert_true(profile.available(db.story, db.story.start), "the campaign itself stays open")


func test_the_exercise_leaves_nothing_behind() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, DRILL)
	assert_eq(state.gold, 4000)
	SceneCalendar.settle_drill(state, false)
	assert_true(state.advance())
	assert_eq(state.phase, CampaignState.Phase.VICTORY, "a lost exercise is over as well")
	assert_true(profile.record_victory(db))
	assert_true(profile.completed.is_empty(), "no stage of the campaign")
	_pass_by(profile)
	var siege := profile.prepare(db, SIEGE)
	assert_eq(siege.gold, db.rules.economy.start_gold)
	assert_true(siege.audit().is_empty(), "%s" % [siege.audit()])


func test_a_week_passes_between_the_two_sieges() -> void:
	var state := _siege()
	assert_eq(SceneCalendar.days_left(state), 0)
	assert_false(SceneCalendar.quiet(state))
	state.day = 2
	assert_true(SceneCalendar.quiet(state))
	assert_eq(SceneCalendar.days_left(state), 6)
	assert_false(CampaignBattle.begin(state, false), "nobody comes on a quiet day")
	SceneCalendar.rest(state)
	assert_false(CampaignBattle.raid_due(state))
	assert_true(state.advance())
	assert_eq(state.day, 3)


func test_the_second_siege_costs_the_enemy_a_hundred_and_eighty_thousand() -> void:
	var state := _siege()
	state.day = 8
	state.phase = CampaignState.Phase.ASSAULT
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var gold := world.siege.scripted.gold + world.commander.budget + world.commander.west_budget
	assert_near(gold, 180000.0, 3000.0, "medium")
	assert_true(world.commander.purse_hidden)
	assert_eq(world.siege.assault_end, 720 * SimWorld.TICK_RATE)


func test_a_profile_remembers_the_prologue() -> void:
	var profile := StoryProfile.new()
	assert_true(profile.decline(db.story, DRILL))
	profile.prologue_end = "held"
	var copy := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(copy != null and copy.verified)
	assert_eq(copy.prologue_done, profile.prologue_done)
	assert_eq(copy.prologue_end, "held")


func test_people_led_to_the_fork_are_saved() -> void:
	# A column that is still to come: without an enemy the castle would simply be held.
	var late := {"at": 230, "from": "east", "kind": "militia", "men": 8}
	_write(
		{"clock": 240, "exit_at": 2, "share": 100, "grace": 10, "residents": 2, "marches": [late]}
	)
	var runner := _begin(_day8())
	if runner == null:
		return
	var world := runner.world
	_run(runner, 60)
	var script := world.siege.scripted
	assert_true(script.open)
	assert_eq(script.resident_squads, 2)
	assert_true(script.people > 0)
	for _i in 120:
		if runner.live.winner != SimWorld.NO_WINNER:
			break
		_leave(runner)
		_run(runner, 40)
	assert_eq(script.outcome, ScriptedBattle.Outcome.AWAY)
	assert_eq(script.away, script.people)
	assert_eq(runner.live.winner, 0)
	assert_eq(script.ending(), "evacuated")


func test_a_castle_that_stands_to_the_end_is_the_secret_ending() -> void:
	_write({"clock": 60, "exit_at": 2, "share": 25, "grace": 10, "residents": 1})
	var state := _day8()
	var runner := _begin(state)
	if runner == null:
		return
	_run(runner, 60 * SimWorld.TICK_RATE + 20)
	var script := runner.world.siege.scripted
	assert_eq(script.outcome, ScriptedBattle.Outcome.HELD)
	assert_eq(runner.live.winner, 0)
	assert_eq(script.ending(), "held")


func test_a_battle_without_the_owners_word_is_no_secret_ending() -> void:
	var script := ScriptedBattle.new()
	assert_eq(script.ending(), "held", "nobody had to leave")
	script.exit_tick = 100
	assert_eq(script.ending(), "evacuated")


func test_columns_come_by_the_clock_from_their_sides() -> void:
	_write(
		{
			"clock": 60,
			"marches":
			[
				{"at": 1, "from": "east", "kind": "swordsman", "men": 16},
				{"at": 3, "from": "north", "kind": "archer", "men": 8},
				{"at": 5, "from": "south", "kind": "militia", "men": 8},
			]
		}
	)
	var runner := _begin(_day8())
	if runner == null:
		return
	_run(runner, 160)
	var keep := runner.world.siege.fortress
	var kinds := {}
	for squad in runner.world.squads:
		if squad.team == 1:
			kinds[String(squad.def.id)] = squad.anchor
	assert_true(kinds.has("swordsman") and kinds.has("archer") and kinds.has("militia"))
	if kinds.size() >= 3:
		assert_true((kinds["archer"] as Vector2).y < keep.yard.position.y, "from the north")
		assert_true((kinds["militia"] as Vector2).y > keep.yard.end.y, "from the south")


func test_an_errand_brings_its_own_squads_and_carries_nothing_on() -> void:
	var profile := StoryProfile.new()
	profile.decline(db.story, DRILL)
	var state := profile.prepare(db, GANG)
	var party: Array = db.story.nodes[GANG]["party"]
	assert_eq(state.roster.size(), party.size())
	assert_eq(state.gold, 300)
	assert_true(state.audit().is_empty(), "%s" % [state.audit()])
	state.phase = CampaignState.Phase.ASSAULT
	SceneCalendar.settle_errand(state)
	assert_true(state.advance())
	assert_true(profile.record_victory(db))
	_pass_by(profile)
	var siege := profile.prepare(db, SIEGE)
	assert_eq(siege.gold, db.rules.economy.start_gold)


func test_a_gang_must_be_beaten_before_the_clock_runs_out() -> void:
	var march := {"at": 1, "from": "east", "kind": "militia", "men": 8}
	_errand(GANG, {"clock": 60, "goal": "rout", "marches": [march]})
	var runner := _begin(_first(GANG))
	if runner == null:
		return
	_run(runner, 60 * SimWorld.TICK_RATE + 20)
	assert_eq(runner.world.siege.scripted.outcome, ScriptedBattle.Outcome.LOST, "time is up")
	assert_eq(runner.live.winner, 1)
	assert_true(runner.world.siege.keep.hp > 0, "though the castle stands")


func test_a_beaten_gang_ends_the_errand_at_once() -> void:
	var march := {"at": 1, "from": "east", "kind": "militia", "men": 4}
	_errand(GANG, {"clock": 240, "goal": "rout", "marches": [march]})
	var state := _first(GANG)
	var runner := _begin(state)
	if runner == null:
		return
	_sally(runner, 220)
	assert_eq(runner.world.siege.scripted.outcome, ScriptedBattle.Outcome.HELD)
	assert_true(runner.live.settle(state, runner.world))
	assert_eq(state.scene_end, "won")


func test_the_caravan_needs_an_escort_and_is_lost_to_the_gang() -> void:
	var march := {"at": 1, "from": "east", "kind": "militia", "men": 24}
	var road := {"kind": "escort", "radius": 180, "speed": 60, "distance": 1300}
	var terms := {"clock": 240, "goal": "convoy", "convoy": road, "patience": 2}
	_errand(CARAVAN, terms.merged({"marches": [march]}))
	var runner := _begin(_first(CARAVAN))
	if runner == null:
		return
	var start := runner.world.opening.point
	_run(runner, 200 * SimWorld.TICK_RATE)
	assert_eq(runner.world.opening.point, start, "nobody came for it")
	assert_eq(runner.world.siege.scripted.outcome, ScriptedBattle.Outcome.LOST, "plundered")
	_errand(CARAVAN, terms.merged({"marches": []}))
	runner = _begin(_first(CARAVAN))
	_sally(runner, 200)
	assert_eq(runner.world.siege.scripted.outcome, ScriptedBattle.Outcome.HELD, "brought in")
	assert_eq(runner.live.winner, 0)


func test_the_marks_of_danger_follow_the_written_columns() -> void:
	var state := _first(CARAVAN)
	state.phase = CampaignState.Phase.ASSAULT
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(SideForecast.expected(world).is_empty(), "the gang comes by the eastern road only")
	state = _siege()
	state.phase = CampaignState.Phase.ASSAULT
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var sides := SideForecast.expected(world)
	assert_eq(sides, PackedInt32Array([CastleSides.NORTH, CastleSides.SOUTH]), "the west is free")


func test_a_scene_of_days_warns_that_food_runs_out() -> void:
	var state := _siege()
	assert_true(SceneCalendar.warns_hunger(state))
	state.buildings["market"] = true
	if state.working("market"):
		assert_false(SceneCalendar.warns_hunger(state))
	state.buildings.erase("market")
	state.day = 8
	assert_false(SceneCalendar.warns_hunger(state), "nobody eats after the last day")


## The first morning of [param id], everything before it refused.
func _first(id: String) -> CampaignState:
	var profile := StoryProfile.new()
	while profile.prologue_scene(db.story) != id:
		assert_true(profile.decline(db.story, profile.prologue_scene(db.story)))
	return profile.prepare(db, id)


func _errand(id: String, terms: Dictionary) -> void:
	var row := {"day": 1, "vanguard": 0, "crowd": 100}
	row.merge(terms, true)
	db.story.nodes[id]["calendar"] = [row]


## Opens the gate and sends everyone at the enemy, or to the caravan.
func _sally(runner: SimRunner, seconds: int) -> void:
	var world := runner.world
	var fort := world.siege.fortress
	var gate := fort.segments[fort.gate_index]
	runner.queue_command(
		SiegeCommand.create(world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
	)
	for _i in seconds / 5:
		if runner.live.winner != SimWorld.NO_WINNER:
			return
		var target := fort.face(gate, 1, 300.0)
		if world.opening != null:
			target = world.opening.point
		var ids := PackedInt32Array()
		for squad in world.squads:
			if squad.team == 0 and squad.is_alive() and not squad.routed:
				ids.append(squad.id)
			elif squad.team == 1 and squad.is_alive() and world.opening == null:
				target = squad.anchor
		if not ids.is_empty():
			runner.queue_command(AttackMoveCommand.create(world.tick + 1, ids, target))
		_run(runner, 5 * SimWorld.TICK_RATE)


func _siege() -> CampaignState:
	var profile := StoryProfile.new()
	_pass_by(profile)
	return profile.prepare(db, SIEGE)


## Refuses everything that stands before the siege.
func _pass_by(profile: StoryProfile) -> void:
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass


## The second siege's morning, its week already behind.
func _day8() -> CampaignState:
	var state := _siege()
	while state.day < 8:
		SceneCalendar.rest(state)
		state.advance()
	return state


## Puts a small battle in place of the last day's.
func _write(terms: Dictionary) -> void:
	var row := {"day": 8, "vanguard": 100, "crowd": 100, "marches": []}
	row.merge(terms, true)
	var calendar: Array = (db.story.nodes[SIEGE]["calendar"] as Array).duplicate()
	calendar[-1] = row
	db.story.nodes[SIEGE]["calendar"] = calendar


func _begin(state: CampaignState) -> SimRunner:
	if not NativeBridge.available():
		return null
	assert_true(CampaignBattle.begin(state, false))
	_generation += 1
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	var taken := runner.begin_defense(state, _generation)
	assert_true(taken, SimRoute.refusal(world, true))
	return runner if taken else null


func _run(runner: SimRunner, ticks: int) -> void:
	for _i in ceili(ticks / 20.0):
		runner.start(20)
		runner.collect()
	assert_eq(runner.live.stopped, "")


func _leave(runner: SimRunner) -> void:
	var world := runner.world
	var fort := world.siege.fortress
	for gate in fort.all_gates:
		var west := fort.center(gate).x < world.siege.keep.point.x
		if west and gate.gate and gate.hp > 0 and not gate.leaves_open:
			runner.queue_command(
				SiegeCommand.create(world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and not squad.routed:
			ids.append(squad.id)
	if not ids.is_empty():
		runner.queue_command(
			MoveCommand.create(world.tick + 1, ids, world.siege.scripted.exit_point)
		)
