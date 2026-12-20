extends RefCounted
## Plays one Act 1 scene on the C++ owner for tools/act1_cpp.gd (docs/ACT1_CPP.md) and gives
## the verdict. Defenses get the scripted garrison's morning (StoryBot.prepare). Salt Road
## after day one also receives optional defense-tool orders; assaults use the assault bot.
## A scene is "C++" when every battle of it ran on the native owner to an outcome, with no
## fallback, a world that passes validate and an owner that replays its own result (the
## save/resume path), the campaign settled every battle, recorded the scene's victory and
## began the next scenes of the story. The first refusal, stop or missing outcome ends the
## scene, with its reason. A lost battle also ends the scene: the days after it are not checked.

const GENERATION: int = 41000
## Ticks past the scheduled end of an assault before the battle counts as having no outcome.
const SLACK_TICKS: int = 120 * SimWorld.TICK_RATE
const BATCH_TICKS: int = 200
const LOST: String = "lost (C++ ran up to here)"
const AssaultBot = preload("res://tools/act1_assault_bot.gd")
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const Assist = preload("res://tools/act1_bot_assist.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Refusal = preload("res://tools/defense_refusal.gd")

var db: GameDB
var max_days: int = 0  ## play at most this many days of a scene (0: all)
var prep: bool = true  ## the scripted morning purchases of a defense day
## A lost defense day is replayed once from its morning with the bot's reinforcement
## (tools/act1_bot_assist.gd): balance comes later, the act must be playable.
var assist: bool = true
var _generation: int = GENERATION


func _init(p_db: GameDB) -> void:
	db = p_db


## One scene's verdict: battles it played on C++, the first failure (or "C++") and the next
## scenes with their native admission.
class Scene:
	var kind: String = ""
	var days: int = 0
	var battles: int = 0
	var result: String = ""
	var next: String = ""
	var reinforced: PackedStringArray = []


## Separate first-day evidence. Tick -1 means the campaign did not produce a battle.
class DayReport:
	var prepared: bool = false
	var admitted: bool = false
	var tick: int = -1
	var native_ticks: int = 0
	var result: String = ""


## Apply the standard morning and run only its daylight battle. Neither a hold nor a refusal
## here completes a scene, and this does not play a possible night raid or advance the story.
func prepared_defense_day(id: String) -> DayReport:
	var report := DayReport.new()
	if (
		not db.story.nodes.has(id)
		or DataConvert.to_int(db.story.nodes[id].get("act", 1)) != 1
		or db.story.is_assault(id)
	):
		report.result = "not an Act 1 defense"
		return report
	var story := _story_from_predecessor(id)
	var state := story.prepare(db, id)
	if state == null:
		report.result = "the campaign could not prepare the scene"
		return report
	StoryBot.prepare(db, state)
	report.prepared = true
	var result := _battle(state, false, Scene.new(), report)
	report.result = "held on C++" if result.is_empty() else result
	return report


## Plays [param id] from its campaign start, after a route of won scenes that leads to it.
func play(id: String) -> Scene:
	var scene := Scene.new()
	scene.kind = "assault" if db.story.is_assault(id) else "defense"
	_play(id, scene)
	return scene


func _play(id: String, scene: Scene) -> void:
	var story := _story_from_predecessor(id)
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
		var morning := CampaignCodec.encode(state)
		var battles := scene.battles
		var failed := _day(state, scene)
		if assist and failed.ends_with(LOST) and not state.story_assault:
			var retry := CampaignCodec.decode(morning, db)
			if retry != null:
				state = retry
				story.battle = state
				scene.battles = battles
				failed = _day(state, scene, true)
				scene.reinforced.append(day)
		if not failed.is_empty():
			scene.result = "%s%s" % [day, failed]
			return
		played += 1
	scene.result = _advance_story(story, scene)


## After the scene's victory: the story records it, and each next scene prepares and begins its
## first battle. An assault's must be admitted on C++; a defense's admission is only reported.
func _advance_story(story: StoryProfile, scene: Scene) -> String:
	var won := story.battle
	if not story.record_victory(db):
		return "the story did not record the victory"
	var notes := PackedStringArray()
	for id: String in db.story.next_after(won.story_id):
		story.battle = won
		var state := story.prepare(db, id)
		if state == null:
			return "the next scene %s could not be prepared" % id
		if prep and not state.story_assault:
			StoryBot.prepare(db, state)
		if not CampaignBattle.begin(state, false):
			return "the next scene %s refused to begin its battle" % id
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var runner := SimRunner.new(world, false)
		_generation += 1
		var admitted := (
			runner.begin_assault(state, _generation)
			if state.story_assault
			else runner.begin_defense(state, _generation)
		)
		if admitted:
			runner.start(1)
			runner.collect()
			admitted = runner.live.stopped.is_empty() and world.cpp_ticks == 1
		if not admitted and state.story_assault:
			return (
				"the next scene %s is not admitted on C++: %s" % [id, SimRoute.refusal(world, true)]
			)
		notes.append("%s %s" % [id, "C++" if admitted else "not admitted (defense)"])
	scene.next = ", ".join(notes)
	return "C++"


## One day: the morning, the day battle, the raid if due and the dawn. Empty when the campaign
## is at the next morning (or its victory); otherwise the reason, after the day's label.
func _day(state: CampaignState, scene: Scene, reinforced: bool = false) -> String:
	if prep and not state.story_assault:
		DefenseBot.CampaignDay.prepare(db, state)
	if reinforced:
		Assist.reinforce(db, state)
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
func _battle(
	state: CampaignState, raid: bool, scene: Scene, day_report: DayReport = null
) -> String:
	if not CampaignBattle.begin(state, raid):
		return "the campaign refused to begin the battle"
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	_generation += 1
	var admitted := (
		runner.begin_assault(state, _generation)
		if state.story_assault
		else runner.begin_defense(state, _generation)
	)
	if day_report != null:
		day_report.admitted = admitted
		day_report.tick = world.tick
	if not admitted:
		var named := "" if state.story_assault else Refusal.first(state, db, _generation + 1)
		return "refused at tick 0: %s" % (named if named else SimRoute.refusal(world, true))
	var bot: AssaultBot = AssaultBot.new(source) if state.story_assault else null
	var defender: DefenseBot = DefenseBot.new(source) if day_report != null else null
	var campaign_bot: DefenseBot.CampaignDay
	if (
		day_report == null
		and prep
		and not raid
		and not state.story_assault
		and state.day > 1
		and DefenseBot.CampaignDay.handles(state.story_id)
	):
		campaign_bot = DefenseBot.CampaignDay.new(source)
		defender = DefenseBot.new(source)
	var failed := _run(runner, world.siege.assault_end + SLACK_TICKS, bot, defender, campaign_bot)
	if day_report != null:
		day_report.tick = world.tick
		day_report.native_ticks = world.cpp_ticks
	if failed.is_empty():
		failed = _verify(state, source, world)
	# The game's own settlement: the owner's receipt, not the projected view
	# (CampaignFlow uses SiegeLive.settle; the view has no enemy camp).
	if failed.is_empty() and not runner.live.settle(state, world):
		failed = "the campaign could not settle the C++ outcome"
	if failed.is_empty():
		scene.battles += 1
		if state.phase == CampaignState.Phase.DEFEAT:
			failed = LOST
	return failed


## Steps the admitted owner to an outcome. Empty when the world shows the winner.
func _run(
	runner: SimRunner,
	limit: int,
	bot: AssaultBot,
	defender: DefenseBot,
	campaign_bot: DefenseBot.CampaignDay
) -> String:
	var ran := 0
	var live := runner.live
	while live.winner == SimWorld.NO_WINNER and live.stopped.is_empty() and ran < limit:
		var busy := bot != null and bot.act(runner)
		if defender != null:
			busy = defender.act(runner)
		if campaign_bot != null:
			busy = campaign_bot.act(runner)
		var batch := (
			BATCH_TICKS if defender == null and campaign_bot == null else DefenseBot.PULSE_TICKS
		)
		runner.start(1 if busy else batch)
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


## Empty when the finished battle is wholly the C++ owner's (every tick, no fallback), its world
## passes validate and a fresh owner replays the taken orders to the same proof (as a save is
## resumed); otherwise why not.
func _verify(state: CampaignState, source: Replay, world: SimWorld) -> String:
	if world.cpp_failed or world.cpp_ticks != world.tick or world.cpp_generation == 0:
		return "the battle left the C++ owner (%d of %d ticks)" % [world.cpp_ticks, world.tick]
	var problems := world.validate()
	if not problems.is_empty():
		return "validate: %s" % problems[0]
	if not state.story_assault:
		_generation += 1
		return preload("res://tools/act1_defense_replay.gd").verify(
			state, source, world, _generation
		)
	var proof := Proof.claim(world)
	var copy := SimRunner.new(BattleSetup.from_replay(db, source), false)
	_generation += 1
	if (
		proof.is_empty()
		or not copy.begin_assault(state, _generation)
		or not copy.live.restore(copy.world, world.tick, BattleWitness.taken_orders(source), proof)
	):
		return "the C++ owner did not replay its own battle to t%d" % world.tick
	return ""


func _story_from_predecessor(id: String) -> StoryProfile:
	var story := StoryProfile.new()
	story.completed = _predecessor(id)
	return story


## The scenes a campaign has won before [param id]: a whole route from the story's start,
## through the first scene that leads to each step. The route's length is the campaign's
## progress (StoryProfile.route_progress), which sets the enemy's escalation, as in a real
## campaign: White Mill comes after two won scenes, Pale Bridge after five.
func _predecessor(id: String) -> PackedStringArray:
	var route := PackedStringArray()
	var step := id
	while true:
		var previous := ""
		for candidate: String in db.story.order:
			if step in db.story.next_after(candidate):
				previous = candidate
				break
		if previous.is_empty() or previous in route:
			break
		route.insert(0, previous)
		step = previous
	return route
