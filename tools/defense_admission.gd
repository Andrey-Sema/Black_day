extends SceneTree
## Which campaign defenses the C++ owner admits on their first day, before any tick
## (docs/ACT1_CPP.md, "Что меняется в приёмке", item 3: admission by supported mechanics,
## not by scene name). For every defense scene of the story, built after a route of won
## scenes as tools/act1_play.gd does, prints whether the owner's core takes the day
## (SiegeSessionDay.begin) and whether the game's runner admits it (SimRunner.begin_defense,
## which also proves the owner's t0 snapshot equals the world's). Two columns: the authored
## morning, and the scripted garrison's morning (StoryBot.prepare). A refused day names its
## first refusal (tools/defense_refusal.gd); the closing table counts days per reason.
## Usage: godot --headless --path . -s res://tools/defense_admission.gd -- [--act=N]
##   [--challenge=-1|0|1] [--scenes=a,b] [--terms]  (list every refusing term)

const Play = preload("res://tools/act1_play.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Refusal = preload("res://tools/defense_refusal.gd")
const GENERATION: int = 47000


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var act := 0
	var challenge := 0
	var only := PackedStringArray()
	var listed := "--terms" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--act="):
			act = arg.trim_prefix("--act=").to_int()
		elif arg.begins_with("--challenge="):
			var requested := arg.trim_prefix("--challenge=")
			if requested not in ["-1", "0", "1"]:
				push_error("challenge must be -1, 0 or 1")
				quit(2)
				return
			challenge = requested.to_int()
		elif arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
	var player := Play.new(db)
	print("Story challenge: %d (-1 easy, 0 medium, 1 hard)" % challenge)
	print("| Scene | Act | Authored morning | Bot's morning |")
	print("|---|---:|---|---|")
	var admitted := [0, 0]
	var reasons: Array[Dictionary] = [{}, {}]
	var every := {}
	var total := 0
	for id: String in db.story.order:
		var scene_act := DataConvert.to_int(db.story.nodes[id].get("act", 1))
		if db.story.is_assault(id) or (act and scene_act != act):
			continue
		if not only.is_empty() and id not in only:
			continue
		total += 1
		var row := PackedStringArray()
		for prep: int in 2:
			var verdict := _verdict(db, player, id, prep == 1, challenge)
			if verdict == "admitted":
				admitted[prep] += 1
			else:
				var tally: Dictionary = reasons[prep]
				tally[verdict] = DataConvert.to_int(tally.get(verdict, 0)) + 1
				if prep == 1:
					var terms := _terms(db, player, id, challenge)
					for term in terms:
						every[term] = DataConvert.to_int(every.get(term, 0)) + 1
					if listed:
						print("  %s: %s" % [id, "; ".join(terms)])
			row.append(verdict)
		print("| %s | %d | %s | %s |" % [id, scene_act, row[0], row[1]])
	print(
		(
			"Admitted on C++: %d/%d authored, %d/%d after the bot's morning"
			% [admitted[0], total, admitted[1], total]
		)
	)
	for prep: int in [1, 0]:
		_tally("First refusal, " + ("bot's morning" if prep else "authored morning"), reasons[prep])
	_tally("Every refusing term on the refused days, bot's morning", every)
	quit()


func _tally(title: String, tally: Dictionary) -> void:
	var keys: Array = tally.keys()
	keys.sort_custom(
		func(a: String, b: String) -> bool:
			var left := DataConvert.to_int(tally[a])
			var right := DataConvert.to_int(tally[b])
			return a < b if left == right else left > right
	)
	print("\n%s:\n| Reason | Days |\n|---|---:|" % title)
	for key: String in keys:
		print("| %s | %d |" % [key, DataConvert.to_int(tally[key])])


## Every term that refuses the bot's morning of this scene (tools/defense_refusal.gd).
func _terms(db: GameDB, player: Play, id: String, challenge: int) -> PackedStringArray:
	var story: StoryProfile = player._story_from_predecessor(id)
	var state := story.prepare(db, id)
	if state == null:
		return PackedStringArray(["no campaign"])
	ChallengeLevel.choose(state, challenge)
	StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		return PackedStringArray(["no battle"])
	return Refusal.terms(state, db)


func _verdict(db: GameDB, player: Play, id: String, prep: bool, challenge: int) -> String:
	var story: StoryProfile = player._story_from_predecessor(id)
	var state := story.prepare(db, id)
	if state == null:
		return "no campaign"
	ChallengeLevel.choose(state, challenge)
	if prep:
		StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		return "no battle"
	var core := Day.new().begin(state, db, GENERATION)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if runner.begin_defense(state, GENERATION + 1):
		return "admitted"
	if core:
		return "runner: t0 snapshot or seed"
	var reason := Refusal.first(state, db, GENERATION + 2)
	return reason if not reason.is_empty() else "core: refused, the walk found no reason"
