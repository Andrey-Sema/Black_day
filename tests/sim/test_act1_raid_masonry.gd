extends "res://tests/test_case.gd"

const Masonry = preload("res://tools/act1_raid_masonry.gd")
const Play = preload("res://tools/act1_play.gd")
## Observed in the funded+tactical ABI47 Act I play, after an actual Pale Bridge day-four hold.
## Non-player-verified fixture: the existing opt-in dawn grant is recorded in its own ledger.
const NIGHT := "res://tests/sim/fixtures/pale_bridge_funded_d4_night.json"


class NativeNight:
	extends Play

	var tick := 0
	var native_ticks := 0
	var accepted := -1

	func _verify(state: CampaignState, source: Replay, world: SimWorld) -> String:
		tick = world.tick
		native_ticks = world.cpp_ticks
		accepted = source.commands.size()
		return super._verify(state, source, world)


func test_prepared_paid_masonry_holds_the_authentic_night_on_cpp() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(NIGHT), db, false, true)
	assert_true(state != null, "authentic signed funded day-four night")
	if state == null:
		return
	assert_false(state.verified)
	assert_true(state.ledger.test_daily_amount(state.day) > 0)
	assert_eq(state.day, 4)
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	assert_true(CampaignBattle.raid_due(state))
	var untouched := CampaignCodec.encode(state)
	assert_eq(Masonry.prepare(db, state, false), PackedInt32Array())
	assert_eq(CampaignCodec.encode(state), untouched, "non-opted-in play pays nothing")
	var before := state.gold
	var prior := state.ledger.entries.size()
	var fort := state.fort.duplicate(true)
	var planned := Masonry.prepare(db, state, true)
	var expected := PackedInt32Array([4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21])
	assert_eq(planned, expected, "only the collapsed ordinary masonry")
	assert_eq(state.gold, before - 816, "48 legal repairs at the existing 17-gold quote")
	assert_eq(state.ledger.entries.size() - prior, 48)
	for i in range(prior, state.ledger.entries.size()):
		var debit := state.ledger.entries[i]
		assert_eq(debit["reason"], "fort")
		assert_eq(debit["amount"], -17)
	for key: Variant in fort:
		if key != "walls":
			assert_eq(
				_canonical(state.fort.get(key)),
				_canonical(fort[key]),
				"no non-wall change in %s" % str(key),
			)
	var walls: Array = state.fort["walls"]
	var previous: Array = fort["walls"]
	for index in walls.size():
		var hp := DataConvert.to_int(walls[index])
		assert_eq(hp, 561 if index in expected else DataConvert.to_int(previous[index]))
	assert_empty(state.audit())
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(restored != null, "the lawful fort changes survive signed Save/Continue")
	if restored == null:
		return
	assert_eq(restored.gold, state.gold)
	assert_eq(_canonical(restored.fort), _canonical(state.fort))
	assert_eq(DataConvert.to_int(restored.fort.get("keep_hp")), 671)
	assert_true(CampaignBattle.raid_due(restored))
	if NativeBridge.enabled and NativeBridge.available():
		_check_native_hold(db, _guarded(db, untouched))


## Since 0.37.5 the walls alone no longer hold this night: four ordinary squads bought that
## morning stand with the garrison.
func _guarded(db: GameDB, signed_night: String) -> String:
	var state := CampaignCodec.decode(signed_night, db, false, true)
	state.phase = CampaignState.Phase.MORNING
	for _squad in 4:
		assert_eq(state.hire(db, &"halberdier"), "")
	state.phase = CampaignState.Phase.NIGHT
	assert_empty(state.audit())
	return CampaignCodec.encode(state)


func _check_native_hold(db: GameDB, signed_night: String) -> void:
	var runner := NativeNight.new(db)
	assert_eq(runner._retry_paid_raid(signed_night), null, "stock play never spends")
	runner.test_daily_gold = true
	runner.tactical_assist = true
	var state := runner._retry_paid_raid(signed_night)
	assert_true(state != null, "native terminal, fresh-owner replay, validate and settlement")
	if state == null:
		return
	assert_true(runner.tick > 0 and runner.native_ticks == runner.tick)
	assert_eq(runner.accepted, 0, "no alternate combat orders")
	assert_true(DataConvert.to_int(state.fort.get("keep_hp")) > 0, "the keep stands at dawn")
	assert_eq(state.day, 5)
	assert_eq(state.phase, CampaignState.Phase.MORNING)
	assert_empty(state.audit())
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db) != null)


func _canonical(value: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(value))
