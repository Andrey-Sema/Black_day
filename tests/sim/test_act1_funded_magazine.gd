extends TestCase
## Actual Bellfoundry second morning: day one's native receipt destroyed the warehouse;
## funded default preparation left 11 physical buildings and bought powder, not the store.

const Play = preload("res://tools/act1_play.gd")
const BELL := "res://tests/sim/fixtures/bellfoundry_d2_funded_prepared.json"


func test_only_funded_day_two_rebuilds_the_magazine_once() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var signed := FileAccess.get_file_as_string(BELL)
	var state := CampaignCodec.decode(signed, db)
	if state == null or state.day != 2 or state.ledger.test_daily_amount(2) != 5000:
		fail("the actual funded morning must load")
		return
	var player := Play.new(db)
	var gold := state.gold
	var cost := state.building_price("warehouse")
	var entries := state.ledger.entries.size()
	var unchanged := CampaignCodec.encode(state)
	assert_false(player._rebuild_funded_magazine(state))
	assert_eq(CampaignCodec.encode(state), unchanged, "ordinary tool buys nothing")
	var before := CampaignCodec.decode(signed, db)
	assert_true(CampaignBattle.begin(before, false))
	var old := BattleSetup.from_replay(db, CampaignBattle.scenario(before, db))
	assert_false(SimRunner.new(old, false).begin_defense(before, 5171))
	player.test_daily_gold = true
	assert_true(player._rebuild_funded_magazine(state))
	assert_eq(state.gold, gold - cost)
	assert_eq(state.ledger.entries.size(), entries + 1)
	assert_eq(state.ledger.entries[entries], {"day": 2, "reason": "build", "amount": -cost})
	assert_eq(state.ledger.test_daily_amount(2), 5000)
	assert_empty(state.audit())
	assert_false(player._rebuild_funded_magazine(state), "the same store is never charged twice")
	assert_eq(state.gold, gold - cost)
	_native_day(db, state)


func _native_day(db: GameDB, state: CampaignState) -> void:
	if not CampaignBattle.begin(state, false):
		fail("the rebuilt day must open")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 5172):
		fail("the funded rebuild must restore native admission")
		return
	runner.start(1)
	runner.collect()
	assert_eq(world.cpp_ticks, 1)
	assert_eq(world.siege.powder_hp, roundi(db.siege.number("powder_hp")))
	assert_eq(runner.live.stopped, "")
	assert_empty(world.validate())
