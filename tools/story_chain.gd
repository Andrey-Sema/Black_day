extends SceneTree
## Story chain survey: the scripted garrison StoryBot plays one route of the story in order
## through StoryProfile, so what carries between scenes counts (gold, roster, heroes, research,
## relics, specialty, buildings). difficulty_survey.gd plays every scene from a fresh keep and
## cannot see campaign progression; this tool can.
## A lost scene counts as lost and the route goes on as if the player had won it on a retry
## with nothing to show for it (no reward, the morning's roster), so one loss does not end it.
## The bot researches the first option, specialises in artillery and equips its first relic.
## Usage: godot --headless -s res://tools/story_chain.gd -- [--challenges=-1,0,1]
##   [--bot=thrifty] (the bot before 0.14.0) [--keep=auto] (buys keep works with its renown)

const CHALLENGE_NAMES: Dictionary[int, String] = {-1: "Story", 0: "Standard", 1: "Hard"}

var db: GameDB
var thrifty: bool = false
var keep_works: bool = false


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var challenges: Array[int] = [-1, 0, 1]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--challenges="):
			challenges.clear()
			for part in arg.trim_prefix("--challenges=").split(","):
				challenges.append(part.to_int())
		elif arg == "--bot=thrifty":
			thrifty = true
		elif arg == "--keep=auto":
			keep_works = true
	print("| Challenge | Held | Opening gold (mean) | Hero level at the end | Lost scenes |")
	print("|---|---:|---:|---:|---|")
	for challenge in challenges:
		_route(challenge)
	quit()


func _route(challenge: int) -> void:
	var profile := StoryProfile.new()
	profile.name = "chain"
	var held := 0
	var played := 0
	var gold := 0
	var lost: PackedStringArray = []
	while not profile.unlocked(db.story).is_empty():
		var state := profile.prepare(db, profile.unlocked(db.story)[0])
		state.challenge = challenge
		gold += state.gold
		played += 1
		if _play(state):
			held += 1
		else:
			lost.append(state.story_id)
			state.phase = CampaignState.Phase.VICTORY
			state.day = state.duration
		profile.record_victory(db)
		_between_scenes(profile)
	print(
		(
			"| %s | %d/%d | %d | %d | %s |"
			% [
				CHALLENGE_NAMES.get(challenge, str(challenge)),
				held,
				played,
				gold / maxi(1, played),
				_hero_level(profile.battle),
				", ".join(lost)
			]
		)
	)


func _between_scenes(profile: StoryProfile) -> void:
	var options := profile.research_options(db.story)
	if not options.is_empty():
		profile.research(db.story, str((options[0] as Dictionary)["id"]))
	if profile.completed.size() >= 4 and profile.specialty.is_empty():
		profile.specialize(db.story, "artillery")
	if not profile.relics.is_empty() and profile.equipped.is_empty():
		profile.equip(profile.relics[0])
	if keep_works:
		var bought := true
		while bought:
			bought = false
			for branch: String in ["artillery", "masonry", "garrison"]:
				bought = profile.upgrade_keep(db.rules.keep, db.story, branch) or bought


func _play(state: CampaignState) -> bool:
	while state.phase != CampaignState.Phase.VICTORY:
		StoryBot.prepare(db, state, thrifty)
		if not CampaignBattle.begin(state, false) or not _battle(state):
			return false
		if CampaignBattle.raid_due(state):
			if not CampaignBattle.begin(state, true) or not _battle(state):
				return false
		state.ransom()
		if not state.advance():
			return false
	return true


func _battle(state: CampaignState) -> bool:
	var world := StoryBot.fight(db, state)
	if world.get_winner() != 0:
		return false
	return CampaignBattle.settle(state, world)


func _hero_level(state: CampaignState) -> int:
	var best := 0
	for row in state.roster:
		if db.get_unit(StringName(str(row["kind"]))).has_tag(&"hero"):
			best = maxi(
				best, HeroProgress.level(DataConvert.to_int(row.get("xp")), db.rules.progress)
			)
	return best
