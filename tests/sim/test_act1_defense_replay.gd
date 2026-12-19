extends TestCase

const DefenseReplay = preload("res://tools/act1_defense_replay.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const PLAYED_GENERATION: int = 14501
const REPLAY_GENERATION: int = 14502
const END_TICK: int = 8


class Sample:
	var state: CampaignState
	var source: Replay
	var world: SimWorld


func _played_defense() -> Sample:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	if state == null or not CampaignBattle.begin(state, false):
		fail("the authored Raven Keep first daylight battle did not start")
		return null
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, PLAYED_GENERATION):
		fail("the authored Raven Keep defense was not admitted")
		return null
	runner.start(1)
	runner.collect()
	var gate := world.siege.fortress.gate_index
	var order := SiegeCommand.create(world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate)
	if world.tick != 1 or not runner.queue_command(order):
		fail("the actual C++ defense did not accept its gate order at t1")
		return null
	source.record(order)
	runner.start(END_TICK - 1)
	runner.collect()
	assert_eq(world.tick, END_TICK)
	assert_eq(world.cpp_ticks, END_TICK)
	assert_eq(world.cpp_generation, PLAYED_GENERATION)
	assert_false(world.cpp_failed)
	assert_eq(runner.live.owner.frame().commands, 1)
	assert_true(world.siege.fortress.segments[gate].passable())
	assert_true(world.validate().is_empty())
	var sample := Sample.new()
	sample.state = state
	sample.source = source
	sample.world = world
	return sample


func test_a_fresh_cpp_owner_replays_the_recorded_defense() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var played := _played_defense()
	if played == null:
		return
	var journal := played.source.to_json()
	var proof := Proof.claim(played.world)
	assert_true(proof.begins_with(Proof.DEFENSE_DOMAIN))
	assert_eq(
		DefenseReplay.verify(played.state, played.source, played.world, REPLAY_GENERATION), ""
	)
	assert_eq(
		played.source.to_json(), journal, "the second owner must not rewrite the order journal"
	)
	assert_eq(Proof.claim(played.world), proof, "the second owner must not touch the played world")
	assert_eq(played.source.commands[0].queued_at, 1)
	assert_eq(played.source.commands[0].queued_order, 0)


func test_defense_replay_reports_a_missing_order_and_native_refusal() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var played := _played_defense()
	if played == null:
		return
	var without_order := Replay.from_dict(played.source.to_dict().duplicate(true))
	if without_order == null:
		fail("the authored battle journal did not deserialize")
		return
	without_order.commands.clear()
	assert_eq(
		DefenseReplay.verify(played.state, without_order, played.world, REPLAY_GENERATION),
		"defense replay checksum mismatch at t8"
	)
	var native_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	var refused := DefenseReplay.verify(
		played.state, played.source, played.world, REPLAY_GENERATION
	)
	NativeBridge.enabled = native_enabled
	assert_eq(refused, "defense replay refused at t0: native code switched off (--no-native)")
	assert_eq(played.source.commands.size(), 1, "the first battle keeps its recorded order")
