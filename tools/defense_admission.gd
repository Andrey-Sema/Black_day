extends SceneTree
## Which campaign defenses the C++ owner admits on their first day, before any tick
## (docs/ACT1_CPP.md, "Что меняется в приёмке", item 3: admission by supported mechanics,
## not by scene name). For every defense scene of the story, built after a route of won
## scenes as tools/act1_play.gd does, prints whether the owner's core takes the day
## (SiegeSessionDay.begin) and whether the game's runner admits it (SimRunner.begin_defense,
## which also proves the owner's t0 snapshot equals the world's). Two columns: the authored
## morning, and the scripted garrison's morning (StoryBot.prepare).
## Usage: godot --headless --path . -s res://tools/defense_admission.gd -- [--act=N]
##   [--scenes=a,b]

const Play = preload("res://tools/act1_play.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const GENERATION: int = 47000


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var act := 0
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--act="):
			act = arg.trim_prefix("--act=").to_int()
		elif arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
	var player := Play.new(db)
	print("| Scene | Act | Authored morning | Bot's morning |")
	print("|---|---:|---|---|")
	var admitted := [0, 0]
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
			var verdict := _verdict(db, player, id, prep == 1)
			if verdict == "admitted":
				admitted[prep] += 1
			row.append(verdict)
		print("| %s | %d | %s | %s |" % [id, scene_act, row[0], row[1]])
	print(
		(
			"Admitted on C++: %d/%d authored, %d/%d after the bot's morning"
			% [admitted[0], total, admitted[1], total]
		)
	)
	quit()


func _verdict(db: GameDB, player: Play, id: String, prep: bool) -> String:
	var story: StoryProfile = player._story_from_predecessor(id)
	var state := story.prepare(db, id)
	if state == null:
		return "no campaign"
	if prep:
		StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		return "no battle"
	var core := Day.new().begin(state, db, GENERATION)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if runner.begin_defense(state, GENERATION + 1):
		return "admitted"
	return "refused by the runner (list or t0 snapshot)" if core else "refused by the core"
