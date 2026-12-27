extends TestCase
## Signed ordinary mornings; the hero stages with a real command, not a saved position.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const HeroScreen = preload("res://tools/act1_hero_screen.gd")
const Proof = preload("res://tools/act1_defense_replay.gd")
const BeforePale = preload("res://tests/sim/test_session_defense_pale.gd")
const A := SiegeCommand.Action
const GEN := 80157


class Battle:
	var state: CampaignState
	var replay: Replay
	var runner: SimRunner
	var world: SimWorld
	var hero: SimSquad
	var gate: SiegeSegment

	var went_out := false
	var struck := false
	var engine_id := -1
	var engine_hp := 0
	var closed := false
	var rejected := false


func test_pale_watchful_captain_hits_artillery_and_gets_home() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# A sparse enemy leaves its gun without an escort now and then: the way out is clear.
	# The gun is sturdy, or the towers break it before the captain gets there.
	var probe := _start("pale_bridge", 2, 0.9, 12)
	if probe == null or not _stage(probe):
		return
	# The archers on the wall would break the gun before the captain gets there.
	var bows := PackedInt32Array()
	for squad in probe.world.allied_squads(0):
		if squad.def.is_ranged():
			bows.append(squad.id)
	var hold := SetFireModeCommand.create(2, bows, SimSquad.FireMode.HOLD_FIRE)
	assert_true(probe.runner.queue_command(hold))
	probe.replay.record(hold)
	_tick(probe, 1)
	_play(probe, 3600)
	assert_false(probe.rejected)
	var commands: Array = probe.replay.commands.map(
		func(order: SimCommand) -> Dictionary: return order.to_dict()
	)
	assert_true(probe.went_out and probe.struck, "no confirmed hero strike: " + str(commands))
	assert_true(probe.closed and not probe.gate.passable(), "gate left open: " + str(commands))
	assert_true(
		probe.world.siege.fortress.courtyard_bounds().has_point(probe.hero.anchor),
		"the hero did not get fully inside"
	)
	assert_eq(probe.hero.members[0].hp, probe.hero.members[0].max_hp)
	assert_eq(Proof.verify(probe.state, probe.replay, probe.world, GEN + 1), "")


func test_pale_holds_its_post_instead_of_chasing_into_enemy_cover() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# The gun keeps to its escort: since 0.41.0 the foot marches slower than the engines.
	var probe := _start("pale_bridge", 0, 1.0, 1, 0.6)
	if probe == null or not _stage(probe):
		return
	_play(probe, 1580)
	assert_false(probe.rejected)
	assert_false(probe.went_out)
	assert_eq(probe.engine_id, -1)
	assert_eq(probe.replay.commands.size(), 1, "no speculative opening or exterior order")
	assert_empty(probe.world.validate())


func test_unstaged_salt_captain_does_not_chase_the_same_gun_from_the_keep() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var probe := _start("salt_road")
	if probe == null:
		return
	_play(probe, 1490)
	assert_false(probe.went_out)
	assert_eq(probe.engine_id, -1)
	assert_eq(probe.replay.commands.size(), 0)
	assert_empty(probe.world.validate())


func _start(
	mission: String, thinned: int = 0, share: float = 1.0, sturdy: int = 1, pace: float = 1.0
) -> Battle:
	var db := Lean.load_db()
	for gun: StringName in [&"ballista", &"catapult", &"cannon"]:
		if db.siege.machines.has(gun):
			db.siege.machines[gun].hp *= sturdy
			db.siege.machines[gun].speed *= pace
	for _i in thinned:
		Lean.thin(db)
	for purse: Array[int] in [
		db.rules.director.story_first_day_gold, db.rules.director.story_last_day_gold
	]:
		for i in purse.size():
			purse[i] = roundi(purse[i] * share)
	var profile := StoryProfile.new()
	var prior: Array = []
	if mission == "salt_road":
		prior = ["raven_keep"]
	elif mission != "raven_keep":
		prior = BeforePale.predecessors(mission)
	profile.completed = PackedStringArray(prior)
	var state := profile.prepare(db, mission)
	StoryBot.prepare(db, state, true)
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("The paid morning must start and remain verified.")
		return null
	var probe := Battle.new()
	probe.state = state
	probe.replay = CampaignBattle.scenario(state, db)
	probe.world = BattleSetup.from_replay(db, probe.replay)
	probe.runner = SimRunner.new(probe.world, false)
	if not probe.runner.begin_defense(state, GEN):
		fail("The genuine campaign was not admitted: %s" % SimRoute.refusal(probe.world, true))
		return null
	var wall := probe.world.siege.fortress
	probe.gate = wall.segment(wall.gate_index)
	for squad in probe.world.allied_squads(0):
		if squad.def.has_tag(&"hero"):
			probe.hero = squad
			return probe
	fail("The actual captain is missing.")
	return null


func _stage(probe: Battle) -> bool:
	var wall := probe.world.siege.fortress
	var point := wall.face(probe.gate, 0, 3.0 * probe.hero.def.radius).round() + Vector2(0.25, 0)
	var order := MoveCommand.create(1, PackedInt32Array([probe.hero.id]), point)
	if not probe.runner.queue_command(order):
		fail("A genuine inward staging order must be accepted.")
		return false
	probe.replay.record(order)
	_tick(probe, 1)
	return true


func _play(probe: Battle, limit: int = 1900) -> void:
	var policy := HeroScreen.new()
	var w := probe.world
	while w.tick < limit and w.get_winner() == SimWorld.NO_WINNER:
		var order := policy.order(w)
		if order != null:
			if not probe.runner.queue_command(order):
				probe.rejected = true
				fail("Rejected legitimate policy order: " + str(order.to_dict()))
				return
			policy.accepted(order, w.tick)
			probe.replay.record(order)
			_observe(probe, order as SiegeCommand)
		var count := 1 if order != null or policy.watches_sortie() else SimWorld.TICK_RATE
		_tick(probe, mini(count, limit - w.tick))
		if probe.closed or not probe.runner.live.stopped.is_empty():
			break
	assert_eq(probe.runner.live.stopped, "")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())


func _observe(probe: Battle, command: SiegeCommand) -> void:
	if command == null:
		return
	if command.operation == A.CLOSE_GATE:
		probe.closed = command.target == probe.gate.index
	elif command.operation == A.ATTACK_ENGINE:
		probe.engine_id = command.target
		probe.engine_hp = probe.world.siege.get_machine(command.target).hp


func _tick(probe: Battle, ticks: int) -> void:
	var w := probe.world
	probe.runner.start(ticks)
	var events := probe.runner.collect()
	if w.siege.fortress.open_approach(probe.hero.anchor):
		probe.went_out = true
	if probe.engine_id < 0 or not probe.hero.is_alive():
		return
	var engine := w.siege.get_machine(probe.engine_id)
	for event in events:
		if (
			event.type == SimEvent.Type.SWING
			and event.source_id == probe.hero.members[0].id
			and event.to.is_equal_approx(engine.pos)
			and engine.hp < probe.engine_hp
		):
			probe.struck = true
