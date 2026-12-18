extends SceneTree
## Act 1 on the C++ owner (docs/ACT1_CPP.md): for each Act 1 scene, plays its days and night
## raids through the opt-in native owner (SimRunner.begin_defense / begin_assault), with the
## scripted garrison's morning (StoryBot.prepare) and no orders during the battle.
## A scene is "C++" when every battle of it ran on the native owner to an outcome and the
## campaign settled it. The first refusal, stop or missing outcome ends the scene, with its
## reason. A lost battle also ends the scene: the days after it are not checked.
## Usage: godot --headless --path . -s res://tools/act1_cpp.gd -- [--scenes=raven_keep,salt_road]
##   [--max-days=N] (play at most N days of each scene) [--act=1]
##   [--no-prep] (no morning purchases: the authored start of every day as it is)

const GENERATION: int = 41000
## Ticks past the scheduled end of an assault before the battle counts as having no outcome.
const SLACK_TICKS: int = 120 * SimWorld.TICK_RATE
const BATCH_TICKS: int = 200
const LOST: String = "lost (C++ ran up to here)"

var db: GameDB
var max_days: int = 0
var prep: bool = true
var _generation: int = GENERATION


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var act := 1
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg.begins_with("--max-days="):
			max_days = maxi(0, arg.trim_prefix("--max-days=").to_int())
		elif arg == "--no-prep":
			prep = false
		elif arg.begins_with("--act="):
			act = maxi(1, arg.trim_prefix("--act=").to_int())
	if not NativeBridge.available():
		print("The native library is not loaded: nothing runs on C++ here.")
	var done := 0
	var total := 0
	print("| Scene | Kind | Days | Battles on C++ | Result |")
	print("|---|---|---:|---:|---|")
	for id: String in db.story.order:
		if DataConvert.to_int(db.story.nodes[id].get("act", 1)) != act:
			continue
		if not only.is_empty() and id not in only:
			continue
		total += 1
		var scene := Scene.new()
		scene.kind = "assault" if db.story.is_assault(id) else "defense"
		_play(id, scene)
		if scene.result == "C++":
			done += 1
		print(
			"| %s | %s | %d | %d | %s |" % [id, scene.kind, scene.days, scene.battles, scene.result]
		)
	print("Act %d on C++: %d/%d scenes" % [act, done, total])
	quit(0)


class Scene:
	var kind: String = ""
	var days: int = 0
	var battles: int = 0
	var result: String = ""


## Plays one scene from its campaign start; leaves the verdict in scene.result.
func _play(id: String, scene: Scene) -> void:
	var story := StoryProfile.new()
	story.completed = _predecessor(id)
	var state := story.prepare(db, id)
	if state == null:
		scene.result = "the campaign could not prepare the scene"
		return
	scene.days = state.duration
	var last := state.duration if max_days == 0 else mini(state.duration, max_days)
	var played := 0
	while state.phase != CampaignState.Phase.VICTORY:
		if played >= last:
			scene.result = "C++ through d%d (--max-days)" % played
			return
		var day := "d%d" % state.day
		var failed := _day(state, scene)
		if not failed.is_empty():
			scene.result = "%s%s" % [day, failed]
			return
		played += 1
	scene.result = "C++"


## One day: the morning, the day battle, the raid if due and the dawn. Empty when the campaign
## is at the next morning (or its victory); otherwise the reason, after the day's label.
func _day(state: CampaignState, scene: Scene) -> String:
	if prep and not state.story_assault:
		StoryBot.prepare(db, state)
	var failed := _battle(state, false, scene)
	if failed.is_empty() and state.phase == CampaignState.Phase.NIGHT:
		if CampaignBattle.raid_due(state):
			failed = _battle(state, true, scene)
			if not failed.is_empty():
				return " raid: " + failed
	if not failed.is_empty():
		return ": " + failed
	# A story assault settles straight into the next morning (or its victory).
	if state.phase == CampaignState.Phase.NIGHT:
		state.ransom()
		if not state.advance():
			return ": the campaign did not advance after the battle"
	elif state.phase not in [CampaignState.Phase.MORNING, CampaignState.Phase.VICTORY]:
		return ": unexpected campaign phase %s" % CampaignState.Phase.keys()[state.phase]
	return ""


## Empty when the battle ran on the C++ owner to an outcome the campaign settled as held
## (counted in scene.battles); otherwise why not.
func _battle(state: CampaignState, raid: bool, scene: Scene) -> String:
	if not CampaignBattle.begin(state, raid):
		return "the campaign refused to begin the battle"
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	_generation += 1
	var admitted := (
		runner.begin_assault(state, _generation)
		if state.story_assault
		else runner.begin_defense(state, _generation)
	)
	if not admitted:
		return "refused at tick 0: %s" % SimRoute.refusal(world, true)
	var failed := _run(runner, world.siege.assault_end + SLACK_TICKS)
	if failed.is_empty() and not CampaignBattle.settle(state, world):
		failed = "the campaign could not settle the C++ outcome"
	if failed.is_empty():
		scene.battles += 1
		if state.phase == CampaignState.Phase.DEFEAT:
			failed = LOST
	return failed


## Steps the admitted owner to an outcome. Empty when the world shows the winner.
func _run(runner: SimRunner, limit: int) -> String:
	var ran := 0
	var live := runner.live
	while live.winner == SimWorld.NO_WINNER and live.stopped.is_empty() and ran < limit:
		runner.start(BATCH_TICKS)
		runner.collect()
		if runner.last_tick_count == 0 and live.winner == SimWorld.NO_WINNER:
			break
		ran += runner.last_tick_count
	if not live.stopped.is_empty():
		return live.stopped
	if live.winner == SimWorld.NO_WINNER:
		return "no outcome after %d ticks" % ran
	if runner.world.get_winner() == SimWorld.NO_WINNER:
		return "the owner published winner %d but the world shows none" % live.winner
	return ""


func _predecessor(id: String) -> PackedStringArray:
	for candidate: String in db.story.order:
		if id in db.story.next_after(candidate):
			return PackedStringArray([candidate])
	return PackedStringArray()
