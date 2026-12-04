extends SceneTree
## Difficulty survey: the scripted garrison StoryBot (tests/story_bot.gd, shared with the story
## content tests; no micro, no hero abilities) plays every story scenario at each campaign
## challenge and reports how often the keep holds.
## The garrison plays worse than a person, so its hold rate is a lower bound for players.
## Usage: godot --headless -s res://tools/difficulty_survey.gd -- [--challenges=-1,0,1] [--every=1]
## --offset=N: start at chapter index N (paired with --every for nonoverlapping shards).
## --progress: print each completed chapter so interrupted runs can be resumed.
## The standalone three-day campaign (difficulty = commander level): add --standalone=SEEDS.
## --keep=auto: the bot buys keep works with the renown a player has at each scene
## (StoryBot.renown_before); --keep=artillery:3,masonry:1 sets ranks for every scene.
## --trials=MASK: play with challenges on (CampaignState.Trial flags, e.g. 4 = bare walls).
## --bot=thrifty: the bot before 0.14.0, which left about half its gold unspent;
## --bot=veteran: the bot that plays like a player who knows the game (StoryBot: a hero and
## his ability, the reserve sent at breaches, the shooters on the worst engine, little gold
## kept back). Story difficulty is tuned to the plain bot, Hard to the veteran.
## --doctrine=off: no crystals before a scene (the bot still studies what it earns in it);
## --champions=off: heroes fight as before 0.18.0 (no ward, sweep or charge sidestep).
## --plan=double_wall: before every battle the bot first builds the playtest's winning layout
## (0.19.0) as far as its gold goes: a second wall of field pieces before the keep with one gap
## at the lower edge, traps in the gap and bow towers behind it.
## A lost scene is listed with the day it fell on: "salt_road@d4" (day 4), "@d4r" (its raid).
## --max-days=N: scenes last at most N days (to weigh the long scenes of 0.19.0).
## The Graveyard column: in the day assaults with at least GRAVE_MIN attackers fallen before the
## wall, the share of them lying within GRAVE_RADIUS px of the deadliest spot (mean / highest).
## A high share means the waves file into one killing ground (0.19.0, a playtest).
## --raids=off: the bot skips the night raids (to weigh what the raids of 0.19.0 cost).
## --rule=section.field=1,2,3 overrides a rules.json number or list for this run (tuning).

const CHALLENGE_NAMES: Dictionary[int, String] = {-1: "Story", 0: "Standard", 1: "Hard"}
const GRAVE_RADIUS: float = 120.0
const GRAVE_MIN: int = 20
const DIFFICULTY_NAMES: Array[String] = ["Recruit", "Veteran", "Oathbound"]

var db: GameDB
var keep_mode: String = ""
var trials: int = 0
var thrifty: bool = false
var veteran: bool = false
var doctrine: bool = true
var double_wall: bool = false
var raids: bool = true
var max_days: int = 0
## Graveyard shares (percent) of this challenge's day assaults.
var graves: Array[int] = []

## The day (and raid) the last lost scene fell on, for the report.
var fell_on: String = ""


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var challenges: Array[int] = [-1, 0, 1]
	var every := 1
	var offset := 0
	var progress := false
	var standalone := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--challenges="):
			challenges.clear()
			for part in arg.trim_prefix("--challenges=").split(","):
				challenges.append(part.to_int())
		elif arg == "--progress":
			progress = true
		elif arg.begins_with("--offset="):
			offset = maxi(0, arg.trim_prefix("--offset=").to_int())
		elif arg.begins_with("--every="):
			every = maxi(1, arg.trim_prefix("--every=").to_int())
		elif arg.begins_with("--rule="):
			_override(arg.trim_prefix("--rule="))
		elif arg == "--doctrine=off":
			doctrine = false
		elif arg == "--champions=off":
			db.rules.heroes.champion_ward_percent = 100
			db.rules.heroes.champion_cleave_targets = 0
		elif arg.begins_with("--keep="):
			keep_mode = arg.trim_prefix("--keep=")
		elif arg.begins_with("--trials="):
			trials = arg.trim_prefix("--trials=").to_int() & CampaignState.ALL_TRIALS
		elif arg == "--bot=thrifty":
			thrifty = true
		elif arg == "--bot=veteran":
			veteran = true
		elif arg == "--plan=double_wall":
			double_wall = true
		elif arg == "--raids=off":
			raids = false
		elif arg.begins_with("--max-days="):
			max_days = maxi(1, arg.trim_prefix("--max-days=").to_int())
		elif arg.begins_with("--standalone="):
			standalone = maxi(1, arg.trim_prefix("--standalone=").to_int())
	if standalone > 0:
		_standalone(standalone)
		quit()
		return
	print("| Challenge | Keep held | Graveyard | Lost scenarios |")
	print("|---|---:|---:|---|")
	for challenge in challenges:
		var held := 0
		var played := 0
		var lost: PackedStringArray = []
		graves.clear()
		for index in range(offset, db.story.order.size(), every):
			var id := db.story.order[index]
			played += 1
			var won := _campaign(id, challenge)
			if progress:
				print("case %d %d %s %s" % [challenge, index, id, "won" if won else fell_on])
			if won:
				held += 1
			else:
				lost.append("%s@%s" % [id, fell_on])
		if played == 0:
			continue
		print(
			(
				"| %s | %d/%d (%d%%) | %s | %s |"
				% [
					CHALLENGE_NAMES.get(challenge, str(challenge)),
					held,
					played,
					held * 100 / played,
					_graveyard(),
					", ".join(lost)
				]
			)
		)
	quit()


func _standalone(seeds: int) -> void:
	print("| Difficulty | Three days held |")
	print("|---|---:|")
	for difficulty in DIFFICULTY_NAMES.size():
		var held := 0
		for seed_id in seeds:
			var state := CampaignState.start(db, 5003 + seed_id * 97, difficulty, 0)
			state.trials = trials
			if _play(state):
				held += 1
		print("| %s | %d/%d |" % [DIFFICULTY_NAMES[difficulty], held, seeds])


func _campaign(id: String, challenge: int) -> bool:
	var row := db.story.nodes[id]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(row["seed"]),
		DataConvert.to_int(row["difficulty"]),
		DataConvert.to_int(row["oaths"])
	)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	if max_days > 0:
		state.duration = mini(state.duration, max_days)
	state.challenge = challenge
	state.trials = trials
	state.keep = _keep(id)
	state.days_before = db.story.order.find(id)  # as in play: the scenes won before
	state.mana = StoryBot.crystals_before(db, id) if doctrine else 0
	StoryBot.study(db, state)
	return _play(state)


func _keep(id: String) -> Dictionary:
	if keep_mode == "auto":
		return StoryBot.buy_keep(db.rules.keep, StoryBot.renown_before(db, id))
	var ranks := {}
	for part in keep_mode.split(",", false):
		var pair := part.split(":")
		if pair.size() == 2 and pair[0] in KeepWorks.BRANCHES:
			ranks[pair[0]] = clampi(pair[1].to_int(), 0, KeepWorks.MAX_RANK)
	return ranks


func _play(state: CampaignState) -> bool:
	while state.phase != CampaignState.Phase.VICTORY:
		if double_wall:
			_double_wall(state)
		StoryBot.prepare(db, state, thrifty, veteran)
		fell_on = "d%d" % state.day
		if not CampaignBattle.begin(state, false) or not _battle(state):
			return false
		if raids and CampaignBattle.raid_due(state):
			fell_on = "d%dr" % state.day
			if not CampaignBattle.begin(state, true) or not _battle(state):
				return false
		state.ransom()
		if not state.advance():
			return false
	return true


## The playtest's layout: field wall pieces a little before the keep from the top of the
## field down to one gap at the bottom, stakes and a moat in the gap, bow towers behind it.
## Pieces already standing are skipped; what the gold does not cover waits for the next day.
func _double_wall(state: CampaignState) -> void:
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	var wall := siege.fortress
	var area := wall.bounds
	var step := 128.0
	var x := wall.x + 320.0
	var orders: Array[Array] = []
	var y := area.position.y + step * 0.5
	while y < area.end.y - step * 1.5:
		orders.append([SiegeCommand.Action.BUILD_WALL, SiegeCommand.WALL_ALONG, Vector2(x, y)])
		y += step
	var gap := Vector2(x, area.end.y - step * 0.6)
	orders.append([SiegeCommand.Action.BUILD_TRAP, &"stakes", gap + Vector2(90.0, 0.0)])
	orders.append([SiegeCommand.Action.BUILD_TRAP, &"moat", gap])
	orders.append([SiegeCommand.Action.BUILD_TOWER, &"arrow", gap + Vector2(-170.0, -150.0)])
	orders.append([SiegeCommand.Action.BUILD_TOWER, &"arrow", gap + Vector2(-170.0, 10.0)])
	for order in orders:
		var action: SiegeCommand.Action = order[0]
		CampaignFort.change(state, db, action, -1, order[1] as StringName, -1, order[2] as Vector2)


func _battle(state: CampaignState) -> bool:
	var world := StoryBot.fight(db, state, veteran)
	if not world.commander.raid:
		_dig(world)
	if world.get_winner() != 0:
		return false
	return CampaignBattle.settle(state, world)


## Counts the battle's graveyard share (see the Graveyard column).
func _dig(world: SimWorld) -> void:
	var dead: Array[Vector2] = []
	for corpse in world.corpses:
		if corpse.team == 1 and world.siege.fortress.side(corpse.pos) > 0.0:
			dead.append(corpse.pos)
	if dead.size() < GRAVE_MIN:
		return
	var most := 0
	for here in dead:
		var near := 0
		for there in dead:
			if here.distance_squared_to(there) <= GRAVE_RADIUS * GRAVE_RADIUS:
				near += 1
		most = maxi(most, near)
	graves.append(most * 100 / dead.size())


func _graveyard() -> String:
	if graves.is_empty():
		return "—"
	var total := 0
	for share in graves:
		total += share
	return "%d%% / %d%%" % [total / graves.size(), graves.max()]


## Sets "section.field=a,b,c" in the loaded rules: a list when the field is one, else a number.
func _override(spec: String) -> void:
	var pair := spec.split("=")
	var path := pair[0].split(".")
	if pair.size() != 2 or path.size() != 2:
		push_error("--rule=section.field=value")
		return
	var section: RefCounted = db.rules.get(path[0])
	var current: Variant = section.get(path[1])
	if current is Array:
		var list: Array = current
		var values := pair[1].split(",")
		for i in mini(list.size(), values.size()):
			list[i] = values[i].to_float() if list[i] is float else values[i].to_int()
	elif current is float:
		section.set(path[1], pair[1].to_float())
	else:
		section.set(path[1], pair[1].to_int())
	print("rule %s = %s" % [pair[0], section.get(path[1])])
