extends SceneTree
## Which campaign defenses the C++ owner admits on their first day, before any tick
## (docs/ACT1_CPP.md, "Что меняется в приёмке", item 3: admission by supported mechanics,
## not by scene name). For every defense scene of the story, built after a route of won
## scenes as tools/act1_play.gd does, prints whether the game's runner admits it
## (SimRunner.begin_defense,
## which also proves the owner's t0 snapshot equals the world's). Two columns: the authored
## morning, and the scripted garrison's morning (StoryBot.prepare). A refused day names its
## first refusal (tools/defense_refusal.gd); the closing table counts days per reason.
## Usage: godot --headless --path . -s res://tools/defense_admission.gd -- [--act=N]
##   [--challenge=-1|0|1] [--scenes=a,b] [--terms]  (list every refusing term)

const Play = preload("res://tools/act1_play.gd")
const Refusal = preload("res://tools/defense_refusal.gd")
const GENERATION: int = 47000


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var options := parse_options(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr(options["error"])
		quit(2)
		return
	var act: int = options["act"]
	var challenge: int = options["challenge"]
	var only: PackedStringArray = options["scenes"]
	var listed: bool = options["terms"]
	var selected := select_scenes(db, act, only)
	if selected.has("error"):
		printerr(selected["error"])
		quit(2)
		return
	var ids: PackedStringArray = selected["ids"]
	var player := Play.new(db)
	print("Story challenge: %d (-1 easy, 0 medium, 1 hard)" % challenge)
	print("| Scene | Act | Authored morning | Bot's morning |")
	print("|---|---:|---|---|")
	var admitted := [0, 0]
	var reasons: Array[Dictionary] = [{}, {}]
	var every := {}
	var total := ids.size()
	for id: String in ids:
		var scene_act := DataConvert.to_int(db.story.nodes[id].get("act", 1))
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


## CLI typos must never look like a successful empty sweep.
static func parse_options(args: PackedStringArray) -> Dictionary:
	var options := {"act": 0, "challenge": 0, "scenes": PackedStringArray(), "terms": false}
	var seen := {}
	for arg: String in args:
		var flag := arg.get_slice("=", 0)
		if seen.has(flag):
			return {"error": "duplicate option: " + flag}
		seen[flag] = true
		if arg == "--terms":
			options["terms"] = true
		elif arg.begins_with("--act="):
			var value := arg.trim_prefix("--act=")
			if not value.is_valid_int() or value.to_int() < 0:
				return {"error": "--act must be 0 (all acts) or a positive integer"}
			options["act"] = value.to_int()
		elif arg.begins_with("--challenge="):
			var value := arg.trim_prefix("--challenge=")
			if value not in ["-1", "0", "1"]:
				return {"error": "--challenge must be -1, 0 or 1"}
			options["challenge"] = value.to_int()
		elif arg.begins_with("--scenes="):
			var scenes := PackedStringArray()
			for item: String in arg.trim_prefix("--scenes=").split(","):
				var id := item.strip_edges()
				if id.is_empty():
					return {"error": "--scenes needs a comma-separated list of scene IDs"}
				if id in scenes:
					return {"error": "duplicate scene: " + id}
				scenes.append(id)
			options["scenes"] = scenes
		else:
			return {"error": "unknown option: " + arg}
	return options


## Validate every explicit scene before beginning the first one, in campaign order.
static func select_scenes(db: GameDB, act: int, only: PackedStringArray) -> Dictionary:
	var ids := PackedStringArray()
	for id: String in db.story.order:
		var scene_act := DataConvert.to_int(db.story.nodes[id].get("act", 1))
		if not db.story.is_assault(id) and (act == 0 or scene_act == act):
			if only.is_empty() or id in only:
				ids.append(id)
	for id: String in only:
		if not db.story.nodes.has(id):
			return {"error": "unknown campaign scene: " + id}
		if db.story.is_assault(id):
			return {"error": "not a defense scene: " + id}
		if id not in ids:
			return {"error": "defense scene %s is outside the selected act" % id}
	if ids.is_empty():
		return {"error": "no defense scenes match the selected act"}
	return {"ids": ids}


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
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if w == null:
		return "no siege world"
	var runner := SimRunner.new(w, false)
	SiegeRefusal.clear()
	if runner.begin_defense(state, GENERATION):
		return "admitted"
	# Report this actual runner's refusal before probing another copy. A generic
	# final note was emitted on every older Day.begin failure; it carries no stage.
	var notes := SiegeRefusal.text().split(" < ")
	if notes[-1].begins_with("the owner did not start:"):
		notes.remove_at(notes.size() - 1)
	var recorded := " < ".join(notes)
	if not recorded.is_empty() and recorded != "no reason noted":
		return recorded
	var reason := Refusal.first(state, db, GENERATION + 1)
	return reason if not reason.is_empty() else "runner refused at t0; no stage recorded"
