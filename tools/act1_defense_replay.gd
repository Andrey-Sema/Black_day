extends RefCounted
## Replays a C++ defense in a new owner from its original setup and accepted orders only.
## The caller already validated the played world. No terminal snapshot is used as input.
const Proof = preload("res://src/core/siege_proof.gd")


static func verify(
	state: CampaignState, source: Replay, played: SimWorld, generation: int
) -> String:
	var target := played.tick
	if (
		state == null
		or source == null
		or state.story_assault
		or played.assault_player != null
		or target <= 0
		or played.cpp_failed
		or played.cpp_ticks != target
		or played.cpp_generation <= 0
		or generation <= 0
		or generation == played.cpp_generation
	):
		return "defense replay needs a played C++ defense at t%d and a fresh generation" % target
	var proof := Proof.claim(played)
	if not proof.begins_with(Proof.DEFENSE_DOMAIN):
		return "defense replay has no native checksum at t%d" % target

	# Copy orders and setup: restore stamps accepted commands in its own world.
	var replay := Replay.from_dict(source.to_dict().duplicate(true))
	if replay == null or replay.commands.size() != source.commands.size():
		return "defense replay could not copy the recorded battle"
	var replayed := BattleSetup.from_replay(played.db, replay)
	var copy := SimRunner.new(replayed, false)
	if not copy.begin_defense(state, generation):
		return "defense replay refused at t0: %s" % SimRoute.refusal(replayed, true)
	var orders := BattleWitness.taken_orders(replay)
	if not copy.live.restore(replayed, target, orders, proof):
		return _restore_failure(copy, target, proof)
	return _validate_finish(played, replayed, generation)


static func _restore_failure(copy: SimRunner, target: int, proof: String) -> String:
	if not copy.live.stopped.is_empty():
		return "defense replay stopped: %s" % copy.live.stopped
	if copy.world.tick != target:
		return "defense replay did not reach t%d (last published t%d)" % [target, copy.world.tick]
	if Proof.claim(copy.world) != proof:
		return "defense replay checksum mismatch at t%d" % target
	return "defense replay did not consume all recorded orders by t%d" % target


static func _validate_finish(played: SimWorld, replayed: SimWorld, generation: int) -> String:
	var target := played.tick
	if (
		replayed.cpp_failed
		or replayed.cpp_ticks != target
		or replayed.cpp_generation != generation
		or replayed.get_winner() != played.get_winner()
	):
		return "defense replay did not reproduce the native result at t%d" % target
	var problems := replayed.validate()
	if not problems.is_empty():
		return "defense replay validate at t%d: %s" % [target, problems[0]]
	return ""
