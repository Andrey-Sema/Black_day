extends TestCase
## Real prepared Salt Road Day 1 earns the damaged keep carried into Day 2.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const SNAPSHOT_KEEP_HP := 9


func _parents(db: GameDB, id: String) -> PackedStringArray:
	var route := PackedStringArray()
	while id != db.story.start:
		var parent := ""
		for prior: String in db.story.order:
			if id in db.story.next_after(prior):
				parent = prior
				break
		if parent.is_empty() or parent in route:
			break
		route.insert(0, parent)
		id = parent
	return route


func _play(db: GameDB, state: CampaignState, generation: int, require_damage: bool) -> SimRunner:
	if not CampaignBattle.begin(state, false):
		fail("Salt Road did not begin")
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var cap := world.siege.keep.max_hp
	var start_hp := world.siege.keep.hp
	var runner := SimRunner.new(world, false)
	if start_hp <= 0 or start_hp > cap or (require_damage and start_hp == cap):
		fail("Salt Road Day %d did not start with the expected keep HP" % state.day)
		return null
	if not runner.begin_defense(state, generation):
		fail("Salt Road Day %d on C++: %s" % [state.day, SimRoute.refusal(world, true)])
		return null
	var snapshot := runner.live.owner.snapshot()
	if snapshot.size() <= SNAPSHOT_KEEP_HP:
		fail("Salt Road owner did not publish its initial keep HP")
		return null
	assert_eq(snapshot[SNAPSHOT_KEEP_HP], start_hp)
	var limit := world.siege.assault_end + 300
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < limit:
		var old_tick := world.tick
		runner.start(100)
		runner.collect()
		if (
			world.cpp_failed
			or not runner.live.stopped.is_empty()
			or world.tick <= old_tick
			or world.cpp_ticks != world.tick
			or world.siege.keep.hp < 0
			or world.siege.keep.hp > cap
		):
			fail(
				(
					"Salt Road Day %d owner stopped at tick %d (%s) or published keep HP %d"
					% [state.day, world.tick, runner.live.stopped, world.siege.keep.hp]
				)
			)
			return null
	assert_true(world.validate().is_empty())
	assert_true(world.tick > 100)
	assert_true(runner.live.winner in [0, 1])
	return runner


func test_damaged_keep_replays_and_settles_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := StoryProfile.new()
	story.completed = _parents(db, "salt_road")
	story.prepare(db, "salt_road")
	StoryBot.prepare(db, story.battle)
	var first := _play(db, story.battle, 62500, false)
	if (
		first == null
		or first.live.winner != 0
		or not first.live.settle(story.battle, first.world)
		or CampaignBattle.raid_due(story.battle)
		or not story.battle.advance()
		or story.battle.day != 2
	):
		fail("Salt Road did not earn its second morning")
		return
	StoryBot.prepare(db, story.battle)
	# The lean enemy never reached the keep: take the masonry a harder day would.
	story.battle.fort["keep_hp"] = DataConvert.to_int(story.battle.fort["keep_hp"]) / 2
	var reload := StoryCodec.decode(StoryCodec.encode(story), db)
	if reload == null:
		fail("Salt Road damaged keep snapshot could not reload")
		return
	var played := _play(db, story.battle, 62501, true)
	var replay := _play(db, reload.battle, 62502, true)
	if played == null or replay == null:
		return
	var proof := Proof.claim(played.world)
	assert_true(proof.begins_with(Proof.DEFENSE_DOMAIN))
	assert_eq(Proof.claim(replay.world), proof)
	var session := played.live.owner
	var receipt: Dictionary = session._native.call(&"receipt", session._generation, session._tick)
	assert_eq(receipt.get("keep_hp"), played.world.siege.keep.hp)
	assert_eq(receipt.get("keep_max_hp"), played.world.siege.keep.max_hp)
	assert_true(played.live.settle(story.battle, played.world))
	assert_true(replay.live.settle(reload.battle, replay.world))
	if played.live.winner == 0:
		assert_eq(story.battle.phase, CampaignState.Phase.NIGHT)
		assert_eq(story.battle.fort.get("keep_hp"), DoctrineDrill.plain_keep_hp(played.world))
	else:
		assert_eq(story.battle.phase, CampaignState.Phase.DEFEAT)
	assert_eq(StoryCodec.encode(story), StoryCodec.encode(reload))


func test_reject_receipt_with_invalid_keep_hp_or_capacity() -> void:
	var db := Lean.load_db()
	var story := StoryProfile.new()
	story.prepare(db, "raven_keep")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))
	var cap := world.siege.keep.max_hp
	assert_true(not Day._fort(world, {"keep_hp": cap}))
	assert_true(not Day._fort(world, {"keep_hp": -1, "keep_max_hp": cap}))
	assert_true(not Day._fort(world, {"keep_hp": cap + 1, "keep_max_hp": cap}))
	assert_true(not Day._fort(world, {"keep_hp": cap, "keep_max_hp": cap + 1}))
	assert_eq(world.siege.keep.hp, cap)
