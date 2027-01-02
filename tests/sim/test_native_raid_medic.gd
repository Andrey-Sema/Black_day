extends TestCase
## A paid healer during an actual signed current raid is a role, not just a new body.
const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Play = preload("res://tools/act1_play.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Keep = preload("res://src/sim/siege/siege_session_keep.gd")
const Castle = preload("res://src/sim/siege/siege_session_castle.gd")
const Written = preload("res://src/sim/siege/siege_session_script.gd")
const Escort = preload("res://src/sim/siege/siege_session_escort.gd")
const Sides = preload("res://src/sim/siege/siege_session_sides.gd")
const SOURCE := "res://tests/sim/fixtures/salt_road_d2_night.json"
const PRICE := 165
const GEN := 298900


func test_paid_medic_is_admitted_on_authentic_salt_night() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _database()
	var prepared := _prepared(db, true)
	if prepared.is_empty():
		return
	var state := prepared.state as CampaignState
	var replay := prepared.replay as Replay
	var w := prepared.world as SimWorld
	var runner := SimRunner.new(w, false)
	assert_true(runner.begin_defense(state, GEN), SiegeRefusal.text())
	if runner.live == null:
		return
	var owner := runner.live.owner
	var ordinary := Raid.offers(w)
	assert_false(ordinary.has(&"medic"), "the existing ordinary contract must not change")
	for i in ordinary.size():
		assert_eq(owner._quotes.get(ordinary[i], -1), i)
	assert_eq(owner._quotes.get(&"medic", -1), ordinary.size(), "append the distinct role offer")
	var prior := CampaignCodec.encode(state)
	var hire := RaidHireCommand.create(1, &"medic", PRICE)
	assert_eq(w.supplies.raid_price(&"medic"), PRICE)
	assert_eq(hire.validate(w), "")
	assert_false(runner.queue_command(RaidHireCommand.create(1, &"medic", PRICE - 1)))
	assert_eq(w.supplies.raid_spent(), 0)
	assert_eq(w.tick, 0)
	assert_eq(CampaignCodec.encode(state), prior)
	var accepted := runner.queue_command(hire)
	assert_true(accepted, runner.refusal)
	if not accepted:
		return
	replay.record(hire)
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_eq(w.supplies.raid_spent(), PRICE)
	assert_eq(w.supplies.raid_squads.size(), 1)
	assert_eq(w.supplies.raid_kinds, PackedStringArray(["medic"]))
	assert_eq(CampaignCodec.encode(state), prior, "the charge is settled only after the raid")
	if w.supplies.raid_squads.is_empty():
		return
	var medic := w.get_squad(w.supplies.raid_squads[0])
	assert_true(medic != null)
	if medic != null:
		assert_eq(medic.team, 0)
		assert_eq(medic.def.id, &"medic")
		assert_eq(medic.members.size(), db.get_unit(&"medic").squad_size)
	assert_empty(w.validate())
	assert_eq(runner.live.dropped, 0)
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")


static func _database() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"medic").cost_gold = PRICE
	db.rules.heroes.gear_cost[HeroProgress.Gear.VEST] = 130
	return db


func _prepared(db: GameDB, support_prep: bool) -> Dictionary:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(SOURCE), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return {}
	if support_prep:
		# The same genuine legal preparations as the independently observed Salt raid.
		assert_eq(state.build(db, "infirmary"), "")
		assert_eq(HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db), "")
		assert_eq(CampaignDeployment.post(state, db, [10, 15], Vector2(332, -304)), "")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return {}
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_true(world != null and world.siege != null and world.commander.raid)
	if world == null or world.siege == null:
		return {}
	return {"state": state, "replay": replay, "world": world}


## Real enemy hits, only genuine public movement, no injected HP, positions or roles.
## The original signed night has no infirmary and no pre-existing medic.
func test_paid_medic_actually_heals_a_wounded_defender() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var native := _observe_treatment(true)
	var reference := _observe_treatment(false)
	assert_false(native.is_empty(), "the hired medic must actually treat the wounded")
	assert_false(reference.is_empty(), "independent reference effect")
	if native.is_empty() or reference.is_empty():
		return
	assert_eq(native.healing, reference.healing, "same real recipient, scheduled tick and HP delta")
	assert_eq(native.orders, reference.orders)
	assert_eq(native.proof, reference.proof, "the actual treatment and battle state agree")
	print("Raid paid medic actual treatment: ", native.healing, ", ", native.orders, " orders")


# gdlint: disable=max-returns
func _observe_treatment(native: bool) -> Dictionary:
	var db := _database()
	const HEAL := 7
	const REACH := 105.0
	const INTERVAL := 8
	db.rules.troops.medic_heal = HEAL
	db.rules.troops.medic_range = REACH
	db.rules.troops.medic_interval_ticks = INTERVAL
	var prepared := _prepared(db, false)
	if prepared.is_empty():
		return {}
	var state := prepared.state as CampaignState
	var replay := prepared.replay as Replay
	var w := prepared.world as SimWorld
	var runner := SimRunner.new(w, false)
	assert_false(state.working("infirmary"))
	if native:
		assert_true(runner.begin_defense(state, GEN + 10), SiegeRefusal.text())
		if runner.live == null:
			return {}
		assert_true(runner.live.enable_display(w))
	var hero: SimSquad
	for s: SimSquad in w.squads:
		if s.team == 0 and s.def.id == &"captain":
			hero = s
		assert_false(s.team == 0 and s.def.id == &"medic", "no other healer")
	if hero == null or not _queue(runner, replay, RaidHireCommand.create(1, &"medic", PRICE)):
		return {}
	runner.start(1)
	runner.collect()
	assert_eq(w.supplies.raid_squads.size(), 1)
	assert_eq(w.supplies.raid_spent(), PRICE)
	if w.supplies.raid_squads.is_empty():
		return {}
	var medic := w.get_squad(w.supplies.raid_squads[0])
	if medic == null:
		return {}
	var wall := w.siege.fortress
	var gate := wall.segments[wall.gate_index]
	assert_eq(gate.hp, 0, "the already breached gate needs no open command")
	var guard_point := wall.face(gate, 0, 80.0).round()
	var struck := {}
	for tick in range(2, 3201):
		if not hero.is_alive() or not medic.is_alive():
			break
		if (
			tick == 2
			and not _queue(runner, replay, AttackMoveCommand.create(tick, [hero.id], guard_point))
		):
			return {}
		if tick == 3 or tick % 20 == 3:
			var patient := _patient(w, medic, hero)
			if not _queue(
				runner, replay, MoveCommand.create(tick, [medic.id], patient.anchor.round())
			):
				return {}
		var before := {}
		for u: SimUnit in w.units:
			if u.team == 0 and u.is_alive():
				before[u.id] = u.hp
		var near: Array[int] = []
		if (tick + medic.id) % INTERVAL == 0:
			near = _near_wounded(w, medic, REACH)
		runner.start(1)
		var events := runner.collect()
		if native:
			events.append_array(runner.live.take_display(w))
		for e: SimEvent in events:
			if e.type == SimEvent.Type.HIT and before.has(e.target_id):
				struck[e.target_id] = tick
		for u: SimUnit in w.units:
			if u.id not in near or not struck.has(u.id) or DataConvert.to_int(struck[u.id]) >= tick:
				continue
			var hp := DataConvert.to_int(before[u.id])
			if u.hp <= hp:
				continue
			assert_eq(u.hp, mini(u.max_hp, hp + HEAL), "actual scheduled treatment amount")
			var proof := (
				Proof.claim(w) if native else Proof._digest(Checked.new().capture(w, 1), true)
			)
			if native:
				assert_true(not w.cpp_failed and w.cpp_ticks == tick and runner.live.dropped == 0)
				assert_eq(Verify.verify(state, replay, w, GEN + 11), "")
				proof = Proof.claim(w)
			assert_empty(w.validate())
			return {
				"healing": [tick, u.id, struck[u.id], hp, u.hp, u.max_hp, medic.id],
				"orders": replay.commands.size(),
				"proof": proof
			}
	return {}


static func _near_wounded(w: SimWorld, medic: SimSquad, reach: float) -> Array[int]:
	var out: Array[int] = []
	for u: SimUnit in w.units:
		if u.team != 0 or not u.is_alive() or u.hp >= u.max_hp:
			continue
		for healer: SimUnit in medic.members:
			if u.z == healer.z and u.pos.distance_squared_to(healer.pos) <= reach * reach:
				out.append(u.id)
				break
	return out


static func _patient(w: SimWorld, medic: SimSquad, fallback: SimSquad) -> SimSquad:
	var best := fallback
	var score := 2.0
	for s: SimSquad in w.squads:
		if s.team != 0 or s == medic or s.routed or s.wall_section != medic.wall_section:
			continue
		for u: SimUnit in s.members:
			if not u.is_alive() or u.hp == u.max_hp:
				continue
			var share := float(u.hp) / float(u.max_hp)
			if share < score:
				score = share
				best = s
	return best


func _queue(runner: SimRunner, replay: Replay, command: SimCommand) -> bool:
	var accepted := runner.queue_command(command)
	assert_true(accepted, runner.refusal)
	if accepted:
		replay.record(command)
	return accepted


## Mid-raid signed Continue and actual final receipt, with the same proven paid
## captain preparation as the existing won-night lifecycle test.
# gdlint: disable=max-returns
func test_medic_raid_continue_and_terminal_debit_once() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _database()
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(SOURCE), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_eq(HeroProgress.equip(state, 10, HeroProgress.Gear.SEAL, db), "")
	assert_eq(state.captains.train(state, db, 15), "")
	assert_eq(state.captains.hire(state, db, 15), "")
	assert_eq(state.captains.study(state, db, 1, &"drill"), "")
	assert_empty(state.audit())
	var retry := CampaignCodec.encode(state)
	state = CampaignCodec.decode(retry, db, false, true)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	assert_true(runner.begin_defense(state, GEN + 20), SiegeRefusal.text())
	if (
		runner.live == null
		or not _queue(runner, replay, RaidHireCommand.create(1, &"medic", PRICE))
	):
		return
	runner.start(400)
	runner.collect()
	assert_eq(w.cpp_ticks, 400)
	assert_eq(w.supplies.raid_spent(), PRICE)
	var path := "user://test-native-raid-medic.json"
	var signed := CampaignCodec.encode(state)
	assert_eq(BattleSave.write(w, replay, 0, signed, retry, path), OK)
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	assert_true(saved != null and saved.latest)
	if saved == null:
		return
	var restored := CampaignCodec.decode(saved.campaign, db, true, true)
	assert_true(restored != null and restored.verified)
	if restored == null:
		return
	var copy := SimRunner.new(BattleSetup.from_replay(db, saved.replay), false)
	assert_true(copy.begin_defense(restored, GEN + 21), SiegeRefusal.text())
	if copy.live == null:
		return
	assert_true(
		copy.live.restore(
			copy.world, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	)
	assert_eq(Proof.claim(copy.world), Proof.claim(w))
	assert_eq(copy.world.supplies.raid_spent(), PRICE)
	assert_eq(copy.world.supplies.raid_kinds, PackedStringArray(["medic"]))
	var play := Play.new(db)
	var problem: String = play._run(
		copy, copy.world.siege.assault_end + Play.SLACK_TICKS, null, null, null
	)
	assert_eq(problem, "")
	assert_eq(copy.world.get_winner(), 0, "the genuine paid night is won")
	assert_eq(copy.world.cpp_ticks, copy.world.tick)
	assert_eq(copy.live.dropped, 0)
	assert_eq(Verify.verify(restored, saved.replay, copy.world, GEN + 22), "")
	var first := restored.ledger.entries.size()
	assert_true(copy.live.settle(restored, copy.world), SiegeRefusal.text())
	assert_true(restored.verified and restored.raided)
	assert_empty(restored.audit())
	var payments: Array[int] = []
	for entry: Dictionary in restored.ledger.entries.slice(first):
		if entry["reason"] == "hire":
			payments.append(DataConvert.to_int(entry["amount"]))
	assert_eq(payments, [-PRICE], "one paid medic in the receipt, no duplicate")
	var settled := CampaignCodec.encode(restored)
	assert_false(copy.live.settle(restored, copy.world))
	assert_eq(CampaignCodec.encode(restored), settled)
	print(
		"Raid medic signed Continue and settlement: ",
		copy.world.tick,
		" native ticks, debit ",
		payments
	)


## Build the actual old raid owner, then supply the new typed packet directly.
## Malformed additions must not poison the already admitted ordinary owner.
# gdlint: disable=max-returns
func test_raid_specialist_extension_rejects_wrong_role_and_is_atomic() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _database()
	var prepared := _prepared(db, false)
	if prepared.is_empty():
		return
	var source := prepared.world as SimWorld
	var old := _old_owner(source, GEN + 30)
	if old.is_empty():
		return
	var owner := old.owner as SiegeSession
	var templates := old.templates as SimWorld
	var packet := Raid._specialist_packet(source, templates)
	assert_eq(packet.size(), 2)
	if packet.size() != 2:
		return
	var raw := owner._native
	var defs := packet[0]
	var data := packet[1]
	var before := owner.snapshot()
	for role: float in [0.0, 2.0, 3.0, 4.0, 1.5, INF]:
		var wrong := data.duplicate()
		wrong[1] = role
		assert_false(
			DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, defs, wrong)),
			"unsupported role"
		)
		assert_eq(owner.snapshot(), before)
	for version: float in [0.0, 2.0, 1.5, INF]:
		var wrong := data.duplicate()
		wrong[0] = version
		assert_false(
			DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, defs, wrong)),
			"wrong version"
		)
		assert_eq(owner.snapshot(), before)
	for price: float in [0.0, -1.0, 165.5, INF]:
		var wrong := data.duplicate()
		wrong[2] = price
		assert_false(
			DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, defs, wrong)), "wrong price"
		)
		assert_eq(owner.snapshot(), before)
	var foreign := defs.duplicate()
	foreign[0] = 1
	assert_false(
		DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, foreign, data)), "wrong side"
	)
	var wrong_tags := defs.duplicate()
	wrong_tags[15] = 1 << SiegeSession.TAGS.find(&"cavalry")
	assert_false(
		DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, wrong_tags, data)),
		"wrong healer type"
	)
	assert_false(
		DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, defs + defs, data)),
		"one typed offer only"
	)
	assert_false(
		DataConvert.to_bool(
			raw.call(&"raid_specialists", GEN + 30, defs, data.slice(0, data.size() - 1))
		)
	)
	assert_false(
		DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 31, defs, data)), "wrong generation"
	)
	assert_eq(owner.snapshot(), before)
	var accepted := DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, defs, data))
	assert_true(accepted, "after malformed data the unchanged owner can take the real packet")
	if not accepted:
		return
	assert_false(
		DataConvert.to_bool(raw.call(&"raid_specialists", GEN + 30, defs, data)),
		"the extension is one-time"
	)
	var old_count := owner._quotes.size()
	owner._quotes[&"medic"] = old_count
	owner._types.append(&"medic")
	var fit := SiegeSession.Care.raid_matchups(templates, owner._types, owner._quotes, false, 1)
	assert_true(not fit.is_empty(), "expanded matchup packet")
	assert_true(
		DataConvert.to_bool(raw.call(&"raid_matchups", GEN + 30, fit)),
		"valid expanded matchup packet: " + SiegeRefusal.native()
	)
	assert_true(DataConvert.to_bool(raw.call(&"display_open", GEN + 30)), "open real owner display")
	var opcode := preload("res://src/core/siege_live_orders.gd").RAID_HIRE
	assert_true(
		DataConvert.to_bool(
			raw.call(&"accepts", GEN + 30, 1, PackedInt64Array([opcode, old_count]))
		),
		"native quote index after rejected packets: " + SiegeRefusal.native()
	)


# gdlint: disable=max-returns
func _old_owner(source: SimWorld, generation: int) -> Dictionary:
	var kernel := SiegeSession._open()
	var works := SiegeSession.Defense.configuration(source, true)
	var templates := SiegeSession.Ring.fresh(source.db, source.rng_seed, source.army_balance, works)
	if kernel == null or works.is_empty() or templates == null:
		fail("the actual old raid setup must be admitted")
		return {}
	templates.attacker_controlled = false
	templates.siege_tuning = source.siege_tuning
	templates.castle_balance = source.castle_balance
	templates.siege.tower_rate = source.siege.tower_rate
	var captured := SiegeSession.Roster.capture(source, templates)
	if captured.is_empty():
		fail(SiegeRefusal.text())
		return {}
	var extra := Director.roster(source, templates, captured.roster as Array)
	if extra.is_empty():
		fail(SiegeRefusal.text())
		return {}
	captured["wave_templates"] = extra
	var owner := SiegeSession._launch(
		kernel, templates, generation, source.siege.assault_end, works, captured, source
	)
	if (
		owner == null
		or not Raid.configure(owner, source, templates, captured.roster as Array)
		or not Keep.configure(kernel, generation, source, owner._types)
		or not Castle.configure(owner, source, templates, captured.roster as Array)
		or not Escort.configure(kernel, generation, source)
		or not Written.configure(owner, source, templates, captured.roster as Array)
		or not Sides.configure(kernel, generation, source)
		or not SiegeSession.Defense.Town.configure_work(kernel, generation, source)
	):
		fail("the old raid packet must succeed: " + SiegeRefusal.text())
		return {}
	return {"owner": owner, "templates": templates}


## The typed role shares ordinary raid purse and room. A real rank-2 castle is
## bought on the signed night. Its damaged market/smithy cannot forge a kit here;
## the two real hires instead pay full price and exhaust the two ordinary slots.
# gdlint: disable=max-returns
func test_paid_medics_share_two_ordinary_slots_at_rank_two() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _database()
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(SOURCE), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_eq(state.build(db, "castle"), "")
	assert_eq(state.build(db, "castle"), "")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	assert_true(runner.begin_defense(state, GEN + 40), SiegeRefusal.text())
	if runner.live == null:
		return
	var owner := runner.live.owner
	assert_eq(w.siege.keep.level, 2)
	assert_true(w.siege.castle_events != null)
	assert_eq(owner._types.slice(-4), [&"dragoon", &"greatsword", &"swordsman", &"medic"])
	assert_eq(owner._quotes.get(&"medic", -1), Raid.offers(w).size())
	assert_eq(w.supplies.raid_room, 2)
	assert_eq(w.supplies.raid_price(&"medic"), PRICE)
	for tick: int in [1, 2]:
		if not _queue(runner, replay, RaidHireCommand.create(tick, &"medic", PRICE)):
			return
		runner.start(1)
		runner.collect()
	assert_eq(w.supplies.raid_squads.size(), 2)
	assert_eq(w.supplies.raid_kits_used, 0)
	assert_eq(w.supplies.raid_spent(), 2 * PRICE)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([PRICE, PRICE]))
	assert_eq(w.supplies.raid_kinds, PackedStringArray(["medic", "medic"]))
	assert_false(runner.queue_command(RaidHireCommand.create(3, &"medic", PRICE)), "no third slot")
	runner.start(78)
	runner.collect()
	assert_eq(w.cpp_ticks, 80)
	assert_eq(runner.live.dropped, 0)
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + 41), "")
