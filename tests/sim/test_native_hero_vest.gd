# gdlint: disable=max-returns
extends TestCase
## Exercise paid armor through the live owner, and malformed packets directly
## so a host-side refusal cannot conceal a permissive native decoder.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Roster = preload("res://src/sim/siege/siege_session_roster.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const RAVEN := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
const SALT := "res://tests/sim/fixtures/salt_road_d2_night.json"
const GEN := 165708
const HERO := 10
const ROSTER_ARG := 12
const VEST_COLUMN := 30
const BODY_COLUMNS := 6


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


func test_paid_steel_vest_absorbs_actual_damage_and_settles_raven_day_three() -> void:
	_play(RAVEN, 1300)


func test_paid_steel_vest_absorbs_actual_damage_and_settles_salt_raid() -> void:
	_play(SALT, 1545)


func _open(db: GameDB, path: String, gear: int) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return null
	var gold := state.gold
	if gear != HeroProgress.Gear.NONE:
		assert_eq(HeroProgress.equip(state, HERO, gear, db), "")
		assert_eq(state.gold, gold - HeroProgress.gear_cost(db, gear))
		assert_eq(state.ledger.entries[-1]["reason"], "gear")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return null
	assert_true(CampaignBattle.begin(state, state.phase == CampaignState.Phase.NIGHT))
	return state


func _play(path: String, seed_value: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var losses: Array[Dictionary] = []
	for gear: int in [HeroProgress.Gear.NONE, HeroProgress.Gear.VEST]:
		var state := _open(db, path, gear)
		if state == null:
			return
		var replay := CampaignBattle.scenario(state, db)
		assert_eq(replay.rng_seed, seed_value)
		var world := BattleSetup.from_replay(db, replay)
		assert_true(Town.first(world))
		var hero := world.get_squad(world.supplies.deployment[HERO])
		assert_true(hero != null and hero.members.size() == 1)
		if hero == null or hero.members.size() != 1:
			return
		assert_eq(hero.hero_gear, gear)
		var marker := PackedInt64Array([0x56455354, hero.id, db.rules.heroes.vest_armor])
		assert_eq(Checked.new().capture(world, GEN).slice(-3) == marker, gear != 0)
		var runner := SimRunner.new(world, false)
		if not runner.begin_defense(state, GEN):
			fail("paid armor control refused: " + SiegeRefusal.text())
			return
		assert_eq(runner.live.owner.snapshot().slice(-3) == marker, gear != 0)
		assert_true(runner.live.enable_display(world))
		var first := _incoming(world, hero, runner, replay, gear)
		losses.append(first)
		if gear == HeroProgress.Gear.VEST and not first.is_empty():
			assert_eq(
				Verify.verify(state, replay, world, GEN + 1), "", "replay the live vested hit"
			)
			_finish(runner, replay, state)
	if losses.size() != 2 or losses[0].is_empty() or losses[1].is_empty():
		return
	assert_eq(losses[0].packet, losses[1].packet, "same hit source, raw damage and tick")
	assert_true(
		DataConvert.to_int(losses[1].loss) < DataConvert.to_int(losses[0].loss),
		"the same blow must cost less HP with paid armor"
	)
	print("Paid vest actual hit ", seed_value, ": ", losses)


func _queue(runner: SimRunner, replay: Replay, cmd: SimCommand) -> void:
	if runner.queue_command(cmd):
		replay.record(cmd)
	else:
		fail("valid order rejected: %s / %s" % [cmd.get_kind(), runner.refusal])


func _incoming(
	world: SimWorld, hero: SimSquad, runner: SimRunner, replay: Replay, gear: int
) -> Dictionary:
	var soldier := hero.members[0]
	var target := -1
	for tick in range(1, 2401):
		if tick == 2:
			var enemy := world.allied_squads(1)
			if not enemy.is_empty():
				target = enemy[0].id
				_queue(
					runner, replay, AttackCommand.create(tick, PackedInt32Array([hero.id]), target)
				)
		var hp := soldier.hp
		runner.start(1)
		var events := runner.collect()
		events.append_array(runner.live.take_display(world))
		if world.cpp_failed or soldier.hp <= 0 or world.tick != tick:
			break
		var hits: Array[SimEvent] = []
		for event: SimEvent in events:
			if event.type == SimEvent.Type.HIT and event.target_id == soldier.id:
				hits.append(event)
		if hits.size() != 1:
			continue
		var hit := hits[0]
		assert_eq(hero.carried_engine, -1)
		assert_true(hero.guard_until <= world.tick)
		var raw := maxi(1, hit.amount - world.supplies.armor)
		var vest := world.db.rules.heroes.vest_armor
		var without := Champion.ward(world, soldier, hero.drill.endure(raw))
		var with := Champion.ward(world, soldier, hero.drill.endure(maxi(1, raw - vest)))
		var loss := hp - soldier.hp
		# Find a blow whose rounding can actually distinguish the implementation;
		# there may be earlier hits with identical warded damage.
		if without == with:
			continue
		assert_eq(loss, with if gear == HeroProgress.Gear.VEST else without)
		return {"packet": [tick, hit.source_id, hit.amount, hit.critical], "loss": loss}
	fail("no distinguishable actual attack on the hero at t%d, target %d" % [world.tick, target])
	return {}


func _finish(runner: SimRunner, replay: Replay, state: CampaignState) -> void:
	var w := runner.world
	while w.tick < w.siege.assault_end + 2400 and w.get_winner() == SimWorld.NO_WINNER:
		runner.start(100)
		runner.collect()
		runner.live.take_display(w)
		if runner.last_tick_count <= 0 or w.cpp_failed:
			break
	assert_eq(runner.live.stopped, "")
	assert_eq(runner.live.dropped, 0)
	assert_eq(w.cpp_ticks, w.tick)
	assert_true(w.get_winner() in [0, 1], "ordinary native battle reached an outcome")
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + 2), "", "terminal replay from accepted orders")
	assert_true(runner.live.settle(state, w), "the real owner settles the gear battle")
	assert_empty(state.audit())
	assert_true(state.verified)
	for row: Dictionary in state.roster:
		if DataConvert.to_int(row["id"]) == HERO:
			assert_eq(DataConvert.to_int(row["gear"]), HeroProgress.Gear.VEST)
			print(
				"Paid vest terminal ",
				state.story_id,
				": ",
				w.tick,
				" ticks, winner ",
				w.get_winner()
			)
			return
	fail("the permanently equipped hero was not retained")


func test_vest_cold_packet_preserves_v5_and_rejects_malformed_or_foreign_rows() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var plain := _wire(db, HeroProgress.Gear.NONE)
	var vested := _wire(db, HeroProgress.Gear.VEST)
	if plain.is_empty() or vested.is_empty():
		return
	var args: Array = vested.args
	var walls: PackedFloat64Array = vested.walls
	var normal: PackedFloat64Array = plain.args[ROSTER_ARG]
	var data: PackedFloat64Array = args[ROSTER_ARG]
	assert_eq(normal[0], float(Roster.VERSION))
	assert_eq(data[0], float(Roster.VEST_VERSION))
	var expected := data.slice(0, 3)
	expected[0] = Roster.VERSION
	var row := 3
	var slot := -1
	var other := -1
	for i in _order_count(args):
		expected.append_array(data.slice(row, row + VEST_COLUMN))
		if i + 1 == vested.hero:
			slot = row + VEST_COLUMN
		else:
			other = row + VEST_COLUMN
			assert_eq(data[other], 0.0)
		var end := row + VEST_COLUMN + 1 + int(data[row + 5])
		end += int((args[5] as PackedFloat64Array)[4 * i + 3]) * BODY_COLUMNS
		expected.append_array(data.slice(row + VEST_COLUMN + 1, end))
		row = end
	expected.append_array(data.slice(row))
	assert_eq(
		expected, normal, "remove only the unrequested column: ordinary initial bytes are exact"
	)
	assert_true(slot > VEST_COLUMN and other > VEST_COLUMN)
	if slot < 0 or other < 0:
		return
	assert_eq(data[slot], float(db.rules.heroes.vest_armor))
	assert_true(_admitted(plain.args as Array, normal, plain.walls as PackedFloat64Array))
	assert_true(_admitted(args, data, walls))
	for malformed_value: float in [-1.0, 0.0, 100.5, INF, 101.0]:
		var broken := data.duplicate()
		broken[slot] = malformed_value
		assert_false(
			_admitted(args, broken, walls), "reject malformed armor amount %s" % malformed_value
		)
	var wrong_owner := data.duplicate()
	wrong_owner[other] = wrong_owner[slot]
	assert_false(_admitted(args, wrong_owner, walls), "reject multiple vested squads")
	wrong_owner[slot] = 0
	assert_false(_admitted(args, wrong_owner, walls), "reject a vest on another roster row")
	var stale := data.duplicate()
	stale[0] = Roster.VERSION
	assert_false(_admitted(args, stale, walls), "a v6 row cannot masquerade as the legacy stride")
	var no_town := args.duplicate()
	var defense := (args[-1] as PackedFloat64Array).duplicate()
	defense[0] -= Town.YARD_MODE
	no_town[-1] = defense
	assert_false(_admitted(no_town, data, walls), "do not grant armor from a non-Town envelope")
	# A configured zero effect stays on the exact legacy bytes, even if bought.
	db.rules.heroes.vest_armor = 0
	var zero := _wire(db, HeroProgress.Gear.VEST)
	if not zero.is_empty():
		assert_eq((zero.args as Array)[ROSTER_ARG], normal)


func test_vest_authoring_requires_the_town_campaign_hero() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _open(db, RAVEN, HeroProgress.Gear.VEST)
	if state == null:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var hero := world.get_squad(world.supplies.deployment[HERO])
	assert_true(Roster._hero_gear_fits(hero, world))
	var nonhero := world.squads[0]
	assert_false(nonhero.def.has_tag(&"hero"))
	nonhero.hero_gear = HeroProgress.Gear.VEST
	assert_false(
		Roster._hero_gear_fits(nonhero, world), "plain infantry cannot carry the hero vest"
	)
	nonhero.hero_gear = HeroProgress.Gear.NONE
	var commander := world.commander
	world.commander = null
	assert_false(Roster._hero_gear_fits(hero, world), "a field expedition has no Town contract")
	world.commander = commander
	var second := world.spawn_squad(&"captain", 0, hero.anchor, Vector2.RIGHT, 1)
	assert_true(second != null)
	assert_false(Roster._hero_gear_fits(hero, world), "two captains cannot share one Town hero ID")


func _order_count(args: Array) -> int:
	return (args[5] as PackedFloat64Array).size() / 4


func _admitted(args: Array, initial: PackedFloat64Array, walls: PackedFloat64Array) -> bool:
	var owner := SiegeSession._open()
	if owner == null:
		return false
	if not walls.is_empty() and not owner.call(&"field_walls", walls):
		return false
	var copy := args.duplicate()
	copy[ROSTER_ARG] = initial
	return DataConvert.to_bool(owner.callv(&"bootstrap", copy))


func _wire(db: GameDB, gear: int) -> Dictionary:
	var state := _open(db, RAVEN, gear)
	if state == null:
		return {}
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var setup := SiegeSession.Defense.configuration(world, true)
	var sample := SiegeSession.Ring.fresh(db, world.rng_seed, world.army_balance, setup)
	if setup.is_empty() or sample == null:
		fail("expected town defense configuration")
		return {}
	sample.attacker_controlled = false
	sample.siege_tuning = world.siege_tuning
	sample.castle_balance = world.castle_balance
	sample.siege.tower_rate = world.siege.tower_rate
	var data := Roster.capture(world, sample)
	if data.is_empty():
		fail("expected town roster: " + SiegeRefusal.text())
		return {}
	data["wave_templates"] = Director.roster(world, sample, data.roster as Array)
	var capture := Packet.new()
	SiegeSession._launch(capture, sample, GEN, world.siege.assault_end, setup, data, world)
	if capture.args.size() != 15:
		fail("authentic boot packet was not captured: " + SiegeRefusal.text())
		return {}
	return {"args": capture.args, "hero": world.supplies.deployment[HERO], "walls": capture.walls}
