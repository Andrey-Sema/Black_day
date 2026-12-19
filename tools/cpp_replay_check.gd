extends SceneTree
## Compare two independently admitted C++ battles at fixed tick boundaries.
## The default uses the authored starts and official Act I assault bot of act1_cpp.gd.
## --scenes=id,..., --no-prep and --max-days=N select a smaller run.
## --max-ticks=N is a bounded diagnostic; a truncated scene is never a pass.
## --fixture-orders checks a short authored command stream; --fixture-handoff also restores it.

var db: GameDB


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		print("Native C++ replay check failed: invalid game data.")
		quit(1)
		return
	if not NativeBridge.available():
		print("Native C++ replay check refused: native library is unavailable.")
		quit(2)
		return
	var args := OS.get_cmdline_user_args()
	var check := Checker.new(db)
	if "--fixture-orders" in args or "--fixture-handoff" in args:
		_run_order_fixture(check, args)
		return
	var only := PackedStringArray()
	var prep := true
	var max_days := 0
	var max_ticks := 0
	for arg in args:
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg == "--no-prep":
			prep = false
		elif arg.begins_with("--max-days="):
			max_days = maxi(0, arg.trim_prefix("--max-days=").to_int())
		elif arg.begins_with("--max-ticks="):
			max_ticks = maxi(0, arg.trim_prefix("--max-ticks=").to_int())
	var checked := 0
	var refused := 0
	var incomplete := 0
	for id: String in db.story.order:
		if DataConvert.to_int(db.story.nodes[id].get("act", 1)) != 1:
			continue
		if not only.is_empty() and id not in only:
			continue
		var result := check.scene(id, prep, max_days, max_ticks)
		checked += 1
		var orders := "; bot accepted %d commands per replay" % result.bot_commands
		print(
			(
				"%s [%s]: %s%s"
				% [id, result.label(), result.message, orders if result.bot_commands > 0 else ""]
			)
		)
		if result.failed:
			quit(1)
			return
		if result.verdict == Result.Verdict.REFUSED:
			refused += 1
		elif not result.complete:
			incomplete += 1
	print("C++ self-replay: %d scenes, %d refused, %d incomplete" % [checked, refused, incomplete])
	quit(0 if checked > 0 and refused == 0 and incomplete == 0 else 2)


func _run_order_fixture(check: Checker, args: PackedStringArray) -> void:
	if args.size() != 1:
		print("Choose only one fixture mode, without campaign options.")
		quit(2)
		return
	var result := check.command_fixture("--fixture-handoff" in args)
	print("%s: %s" % [Checker.FIXTURE_SCENE, result.message])
	quit(1 if result.failed else (0 if result.complete else 2))


class Result:
	enum Verdict { INCOMPLETE, REFUSED, FAILED, DIVERGED, COMPLETE }

	var verdict: Verdict = Verdict.INCOMPLETE
	var failed: bool:
		get:
			return verdict in [Verdict.FAILED, Verdict.DIVERGED]
	var complete: bool:
		get:
			return verdict == Verdict.COMPLETE
	var message := ""
	var tick := 0
	var checksums := 0
	var validations := 0
	var fixture_commands := 0
	var fixture_accepted_at := PackedInt32Array()
	var fixture_committed_at := PackedInt32Array()
	var fixture_checkpoint_commands := -1
	var fixture_handoff_tick := -1
	var first_differing_tick := -1
	var bot_commands := 0

	func label() -> String:
		var labels: Array[String] = [
			"incomplete", "refused", "failed", "observed difference", "complete"
		]
		return labels[verdict]


class Checker:
	const PROOF = preload("res://src/core/siege_proof.gd")
	const Play = preload("res://tools/act1_play.gd")
	const AssaultBot = preload("res://tools/act1_assault_bot.gd")
	const CHECKPOINT_TICKS: int = 100
	const SNAPSHOT_GENERATION_WORD: int = 1
	const FIXTURE_SCENE: String = "ridge_pass"
	const FIXTURE_TICKS: int = CHECKPOINT_TICKS + 4
	var db: GameDB
	var generation: int = 52000

	class Playback:
		var runners: Array[SimRunner] = []
		var sources: Array[Replay] = []
		var bots: Array[AssaultBot] = []

	func _init(p_db: GameDB) -> void:
		db = p_db

	func scene(id: String, prep: bool = true, max_days: int = 0, max_ticks: int = 0) -> Result:
		var result := Result.new()
		var states := _prepare_states(id)
		if states.is_empty():
			result.message = "%s: campaign could not prepare" % id
			return result
		var played := 0
		while states[0].phase != CampaignState.Phase.VICTORY:
			if max_days > 0 and played >= max_days:
				result.message = "day %d: incomplete (--max-days)" % states[0].day
				return result
			var day := states[0].day
			if prep and not states[0].story_assault:
				for state in states:
					StoryBot.prepare(db, state)
			if not _battle(states, false, result, id, day, max_ticks):
				return result
			if states[0].phase == CampaignState.Phase.NIGHT and CampaignBattle.raid_due(states[0]):
				if not _battle(states, true, result, id, day, max_ticks):
					return result
			if not _advance(states, result, id, day):
				return result
			played += 1
		result.verdict = Result.Verdict.COMPLETE
		result.message = "C++ self-replay passed through outcome"
		return result

	func _prepare_states(id: String, copies: int = 2) -> Array[CampaignState]:
		var states: Array[CampaignState] = []
		for unused in copies:
			var story := StoryProfile.new()
			story.completed = _predecessor(id)
			var state := story.prepare(db, id)
			if state == null:
				states.clear()
				return states
			states.append(state)
		return states

	func command_fixture(handoff: bool = false) -> Result:
		var result := Result.new()
		var states := _prepare_states(FIXTURE_SCENE)
		if states.is_empty():
			result.message = "fixture campaign could not prepare"
			return result
		var playback := Playback.new()
		if not _open(states, false, result, 1, playback):
			return result
		var runners := playback.runners
		if not _compare(runners, result, FIXTURE_SCENE, 1):
			_mark_exact_fixture_difference(runners, result, 0)
			return result
		var stream := _fixture_stream(runners[0].world)
		if stream.is_empty():
			_fail(result, FIXTURE_SCENE, 1, 0, "no legal fixture ram order")
			return result
		var replays: Array[Replay] = [Replay.from_json(stream), Replay.from_json(stream)]
		if not _play_fixture(runners, replays, result, handoff):
			return result
		result.verdict = Result.Verdict.COMPLETE
		result.message = (
			(
				"fixture passed at tick %d (not a full scene); accepted at %s, committed at %s "
				+ "in each C++ replay; tick %d committed count=%d"
			)
			% [
				result.tick,
				str(Array(result.fixture_accepted_at)),
				str(Array(result.fixture_committed_at)),
				CHECKPOINT_TICKS,
				result.fixture_checkpoint_commands
			]
		)
		if handoff:
			result.message += (
				"; normalized snapshot preserved at owner handoff t%d" % result.fixture_handoff_tick
			)
		return result

	func _fixture_stream(world: SimWorld) -> String:
		for machine in world.siege.machines:
			if machine.profile.mode != &"ram":
				continue
			var advance := AssaultPlayerCommand.order_engine(
				CHECKPOINT_TICKS - 1, machine.id, world.siege.fortress.gate_index
			)
			if not advance.validate(world).is_empty():
				continue
			var stream := Replay.new()
			stream.setup_id = FIXTURE_SCENE
			stream.rng_seed = world.rng_seed
			stream.record(advance)
			stream.record(AssaultPlayerCommand.hold_engine(CHECKPOINT_TICKS + 2, machine.id))
			return stream.to_json()
		return ""

	func _play_fixture(
		runners: Array[SimRunner], replays: Array[Replay], result: Result, handoff: bool
	) -> bool:
		for replay in replays:
			if replay == null or replay.commands.size() != 2:
				return _fail(result, FIXTURE_SCENE, 1, 0, "fixture command stream did not decode")
		for tick in range(1, FIXTURE_TICKS + 1):
			var incoming := _fixture_orders_at(replays[0], tick).size()
			for i in runners.size():
				var problem := _step_fixture(
					runners[i], replays[i], tick, result.fixture_commands, incoming
				)
				if not problem.is_empty():
					return _fail(
						result, FIXTURE_SCENE, 1, tick, "fixture replay %d: %s" % [i + 1, problem]
					)
			if not _compare(runners, result, FIXTURE_SCENE, 1, tick == FIXTURE_TICKS):
				_mark_exact_fixture_difference(runners, result, tick)
				return false
			if result.tick != tick:
				return _fail(
					result, FIXTURE_SCENE, 1, result.tick, "fixture did not reach scheduled tick"
				)
			if incoming > 0:
				result.fixture_accepted_at.append(tick - 1)
				result.fixture_committed_at.append(tick)
			result.fixture_commands += incoming
			if tick == CHECKPOINT_TICKS:
				result.fixture_checkpoint_commands = result.fixture_commands
				if handoff and not _handoff_fixture(runners, replays[0], result):
					return false
		return true

	func _handoff_fixture(runners: Array[SimRunner], source: Replay, result: Result) -> bool:
		var tick := result.tick
		var states := _prepare_states(FIXTURE_SCENE, 1)
		if states.is_empty():
			return _fail(result, FIXTURE_SCENE, 1, tick, "could not prepare new fixture owner")
		var playback := Playback.new()
		var admitted := _open(states, false, result, 1, playback)
		result.tick = tick
		if not admitted:
			result.message = "handoff t%d: %s" % [tick, result.message]
			return false
		var a := runners[0]
		var restored := playback.runners[0]
		var problem := _restore_fixture(a, restored, source, result)
		if not problem.is_empty():
			return _fail(result, FIXTURE_SCENE, 1, tick, problem)
		var compared: Array[SimRunner] = [a, restored]
		if not _compare(compared, result, FIXTURE_SCENE, 1, true):
			return false
		runners[1] = restored
		result.fixture_handoff_tick = tick
		return true

	func _restore_fixture(
		a: SimRunner, restored: SimRunner, source: Replay, result: Result
	) -> String:
		var replay := Replay.from_json(source.to_json())
		var proof := _claim(a.world)
		if replay == null or proof.is_empty():
			return "could not rebuild the in-memory handoff receipt"
		# Future fixture orders must not leak across the handoff as accepted commands.
		var accepted := BattleWitness.taken_orders(replay)
		if accepted.size() != result.fixture_checkpoint_commands:
			return "handoff order stream contains the wrong number of taken orders"
		if not restored.live.restore(restored.world, result.tick, accepted, proof):
			return "fresh C++ owner did not restore the checkpoint proof"
		if (
			a.world.cpp_generation == restored.world.cpp_generation
			or _fixture_commands(restored) != result.fixture_checkpoint_commands
		):
			return "handoff reused the generation or changed the native command count"
		return first_snapshot_difference(a.live.owner.snapshot(), restored.live.owner.snapshot())

	func _fixture_orders_at(replay: Replay, tick: int) -> Array[SimCommand]:
		var orders: Array[SimCommand] = []
		for cmd in replay.commands:
			if cmd.tick == tick:
				orders.append(cmd)
		return orders

	func _step_fixture(
		runner: SimRunner, replay: Replay, tick: int, done: int, incoming: int
	) -> String:
		var orders := _fixture_orders_at(replay, tick)
		if orders.size() != incoming:
			return "scheduled command count differs"
		for cmd in orders:
			if not runner.queue_command(cmd):
				return "order refused at input tick %d" % runner.world.tick
		var audit := incoming > 0 or tick in [CHECKPOINT_TICKS, FIXTURE_TICKS]
		if audit and _fixture_commands(runner) != done:
			return "native committed count changed before stepping"
		runner.start(1)
		runner.collect()
		if audit and _fixture_commands(runner) != done + incoming:
			return "native committed count did not advance as expected"
		return ""

	func _fixture_commands(runner: SimRunner) -> int:
		return DataConvert.to_int(runner.live.owner.frame().get("commands", -1), -1)

	func _mark_exact_fixture_difference(
		runners: Array[SimRunner], result: Result, tick: int
	) -> void:
		if (
			result.verdict == Result.Verdict.DIVERGED
			and runners[0].world.tick == tick
			and runners[1].world.tick == tick
		):
			result.first_differing_tick = tick
			result.message += " (first unequal fixture tick; every earlier tick was compared)"

	func _advance(states: Array[CampaignState], result: Result, id: String, day: int) -> bool:
		var first := _advance_state(states[0])
		var second := _advance_state(states[1])
		if first != second or _campaign_positions_differ(states):
			return _difference(result, id, day, result.tick, "campaigns differ after advance")
		if not first:
			result.message = "day %d tick %d: campaign did not advance" % [day, result.tick]
			return false
		return true

	func _advance_state(state: CampaignState) -> bool:
		if state.phase == CampaignState.Phase.NIGHT:
			state.ransom()
			return state.advance()
		return state.phase in [CampaignState.Phase.MORNING, CampaignState.Phase.VICTORY]

	func _campaign_positions_differ(states: Array[CampaignState]) -> bool:
		return states[0].day != states[1].day or states[0].phase != states[1].phase

	func _battle(
		states: Array[CampaignState], raid: bool, result: Result, id: String, day: int, cap: int
	) -> bool:
		var playback := Playback.new()
		if not _open(states, raid, result, day, playback):
			return false
		var limit := playback.runners[0].world.siege.assault_end + Play.SLACK_TICKS
		if cap > 0:
			limit = mini(limit, cap)
		if not _compare(playback.runners, result, id, day):
			return false
		if not _run_battle(playback, result, id, day, limit):
			return false
		return _settle(states, playback.runners, result, id, day)

	func _run_battle(playback: Playback, result: Result, id: String, day: int, limit: int) -> bool:
		var a := playback.runners[0]
		var batch_left := 0
		var checkpoint := mini(CHECKPOINT_TICKS, limit)
		while a.live.winner == SimWorld.NO_WINNER and a.world.tick < limit:
			if batch_left == 0:
				batch_left = _schedule(playback, result, id, day)
				if batch_left == 0:
					return false
			# Split the native work at checkpoints, without polling the bot between batch parts.
			var count := mini(batch_left, checkpoint - a.world.tick)
			for runner in playback.runners:
				runner.start(count)
				runner.collect()
			batch_left -= count
			if not _observe(playback.runners, result, id, day):
				return false
			if a.last_tick_count == 0:
				return _fail(result, id, day, result.tick, "C++ stopped advancing")
			if a.world.tick == checkpoint or a.live.winner != SimWorld.NO_WINNER:
				if not _compare(playback.runners, result, id, day):
					return false
				checkpoint = mini(checkpoint + CHECKPOINT_TICKS, limit)
		return true

	func _schedule(playback: Playback, result: Result, id: String, day: int) -> int:
		if playback.bots.is_empty():
			return Play.BATCH_TICKS
		var a := playback.bots[0]
		var b := playback.bots[1]
		var preceding := a.orders
		var busy_a := a.act(playback.runners[0])
		var busy_b := b.act(playback.runners[1])
		if busy_a != busy_b or not _bot_orders_match(playback):
			_difference(
				result, id, day, result.tick, "official assault bots selected different input"
			)
			return 0
		result.bot_commands += a.orders - preceding
		return 1 if busy_a else Play.BATCH_TICKS

	func _bot_orders_match(playback: Playback) -> bool:
		var a := playback.bots[0]
		var b := playback.bots[1]
		if a.orders != b.orders or a.refusals.size() != b.refusals.size():
			return false
		if not a.refusals.is_empty() and a.refusals[-1] != b.refusals[-1]:
			return false
		if a.orders == 0:
			return true
		var first: SimCommand = playback.sources[0].commands[-1]
		var second: SimCommand = playback.sources[1].commands[-1]
		return first.to_dict() == second.to_dict()

	func _open(
		states: Array[CampaignState], raid: bool, result: Result, day: int, playback: Playback
	) -> bool:
		result.tick = 0
		for i in states.size():
			var state := states[i]
			if not CampaignBattle.begin(state, raid):
				result.verdict = Result.Verdict.REFUSED
				result.message = (
					"day %d tick 0: campaign refused battle in replay %d" % [day, i + 1]
				)
				return false
			var source := CampaignBattle.scenario(state, db)
			var world := BattleSetup.from_replay(db, source)
			var runner := SimRunner.new(world, false)
			generation += 1
			var admitted := (
				runner.begin_assault(state, generation)
				if state.story_assault
				else runner.begin_defense(state, generation)
			)
			if not admitted:
				result.verdict = Result.Verdict.REFUSED
				result.message = (
					"day %d tick 0: C++ refused replay %d: %s"
					% [day, i + 1, SimRoute.refusal(world, true)]
				)
				return false
			playback.runners.append(runner)
			playback.sources.append(source)
			if state.story_assault:
				playback.bots.append(AssaultBot.new(source))
		return true

	func _settle(
		states: Array[CampaignState],
		runners: Array[SimRunner],
		result: Result,
		id: String,
		day: int
	) -> bool:
		if runners[0].live.winner == SimWorld.NO_WINNER:
			result.message = "day %d tick %d: incomplete (tick limit)" % [day, result.tick]
			return false
		var first := CampaignBattle.settle(states[0], runners[0].world)
		var second := CampaignBattle.settle(states[1], runners[1].world)
		if first != second or _campaign_positions_differ(states):
			return _difference(result, id, day, result.tick, "campaigns differ after settlement")
		if not first:
			result.message = "day %d tick %d: C++ outcome not settled" % [day, result.tick]
			return false
		if states[0].phase == CampaignState.Phase.DEFEAT:
			result.message = "day %d tick %d: lost; later days not checked" % [day, result.tick]
			return false
		return true

	func _compare(
		runners: Array[SimRunner],
		result: Result,
		id: String,
		day: int,
		validate_final: bool = false
	) -> bool:
		if not _observe(runners, result, id, day):
			return false
		var a := runners[0]
		var b := runners[1]
		var first := _claim(a.world)
		var second := _claim(b.world)
		if first.is_empty() or second.is_empty():
			return _fail(result, id, day, result.tick, "native checksum is unavailable")
		if first != second:
			var detail := first_snapshot_difference(
				a.world.cpp_owner.snapshot(), b.world.cpp_owner.snapshot()
			)
			if detail.is_empty():
				detail = "no differing snapshot word found"
			return _difference(
				result, id, day, result.tick, "native checksums differ at checkpoint; " + detail
			)
		result.checksums += 1
		if validate_final or result.tick % 500 == 0 or a.live.winner != SimWorld.NO_WINNER:
			for runner in runners:
				var errors := runner.world.validate()
				result.validations += 1
				if not errors.is_empty():
					return _fail(result, id, day, result.tick, "validate: %s" % "; ".join(errors))
		return true

	func _observe(runners: Array[SimRunner], result: Result, id: String, day: int) -> bool:
		var a := runners[0]
		var b := runners[1]
		result.tick = a.world.tick
		if not a.live.stopped.is_empty() or not b.live.stopped.is_empty():
			var reason := a.live.stopped if not a.live.stopped.is_empty() else b.live.stopped
			return _fail(result, id, day, result.tick, "native owner stopped: " + reason)
		if a.world.tick != b.world.tick or a.live.winner != b.live.winner:
			return _difference(
				result,
				id,
				day,
				result.tick,
				(
					"tick or winner differs (first %d/%d, second %d/%d)"
					% [a.world.tick, a.live.winner, b.world.tick, b.live.winner]
				)
			)
		return true

	func _claim(world: SimWorld) -> String:
		return PROOF.claim(world) if world.cpp_owner != null and world.cpp_generation > 0 else ""

	## Reports the first differing zero-based word without decoding variable-sized sections.
	static func first_snapshot_difference(
		first: PackedInt64Array, second: PackedInt64Array
	) -> String:
		var shared := mini(first.size(), second.size())
		for i in shared:
			if i != SNAPSHOT_GENERATION_WORD and first[i] != second[i]:
				return "snapshot[%d]: first=%d second=%d" % [i, first[i], second[i]]
		if first.size() != second.size():
			return (
				"snapshot[%d]: missing in %s (first length=%d, second length=%d)"
				% [
					shared,
					"first" if first.size() == shared else "second",
					first.size(),
					second.size()
				]
			)
		return ""

	func _predecessor(id: String) -> PackedStringArray:
		for candidate: String in db.story.order:
			if id in db.story.next_after(candidate):
				return PackedStringArray([candidate])
		return PackedStringArray()

	func _fail(result: Result, id: String, day: int, tick: int, why: String) -> bool:
		result.verdict = Result.Verdict.FAILED
		result.message = "%s day %d tick %d: %s" % [id, day, tick, why]
		return false

	func _difference(result: Result, id: String, day: int, tick: int, why: String) -> bool:
		_fail(result, id, day, tick, why)
		result.verdict = Result.Verdict.DIVERGED
		return false
