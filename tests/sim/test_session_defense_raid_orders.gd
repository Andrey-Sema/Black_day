extends TestCase
## The player's orders during the night raid of Raven Keep on the C++ owner: a move, a group
## march in line, a stance, a fire mode and an attack on a raider are all taken (the owner
## used to refuse every raid order, so a click had no effect), and so is a reinforcement
## hired from the panel (RaidHireCommand), which lands by the well and joins the army.
## "Continue" after those orders restores the owner to the same snapshot, and the raid still
## finishes with a valid world and settles from the owner's receipt.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const GEN := 62811
const RaidHire = preload("res://src/sim/siege/siege_session_raid_hire.gd")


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
	while trial.session._tick < 9000 and trial.session.step():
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


func _finish(runner: SimRunner, state: CampaignState) -> void:
	var w := runner.world
	while runner.live.winner < 0 and w.tick < w.siege.assault_end + 2400:
		if not _step(runner, 100):
			return
	assert_true(runner.live.winner in [0, 1], "the raid reached its outcome")
	assert_empty(w.validate())
	assert_true(runner.live.settle(state, w), "the raid settled from the owner's receipt")


func test_raid_orders_on_cpp_and_continue() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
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
	var db := GameDB.load_default(20)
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
	var kind := kinds[0]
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
	if not _step(runner, 30):
		return
	_continues(db, state, runner, taken)
	var entries := state.ledger.entries.size()
	_finish(runner, state)
	var paid := false
	for entry: Dictionary in state.ledger.entries.slice(entries):
		paid = (
			paid
			or (str(entry["reason"]) == "hire" and DataConvert.to_int(entry["amount"]) == -price)
		)
	assert_true(paid, "the campaign paid the raid hire from the owner's receipt")
