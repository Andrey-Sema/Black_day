extends TestCase
## The C++ script's clock and one-detachment-per-side rule survive an idle pulse and replay.

const Proof = preload("res://src/core/siege_proof.gd")
const GENERATION: int = 71316


func test_future_columns_and_same_side_cooldown_survive_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.story.nodes["gang_hunt"]["calendar"] = [
		{
			"day": 1,
			"clock": 60,
			"vanguard": 0,
			"crowd": 100,
			"goal": "rout",
			"marches":
			[
				{"at": 3, "from": "east", "kind": "swordsman", "men": 8},
				{"at": 3, "from": "east", "kind": "militia", "men": 8},
				{"at": 3, "from": "north", "kind": "archer", "men": 8},
				{"at": 8, "from": "south", "kind": "pikeman", "men": 8},
			]
		},
	]
	var profile := StoryProfile.new()
	assert_true(profile.decline(db.story, "bruno_drill"))
	var state := profile.prepare(db, "gang_hunt")
	if state == null or not CampaignBattle.begin(state, false):
		fail("the scripted campaign battle did not start")
		return
	var source := CampaignBattle.scenario(state, db)
	var first := _begin(state, db, source)
	if first == null:
		return
	_advance(first, 59)
	assert_eq(_attackers(first), PackedStringArray())
	assert_eq(first.live.winner, SimWorld.NO_WINNER, "future columns prevent an early victory")
	_advance(first, 60)
	assert_eq(_attackers(first), PackedStringArray(["swordsman", "archer"]))
	_advance(first, 119)
	assert_eq(_attackers(first), PackedStringArray(["swordsman", "archer"]))

	var saved := Proof.claim(first.world)
	assert_false(saved.is_empty())
	var reopened := _begin(state, db, source)
	if reopened == null:
		return
	assert_true(reopened.live.restore(reopened.world, 119, [], saved))
	assert_eq(reopened.live.owner.snapshot(), first.live.owner.snapshot())
	for runner: SimRunner in [first, reopened]:
		_advance(runner, 120)
		assert_eq(_attackers(runner), PackedStringArray(["swordsman", "archer", "militia"]))
		_advance(runner, 165)
		assert_eq(
			_attackers(runner), PackedStringArray(["swordsman", "archer", "militia", "pikeman"])
		)
	assert_eq(reopened.live.owner.snapshot(), first.live.owner.snapshot())


func _begin(state: CampaignState, db: GameDB, source: Replay) -> SimRunner:
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GENERATION):
		fail("scripted battle refused: %s" % SimRoute.refusal(world, true))
		return null
	return runner


func _advance(runner: SimRunner, tick: int) -> void:
	while runner.world.tick < tick:
		runner.start(mini(20, tick - runner.world.tick))
		runner.collect()
		if runner.last_tick_count == 0:
			break
	assert_eq(runner.world.tick, tick)
	assert_eq(runner.world.cpp_ticks, tick)
	assert_eq(runner.live.stopped, "")


func _attackers(runner: SimRunner) -> PackedStringArray:
	var types := PackedStringArray()
	for squad: SimSquad in runner.world.squads:
		if squad.team == 1:
			types.append(String(squad.def.id))
	return types
