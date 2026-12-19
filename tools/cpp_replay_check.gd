extends SceneTree
## Compare two independently admitted C++ battles at fixed tick boundaries.
## The default walks Act I through the same campaign path as act1_cpp.gd.
## --scenes=id,..., --no-prep and --max-days=N select a smaller run.
## --max-ticks=N is a bounded diagnostic; a truncated scene is never a pass.

var db: GameDB


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid() or not NativeBridge.available():
		print("Native C++ replay check unavailable: invalid game data or native library.")
		quit(1)
		return
	var only := PackedStringArray()
	var prep := true
	var max_days := 0
	var max_ticks := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg == "--no-prep":
			prep = false
		elif arg.begins_with("--max-days="):
			max_days = maxi(0, arg.trim_prefix("--max-days=").to_int())
		elif arg.begins_with("--max-ticks="):
			max_ticks = maxi(0, arg.trim_prefix("--max-ticks=").to_int())
	var check := Checker.new(db)
	var checked := 0
	var incomplete := 0
	for id: String in db.story.order:
		if DataConvert.to_int(db.story.nodes[id].get("act", 1)) != 1:
			continue
		if not only.is_empty() and id not in only:
			continue
		var result := check.scene(id, prep, max_days, max_ticks)
		checked += 1
		print("%s: %s" % [id, result.message])
		if result.failed:
			quit(1)
			return
		if not result.complete:
			incomplete += 1
	print("C++ self-replay: %d scenes, %d incomplete" % [checked, incomplete])
	quit(0 if checked > 0 and incomplete == 0 else 2)


class Result:
	var failed := false
	var complete := false
	var message := ""
	var tick := 0
	var checksums := 0
	var validations := 0


class Checker:
	const PROOF = preload("res://src/core/siege_proof.gd")
	const SLACK_TICKS: int = 120 * SimWorld.TICK_RATE
	const SNAPSHOT_GENERATION_WORD: int = 1
	var db: GameDB
	var generation: int = 52000

	func _init(p_db: GameDB) -> void:
		db = p_db

	func scene(id: String, prep: bool = true, max_days: int = 0, max_ticks: int = 0) -> Result:
		var result := Result.new()
		var states: Array[CampaignState] = []
		for unused in 2:
			var story := StoryProfile.new()
			story.completed = _predecessor(id)
			var state := story.prepare(db, id)
			if state == null:
				result.message = "%s: campaign could not prepare" % id
				return result
			states.append(state)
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
		result.complete = true
		result.message = "C++ self-replay passed through outcome"
		return result

	func _advance(states: Array[CampaignState], result: Result, id: String, day: int) -> bool:
		var first := _advance_state(states[0])
		var second := _advance_state(states[1])
		if first != second or _campaign_positions_differ(states):
			return _fail(result, id, day, result.tick, "campaigns differ after advance")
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
		var runners: Array[SimRunner] = []
		if not _open(states, raid, result, day, runners):
			return false
		var limit := runners[0].world.siege.assault_end + SLACK_TICKS
		if cap > 0:
			limit = mini(limit, cap)
		if not _compare(runners, result, id, day):
			return false
		while runners[0].live.winner == SimWorld.NO_WINNER and runners[0].world.tick < limit:
			var count := mini(100, limit - runners[0].world.tick)
			for runner in runners:
				runner.start(count)
				runner.collect()
			if not _compare(runners, result, id, day):
				return false
			if runners[0].last_tick_count == 0:
				return _fail(result, id, day, result.tick, "C++ stopped advancing")
		return _settle(states, runners, result, id, day)

	func _open(
		states: Array[CampaignState],
		raid: bool,
		result: Result,
		day: int,
		runners: Array[SimRunner]
	) -> bool:
		for state in states:
			if not CampaignBattle.begin(state, raid):
				result.message = "day %d: campaign refused battle" % day
				return false
			var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
			var runner := SimRunner.new(world, false)
			generation += 1
			var admitted := (
				runner.begin_assault(state, generation)
				if state.story_assault
				else runner.begin_defense(state, generation)
			)
			if not admitted:
				result.message = (
					"day %d tick 0: C++ refused: %s" % [day, SimRoute.refusal(world, true)]
				)
				return false
			runners.append(runner)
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
			return _fail(result, id, day, result.tick, "campaigns differ after settlement")
		if not first:
			result.message = "day %d tick %d: C++ outcome not settled" % [day, result.tick]
			return false
		if states[0].phase == CampaignState.Phase.DEFEAT:
			result.message = "day %d tick %d: lost; later days not checked" % [day, result.tick]
			return false
		return true

	func _compare(runners: Array[SimRunner], result: Result, id: String, day: int) -> bool:
		var a := runners[0]
		var b := runners[1]
		result.tick = a.world.tick
		if not a.live.stopped.is_empty() or not b.live.stopped.is_empty():
			return _fail(result, id, day, result.tick, "native owner stopped")
		if a.world.tick != b.world.tick or a.live.winner != b.live.winner:
			return _fail(result, id, day, result.tick, "tick or winner differs")
		var problem := _checksum_problem(a.world, b.world)
		if not problem.is_empty():
			return _fail(result, id, day, result.tick, problem)
		result.checksums += 1
		if result.tick % 500 == 0 or a.live.winner != SimWorld.NO_WINNER:
			for runner in runners:
				var errors := runner.world.validate()
				result.validations += 1
				if not errors.is_empty():
					return _fail(result, id, day, result.tick, "validate: %s" % "; ".join(errors))
		return true

	func _checksum_problem(a: SimWorld, b: SimWorld) -> String:
		if (
			a.cpp_owner == null
			or b.cpp_owner == null
			or a.cpp_generation == 0
			or b.cpp_generation == 0
		):
			return "native owner is unavailable"
		var first := PROOF.claim(a)
		var second := PROOF.claim(b)
		if first.is_empty() or second.is_empty():
			return "native checksum is unavailable"
		if first == second:
			return ""
		var detail := first_snapshot_difference(a.cpp_owner.snapshot(), b.cpp_owner.snapshot())
		if detail.is_empty():
			detail = "no differing snapshot word found"
		return "native checksums differ at checkpoint; " + detail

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
		result.failed = true
		result.message = "%s day %d tick %d: %s" % [id, day, tick, why]
		return false
