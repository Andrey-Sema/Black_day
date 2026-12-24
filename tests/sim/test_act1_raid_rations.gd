extends TestCase
## Earned after the funded Bellfoundry d4 defense lost its market and warehouse. The
## Bell night is a signed true stage; neither hunger nor gold is injected into the fixture.

const Rations = preload("res://tools/act1_raid_rations.gd")
const Play = preload("res://tools/act1_play.gd")
const BELL := "res://tests/sim/fixtures/bellfoundry_d4_funded_hungry_night.json"
const Hire = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const HUNGRY_GEN := 5107


class FedNight:
	extends Play

	var prepared_night := ""

	func _battle(
		state: CampaignState, raid: bool, scene: Play.Scene, report: Play.DayReport = null
	) -> String:
		prepared_night = CampaignCodec.encode(state)
		return super._battle(state, raid, scene, report)


func test_paid_preparation_feeds_the_native_night_once_and_keeps_the_path() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var content := FileAccess.get_file_as_string(BELL)
	var state := CampaignCodec.decode(content, db, false, true)
	if state == null:
		fail("the earned, signed Bell night must load")
		return
	assert_true(state.hungry)
	assert_eq(state.ledger.test_daily_amount(4), 5000)
	# Since 0.37.5 a meal alone no longer holds this night: four ordinary squads bought that
	# morning stand with the garrison.
	state.phase = CampaignState.Phase.MORNING
	for _squad in 4:
		assert_eq(state.hire(db, &"pikeman"), "")
	state.phase = CampaignState.Phase.NIGHT
	var original_gold := state.gold
	var market := state.building_price("market")
	var meal := TownLife.food_cost(state)
	var old_fort := state.fort.duplicate(true)
	var rows := state.ledger.entries.size()
	var unchanged := CampaignCodec.encode(state)
	assert_false(Rations.prepare(db, state, false))
	assert_eq(CampaignCodec.encode(state), unchanged)
	var scene := Play.Scene.new()
	var player := FedNight.new(db)
	player.test_daily_gold = true
	player.tactical_assist = true
	assert_eq(player._night_battle(state, scene), "")
	assert_eq(scene.battles, 1, "the whole raid was verified, replayed and settled on C++")
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	assert_empty(state.audit())
	assert_eq(scene.signed_raid_night, player.prepared_night, "retry holds the paid ledger")
	var prepared := CampaignCodec.decode(player.prepared_night, db, false, true)
	if prepared == null:
		fail("the actual paid night must stay loadable")
		return
	state = prepared
	assert_eq(state.gold, original_gold - market - meal)
	assert_eq(
		state.ledger.entries.slice(rows),
		[
			{"day": 4, "reason": "build", "amount": -market},
			{"day": 4, "reason": "food", "amount": -meal},
		]
	)
	assert_eq(state.ledger.test_daily_amount(4), 5000)
	assert_eq(state.building_count("warehouse"), 0)
	assert_false(state.hungry)
	assert_empty(state.audit())
	_check_plot_only(old_fort, state.fort)
	var paid := CampaignCodec.encode(state)
	assert_false(Rations.prepare(db, state, true))
	assert_eq(CampaignCodec.encode(state), paid)


## The same earned night can also fight without buying a meal. Its existing garrison
## and a paid in-battle hire receive the same ordinary hunger penalties.
func test_hungry_raid_keeps_its_garrison_penalties_and_paid_hire_on_native() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var content := FileAccess.get_file_as_string(BELL)
	var state := CampaignCodec.decode(content, db, false, true)
	if state == null or not CampaignBattle.begin(state, true):
		fail("the earned hungry night did not begin")
		return
	var fed := _fed_control(db, content)
	if fed == null:
		return
	var source := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, source)
	assert_true(w.supplies.hungry)
	assert_eq(w.commander.camp_day, 1, "a night raid is not a new morning")
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, HUNGRY_GEN):
		fail("the genuine hungry raid did not admit its signed garrison drill")
		return
	if not _check_initial_drill(w, fed) or not _hire_hungry(db, state, source, runner, fed):
		return
	_finish_hungry(db, state, source, runner)


func _check_initial_drill(w: SimWorld, fed: SimWorld) -> bool:
	# The autonomous castle guard is installed before the campaign garrison.
	var hungry_guard := w.get_squad(1)
	var fed_guard := fed.get_squad(1)
	if hungry_guard == null or fed_guard == null:
		fail("Both variants must deploy the autonomous guard")
		return false
	assert_true(hungry_guard.autonomous_guard)
	assert_true(fed_guard.autonomous_guard)
	if hungry_guard.drill == null or fed_guard.drill == null:
		fail("Both autonomous guards must have their normal side drill")
		return false
	assert_eq(hungry_guard.drill.damage_percent, fed_guard.drill.damage_percent)
	assert_eq(hungry_guard.drill.guard_percent, fed_guard.drill.guard_percent)
	assert_eq(hungry_guard.drill.resolve, fed_guard.drill.resolve)
	const CAPTAIN_ROSTER := 10
	var hungry_id: int = w.supplies.deployment.get(CAPTAIN_ROSTER, -1)
	var fed_id: int = fed.supplies.deployment.get(CAPTAIN_ROSTER, -1)
	var hungry_captain := w.get_squad(hungry_id)
	var fed_captain := fed.get_squad(fed_id)
	if hungry_captain == null or fed_captain == null:
		fail("Both variants must deploy the same persistent campaign captain")
		return false
	assert_eq(hungry_captain.def.id, &"captain")
	assert_false(hungry_captain.autonomous_guard)
	_check_hungry_drill(w, hungry_captain, fed_captain)
	return true


func _fed_control(db: GameDB, content: String) -> SimWorld:
	var fed := CampaignCodec.decode(content, db, false, true)
	if fed == null or not fed.build(db, "market").is_empty() or TownLife.feed(fed) <= 0:
		fail("the unchanged comparison night could not pay the ordinary ration bill")
		return null
	if fed.hungry or not CampaignBattle.begin(fed, true):
		fail("the paid comparison must take the same scheduled raid")
		return null
	return BattleSetup.from_replay(db, CampaignBattle.scenario(fed, db))


func _hire_hungry(
	db: GameDB, state: CampaignState, source: Replay, runner: SimRunner, fed: SimWorld
) -> bool:
	var w := runner.world
	var kinds := Hire.offers(w)
	if kinds.is_empty():
		fail("the unchanged raid must have a genuine hire offer")
		return false
	var kind: StringName = kinds[0]
	var price := w.supplies.raid_price(kind)
	assert_false(runner.queue_command(RaidHireCommand.create(1, kind, price + 1)))
	var order := RaidHireCommand.create(1, kind, price)
	if not runner.queue_command(order):
		fail("the ordinary priced raid hire was not taken")
		return false
	source.record(order)
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_eq(w.supplies.raid_spent(), price)
	if w.supplies.raid_squads.size() != 1:
		fail("the accepted native hire was not projected")
		return false
	var shape := fed.spawn_squad(kind, 0, fed.bounds.get_center(), Vector2.RIGHT)
	if shape == null:
		fail("the normal hire needs an ordinary comparison squad")
		return false
	BattleSupplies.drill_garrison(fed, shape)
	_check_hungry_drill(w, w.get_squad(w.supplies.raid_squads[0]), shape)
	_check_save(db, state, source, runner)
	return true


func _check_save(db: GameDB, state: CampaignState, source: Replay, runner: SimRunner) -> void:
	const SLOT := "native_hungry_raid"
	var path := BattleSave.story_path(SLOT)
	var error := BattleSave.write(
		runner.world, source, 0, CampaignCodec.encode(state), "", path, SLOT
	)
	assert_eq(error, OK)
	if error != OK:
		return
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	if saved == null:
		fail("the normal save did not reopen")
		return
	var restored := CampaignCodec.decode(saved.campaign, db, true)
	var w := BattleSetup.from_replay(db, saved.replay)
	var resumed := SimRunner.new(w, false)
	if restored == null or not resumed.begin_defense(restored, HUNGRY_GEN + 1):
		fail("Continue did not reopen the hungry native raid")
		return
	assert_true(
		resumed.live.restore(
			w, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	)
	assert_eq(w.cpp_ticks, saved.tick)
	assert_true(w.supplies.hungry)
	assert_eq(w.supplies.raid_spent(), runner.world.supplies.raid_spent())
	assert_empty(w.validate())
	var original := runner.live.owner.snapshot()
	assert_true(resumed.live.owner.snapshot().slice(2) == original.slice(2))


func _check_hungry_drill(w: SimWorld, squad: SimSquad, fed: SimSquad) -> void:
	if squad == null or squad.drill == null or fed == null:
		fail("a hungry defender must receive its starting drill")
		return
	assert_eq(squad.def.id, fed.def.id)
	var ordinary := fed.drill if fed.drill != null else SquadDrill.new()
	var penalty := w.db.rules.town.hunger_percent
	assert_eq(squad.drill.damage_percent, ordinary.damage_percent - penalty)
	assert_eq(squad.drill.guard_percent, ordinary.guard_percent - penalty)
	assert_eq(squad.drill.resolve, ordinary.resolve - squad.def.morale * penalty / 100)


func _finish_hungry(db: GameDB, state: CampaignState, source: Replay, runner: SimRunner) -> void:
	var w := runner.world
	var play := Play.new(db)
	assert_eq(play._run(runner, w.siege.assault_end + Play.SLACK_TICKS, null, null, null), "")
	assert_eq(play._verify(state, source, w), "")
	assert_true(runner.live.settle(state, w))
	assert_true(state.hungry)
	assert_eq(state.building_count("market"), 0)
	assert_empty(state.audit())


func _check_plot_only(old: Dictionary, paid: Dictionary) -> void:
	var old_rows: Array = old["buildings"]
	var paid_rows: Array = paid["buildings"]
	assert_eq(paid_rows.size(), old_rows.size() + 1)
	assert_eq(_canonical(paid_rows.slice(0, old_rows.size())), _canonical(old_rows))
	assert_eq(paid_rows.back()["kind"], "market")
	var normalized := paid.duplicate(true)
	normalized["buildings"] = old_rows
	assert_eq(_canonical(normalized), _canonical(old), "no keep, wall, gate or warehouse change")


func _canonical(value: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(value))
