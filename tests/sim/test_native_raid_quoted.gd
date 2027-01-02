extends TestCase
## The exact signed preparation from the real Raven d2 earned daytime
## victory / receipt, then the ordinary paid war-school rebuild at night.
## ABI99 accepted two discounted clicks for one kit and charged the second
## full price. This regression must preserve the user's requested price.
const SOURCE := "res://tests/sim/fixtures/raven_keep_d2_night_one_kit.json"
const SALT := "res://tests/sim/fixtures/salt_road_d2_night.json"
const SOURCE_SHA := "b5a9e99720917c2feb505636418c545347bfa5f3311958e2ea49c3b14199c45e"
const Orders = preload("res://src/core/siege_live_orders.gd")
const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Play = preload("res://tools/act1_play.gd")
const SAPPER := 205
const MEDIC := 165
const SAPPER_DISCOUNT := 164
const MEDIC_DISCOUNT := 132
const GEN := 610100
const SAVE := "user://test-raid-quoted.json"


static func _db() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# Fixed test quote numbers: don't rely on current game balance.
	db.get_unit(&"sapper").cost_gold = SAPPER
	db.get_unit(&"medic").cost_gold = MEDIC
	db.rules.town.armory_kit_percent = 20
	return db


func _one_kit(db: GameDB, generation: int, native: bool = true) -> Dictionary:
	assert_eq(FileAccess.get_sha256(SOURCE), SOURCE_SHA)
	var retry := FileAccess.get_file_as_string(SOURCE)
	var state := CampaignCodec.decode(retry, db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return {}
	assert_empty(state.audit())
	assert_eq(state.kits, 1)
	assert_eq(CampaignBattle.raid_room(state), 2)
	assert_true(CampaignBattle.raid_due(state))
	return _begin(db, state, generation, native, retry)


func _begin(
	db: GameDB, state: CampaignState, generation: int, native: bool, retry: String
) -> Dictionary:
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	assert_true(w != null and w.siege != null and w.commander != null and w.commander.raid)
	if w == null or w.siege == null:
		return {}
	var runner := SimRunner.new(w, false)
	if native:
		assert_true(runner.begin_defense(state, generation), SiegeRefusal.text())
		if runner.live == null:
			return {}
	return {"state": state, "replay": replay, "runner": runner, "retry": retry}


func _queue(runner: SimRunner, replay: Replay, cmd: SimCommand) -> bool:
	var accepted := runner.queue_command(cmd)
	assert_true(accepted, runner.refusal)
	if accepted:
		replay.record(cmd)
	return accepted


func _advance(runner: SimRunner, ticks: int) -> void:
	var w := runner.world
	var target := w.tick + ticks
	runner.start(ticks)
	runner.collect()
	assert_eq(w.tick, target)
	assert_empty(w.validate())
	if runner.live != null:
		assert_eq(w.cpp_ticks, target)
		assert_eq(runner.live.dropped, 0)
		assert_eq(runner.live.stopped, "")
		assert_false(w.cpp_failed)


func test_last_kit_stale_quote_refused_before_tick_and_new_full_price_requires_confirmation(
) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_price_case(&"sapper", SAPPER_DISCOUNT, &"medic", MEDIC_DISCOUNT, MEDIC, GEN)
	_price_case(&"medic", MEDIC_DISCOUNT, &"sapper", SAPPER_DISCOUNT, SAPPER, GEN + 3)


# gdlint: disable=max-returns
func _price_case(
	first: StringName,
	first_price: int,
	second: StringName,
	second_price: int,
	second_full: int,
	generation: int
) -> void:
	var opened := _one_kit(_db(), generation)
	if opened.is_empty():
		return
	var runner := opened.runner as SimRunner
	var w := runner.world
	var state := opened.state as CampaignState
	var replay := opened.replay as Replay
	var owner := runner.live.owner
	var original := CampaignCodec.encode(state)
	var old := owner.snapshot()
	assert_eq(w.supplies.raid_price(first), first_price)
	assert_eq(w.supplies.raid_price(second), second_price)
	var one := RaidHireCommand.create(1, first, first_price)
	var two := RaidHireCommand.create(1, second, second_price)
	assert_eq(one.validate(w), "")
	assert_eq(two.validate(w), "")
	assert_true(Orders.takes(w, owner, one))
	if not _queue(runner, replay, one):
		return
	assert_false(Orders.takes(w, owner, two), "the pending quote reserves the last kit")
	assert_true("price changed" in Orders.raid_pending_refusal(w, owner, two))
	assert_false(runner.queue_command(two))
	assert_true("price changed" in runner.refusal, runner.refusal)
	assert_eq(w._pending.size(), 1)
	assert_eq(replay.commands.size(), 1)
	assert_eq(owner.snapshot(), old, "no speculative spend or spawn in admission")
	assert_eq(w.supplies.raid_spent(), 0)
	assert_eq(w.supplies.raid_kits_used, 0)
	assert_eq(CampaignCodec.encode(state), original)
	_advance(runner, 1)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([first_price]))
	assert_eq(w.supplies.raid_kits_used, 1)
	assert_eq(w.supplies.raid_price(second), second_full)
	assert_false(runner.queue_command(RaidHireCommand.create(2, second, second_price)))
	var new_order := RaidHireCommand.create(2, second, second_full)
	assert_true(Orders.takes(w, owner, new_order))
	if not _queue(runner, replay, new_order):
		return
	_advance(runner, 1)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([first_price, second_full]))
	assert_eq(w.supplies.raid_kinds, PackedStringArray([String(first), String(second)]))
	assert_eq(w.supplies.raid_spent(), first_price + second_full)
	assert_eq(w.supplies.raid_kits_used, 1)
	assert_eq(CampaignCodec.encode(state), original)
	assert_eq(Verify.verify(state, replay, w, generation + 1), "")
	var frame: Dictionary = owner._native.call(&"display_state", generation)
	var ledger: PackedInt64Array = frame["raid_hires_v1"]
	assert_true(Raid.ledger_fits(w, owner._types, owner._quotes, ledger))
	for index: int in [0, 1, 2, 3, 4, 5, 6, 7, 8]:
		var bad := ledger.duplicate()
		bad[index] += 1
		assert_false(
			Raid.ledger_fits(w, owner._types, owner._quotes, bad), "raw payment row %d" % index
		)
	print(
		"Raid quote: ",
		first,
		" ",
		first_price,
		", refused ",
		second,
		" ",
		second_price,
		", refreshed accepted ",
		second_full,
		"; ",
		Proof.claim(w)
	)


func test_pending_room_reserved_across_actual_mixed_move_and_two_hires() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(SALT), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	for i in 2:
		assert_eq(state.build(db, "castle"), "")
	assert_eq(CampaignDeployment.post(state, db, [10, 15, 17], Vector2(332, -304)), "")
	var retry := CampaignCodec.encode(state)
	state = CampaignCodec.decode(retry, db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_eq(state.kits, 0)
	assert_eq(CampaignBattle.raid_room(state), 2)
	var opened := _begin(db, state, GEN + 10, true, retry)
	if opened.is_empty():
		return
	var runner := opened.runner as SimRunner
	var replay := opened.replay as Replay
	var w := runner.world
	var hero: SimSquad
	for s: SimSquad in w.squads:
		if s.team == 0 and s.def.id == &"captain":
			hero = s
	if hero == null:
		fail("actual captain required")
		return
	var original := CampaignCodec.encode(state)
	var one := RaidHireCommand.create(1, &"medic", MEDIC)
	var move := MoveCommand.create(1, [hero.id], Vector2(332, -304))
	var two := RaidHireCommand.create(1, &"sapper", SAPPER)
	if (
		not _queue(runner, replay, one)
		or not _queue(runner, replay, move)
		or not _queue(runner, replay, two)
	):
		return
	var extra := RaidHireCommand.create(1, &"medic", MEDIC)
	assert_eq(extra.validate(w), "")
	assert_false(Orders.takes(w, runner.live.owner, extra))
	assert_false(runner.queue_command(extra))
	assert_true("slots already reserved" in runner.refusal, runner.refusal)
	assert_eq(w._pending.size(), 3)
	assert_eq(replay.commands.size(), 3)
	_advance(runner, 1)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([MEDIC, SAPPER]))
	assert_eq(w.supplies.raid_spent(), MEDIC + SAPPER)
	assert_eq(w.supplies.raid_squads.size(), 2)
	assert_eq(w.supplies.raid_kits_used, 0)
	assert_eq(CampaignCodec.encode(state), original)
	_advance(runner, 399)
	assert_eq(Verify.verify(state, replay, w, GEN + 11), "")
	print("Raid room reserved: 3 accepted mixed orders, 1 explicit rejected; ", w.tick, " ticks")


func test_raw_quote_discriminant_and_immutable_old_standalone_compatibility() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var opened := _one_kit(_db(), GEN + 20)
	if opened.is_empty():
		return
	var runner := opened.runner as SimRunner
	var owner := runner.live.owner
	var raw := owner._native
	var before := owner.snapshot()
	var si: int = owner._quotes[&"sapper"]
	var mi: int = owner._quotes[&"medic"]
	var op := Orders.QUOTED_RAID_HIRE
	var one := PackedInt64Array([op, si, SAPPER_DISCOUNT, 0])
	var two := PackedInt64Array([op, mi, MEDIC_DISCOUNT, 0])
	var list := (
		PackedInt64Array([Orders.ORDER_LIST, 2, 4, 0]) + one + PackedInt64Array([4, 0]) + two
	)
	assert_eq(raw.call(&"raid_quote_status", GEN + 20, 1, one), 0)
	assert_true(DataConvert.to_bool(raw.call(&"accepts", GEN + 20, 1, one)))
	assert_eq(raw.call(&"raid_quote_status", GEN + 20, 1, list), 3)
	assert_false(DataConvert.to_bool(raw.call(&"accepts", GEN + 20, 1, list)))
	var legacy := PackedInt64Array([Orders.RAID_HIRE, si])
	assert_true(DataConvert.to_bool(raw.call(&"accepts", GEN + 20, 1, legacy)))
	var mix := (
		PackedInt64Array([Orders.ORDER_LIST, 2, 2, 0]) + legacy + PackedInt64Array([4, 0]) + two
	)
	assert_eq(raw.call(&"raid_quote_status", GEN + 20, 1, mix), 6)
	assert_false(DataConvert.to_bool(raw.call(&"accepts", GEN + 20, 1, mix)))
	for bad: PackedInt64Array in [
		PackedInt64Array([op, si, 0, 0]),
		PackedInt64Array([op, si, -1, 0]),
		PackedInt64Array([op, si, SAPPER_DISCOUNT + 1, 0]),
		PackedInt64Array([op, si, SAPPER, 0]),
		PackedInt64Array([op, si, SAPPER_DISCOUNT, 1]),
		PackedInt64Array([op, si, SAPPER_DISCOUNT]),
		PackedInt64Array([op, -1, SAPPER_DISCOUNT, 0]),
		PackedInt64Array([op, 100, SAPPER_DISCOUNT, 0]),
		list,
		mix
	]:
		assert_false(DataConvert.to_bool(raw.call(&"accepts", GEN + 20, 1, bad)))
		assert_eq(owner.snapshot(), before)
	assert_false(DataConvert.to_bool(raw.call(&"accepts", GEN + 21, 1, one)))
	assert_false(DataConvert.to_bool(raw.call(&"accepts", GEN + 20, 2, one)))
	# Still valid, neither malformed packet nor preview mutated the owner.
	assert_true(DataConvert.to_bool(raw.call(&"accepts", GEN + 20, 1, one)))


func test_pending_gold_is_reserved_instead_of_rechecking_each_offer_alone() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	# Fixed expensive test offers individually affordable, together exceeds
	# the real fixture's purse; discount zero leaves their quote identical.
	db.get_unit(&"sapper").cost_gold = 4000
	db.get_unit(&"medic").cost_gold = 4000
	db.rules.town.armory_kit_percent = 0
	var opened := _one_kit(db, GEN + 30)
	if opened.is_empty():
		return
	var runner := opened.runner as SimRunner
	var w := runner.world
	var replay := opened.replay as Replay
	assert_true(w.supplies.starting_gold >= 4000 and w.supplies.starting_gold < 8000)
	assert_eq(w.supplies.raid_price(&"sapper"), 4000)
	assert_eq(w.supplies.raid_price(&"medic"), 4000)
	if not _queue(runner, replay, RaidHireCommand.create(1, &"sapper", 4000)):
		return
	var next := RaidHireCommand.create(1, &"medic", 4000)
	assert_eq(next.validate(w), "")
	assert_false(runner.queue_command(next))
	assert_true("Not enough gold" in runner.refusal, runner.refusal)
	assert_eq(w._pending.size(), 1)
	_advance(runner, 1)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([4000]))
	assert_eq(w.supplies.raid_squads.size(), 1)


func test_old_conflicting_public_replay_is_refused_not_repriced() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	var opened := _one_kit(db, GEN + 40, false)
	if opened.is_empty():
		return
	var gd := opened.runner as SimRunner
	var replay := opened.replay as Replay
	var state := opened.state as CampaignState
	# This reproduces the old public command journal (both quotes taken
	# before a tick), which older native code silently repriced.
	if not _queue(gd, replay, RaidHireCommand.create(1, &"sapper", SAPPER_DISCOUNT)):
		return
	if not _queue(gd, replay, RaidHireCommand.create(1, &"medic", MEDIC_DISCOUNT)):
		return
	_advance(gd, 1)
	assert_eq(gd.world.supplies.raid_prices, PackedInt32Array([SAPPER_DISCOUNT]))
	var copy := SimRunner.new(BattleSetup.from_replay(db, replay), false)
	assert_true(copy.begin_defense(state, GEN + 41), SiegeRefusal.text())
	if copy.live == null:
		return
	assert_false(
		copy.live.restore(copy.world, 1, BattleWitness.taken_orders(replay), Proof.claim(gd.world))
	)
	assert_true("saved raid hire cannot replay" in SiegeRefusal.text(), SiegeRefusal.text())
	assert_eq(copy.world.tick, 0)
	assert_eq(copy.world.supplies.raid_spent(), 0)
	assert_false(copy.world.cpp_failed)


func test_actual_signed_one_kit_receipt_charges_only_accepted_price_once() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	var opened := _one_kit(db, GEN + 50)
	if opened.is_empty():
		return
	var runner := opened.runner as SimRunner
	var w := runner.world
	var state := opened.state as CampaignState
	var replay := opened.replay as Replay
	if not _queue(runner, replay, RaidHireCommand.create(1, &"sapper", SAPPER_DISCOUNT)):
		return
	assert_false(runner.queue_command(RaidHireCommand.create(1, &"medic", MEDIC_DISCOUNT)))
	_advance(runner, 1)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([SAPPER_DISCOUNT]))
	var before := CampaignCodec.encode(state)
	assert_eq(BattleSave.write(w, replay, 0, before, str(opened.retry), SAVE), OK)
	var saved := BattleSave.read(SAVE)
	assert_true(saved != null and saved.latest)
	if saved == null:
		return
	var restored := CampaignCodec.decode(saved.campaign, db, true, true)
	assert_true(restored != null and restored.verified)
	if restored == null:
		return
	var copy := SimRunner.new(BattleSetup.from_replay(db, saved.replay), false)
	assert_true(copy.begin_defense(restored, GEN + 51), SiegeRefusal.text())
	if copy.live == null:
		return
	assert_true(
		copy.live.restore(
			copy.world, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	)
	assert_eq(Proof.claim(copy.world), Proof.claim(w))
	assert_eq(copy.world.supplies.raid_prices, PackedInt32Array([SAPPER_DISCOUNT]))
	var play := Play.new(db)
	assert_eq(
		play._run(copy, copy.world.siege.assault_end + Play.SLACK_TICKS, null, null, null), ""
	)
	assert_eq(copy.world.cpp_ticks, copy.world.tick)
	assert_eq(copy.world.get_winner(), 0, "actual earned Raven night must be held")
	assert_eq(Verify.verify(restored, saved.replay, copy.world, GEN + 52), "")
	assert_eq(copy.live.dropped, 0)
	var owner := copy.live.owner
	var receipt: Dictionary = owner._native.call(&"receipt", GEN + 51, copy.world.tick)
	assert_true(
		Raid.ledger_fits(copy.world, owner._types, owner._quotes, receipt.get("raid_hires_v1"))
	)
	var entries := restored.ledger.entries.size()
	assert_true(copy.live.settle(restored, copy.world), SiegeRefusal.text())
	var fees: Array[int] = []
	for entry: Dictionary in restored.ledger.entries.slice(entries):
		if entry["reason"] == "hire":
			fees.append(DataConvert.to_int(entry["amount"]))
	assert_eq(fees, [-SAPPER_DISCOUNT])
	assert_eq(restored.kits, 0)
	assert_empty(restored.audit())
	assert_true(restored.verified)
	var after := CampaignCodec.encode(restored)
	assert_false(copy.live.settle(restored, copy.world))
	assert_eq(CampaignCodec.encode(restored), after)
	print("Raid quote terminal: ", copy.world.tick, " native ticks; paid ", fees, " once")
	BattleSave.remove(SAVE)
