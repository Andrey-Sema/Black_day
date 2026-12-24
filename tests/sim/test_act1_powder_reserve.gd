extends TestCase
## Exact earned reinforced Bell morning: isolated legal reserve purchases on rank-one stock.

const Reserve = preload("res://tools/act1_powder_reserve.gd")
const MORNING := "res://tests/sim/fixtures/bellfoundry_d4_funded_stock_morning.json"
const UNFUNDED := "res://tests/sim/fixtures/bellfoundry_d4_before_test_dawn.json"
const MORNING_SHA := "4256439805e4725de80f5231ec88cca7fd95762d93b556d648d5e313bbfc2a8b"
const UNFUNDED_SHA := "950ec41dc1c98719543adfde13c87c7a5f15da375ef6508d01db46144e938d58"


func test_funded_reserve_fills_an_admitted_morning_once_with_owned_gold() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var signed := FileAccess.get_file_as_string(MORNING)
	assert_eq(signed.sha256_text(), MORNING_SHA)
	var state := CampaignCodec.decode(signed, db)
	if state == null:
		fail("The earned signed Bell morning did not load.")
		return
	assert_eq(state.stock_price("powder"), 42)
	assert_eq(state.powder_shipment(), 140)
	assert_eq(state.powder, 150)
	assert_eq(state.gold, 4269)
	assert_eq(state.powder_cap(), 1500)
	var rows := state.ledger.entries.size()
	var canonical := CampaignCodec.encode(state)
	var expected := _assert_classic_normalization(signed, canonical)
	assert_eq(state.enemy_tactics, 0)
	assert_eq(Reserve.prepare(db, state, false), 0)
	assert_eq(CampaignCodec.encode(state), canonical)
	assert_eq(Reserve.prepare(db, state, true), 420)
	assert_eq(state.gold, 3849)
	assert_eq(state.powder, 1500)
	assert_eq(state.ledger.test_daily_amount(4), 5000)
	assert_empty(state.audit())
	var appended := state.ledger.entries.slice(rows)
	assert_eq(appended.size(), 10)
	for row: Dictionary in appended:
		assert_eq(row, {"day": 4, "reason": "stock", "amount": -42})
	var stocked := CampaignCodec.encode(state)
	expected["gold"] = 3849.0
	expected["powder"] = 1500.0
	var expected_ledger: Array = expected["ledger"]
	for ignored in 10:
		expected_ledger.append([4.0, "stock", -42.0])
	var paid := DataConvert.parse_json(stocked) as Dictionary
	assert_eq(
		JSON.stringify(paid["state"]),
		JSON.stringify(expected),
		"the ten ordinary purchases are the only payload changes"
	)
	var restored := CampaignCodec.decode(stocked, db)
	assert_true(restored != null, "the ABI49 paid checkpoint is signed and loadable")
	if restored != null:
		assert_eq(CampaignCodec.encode(restored), stocked)
	assert_eq(Reserve.prepare(db, state, true), 0)
	assert_eq(CampaignCodec.encode(state), stocked, "already full incurs no double debit")


func test_unfunded_dawn_does_not_buy_a_test_reserve() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var signed := FileAccess.get_file_as_string(UNFUNDED)
	assert_eq(signed.sha256_text(), UNFUNDED_SHA)
	var state := CampaignCodec.decode(signed, db)
	if state == null:
		fail("The earned dawn before funding did not load.")
		return
	assert_eq(state.ledger.test_daily_amount(state.day), -1)
	var canonical := CampaignCodec.encode(state)
	_assert_classic_normalization(signed, canonical)
	assert_eq(state.enemy_tactics, 0)
	assert_eq(Reserve.prepare(db, state, true), 0)
	assert_eq(CampaignCodec.encode(state), canonical)


func test_reserving_the_raid_meal_prevents_partial_ammunition_spending() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(MORNING), db)
	if state == null:
		fail("The earned signed Bell morning did not load.")
		return
	var preserve := TownLife.food_cost(state) + state.building_price("market")
	# Model a prior expense via the ledger; this negative checks the quote, not battle.
	state.pay("upkeep", state.gold - (420 + preserve - 1))
	assert_empty(state.audit())
	var before := CampaignCodec.encode(state)
	assert_eq(Reserve.prepare(db, state, true), 0)
	assert_eq(CampaignCodec.encode(state), before)


## Keep the old signed fixture: the v12 writer now explicitly emits the default.
func _assert_classic_normalization(signed: String, canonical: String) -> Dictionary:
	var original := DataConvert.parse_json(signed) as Dictionary
	var encoded := DataConvert.parse_json(canonical) as Dictionary
	var expected := (original["state"] as Dictionary).duplicate(true)
	assert_false(expected.has("enemy_tactics"), "historical input did not name a tactics mode")
	assert_eq(encoded["version"], original["version"])
	expected["enemy_tactics"] = 0.0
	(expected["plan"] as Dictionary)["castle"] = 0.0
	assert_eq(
		JSON.stringify(encoded["state"]),
		JSON.stringify(expected),
		"loading the historic signing adds only Classic tactics and the plan's castle"
	)
	return expected
