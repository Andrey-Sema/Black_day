extends TestCase
## The author's test mode (docs/TEST_MODE.md): TestCommand on the C++ owner, the campaign's
## powers between battles, and the way back into an ordinary settlement and save.

const Live = preload("res://src/core/siege_live.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const KIND := TestCommand.Kind
const SIDE := TestCommand.Front

var db: GameDB
var _given: Array[TestCommand] = []


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_every_chapter_opens_and_its_first_battle_takes_test_orders() -> void:
	if not NativeBridge.enabled:
		return
	for id in db.story.order:
		var state := _morning(id)
		if state == null:
			fail("%s does not open" % id)
			continue
		var fight := _battle(state)
		if fight.is_empty():
			fail("%s has no C++ battle" % id)
			continue
		var live: Live = fight[0]
		var world: SimWorld = fight[1]
		assert_true(_order(live, world, KIND.GUARD, 1), "%s: guard" % id)
		assert_true(_run(live, world, 3), "%s runs on" % id)


func test_enemy_gold_joins_the_purse_and_a_column_marches_on_every_wall() -> void:
	if not NativeBridge.enabled:
		return
	var state := _morning("white_mill")
	var fight := _battle(state)
	var live: Live = fight[0]
	var world: SimWorld = fight[1]
	assert_true(_run(live, world, 2))
	var budget := world.commander.budget
	assert_true(_order(live, world, KIND.ENEMY_GOLD, 7000))
	assert_true(_run(live, world, 1))
	var waiting := world.commander.wave_count - world.commander.waves
	var now := 7000 / (waiting + 1)
	assert_eq(world.commander.budget, budget + 7000 - now, "the next waves share the rest")
	for side: int in SIDE.values():
		var before := _enemies(world)
		assert_true(_order(live, world, KIND.STRIKE, 6000, side), "side %d" % side)
		assert_true(_run(live, world, 1), "side %d" % side)
		assert_true(_enemies(world) > before, "side %d brings men" % side)
	assert_true(_run(live, world, 400), "and the battle goes on")


func test_a_fortune_marches_in_by_detachments_and_never_stops_the_battle() -> void:
	if not NativeBridge.enabled:
		return
	var fight := _battle(_morning("white_mill"))
	var live: Live = fight[0]
	var world: SimWorld = fight[1]
	assert_true(_order(live, world, KIND.ENEMY_GOLD, TestCommand.MOST_GOLD))
	assert_true(_order(live, world, KIND.STRIKE, TestCommand.MOST_GOLD, SIDE.NORTH))
	assert_true(_run(live, world, 1))
	var first := _enemies(world)
	assert_true(_run(live, world, 600), live.stopped)
	assert_true(_enemies(world) > first, "more detachments follow")


## The author's report of 24.12.2026: however much gold the enemy got, the first wave came as
## it was. A gift before the battle and a gift during a wave both bring men to that wave.
func test_a_gift_brings_men_to_the_very_first_wave() -> void:
	if not NativeBridge.enabled:
		return
	var plain := _battle(_morning("white_mill"))
	var rich := _battle(_morning("white_mill"))
	var late := _battle(_morning("white_mill"))
	var men: Array[int] = []
	for fight: Array in [plain, rich, late]:
		var live: Live = fight[0]
		var world: SimWorld = fight[1]
		if fight == rich:
			assert_true(_order(live, world, KIND.ENEMY_GOLD, 60000))
		assert_true(_run(live, world, 100))
		assert_eq(world.commander.waves, 1)
		if fight == late:
			assert_true(_order(live, world, KIND.ENEMY_GOLD, 60000))
		assert_true(_run(live, world, 400), live.stopped)
		assert_eq(world.commander.waves, 1, "still the first wave")
		men.append(_enemies(world))
	assert_true(men[1] > men[0] + 100, "given in the morning: %s" % [men])
	assert_true(men[2] > men[0] + 100, "given during the wave: %s" % [men])


func test_repair_guard_and_outcomes() -> void:
	if not NativeBridge.enabled:
		return
	var state := _morning("white_mill")
	var fight := _battle(state)
	var live: Live = fight[0]
	var world: SimWorld = fight[1]
	assert_true(_order(live, world, KIND.GUARD, 1))
	assert_true(_order(live, world, KIND.STRIKE, 20000, SIDE.WEST))
	var mine := _soldiers(world)
	assert_true(_run(live, world, 1200), live.stopped)
	assert_eq(_soldiers(world), mine, "nobody of mine may fall")
	assert_true(_order(live, world, KIND.SLAY))
	assert_true(_run(live, world, 1))
	assert_eq(_enemies(world), 0)
	assert_true(_order(live, world, KIND.PURSE, 3000))
	assert_true(_order(live, world, KIND.WIN))
	assert_true(_run(live, world, 5), live.stopped)
	assert_eq(live.winner, 0)
	var gold := state.gold
	assert_true(live.settle(state, world), "an ordinary settlement")
	assert_true(state.gold >= gold + 3000, "with the gift in the treasury")
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	assert_empty(state.audit())
	assert_false(state.verified)


func test_an_assault_is_won_and_lost_on_request() -> void:
	if not NativeBridge.enabled:
		return
	for kind: TestCommand.Kind in [KIND.WIN, KIND.LOSE]:
		var state := _morning(_assault_scene())
		var fight := _battle(state)
		var live: Live = fight[0]
		var world: SimWorld = fight[1]
		assert_true(_run(live, world, 2))
		assert_false(_order(live, world, KIND.STRIKE, 5000), "nobody would spend it")
		var left := world.assault_player.gold_left()
		assert_true(_order(live, world, KIND.PURSE, 2000))
		assert_true(_run(live, world, 1))
		assert_eq(world.assault_player.gold_left(), left + 2000, "spent in the battle")
		assert_true(_order(live, world, kind))
		assert_true(_run(live, world, 3), live.stopped)
		assert_eq(live.winner, 1 if kind == KIND.WIN else 0)
		assert_true(live.settle(state, world))
		assert_empty(state.audit())


func test_a_saved_battle_replays_the_test_orders() -> void:
	if not NativeBridge.enabled:
		return
	var state := _morning("white_mill")
	var text := CampaignCodec.encode(state)
	_given.clear()
	var fight := _battle(state)
	var live: Live = fight[0]
	var world: SimWorld = fight[1]
	assert_true(_order(live, world, KIND.STRIKE, 8000, SIDE.SOUTH))
	assert_true(_run(live, world, 60))
	assert_true(_order(live, world, KIND.PURSE, 1500))
	assert_true(_order(live, world, KIND.REPAIR))
	assert_true(_run(live, world, 60))
	var again := CampaignCodec.decode(text, db, true)
	assert_true(CampaignBattle.begin(again, false))
	var copy := BattleSetup.from_replay(db, CampaignBattle.scenario(again, db))
	var other := Live.new()
	assert_true(other.open(copy, again, 2, true))
	var orders: Array[SimCommand] = []
	for order in _given:
		var raw := order.to_dict()
		var twin := SimCommand.from_dict(raw)
		twin.queued_at = order.queued_at
		twin.queued_order = order.queued_order
		orders.append(twin)
	assert_eq(orders.size(), 3)
	assert_true(other.restore(copy, world.tick, orders, Proof.claim(world)))


func test_an_honest_battle_refuses_every_test_order() -> void:
	if not NativeBridge.enabled:
		return
	var profile := StoryProfile.new()
	profile.completed = TrialPowers.predecessors(db.story, "white_mill")
	var state := profile.prepare(db, "white_mill")
	var fight := _battle(state)
	var live: Live = fight[0]
	var world: SimWorld = fight[1]
	for kind: TestCommand.Kind in KIND.values():
		assert_false(_order(live, world, kind, 1), "kind %d" % kind)
	assert_eq(TrialPowers.apply(state, "trial_gold", 500), "")
	assert_true(state.verified)


func test_mornings_give_gold_stocks_and_free_nights() -> void:
	var state := _morning("white_mill")
	var gold := state.gold
	assert_eq(TrialPowers.apply(state, "trial_gold", 4000), "Test mode: +4000 gold.")
	assert_eq(state.gold, gold + 4000)
	TrialPowers.apply(state, "trial_gold", TestCommand.MOST_GOLD)
	assert_eq(state.gold, state.gold_limit(), "up to the treasury's ceiling")
	TrialPowers.apply(state, "trial_stocks", 0)
	assert_eq([state.powder, state.mana], [state.powder_cap(), state.mana_cap()])
	var fit := DataConvert.to_int(state.roster[0]["fit"]) - 2
	state.roster[0]["fit"] = fit
	state.roster[0]["wounded"] = [2, 3]
	TrialPowers.apply(state, "trial_heal", 0)
	assert_eq(DataConvert.to_int(state.roster[0]["fit"]), fit + 2)
	TrialPowers.apply(state, "trial_skip", 0)
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	TrialPowers.apply(state, "trial_skip", 0)
	assert_true(state.raided, "no raid tonight")
	assert_true(state.advance())
	assert_eq(state.day, 2)
	assert_empty(state.audit())
	assert_false(state.verified)
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db) != null)


## A skipped day left no news of yesterday, and the C++ owner refused every morning after it.
func test_the_morning_after_a_skipped_day_runs_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _morning("white_mill")
	for i in 2:
		TrialPowers.apply(state, "trial_skip", 0)
	assert_true(state.advance())
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(SimRunner.new(world, false).begin_defense(state, 9), SiegeRefusal.text())


func _morning(id: String) -> CampaignState:
	var profile := TrialPowers.open_scene(db, id, "test_mode")
	if profile == null:
		return null
	CampaignLedger.mark_trial(profile.battle)
	return profile.battle


func _assault_scene() -> String:
	for id in db.story.order:
		var state := _morning(id)
		if state != null and state.story_assault:
			return id
	return ""


## [Live, SimWorld] of the day's battle, or [] when the core refuses it.
func _battle(state: CampaignState) -> Array:
	if state == null or not CampaignBattle.begin(state, false):
		return []
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var live := Live.new()
	return [live, world] if live.open(world, state, 1, not state.story_assault) else []


func _order(live: Live, world: SimWorld, kind: int, amount := 0, side: int = 0) -> bool:
	var order := TestCommand.create(
		world.tick + 1, kind as TestCommand.Kind, amount, side as TestCommand.Front
	)
	if not live.queue(world, order):
		return false
	_given.append(order)
	return true


func _run(live: Live, world: SimWorld, ticks: int) -> bool:
	for i in ticks:
		if live.winner != SimWorld.NO_WINNER:
			return true
		if not live.advance(world):
			return false
		if i % 16 == 15 or i == ticks - 1 or live.winner != SimWorld.NO_WINNER:
			var events: Array[SimEvent] = []
			if not live.present(world, events, true):
				return false
	return true


func _enemies(world: SimWorld) -> int:
	return world.units.filter(func(u: SimUnit) -> bool: return u.team == 1 and u.hp > 0).size()


func _soldiers(world: SimWorld) -> int:
	return world.units.filter(func(u: SimUnit) -> bool: return u.team == 0 and u.hp > 0).size()
