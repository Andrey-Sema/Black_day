extends RefCounted
## A one-day, non-canonical authored expedition. Numbers come from the repository's
## fixed test snapshot; no live game balance, canon or free trial gold is changed.

const Lean = preload("res://tests/sim/lean_enemy.gd")
const Play = preload("res://tools/act1_play.gd")
const Bot = preload("res://tools/act1_assault_bot.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const ID := "qa_operation_assault"
const ORIGINAL := "iron_chapel"
const MAX_TICKS := 30000


static func load_db() -> GameDB:
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	# Fixed fixture purse and deadline: a single day must be enough for a real
	# siege with bought troops/engines. The idle variant uses the identical recipe.
	db.rules.economy.expedition_gold_percent = 350
	db.rules.director.story_assault_time_percent = 200
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	for row: Dictionary in raw["entries"]:
		if row["id"] == ORIGINAL:
			row["id"] = ID
			row["name"] = "Operation expedition QA only"
			row.erase("castle")
			row["days"] = 1
			row["seconds"] = 190
			row["relic"] = ""
			row["scene"] = [{"speaker": "captain", "line": "QA fixture only."}]
			row[StoryCatalog.BATTLE_ROLE] = "assault"
			row[StoryCatalog.WorldGeometry.KEY] = {"field": "expedition", "shape": 0}
			row[ExpeditionDirector.AUTHORED_KEY] = "line"
			row[ExpeditionDirector.GARRISON_KEY] = ["line"]
		var exits: Array = row["next"]
		if ORIGINAL in exits:
			exits[exits.find(ORIGINAL)] = ID
	db.story = StoryCatalog.parse(
		JSON.stringify(raw), db, FileAccess.get_file_as_string(StoryCatalog.PROLOGUE_PATH)
	)
	return db


static func prepare(db: GameDB) -> CampaignState:
	var p := Play.new(db)._story_with_works(ID)
	return p.prepare(db, ID)


static func request() -> StoryOperationRequest:
	return StoryOperationRequest.make("qa_assault_operation", "qa_army", ID, "qa_target", 1)


## Generate a journal with the existing real paid-assault player. The bridge is then
## driven through its public .queue API at the original native acceptance ticks.
static func native_oracle(db: GameDB, paid: bool) -> Dictionary:
	var state := prepare(db)
	if state == null or not CampaignBattle.begin(state, false):
		return {}
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_assault(state, 3001):
		push_error("reference admission: " + SiegeRefusal.text())
		return {}
	var bot := Bot.new(replay)
	while world.tick < MAX_TICKS and runner.live.winner == SimWorld.NO_WINNER:
		var busy := paid and bot.act(runner)
		runner.start(1 if busy else 6)
		runner.collect()
		if runner.last_tick_count <= 0 or world.cpp_failed:
			print(
				"ORACLE STOP ",
				world.tick,
				" native=",
				world.cpp_ticks,
				" stop=",
				runner.live.stopped
			)
			return {}
	if world.get_winner() not in [0, 1] or world.cpp_ticks != world.tick:
		print("ORACLE NO VERDICT ", world.tick, " deadline=", world.siege.assault_end)
		return {}
	var proof := Proof.claim(world)
	var settled := runner.live.settle(state, world)
	if not settled or not state.audit().is_empty():
		print(
			"ORACLE SETTLE ",
			world.tick,
			" win=",
			world.get_winner(),
			" settled=",
			settled,
			" phase=",
			state.phase,
			" audit=",
			state.audit(),
			" refusal=",
			SiegeRefusal.text()
		)
		return {}
	return {
		"replay": replay.to_dict(),
		"proof": proof,
		"winner": world.get_winner(),
		"ticks": world.tick,
		"phase": state.phase,
		"orders": bot.orders,
	}


static func orders(oracle: Dictionary) -> Array[SimCommand]:
	var source: Dictionary = oracle["replay"]
	var replay := Replay.from_dict(source, true)
	var empty: Array[SimCommand] = []
	return BattleWitness.taken_orders(replay) if replay != null else empty


## Checkpoint before processing orders accepted exactly on that tick. The resumed
## owner retains older accepted commands; the next call starts with that tick's input.
static func play_until(
	battle: StoryOperationBattle, journal: Array[SimCommand], target: int
) -> bool:
	var world := battle.world()
	if world == null or target < world.tick:
		return false
	var index := 0
	while index < journal.size() and journal[index].queued_at < world.tick:
		index += 1
	while world.tick < target and world.get_winner() == SimWorld.NO_WINNER:
		while index < journal.size() and journal[index].queued_at == world.tick:
			if not battle.queue(journal[index]):
				return false
			index += 1
		var stop := target
		if index < journal.size():
			stop = mini(stop, journal[index].queued_at)
		var before := world.tick
		battle.step(mini(StoryOperationBattle.MAX_STEP, stop - before))
		if world.tick <= before or world.cpp_failed or world.cpp_ticks != world.tick:
			return false
	return world.tick == target
