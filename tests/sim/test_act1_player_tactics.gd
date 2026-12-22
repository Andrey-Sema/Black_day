extends TestCase
## The price, receipts and geometry belong to the ordinary campaign, not a cheat budget.

const CLI = preload("res://tools/act1_cpp.gd")
const Purchase = preload("res://tools/act1_battery_purchase.gd")
const Player = preload("res://tools/act1_play.gd")
const Screen = preload("res://tools/act1_hero_screen.gd")
const Proof = preload("res://tools/act1_defense_replay.gd")
const GEN := 75521


func test_paid_battery_covers_observed_machine_without_repeated_charges() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	state.build(db, "market")
	StoryBot.staff_smithy(db, state, db.rules.act1_bot.reserve_gold)
	var before := state.gold
	var fort := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(fort, state.fort)
	var gate := fort.fortress.segments[fort.fortress.gate_index]
	var point := fort.fortress.face(gate, 1, db.siege.machines[&"catapult"].reach)
	var goals: Array[Vector2] = [point]
	assert_true(Purchase.prepare(db, state, goals), "the ordinary verified morning can pay")
	assert_true(state.gold < before and state.gold >= db.rules.act1_bot.reserve_gold)
	var after := state.gold
	assert_false(Purchase.prepare(db, state, goals), "do not buy coverage twice")
	assert_eq(state.gold, after)
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db).verified)


func test_independent_scene_keeps_an_unaffordable_plan_out_of_the_ledger() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := Player.new(db)._story_from_predecessor("salt_road").prepare(db, "salt_road")
	state.pay("test_debit", state.gold)
	var before := CampaignCodec.encode(state)
	var empty: Array[Vector2] = []
	assert_false(Purchase.prepare(db, state, empty))
	assert_eq(CampaignCodec.encode(state), before)


func test_safely_recovering_hero_holds_until_healed_under_pressure() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var hero: SimSquad
	for squad in world.allied_squads(0):
		if squad.def.has_tag(&"hero"):
			hero = squad
			break
	assert_true(hero != null)
	if hero == null:
		return
	var policy := Screen.new()
	var man := hero.members[0]
	# A previously damaged hero who has just reached safety does not forget why he withdrew.
	policy.recovering[hero.id] = true
	man.hp = floori(man.max_hp * 0.70)
	policy.order(world)
	assert_true(policy.recovering.has(hero.id))
	man.hp = ceili(man.max_hp * 0.82)
	policy.order(world)
	assert_false(policy.recovering.has(hero.id))


func test_exposed_hero_returns_through_a_real_open_gate_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	StoryBot.prepare(db, state, true)
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var section := fort.gate_index - 3
	assert_eq(StoryBot.buy_tower(db, state, section, &"ballista", 0), "")
	var site := WallTowerWorks.platform_site(fort, section)
	for _i in 2:
		assert_eq(CampaignTowerAim.turn(state, db, SiegeCommand.AIM_LEFT, site, Vector2.INF), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("the real paid morning must decode and start")
		return
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("native owner refused the real morning")
		return
	_native_recall(runner, replay)
	assert_eq(Proof.verify(state, replay, w, GEN + 1), "")


func _native_recall(runner: SimRunner, replay: Replay) -> void:
	var w := runner.world
	var wall := w.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var hero := w.get_squad(10)
	var outside := Vector2(wall.x + 98.25, gate.center())
	var open := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, gate.index)
	var advance := MoveCommand.create(2, PackedInt32Array([hero.id]), outside)
	if not _issue(runner, replay, open, 1) or not _issue(runner, replay, advance, 240):
		return
	assert_true(hero.anchor.x > wall.x, "control walks the hero outside by a genuine order")
	var policy := Screen.new()
	while w.tick < 1600:
		var cmd := policy.order(w) as MoveCommand
		if cmd != null:
			var before := DataConvert.to_int(runner.live.owner.frame()["commands"])
			assert_true(cmd.point.x < wall.x and gate.passable())
			if not _issue(runner, replay, cmd, 1):
				return
			policy.accepted(cmd, w.tick)
			assert_eq(DataConvert.to_int(runner.live.owner.frame()["commands"]), before + 1)
			assert_eq(policy.protected_gate(), gate.index)
			runner.start(150)
			runner.collect()
			assert_true(hero.anchor.x < wall.x - 40 and hero.is_alive())
			assert_eq(w.cpp_ticks, w.tick)
			assert_empty(w.validate())
			policy.order(w)
			assert_eq(policy.protected_gate(), -1, "free the gate after the actual return")
			return
		runner.start(20)
		runner.collect()
	fail("the approach never triggered a native recall")


func _issue(runner: SimRunner, replay: Replay, cmd: SimCommand, ticks: int) -> bool:
	if not runner.queue_command(cmd):
		fail("native order refused: " + str(cmd.to_dict()))
		return false
	replay.record(cmd)
	runner.start(ticks)
	runner.collect()
	return runner.live.stopped.is_empty()


func test_untested_approaches_do_not_spend_a_fresh_garrison_budget() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	var before := CampaignCodec.encode(state)
	var no_observation: Array[Vector2] = []
	assert_false(Purchase.prepare(db, state, no_observation))
	assert_eq(CampaignCodec.encode(state), before)


func test_fieldcraft_preserves_salt_road_day_two_without_extra_gold() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Player.new(db)
	player.player_tactics = true
	player.assist = false
	player.max_days = 2
	var result := player.play("salt_road")
	assert_eq(result.result, "C++ through d2 (--max-days)")
	assert_eq(result.battles, 3)


func test_authored_tactical_assist_is_not_a_fieldcraft_run() -> void:
	var player := Player.new(GameDB.load_default(SimWorld.TICK_RATE))
	player.player_tactics = true
	player.tactical_assist = true
	player.test_daily_gold = true
	var flags := PackedStringArray(["--jobs=1"])
	assert_eq(
		CLI._validate_experiments(player, flags, 1, false, false),
		"--player-tactics and --tactical-assist are separate experiments; select one."
	)
	player.tactical_assist = false
	assert_eq(CLI._validate_experiments(player, flags, 1, false, false), "")
	player.test_daily_gold = false
	player.test_retry_gold = true
	player.assist = false
	assert_eq(CLI._validate_experiments(player, flags, 1, false, false), "")
