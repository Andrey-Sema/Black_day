extends TestCase
## A paid Raven Keep recruit morning with an authored reserve and a naturally rolled
## unarmed barn. The two objectives, and their native receipt fields, are independent.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Proof = preload("res://tools/act1_defense_replay.gd")
const FIXTURE := "res://tests/sim/fixtures/raven_recruit_reserve_barn.json"
const GEN := 197420
const PURSE := 3331
const RESERVE_ID := 4
const DRAGOON_ID := 14


class Fight:
	var state: CampaignState
	var replay: Replay
	var sim: SimRunner

	func step(amount: int) -> void:
		sim.start(amount)
		sim.collect()

	func give(order: SimCommand) -> bool:
		if not sim.queue_command(order):
			return false
		replay.record(order)
		return true

	func move(id: int, point: Vector2) -> bool:
		return give(MoveCommand.create(sim.world.tick + 1, PackedInt32Array([id]), point.round()))

	func gate(g: SiegeSegment, action: SiegeCommand.Action) -> bool:
		if not give(SiegeCommand.create(sim.world.tick + 1, action, g.index)):
			return false
		step(1)
		return true

	func active() -> bool:
		return (
			sim.world.get_winner() == SimWorld.NO_WINNER
			and not sim.world.cpp_failed
			and sim.live.stopped.is_empty()
		)

	func march(point: Vector2, threshold: float, limit: int, claim := false) -> bool:
		if not move(DRAGOON_ID, point):
			return false
		var end := sim.world.tick + limit
		while sim.world.tick < end and active():
			step(20)
			var group := sim.world.get_squad(DRAGOON_ID)
			if group == null or group.members.is_empty():
				return false
			if claim and sim.world.siege.incidents.barn_taken:
				return true
			if not claim and group.anchor.distance_to(point) < threshold:
				return true
		return false


func test_the_reserve_and_unarmed_barn_settle_once_after_a_signed_continue() -> void:
	_play_barn(false)


func test_the_reserve_and_armed_barn_spawn_bandits_and_settle_once() -> void:
	_play_barn(true)


func _play_barn(armed: bool) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _numbers()
	if armed:
		# Independently force this incident in the otherwise identical signed fixture.
		db.rules.events.barn_bandit_chance = 10000
	var fight := _cold(db)
	if fight == null:
		return
	var w := fight.sim.world
	if not fight.sim.begin_defense(fight.state, GEN):
		fail(SiegeRefusal.text())
		return
	var gate := _south(w.siege.fortress)
	if gate == null:
		fail("the fixture must have its south gate")
		return
	if not _take_purse(fight, gate, armed):
		return
	assert_true(w.opening.complete)
	assert_eq(w.opening.held, w.opening.needed)
	assert_eq(w.supplies.found_gold, PURSE)
	assert_eq(fight.state.gold, 5295, "the live battle has not paid its settlement early")
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(Proof.verify(fight.state, fight.replay, w, GEN + 1), "")
	var resumed := _continue(fight)
	if resumed == null:
		return
	_finish(resumed)


func test_the_new_contract_does_not_admit_escort_raid_or_a_moved_purse() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var fight := _cold(_numbers())
	if fight == null:
		return
	var w := fight.sim.world
	var works := SiegeSession.Defense.configuration(w, true)
	var samples := SiegeSession.Ring.fresh(w.db, w.rng_seed, w.army_balance, works)
	samples.attacker_controlled = false
	samples.siege_tuning = w.siege_tuning
	samples.castle_balance = w.castle_balance
	var captured := SiegeSession.Roster.capture(w, samples)
	if captured.is_empty():
		fail("the fixture needs valid garrison templates")
		return
	# Admission-level substitutions only: none are a purported authored or played campaign.
	var point := w.siege.incidents.barn_spot
	var oaths := w.commander.oaths
	for armed: bool in [false, true]:
		w.siege.incidents.barn_bandits = armed
		w.opening.kind = "escort"
		assert_true(
			Director.roster(w, samples, (captured.roster as Array).duplicate(true)).is_empty()
		)
		w.opening.kind = "reserve"
		w.commander.raid = true
		assert_true(
			Director.roster(w, samples, (captured.roster as Array).duplicate(true)).is_empty()
		)
		w.commander.raid = false
		w.commander.oaths = AssaultDirector.Oath.DREAD
		assert_true(
			Director.roster(w, samples, (captured.roster as Array).duplicate(true)).is_empty()
		)
		w.commander.oaths = oaths
		w.siege.incidents.barn_spot = point + Vector2(2, 0)
		assert_true(
			Director.roster(w, samples, (captured.roster as Array).duplicate(true)).is_empty()
		)
		w.siege.incidents.barn_spot = point


static func _numbers() -> GameDB:
	# Closed test terms: hold against a smaller, fixed enemy instead of tying this
	# receipt test to the difficulty of today's live Raven Keep.
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var d := db.rules.director
	d.story_first_day_gold.fill(6300)
	d.story_last_day_gold.fill(6300)
	d.challenge_budget_percent.fill(80)
	d.challenge_deadline_percent = [220, 308, 420]
	d.challenge_extra_squads.fill(0)
	d.challenge_extra_ladders.fill(0)
	d.challenge_waves.fill(3)
	d.side_front_day = 0
	var events := db.rules.events
	events.find_chance = 0
	events.barn_chance = 4500
	events.barn_gold_min = 2120
	events.barn_gold_max = 3830
	events.barn_bandit_chance = 1200
	events.barn_reach = 70.0
	var row: Dictionary = db.story.nodes["raven_keep"].duplicate(true)
	row["seed"] = 500084
	db.story.nodes["raven_keep"] = row
	db.get_unit(SiegeIncidents.BANDITS).squad_size = 7
	return db


func _cold(db: GameDB) -> Fight:
	var signed := FileAccess.get_file_as_string(FIXTURE)
	var state := CampaignCodec.decode(signed, db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		fail("the paid signed preparation must reopen: %s" % CampaignCodec.trouble)
		return null
	assert_eq(state.day, 1)
	assert_eq(state.gold, 5295)
	assert_eq(state.roster.size(), 16)
	assert_eq(state.oaths, AssaultDirector.Oath.NIGHT_RAIDS)
	if not CampaignBattle.begin(state, false):
		fail("the signed campaign must enter its actual day")
		return null
	var f := Fight.new()
	f.state = state
	f.replay = CampaignBattle.scenario(state, db)
	f.sim = SimRunner.new(BattleSetup.from_replay(db, f.replay), false)
	assert_eq(f.replay.rng_seed, 500221)
	assert_eq(f.sim.world.siege.incidents.barn_gold, PURSE)
	return f


static func _south(fort: SiegeFortress) -> SiegeSegment:
	for gate: SiegeSegment in fort.side_gates:
		if CastleSides.of_section(fort, gate.index) == CastleSides.SOUTH:
			return gate
	return null


func _take_purse(f: Fight, gate: SiegeSegment, armed: bool) -> bool:
	var w := f.sim.world
	assert_eq(w.opening.kind, "reserve")
	assert_false(w.opening.complete)
	assert_eq(w.siege.incidents.barn_bandits, armed)
	assert_false(w.siege.incidents.barn_taken)
	if not f.move(RESERVE_ID, w.opening.point):
		fail("the swordsmen must be able to hold the reserve")
		return false
	f.step(1)
	if not gate.grate_raised and not f.gate(gate, SiegeCommand.Action.RAISE_GRATE):
		fail("the south grate must open")
		return false
	if not gate.leaves_open and not f.gate(gate, SiegeCommand.Action.OPEN_GATE):
		fail("the south leaves must open")
		return false
	var wall := w.siege.fortress
	var outward := wall.outward(gate)
	var outside := (wall.center(gate) + outward * 190.0).round()
	var barn := w.siege.incidents.barn_spot
	var route := Vector2(barn.x, outside.y)
	var inside := (wall.center(gate) - outward * 200.0).round()
	if (
		not f.march(outside, 45.0, 1050)
		or not f.march(route, 110.0, 1300)
		or not f.march(barn, 70.0, 1000, true)
	):
		fail("the dragoon must leave the south gate and physically visit the barn")
		return false
	var finder := w.get_squad(DRAGOON_ID)
	assert_true(
		finder.members.any(func(man: SimUnit) -> bool: return man.pos.distance_to(barn) <= 70.0),
		"a real surviving dragoon was next to the barn"
	)
	assert_eq(w.supplies.found_gold, PURSE)
	var ambush: Array[SimSquad] = []
	for group: SimSquad in w.squads:
		if (
			group.team == 1
			and group.def.id == SiegeIncidents.BANDITS
			and group.anchor.distance_to(barn) < 300.0
		):
			ambush.append(group)
	assert_eq(ambush.size(), 1 if armed else 0, "only an armed barn enlists one ambush")
	if armed and ambush.size() == 1:
		assert_eq(ambush[0].members.size(), 7)
		assert_eq(ambush[0].target_squad_id, DRAGOON_ID)
		assert_eq(ambush[0].stance, SimSquad.Stance.AGGRESSIVE)
	if not f.march(outside, 125.0, 1450) or not f.march(inside, 100.0, 850):
		fail("the dragoon must return through the south gate")
		return false
	return true


func _continue(original: Fight) -> Fight:
	const SLOT := "reserve_barn_fixture"
	var w := original.sim.world
	var path := BattleSave.story_path(SLOT)
	var error := BattleSave.write(
		w, original.replay, 0, CampaignCodec.encode(original.state), "", path, SLOT
	)
	if error != OK:
		fail("the native active battle must save")
		return null
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	if saved == null:
		fail("the native checkpoint must reopen")
		return null
	var resumed := Fight.new()
	resumed.state = CampaignCodec.decode(saved.campaign, w.db, true)
	resumed.replay = saved.replay
	var copied := BattleSetup.from_replay(w.db, saved.replay)
	resumed.sim = SimRunner.new(copied, false)
	if (
		resumed.state == null
		or not resumed.sim.begin_defense(resumed.state, GEN + 2)
		or not resumed.sim.live.restore(
			copied, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	):
		fail("Continue must reproduce the kept reserve and the collected barn purse")
		return null
	assert_eq(copied.cpp_ticks, w.cpp_ticks)
	assert_true(copied.opening.complete)
	assert_true(copied.siege.incidents.barn_taken)
	assert_eq(copied.supplies.found_gold, PURSE)
	assert_empty(copied.validate())
	return resumed


func _finish(f: Fight) -> void:
	var w := f.sim.world
	while w.tick < w.siege.assault_end + 2800 and f.active():
		f.step(100)
	assert_false(w.cpp_failed, f.sim.live.stopped)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(f.sim.dropped_ticks, 0)
	assert_empty(w.validate())
	assert_eq(w.get_winner(), 0, "the fixed fixture must survive to settlement")
	var owner: SiegeSession = f.sim.live.owner
	var receipt: Dictionary = owner._native.call(&"receipt", owner._generation, w.tick)
	assert_eq(receipt.get("opening_complete"), true)
	assert_eq(receipt.get("barn_taken"), true)
	assert_eq(receipt.get("found_gold"), PURSE)
	assert_true(f.sim.live.settle(f.state, w))
	assert_eq(f.state.phase, CampaignState.Phase.NIGHT)
	assert_true(f.state.barn_found)
	assert_true(CampaignBattle.barn_today(f.state).is_empty())
	assert_empty(f.state.audit())
	var paid := f.state.gold
	assert_false(f.sim.live.settle(f.state, w))
	assert_eq(f.state.gold, paid, "the verified receipt cannot pay twice")
