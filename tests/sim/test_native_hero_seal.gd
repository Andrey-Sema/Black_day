# gdlint: disable=max-returns
extends TestCase
## A paid command seal reduces the actual C++ Rally timer; a valid signed day
## or raid must not switch solvers because the player used the equipment menu.
const RAVEN := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
const SALT := "res://tests/sim/fixtures/salt_road_d2_night.json"
const GEN := 20875
const HERO := 10
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Roster = preload("res://src/sim/siege/siege_session_roster.gd")


func test_paid_seal_rallies_in_real_raven_day_three() -> void:
	_case(RAVEN, 1300, PackedInt32Array([2, 5, 6]))


func test_paid_seal_rallies_in_real_salt_second_night() -> void:
	_case(SALT, 1545, PackedInt32Array([1]))


func test_paid_seal_survives_a_won_battle_and_casualty_settlement() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := StoryProfile.new().prepare(db, "raven_keep")
	var before := state.gold
	assert_eq(HeroProgress.equip(state, HERO, HeroProgress.Gear.SEAL, db), "")
	assert_eq(state.gold, before - HeroProgress.gear_cost(db, HeroProgress.Gear.SEAL))
	# Real current rules, ordinary initial treasury, no trial grants or modified
	# enemy balance. Prepare through the same paid actions as a regular player.
	StoryBot.prepare(db, state)
	var retry := CampaignCodec.encode(state)
	state = CampaignCodec.decode(retry, db)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	var ready := runner.begin_defense(state, GEN)
	assert_true(ready, SiegeRefusal.text())
	if not ready:
		return
	var hero := w.supplies.deployment[HERO]
	assert_true(_order(runner, replay, hero))
	_run(runner, 1)
	assert_eq(w.get_squad(hero).support_ready, 241)
	_finish(runner, replay, state, retry)
	assert_eq(w.get_winner(), 0, "prepared defense is a real native victory")
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	assert_true(state.verified)
	for row: Dictionary in state.roster:
		if row["id"] == HERO:
			assert_true(DataConvert.to_int(row["xp"]) > 0, "surviving hero earned battle XP")
			assert_eq(DataConvert.to_int(row["gear"]), HeroProgress.Gear.SEAL)
			return
	fail("the victor lost his permanent hero")


func test_seal_requires_the_single_defending_rally_hero_and_town_contract() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var fight := _open(RAVEN, db, HeroProgress.Gear.SEAL, false)
	if fight.is_empty():
		return
	var runner: SimRunner = fight[0]
	var w := runner.world
	var hero := w.get_squad(w.supplies.deployment[HERO])
	assert_true(Roster._hero_gear_fits(hero, w))
	var nonhero: SimSquad
	for squad in w.squads:
		if not squad.def.has_tag(&"hero"):
			nonhero = squad
			break
	assert_true(nonhero != null)
	if nonhero == null:
		return
	nonhero.hero_gear = HeroProgress.Gear.SEAL
	assert_false(Roster._hero_gear_fits(nonhero, w), "only Rally's own hero")
	assert_true(SiegeSession._begin_defense(w, GEN, true) == null)
	assert_true("roster:" in SiegeRefusal.text(), SiegeRefusal.text())
	nonhero.hero_gear = HeroProgress.Gear.NONE
	hero.hero_gear = HeroProgress.Gear.VEST
	assert_false(Roster._hero_gear_fits(hero, w), "incoming armour has no contract")
	hero.hero_gear = HeroProgress.Gear.SEAL
	var commander := w.commander
	w.commander = null
	assert_false(Roster._hero_gear_fits(hero, w), "an expedition has no defending Rally packet")
	w.commander = commander
	# A non-town defense has no cooldown field. Never grant an unimplemented seal.
	var turrets := w.siege.ring_turrets
	var buildings := w.siege.works.buildings
	w.siege.ring_turrets = null
	w.siege.works.buildings = []
	assert_false(Town.first(w))
	assert_false(Roster._hero_gear_fits(hero, w))
	w.siege.ring_turrets = turrets
	w.siege.works.buildings = buildings
	# The town packet publishes a zero hero when two defending captains exist.
	var second := w.spawn_squad(&"captain", 0, hero.anchor, Vector2.RIGHT, 1)
	assert_true(second != null)
	assert_false(Roster._hero_gear_fits(hero, w), "ambiguous hero disables the packet")


func _case(path: String, seed_value: int, affected: PackedInt32Array) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	# Both solvers preserve the ordinary cooldown. The GDScript paid control
	# is the oracle for the already present native Rally packet.
	for gear: int in [HeroProgress.Gear.NONE, HeroProgress.Gear.SEAL]:
		var expected := 360 if gear == HeroProgress.Gear.NONE else 240
		var reference := _open(path, db, gear, false)
		if reference.is_empty():
			return
		var plain: SimRunner = reference[0]
		assert_eq(plain.world.rng_seed, seed_value)
		_rally_timeline(plain, reference[1] as Replay, expected, affected)
		var fight := _open(path, db, gear, true)
		if fight.is_empty():
			return
		var runner: SimRunner = fight[0]
		assert_eq(runner.world.rng_seed, seed_value)
		_rally_timeline(runner, fight[1] as Replay, expected, affected)
		if gear == HeroProgress.Gear.SEAL:
			_finish(runner, fight[1] as Replay, fight[2] as CampaignState, str(fight[3]))


func _open(path: String, db: GameDB, gear: int, native: bool) -> Array:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return []
	var gold := state.gold
	if gear != HeroProgress.Gear.NONE:
		assert_eq(HeroProgress.equip(state, HERO, gear, db), "")
		assert_eq(state.gold, gold - HeroProgress.gear_cost(db, gear))
		assert_eq(state.ledger.entries[-1]["reason"], "gear")
		assert_eq(state.ledger.entries[-1]["amount"], -HeroProgress.gear_cost(db, gear))
	assert_empty(state.audit())
	var retry := CampaignCodec.encode(state)
	state = CampaignCodec.decode(retry, db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return []
	var raid := state.phase == CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, raid))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	assert_true(Town.first(w), "this branch publishes the Rally packet")
	var hero := w.get_squad(w.supplies.deployment[HERO])
	assert_eq(hero.hero_gear, gear)
	var runner := SimRunner.new(w, false)
	if native:
		var ready := runner.begin_defense(state, GEN)
		assert_true(ready, SiegeRefusal.text())
		if not ready:
			return []
	else:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	return [runner, replay, state, retry]


func _rally_timeline(
	runner: SimRunner, replay: Replay, cooldown: int, expected: PackedInt32Array
) -> void:
	var w := runner.world
	var hero := w.supplies.deployment[HERO]
	assert_true(_order(runner, replay, hero))
	_run(runner, 1)
	assert_eq(w.tick, 1)
	assert_eq(w.get_squad(hero).support_ready, 1 + cooldown)
	var changed := PackedInt32Array()
	for squad in w.squads:
		if squad.team == 0 and squad.rally_until == 121:
			changed.append(squad.id)
			assert_eq(squad.shock, 0)
	assert_eq(changed, expected, "the same allied companies actually gain Rally's buff")
	assert_false(_order(runner, replay, hero), "cannot rally twice immediately")
	_run(runner, cooldown - 1)
	assert_eq(w.tick, cooldown)
	assert_false(_order(runner, replay, hero), "cannot rally one tick before expiry")
	_run(runner, 1)
	assert_eq(w.tick, cooldown + 1)
	assert_true(_order(runner, replay, hero), "can rally precisely at cooldown expiry")
	_run(runner, 1)
	assert_eq(w.get_squad(hero).support_ready, 2 * cooldown + 2)
	assert_eq(w.get_squad(hero).rally_until, cooldown + 122)
	assert_empty(w.validate())


func _order(runner: SimRunner, replay: Replay, hero: int) -> bool:
	var cmd := HeroCommand.create(runner.world.tick + 1, hero)
	if not runner.queue_command(cmd):
		return false
	replay.record(cmd)
	return true


func _run(runner: SimRunner, ticks: int) -> void:
	while ticks > 0 and runner.world.get_winner() == SimWorld.NO_WINNER:
		var step := mini(100, ticks)
		runner.start(step)
		runner.collect()
		if runner.live != null:
			assert_eq(runner.live.stopped, "")
		if runner.last_tick_count == 0:
			fail("stopped before the requested tick")
			return
		ticks -= step


func _finish(runner: SimRunner, replay: Replay, state: CampaignState, retry: String) -> void:
	var w := runner.world
	# Signed in-battle save and accepted journal. The resumed native owner must
	# restore exactly the cooldown we observed on the original battlefield.
	var encoded := CampaignCodec.encode(state)
	var path := "user://native-paid-seal-%s.json" % state.story_id
	assert_eq(BattleSave.write(w, replay, 0, encoded, retry, path), OK)
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	assert_true(saved != null)
	if saved == null:
		return
	var restored := CampaignCodec.decode(saved.campaign, w.db, true)
	assert_true(restored != null and restored.verified, CampaignCodec.trouble)
	if restored == null:
		return
	var copy := BattleSetup.from_replay(w.db, saved.replay)
	var resumed := SimRunner.new(copy, false)
	var ready := resumed.begin_defense(restored, GEN + 1)
	assert_true(ready, SiegeRefusal.text())
	if not ready:
		return
	assert_true(
		resumed.live.restore(
			copy, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		),
		"signed midbattle owner restore"
	)
	var hero := w.supplies.deployment[HERO]
	assert_eq(copy.get_squad(hero).support_ready, w.get_squad(hero).support_ready)
	assert_eq(copy.get_squad(hero).rally_until, w.get_squad(hero).rally_until)
	_run(runner, w.siege.assault_end + 2400)
	_run(resumed, copy.siege.assault_end + 2400)
	assert_true(w.get_winner() in [0, 1], "genuine day/raid terminal result")
	assert_eq(copy.get_winner(), w.get_winner())
	assert_eq(copy.tick, w.tick)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(copy.cpp_ticks, copy.tick)
	assert_eq(runner.live.dropped, 0)
	assert_eq(resumed.live.dropped, 0)
	assert_empty(w.validate())
	assert_empty(copy.validate())
	assert_true(runner.live.settle(state, w), "paid gear day settles")
	assert_true(resumed.live.settle(restored, copy), "resumed paid gear day settles")
	assert_eq(CampaignCodec.encode(state), CampaignCodec.encode(restored))
	assert_true(state.verified)
	assert_empty(state.audit())
	print(
		"Paid seal terminal: ",
		state.story_id,
		" day ",
		state.day,
		", ",
		w.tick,
		" native ticks, winner ",
		w.get_winner(),
		"; signed continuation and settlement"
	)
	for row: Dictionary in state.roster:
		if row["id"] == HERO:
			assert_eq(DataConvert.to_int(row.get("gear")), HeroProgress.Gear.SEAL)
			return
	fail("the permanent hero's paid gear was not retained")
