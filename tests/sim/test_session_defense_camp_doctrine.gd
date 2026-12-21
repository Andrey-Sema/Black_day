extends TestCase
## A paid doctrine changes the next camp purchase cap, not its inherited layout.
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Player = preload("res://tools/act1_play.gd")
const Proof = preload("res://tools/act1_defense_replay.gd")
const WHITE := "res://tests/sim/fixtures/white_mill_d4_morning.json"
const TENT_CAP := 7


func _paid_doctrine(db: GameDB) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(WHITE), db, false, true)
	if state == null or state.day != 4 or Doctrine.rank(state.doctrine, "lies") != 3:
		fail("The White Mill fourth morning must reopen with its actual camp and doctrines")
		return null
	for _step in 2:
		var cost := Doctrine.next_cost(db.rules.doctrine, state.doctrine, "lies")
		while state.mana < cost:
			if not state.stock("mana").is_empty():
				fail("Pay for the remaining crystals through the actual market")
				return null
		if not Doctrine.buy(state, db, "lies").is_empty():
			fail("Buy the authored Bribed carpenters rank")
			return null
	assert_eq(Doctrine.rank(state.doctrine, "lies"), 5)
	assert_empty(state.audit())
	StoryBot.prepare(db, state, true)
	if not CampaignBattle.begin(state, false):
		fail("The fourth day must start normally")
		return null
	return state


func test_camp_cap_only_limits_new_tents_and_keeps_inherited_layout() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _paid_doctrine(db)
	if state == null:
		return
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var rules := db.rules.camp
	var before: Array[Dictionary] = world.camp.tents.duplicate(true)
	var base := rules.tent_cap[world.commander.difficulty]
	var cap := base - Doctrine.amount(world.supplies.doctrine, "camp_tents")
	assert_eq(cap, 1)
	assert_true(before.size() > cap, "The genuine morning has two surviving bought tents")
	assert_eq(int(Director.inputs(world)[TENT_CAP]), cap)
	var runner := SimRunner.new(world, false)
	const GEN := 45357
	if not runner.begin_defense(state, GEN):
		fail("Existing tents above the new purchase cap must still admit on C++")
		return
	runner.start(1)
	runner.collect()
	assert_eq(world.cpp_ticks, 1)
	var pitched := 0
	for machine in world.siege.machines:
		pitched += int(machine.profile.id == &"tent")
	assert_eq(pitched, before.size(), "Do not drop either inherited tent or buy an extra one")
	var player := Player.new(db)
	var failure := player._run(
		runner, world.siege.assault_end + Player.SLACK_TICKS, null, null, null
	)
	assert_true(failure.is_empty(), failure)
	if not failure.is_empty():
		return
	assert_eq(world.cpp_ticks, world.tick)
	assert_empty(world.validate())
	var receipt: Dictionary = runner.live.owner._native.call(&"receipt", GEN, world.tick)
	var tents: PackedInt64Array = receipt["tents"]
	assert_eq(tents.size(), before.size() * 3)
	if tents.size() == before.size() * 3:
		for i in before.size():
			var previous := before[i]
			assert_eq(tents[i * 3], EnemyCamp.BRANCHES.find(StringName(str(previous["branch"]))))
			assert_eq(tents[i * 3 + 1], DataConvert.to_int(previous["level"]))
			assert_eq(tents[i * 3 + 2], DataConvert.to_int(previous["spent"]))
	var replay_error := Proof.verify(state, source, world, GEN + 1)
	assert_true(replay_error.is_empty(), replay_error)
	assert_true(runner.live.settle(state, world))
	assert_empty(state.audit())
