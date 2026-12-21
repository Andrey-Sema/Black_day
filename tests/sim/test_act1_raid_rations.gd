extends TestCase
## Earned after the funded Bellfoundry d4 defense lost its market and warehouse. The
## Bell night is a signed true stage; neither hunger nor gold is injected into the fixture.

const Rations = preload("res://tools/act1_raid_rations.gd")
const Play = preload("res://tools/act1_play.gd")
const BELL := "res://tests/sim/fixtures/bellfoundry_d4_funded_hungry_night.json"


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
	var original_gold := state.gold
	var market := state.building_price("market")
	var meal := TownLife.food_cost(state)
	var old_fort := state.fort.duplicate(true)
	var rows := state.ledger.entries.size()
	var unchanged := CampaignCodec.encode(state)
	assert_false(Rations.prepare(db, state, false))
	assert_eq(CampaignCodec.encode(state), unchanged)
	_refuses_without_food(db, content)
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


func _refuses_without_food(db: GameDB, signed: String) -> void:
	var old := CampaignCodec.decode(signed, db, false, true)
	assert_true(CampaignBattle.begin(old, true))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(old, db))
	assert_true(w.supplies.hungry)
	assert_false(SimRunner.new(w, false).begin_defense(old, 5107))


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
