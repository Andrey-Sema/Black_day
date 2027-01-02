extends TestCase
## Imported expedition hero uses its own paid equipment, not the defender's ability packet.
const Play = preload("res://tools/act1_play.gd")
const Spec = preload("res://src/sim/story/realized_expedition_spec.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Roster = preload("res://src/sim/siege/siege_session_roster.gd")
const Bot = preload("res://tools/act1_assault_bot.gd")
const GEN := 187500
const PRICE := 130
const ARMOR := 3
const HIT_ARMOR := 12
const HIT_LIMIT := 2400
const SCENES := ["iron_chapel", "watch_ford", "reed_tower"]
const ROSTER_ARG := 12
const VEST_COLUMN := 30
const BODY_COLUMNS := 6
const SAVE := "user://test-expedition-vest.json"


class Packet:
	extends RefCounted
	var args: Array = []
	var walls := PackedFloat64Array()

	func field_walls(data: PackedFloat64Array) -> bool:
		walls = data
		return true

	func bootstrap(...values: Array) -> bool:
		args = values.duplicate()
		return false


func test_paid_armor_admitted_on_actual_expeditions() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for scene: String in SCENES:
		var db := _db()
		var state := _open(db, scene, HeroProgress.Gear.VEST)
		if state == null:
			continue
		var replay := CampaignBattle.scenario(state, db)
		var world := BattleSetup.from_replay(db, replay)
		var hero := _hero(world)
		assert_true(hero != null and hero.team == 1 and hero.hero_gear == HeroProgress.Gear.VEST)
		if hero == null:
			continue
		var runner := SimRunner.new(world, false)
		assert_true(runner.begin_assault(state, GEN), scene + ": " + SiegeRefusal.text())
		if runner.live == null:
			continue
		assert_eq(
			runner.live.owner.snapshot().slice(-3), PackedInt64Array([0x56455354, hero.id, ARMOR])
		)
		runner.start(20)
		runner.collect()
		assert_eq(world.cpp_ticks, 20)
		assert_false(world.cpp_failed)
		assert_empty(world.validate())


func test_legacy_proposal_requires_exact_paid_source_not_matching_seed() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	var vested := _open(db, SCENES[0], HeroProgress.Gear.VEST)
	var plain := _open(db, SCENES[0], HeroProgress.Gear.NONE)
	if vested == null or plain == null:
		return
	var a := CampaignBattle.scenario(vested, db)
	var b := CampaignBattle.scenario(plain, db)
	assert_eq(a.rng_seed, b.rng_seed)
	assert_true((a.setup["campaign"] as Dictionary).has(Spec.VEST_KEY))
	assert_false((b.setup["campaign"] as Dictionary).has(Spec.VEST_KEY))
	_wrong_source(db, a, plain, GEN + 2)
	_wrong_source(db, b, vested, GEN + 3)
	var unmarked := Replay.from_json(a.to_json())
	(unmarked.setup["campaign"] as Dictionary).erase(Spec.VEST_KEY)
	_wrong_source(db, unmarked, vested, GEN + 4)
	# Recomputing an unkeyed descriptor does not authorize a modified economy.
	var forged := Replay.from_json(a.to_json())
	var config: Dictionary = forged.setup["campaign"]
	config["gold"] = DataConvert.to_int(config["gold"]) - 1
	Spec.stamp(vested, db, forged)
	_wrong_source(db, forged, vested, GEN + 5)
	var physical := BattleSetup.from_replay(db, a)
	physical.siege.fortress.gates[0].hp -= 1
	assert_false(SimRunner.new(physical, false).begin_assault(vested, GEN + 6))
	assert_true(SiegeSession.start_expedition(BattleSetup.from_replay(db, a), GEN + 7) == null)
	assert_true(SimRunner.new(BattleSetup.from_replay(db, b), false).begin_assault(plain, GEN + 8))


func _wrong_source(db: GameDB, replay: Replay, state: CampaignState, generation: int) -> void:
	var world := BattleSetup.from_replay(db, replay)
	assert_true(world.siege != null, "the diagnostic source is structurally readable")
	if world.siege == null:
		return
	var before := CampaignCodec.encode(state)
	assert_false(SimRunner.new(world, false).begin_assault(state, generation))
	assert_eq(CampaignCodec.encode(state), before)
	assert_eq(world.tick, 0)
	assert_eq(world.cpp_generation, 0)


func test_cold_roster_uses_separate_expedition_wire_and_rejects_wrong_roles() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	var plain := _wire(db, HeroProgress.Gear.NONE)
	var vested := _wire(db, HeroProgress.Gear.VEST)
	if plain.is_empty() or vested.is_empty():
		return
	var args: Array = vested.args
	var walls: PackedFloat64Array = vested.walls
	var data: PackedFloat64Array = args[ROSTER_ARG]
	var normal: PackedFloat64Array = plain.args[ROSTER_ARG]
	assert_eq(data[0], float(Roster.EXPEDITION_VEST_VERSION))
	assert_eq(normal[0], float(Roster.VERSION))
	var positions := _vest_positions(args, data, DataConvert.to_int(vested.hero))
	if positions.is_empty():
		return
	var slot := DataConvert.to_int(positions.hero)
	var ally := DataConvert.to_int(positions.ally)
	var enemy := DataConvert.to_int(positions.enemy)
	var legacy: PackedFloat64Array = positions.legacy
	assert_eq(legacy, normal, "new equipment adds only its optional deployment column")
	assert_true(_admitted(args, data, walls))
	assert_true(_admitted(plain.args as Array, normal, plain.walls as PackedFloat64Array))
	for invalid: float in [-1.0, 0.0, 100.5, INF, 101.0]:
		var changed := data.duplicate()
		changed[slot] = invalid
		assert_false(_admitted(args, changed, walls), "invalid vest amount")
	for other: int in [ally, enemy]:
		var wrong := data.duplicate()
		wrong[other] = wrong[slot]
		assert_false(_admitted(args, wrong, walls), "two vested companies")
		wrong[slot] = 0
		assert_false(_admitted(args, wrong, walls), "transfer to a foreign company")
	for old: int in [Roster.VERSION, Roster.VEST_VERSION]:
		var changed := data.duplicate()
		changed[0] = old
		assert_false(_admitted(args, changed, walls), "the new row cannot masquerade as old")
	var no_captain := args.duplicate()
	var care: PackedFloat64Array = (args[8] as PackedFloat64Array).duplicate()
	care[46 + 2 * (DataConvert.to_int(vested.hero) - 1)] = 0
	no_captain[8] = care
	assert_false(_admitted(no_captain, data, walls), "wrong morale role even with valid armor")


func _vest_positions(args: Array, data: PackedFloat64Array, hero: int) -> Dictionary:
	var expected := data.slice(0, 3)
	expected[0] = Roster.VERSION
	var actors: PackedFloat64Array = args[5]
	var definitions: PackedFloat64Array = args[4]
	var row := 3
	var slot := -1
	var ally := -1
	var enemy := -1
	for i in actors.size() / 4:
		expected.append_array(data.slice(row, row + VEST_COLUMN))
		var column := row + VEST_COLUMN
		if i + 1 == hero:
			slot = column
			assert_eq(data[column], float(ARMOR))
		else:
			# Definition starts with team. The exact stride is the existing 32 scalar row.
			var offset := int(actors[4 * i]) * 32
			if definitions[offset] == 0:
				enemy = column
			else:
				ally = column
			assert_eq(data[column], 0.0)
		var end := column + 1 + int(data[row + 5]) + int(actors[4 * i + 3]) * BODY_COLUMNS
		expected.append_array(data.slice(column + 1, end))
		row = end
	expected.append_array(data.slice(row))
	if slot <= 0 or ally <= 0 or enemy <= 0:
		fail("the actual expedition packet has no friendly and hostile controls")
		return {}
	return {"hero": slot, "ally": ally, "enemy": enemy, "legacy": expected}


func _wire(db: GameDB, gear: int) -> Dictionary:
	var state := _open(db, SCENES[0], gear)
	if state == null:
		return {}
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var hero := _hero(world)
	var works := SiegeSession.Campaign.configuration(world)
	var sample := SiegeSession.Ring.fresh(db, world.rng_seed, world.army_balance, works)
	if works.is_empty() or sample == null or hero == null:
		fail("expected real expedition world")
		return {}
	sample.siege_tuning = world.siege_tuning
	sample.castle_balance = world.castle_balance
	var data := Roster.capture(world, sample, gear == HeroProgress.Gear.VEST)
	if data.is_empty():
		fail(SiegeRefusal.text())
		return {}
	var capture := Packet.new()
	SiegeSession._launch(capture, sample, GEN, world.siege.assault_end, works, data, world)
	if capture.args.size() != 15:
		fail("no actual bootstrap packet: " + SiegeRefusal.text())
		return {}
	return {"args": capture.args, "hero": hero.id, "walls": capture.walls}


static func _admitted(args: Array, initial: PackedFloat64Array, walls: PackedFloat64Array) -> bool:
	var owner := SiegeSession._open()
	if owner == null or (not walls.is_empty() and not owner.call(&"field_walls", walls)):
		return false
	var copy := args.duplicate()
	copy[ROSTER_ARG] = initial
	return DataConvert.to_bool(owner.callv(&"bootstrap", copy))


func test_actual_incoming_hit_then_signed_continue_and_terminal_receipt() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	# A pinned, distinguishable amount after the champion's integer rounding.
	db.rules.heroes.vest_armor = HIT_ARMOR
	db.rules.heroes.champion_ward_percent = 10
	var observed: Array[Dictionary] = []
	for gear: int in [HeroProgress.Gear.NONE, HeroProgress.Gear.VEST]:
		var state := _morning(db, SCENES[0], gear)
		if state == null:
			return
		var retry := CampaignCodec.encode(state)
		assert_true(CampaignBattle.begin(state, false))
		var replay := CampaignBattle.scenario(state, db)
		var world := BattleSetup.from_replay(db, replay)
		var hero := _hero(world)
		assert_true(hero != null and hero.members.size() == 1)
		if hero == null or hero.members.size() != 1:
			return
		var runner := SimRunner.new(world, false)
		assert_true(runner.begin_assault(state, GEN + gear + 10), SiegeRefusal.text())
		if runner.live == null:
			return
		assert_true(runner.live.enable_display(world))
		var hit := _incoming(runner, replay, hero, gear)
		observed.append(hit)
		if gear == HeroProgress.Gear.VEST and not hit.is_empty():
			_continue_to_receipt(runner, replay, state, retry)
	if observed.size() == 2 and not observed[0].is_empty() and not observed[1].is_empty():
		assert_eq(observed[0].packet, observed[1].packet, "same incoming blow under fixed orders")
		assert_true(DataConvert.to_int(observed[0].loss) > DataConvert.to_int(observed[1].loss))
		print("Expedition actual incoming hero hit: ", observed)


func _incoming(runner: SimRunner, replay: Replay, hero: SimSquad, gear: int) -> Dictionary:
	var w := runner.world
	var soldier := hero.members[0]
	var bot := Bot.new(replay)
	for tick in range(1, HIT_LIMIT + 1):
		# No hiring, so the equipment's price cannot alter this control's commands.
		var cmd := bot._engine(w)
		if cmd == null and tick % 200 == 5:
			cmd = bot._attack(w)
		if cmd != null:
			if not runner.queue_command(cmd):
				fail("valid incoming-hit fixture order refused: " + runner.refusal)
				return {}
			replay.record(cmd)
		var hp := soldier.hp
		runner.start(1)
		var events := runner.collect()
		events.append_array(runner.live.take_display(w))
		if w.cpp_failed or soldier.hp <= 0 or w.tick != tick:
			break
		var hits: Array[SimEvent] = []
		for event: SimEvent in events:
			if event.type == SimEvent.Type.HIT and event.target_id == soldier.id:
				hits.append(event)
		if hits.size() != 1:
			continue
		var hit := hits[0]
		assert_eq(hero.carried_engine, -1)
		assert_true(hero.guard_until <= w.tick)
		var raw := maxi(1, hit.amount - w.supplies.armor)
		var without := Champion.ward(w, soldier, hero.drill.endure(raw))
		var with := Champion.ward(w, soldier, hero.drill.endure(maxi(1, raw - HIT_ARMOR)))
		if without == with:
			continue
		var loss := hp - soldier.hp
		assert_eq(loss, with if gear == HeroProgress.Gear.VEST else without)
		return {"packet": [tick, hit.source_id, hit.amount, hit.critical], "loss": loss}
	fail("no distinguishable real incoming hit by tick %d" % w.tick)
	return {}


func _continue_to_receipt(
	runner: SimRunner, replay: Replay, state: CampaignState, retry: String
) -> void:
	var db := runner.world.db
	var before := CampaignCodec.encode(state)
	assert_eq(BattleSave.write(runner.world, replay, 0, before, retry, SAVE), OK)
	var saved := BattleSave.read(SAVE)
	assert_true(saved != null and saved.latest)
	if saved == null:
		return
	var restored := CampaignCodec.decode(saved.campaign, db, true, true)
	assert_true(restored != null and restored.verified)
	if restored == null:
		return
	var copy := SimRunner.new(BattleSetup.from_replay(db, saved.replay), false)
	assert_true(copy.begin_assault(restored, GEN + 31), SiegeRefusal.text())
	if copy.live == null:
		return
	assert_true(
		copy.live.restore(
			copy.world, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	)
	assert_eq(Proof.claim(copy.world), Proof.claim(runner.world))
	var play := Play.new(db)
	assert_eq(
		play._run(copy, copy.world.siege.assault_end + 2400, Bot.new(saved.replay), null, null), ""
	)
	assert_eq(play._verify(restored, saved.replay, copy.world), "")
	assert_true(copy.world.get_winner() in [0, 1])
	assert_eq(copy.world.cpp_ticks, copy.world.tick)
	assert_eq(copy.live.dropped, 0)
	# A changed authored recipe may not calculate a different receipt.
	var row: Dictionary = db.story.nodes[restored.story_id]
	var author_name: Variant = row["name"]
	row["name"] = str(author_name) + " [different author]"
	assert_false(copy.live.settle(restored, copy.world))
	assert_eq(CampaignCodec.encode(restored), before)
	row["name"] = author_name
	assert_true(copy.live.settle(restored, copy.world), SiegeRefusal.text())
	assert_empty(restored.audit())
	assert_true(restored.verified)
	var settled := CampaignCodec.encode(restored)
	assert_false(copy.live.settle(restored, copy.world))
	assert_eq(CampaignCodec.encode(restored), settled)
	var kept := false
	for troop: Dictionary in restored.roster:
		if troop["kind"] == "captain":
			kept = DataConvert.to_int(troop["gear"]) == HeroProgress.Gear.VEST
	assert_true(kept, "permanently equipped hero remains in roster")
	print(
		"Expedition vest signed continue and receipt: ",
		copy.world.tick,
		" native ticks, winner=",
		copy.world.get_winner()
	)
	BattleSave.remove(SAVE)


static func _db() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.heroes.vest_armor = ARMOR
	db.rules.heroes.gear_cost[HeroProgress.Gear.VEST] = PRICE
	return db


func _open(db: GameDB, scene: String, gear: int) -> CampaignState:
	var state := _morning(db, scene, gear)
	if state == null:
		return null
	assert_true(CampaignBattle.begin(state, false))
	return state


func _morning(db: GameDB, scene: String, gear: int) -> CampaignState:
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	assert_true(state != null and state.verified)
	if state == null:
		return null
	var id := -1
	for row: Dictionary in state.roster:
		if row["kind"] == "captain":
			id = DataConvert.to_int(row["id"])
			break
	assert_true(id > 0)
	if gear != HeroProgress.Gear.NONE:
		var gold := state.gold
		assert_eq(HeroProgress.equip(state, id, gear, db), "")
		if gear == HeroProgress.Gear.VEST:
			assert_eq(gold - state.gold, PRICE)
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return null
	return state


static func _hero(world: SimWorld) -> SimSquad:
	for squad: SimSquad in world.squads:
		if squad.team == 1 and squad.def.id == &"captain":
			return squad
	return null
