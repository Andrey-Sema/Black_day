extends TestCase
## The player's orders during the night raid of Raven Keep on the C++ owner: a move, a group
## march in line, a stance, a fire mode and an attack on a raider are all taken (the owner
## used to refuse every raid order, so a click had no effect), and so is a reinforcement
## hired from the panel (RaidHireCommand), which lands by the well and joins the army.
## "Continue" after those orders restores the owner to the same snapshot, and the raid still
## finishes with a valid world and settles from the owner's receipt.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const GEN := 62811
const RaidHire = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Care = preload("res://src/sim/siege/siege_session_morale.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const ReplayCheck = preload("res://tools/act1_defense_replay.gd")


func _completed_before(db: GameDB, id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var cursor := id
	while cursor != db.story.start:
		var parent := ""
		for prior: String in db.story.order:
			if cursor in db.story.next_after(prior):
				parent = prior
				break
		if parent.is_empty():
			break
		out.insert(0, parent)
		cursor = parent
	return out


## Raven Keep after its first day, played and settled on the C++ owner alone.
func _raid_state(db: GameDB) -> CampaignState:
	var story := StoryProfile.new()
	story.completed = _completed_before(db, "raven_keep")
	story.prepare(db, "raven_keep")
	var state := story.battle
	StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("the first day did not begin")
		return null
	var trial := Day.new()
	if not trial.begin(state, db, GEN - 1):
		fail("the first day was refused")
		return null
	while trial.session._tick < 12000 and trial.session.step():
		pass
	if not trial.settle(state, GEN - 1) or not CampaignBattle.raid_due(state):
		fail("the first day did not end in a due raid")
		return null
	return state


func _step(runner: SimRunner, ticks: int) -> bool:
	runner.start(ticks)
	runner.collect()
	if runner.world.cpp_failed or not runner.live.stopped.is_empty():
		fail("owner stopped at tick %d: %s" % [runner.world.tick, runner.live.stopped])
		return false
	return true


func _free(w: SimWorld) -> Array[SimSquad]:
	var out: Array[SimSquad] = []
	for s in w.squads:
		if (
			s.team == 0
			and s.is_alive()
			and not s.routed
			and s.wall_section < 0
			and s.def.has_tag(&"infantry")
			and not s.def.is_ranged()
			and not s.def.has_tag(&"hero")
		):
			out.append(s)
	return out


func _shooter(w: SimWorld) -> SimSquad:
	for s in w.squads:
		if s.team == 0 and s.is_alive() and not s.routed and s.def.is_ranged():
			return s
	return null


func _raider(w: SimWorld, near: Vector2) -> SimSquad:
	var best: SimSquad = null
	for s in w.squads:
		if s.team != 1 or not s.is_alive() or s.def.flyer:
			continue
		if best == null or s.anchor.distance_to(near) < best.anchor.distance_to(near):
			best = s
	return best


func _take(runner: SimRunner, cmd: SimCommand, taken: Array[SimCommand], what: String) -> bool:
	if not runner.queue_command(cmd):
		fail("the owner refused the raid order: %s" % what)
		return false
	taken.append(cmd)
	return _step(runner, 1)


## The raid after the first day, admitted on C++ through the game's runner.
func _raid(db: GameDB, state: CampaignState, generation: int) -> SimRunner:
	if not CampaignBattle.begin(state, true):
		fail("the raid did not begin")
		return null
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, generation):
		fail("the raid on C++: %s" % SimRoute.refusal(w, true))
		return null
	return runner


## Holds a shooter's fire, then looses it again.
func _fire_modes(runner: SimRunner, taken: Array[SimCommand]) -> bool:
	var w := runner.world
	var shooter := _shooter(w)
	if shooter == null:
		return true
	var hold := SetFireModeCommand.create(w.tick + 1, [shooter.id], SimSquad.FireMode.HOLD_FIRE)
	if not _take(runner, hold, taken, "hold fire"):
		return false
	var loose := SetFireModeCommand.create(w.tick + 1, [shooter.id], SimSquad.FireMode.AT_WILL)
	return _take(runner, loose, taken, "fire at will")


func _orders(runner: SimRunner, taken: Array[SimCommand]) -> bool:
	var w := runner.world
	var free := _free(w)
	assert_true(free.size() >= 3, "free courtyard squads for the raid orders")
	if free.size() < 3:
		return false
	var one := free[0]
	var step := MoveCommand.create(w.tick + 1, [one.id], (one.anchor + Vector2(-40, 0)).round())
	var pair: PackedInt32Array = [free[1].id, free[2].id]
	var middle := ((free[1].anchor + free[2].anchor) * 0.5 + Vector2(-30, 20)).round()
	if (
		not _take(runner, step, taken, "move")
		or not _take(runner, MoveCommand.create(w.tick + 1, pair, middle), taken, "group line")
		or not _take(
			runner,
			SetStanceCommand.create(w.tick + 1, [one.id], SimSquad.Stance.AGGRESSIVE),
			taken,
			"stance"
		)
	):
		return false
	if not _fire_modes(runner, taken):
		return false
	while w.tick < w.siege.assault_end and runner.live.winner < 0:
		if not _step(runner, 10):
			return false
		var raider := _raider(w, one.anchor)
		if raider == null or not one.is_alive() or one.routed:
			continue
		var attack := AttackCommand.create(w.tick + 1, [one.id], raider.id)
		if attack.validate(w).is_empty() and runner.queue_command(attack):
			taken.append(attack)
			return _step(runner, 1)
	fail("no courtyard squad was ordered onto a raider")
	return false


## Restores the raid in a fresh world from its orders and compares the two owners.
func _continues(
	db: GameDB, state: CampaignState, runner: SimRunner, taken: Array[SimCommand]
) -> void:
	var w := runner.world
	var restored := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var resumed := SimRunner.new(restored, false)
	if not resumed.begin_defense(state, GEN + 1):
		fail("the restored raid was not admitted")
		return
	if not resumed.live.restore(restored, w.tick, taken, Proof.claim(w)):
		fail("the owner could not restore the raid with its orders")
		return
	var left := runner.live.owner.snapshot()
	var right := resumed.live.owner.snapshot()
	assert_true(left.slice(2) == right.slice(2), "restored raid differs from the saved one")


func _finish(
	runner: SimRunner, state: CampaignState, source: Replay = null, archers := PackedInt32Array()
) -> void:
	var w := runner.world
	var fired := archers.is_empty()
	while runner.live.winner < 0 and w.tick < w.siege.assault_end + 2400:
		runner.start(100)
		for event in runner.collect():
			if event.type == SimEvent.Type.FIRE and event.source_id in archers:
				fired = true
		if w.cpp_failed or not runner.live.stopped.is_empty():
			fail("the raid owner stopped at tick %d: %s" % [w.tick, runner.live.stopped])
			return
	assert_true(fired, "the newly typed reinforcement actually fires in the battle")
	assert_eq(w.cpp_ticks, w.tick)
	assert_true(runner.live.winner in [0, 1], "the raid reached its outcome")
	assert_empty(w.validate())
	if source != null:
		for generation: int in [GEN + 4, GEN + 5]:
			assert_eq(ReplayCheck.verify(state, source, w, generation), "")
	assert_true(runner.live.settle(state, w), "the raid settled from the owner's receipt")


func test_raid_orders_on_cpp_and_continue() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_levels(GameDB.load_default(20))
	db.rules.director.siege_seconds = 0  # timed by the older term (test_siege_clock has the new one)
	var state := _raid_state(db)
	var runner := _raid(db, state, GEN) if state != null else null
	if runner == null or not _step(runner, 120):
		return
	var taken: Array[SimCommand] = []
	if not _orders(runner, taken):
		return
	_continues(db, state, runner, taken)
	_finish(runner, state)


func test_raid_hire_on_cpp_joins_the_army() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_levels(GameDB.load_default(20))
	db.rules.director.siege_seconds = 0  # timed by the older term (test_siege_clock has the new one)
	var state := _raid_state(db)
	var runner := _raid(db, state, GEN) if state != null else null
	if runner == null or not _step(runner, 60):
		return
	var w := runner.world
	var kinds := RaidHire.offers(w)
	assert_false(kinds.is_empty(), "the raid offers reinforcements")
	assert_true(w.supplies.raid_room >= 1)
	if kinds.is_empty():
		return
	# A real archer offer receives a newly appended native type, even when a
	# garrison archer has been present since bootstrap.
	var kind: StringName = &"archer"
	assert_true(kind in kinds, "a garrison archer can be hired")
	var price := w.supplies.raid_price(kind)
	var squads := w.squads.size()
	var taken: Array[SimCommand] = []
	if not _take(runner, RaidHireCommand.create(w.tick + 1, kind, price), taken, "raid hire"):
		return
	assert_eq(w.squads.size(), squads + 1, "the hire lands in the projected world")
	var hired := w.squads.back() as SimSquad
	assert_eq(hired.def.id, kind)
	assert_eq(hired.team, 0)
	assert_eq(hired.members.size(), hired.def.squad_size)
	assert_true(w.siege.fortress.courtyard_bounds().has_point(hired.anchor), "lands in the yard")
	assert_eq(w.supplies.raid_squads.size(), 1)
	assert_eq(w.supplies.raid_spent(), price)
	if w.supplies.raid_room == 1:
		var more := RaidHireCommand.create(w.tick + 1, kind, w.supplies.raid_price(kind))
		assert_false(runner.queue_command(more), "no more squads tonight")
	var archers := PackedInt32Array()
	for fighter in hired.members:
		archers.append(fighter.id)
	var post := SiegeCommand.create(
		w.tick + 1, SiegeCommand.Action.MOUNT, w.commander.main_section, [hired.id]
	)
	if not _take(runner, post, taken, "post the reinforcement to the raided wall"):
		return
	if not _step(runner, 30):
		return
	var source := CampaignBattle.scenario(state, db)
	for cmd in taken:
		source.record(cmd)
	_resume_saved_hire(db, state, runner, source, kind, price)
	var entries := state.ledger.entries.size()
	_finish(runner, state, source, archers)
	var paid := false
	for entry: Dictionary in state.ledger.entries.slice(entries):
		paid = (
			paid
			or (str(entry["reason"]) == "hire" and DataConvert.to_int(entry["amount"]) == -price)
		)
	assert_true(paid, "the campaign paid the raid hire from the owner's receipt")


func _resume_saved_hire(
	db: GameDB,
	state: CampaignState,
	runner: SimRunner,
	source: Replay,
	kind: StringName,
	price: int
) -> void:
	const SLOT := "native_raid_matchups"
	var path := BattleSave.story_path(SLOT)
	var err := BattleSave.write(
		runner.world, source, 0, CampaignCodec.encode(state), "", path, SLOT
	)
	assert_eq(err, OK)
	if err != OK:
		return
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	if saved == null:
		fail("the standard raid save could not be reopened")
		return
	# The saved setup has just the campaign and orders, not any native type pairs.
	assert_false(saved.replay.setup.has("raid_matchups"))
	var campaign := CampaignCodec.decode(saved.campaign, db, true)
	var world := BattleSetup.from_replay(db, saved.replay)
	var resumed := SimRunner.new(world, false)
	if campaign == null or not resumed.begin_defense(campaign, GEN + 1):
		fail("the saved raid could not rebuild its native setup")
		return
	assert_true(
		resumed.live.restore(
			world, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		),
		"the normal Save/Continue path replays the paid order without a new saved field"
	)
	assert_eq(world.cpp_ticks, saved.tick)
	assert_eq(world.supplies.raid_kinds, PackedStringArray([String(kind)]))
	assert_eq(world.supplies.raid_spent(), price)
	assert_empty(world.validate())
	var prior := runner.live.owner.snapshot()
	var restored := resumed.live.owner.snapshot()
	assert_true(prior.slice(2) == restored.slice(2), "the saved and restored worlds agree")


func test_raid_owner_refuses_incomplete_matchups_before_first_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_levels(GameDB.load_default(SimWorld.TICK_RATE))
	db.rules.director.siege_seconds = 0  # timed by the older term (test_siege_clock has the new one)
	var state := _raid_state(db)
	if state == null or not CampaignBattle.begin(state, true):
		fail("the first Raven Keep raid must be available")
		return
	var source := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var kernel := SiegeSession._open()
	if kernel == null:
		fail("Raven Keep requires its regular native owner")
		return
	var config := SiegeSession.Defense.configuration(source)
	var templates := SiegeSession.Ring.fresh(
		source.db, source.rng_seed, source.army_balance, config
	)
	if templates == null:
		fail("the raid must have its ordinary ring and roster")
		return
	templates.attacker_controlled = false
	templates.siege_tuning = source.siege_tuning
	templates.castle_balance = source.castle_balance
	var captured := SiegeSession.Roster.capture(source, templates)
	var extra := Director.roster(source, templates, captured.roster as Array)
	captured["wave_templates"] = extra
	var session := SiegeSession._launch(
		kernel, templates, GEN, source.siege.assault_end, config, captured, source
	)
	if session == null:
		fail("the initial Raven Keep owner was refused before the raid offers")
		return
	var old_types := templates.squads.size()
	if not RaidHire.configure(session, source, templates, captured.roster as Array):
		fail("the native Raven Keep offers were refused")
		return
	_check_raid_matchups(kernel, session, templates, old_types)


func _check_raid_matchups(
	kernel: Object, session: SiegeSession, templates: SimWorld, old_types: int
) -> void:
	var values := Care.raid_matchups(templates, session._types, session._quotes)
	var total := session._types.size()
	assert_true(total > old_types + 1, "a real offer was appended after the existing roster")
	assert_eq(values.size(), total * total - old_types * old_types)
	if values.is_empty():
		return
	var original := templates.squads[0].def
	var offer := templates.squads[old_types].def
	assert_eq(values[1], TargetChoice.fit_pair(templates, original, offer).x)
	var hired_row := old_types * (total - old_types) + total
	assert_eq(values[hired_row], TargetChoice.fit_pair(templates, offer, original).x)
	if not kernel.has_method(&"raid_matchups"):
		fail("the C++ owner must accept the authored late-hire matchup packet")
		return
	var before := session.snapshot()
	assert_eq(before[2], 0)
	assert_eq(kernel.call(&"raid_matchups", GEN, values.slice(0, -1)), false)
	var invalid := values.duplicate()
	invalid[0] = 0.0
	assert_eq(kernel.call(&"raid_matchups", GEN, invalid), false)
	assert_eq(kernel.call(&"step", GEN, 1, PackedInt64Array()), false)
	assert_eq(session.snapshot()[2], 0, "a missing authored matchup rejects before the first tick")
	assert_eq(kernel.call(&"raid_matchups", GEN, values), true)
	assert_true(session.snapshot() == before, "loading matchup data does not advance the world")
	assert_eq(kernel.call(&"raid_matchups", GEN, values), false, "the pairs cannot be overwritten")
	assert_true(session.step(), "the same owner can play the first tick with a complete packet")
