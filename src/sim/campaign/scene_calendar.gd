class_name SceneCalendar
extends RefCounted
## A scene whose days differ (data/story.json "calendar"): a day with a row brings a battle on
## that row's own terms, a day without one is quiet, with neither an assault nor a raid. The
## calendar is read from the catalog and never saved. A scene without one is as before: an
## assault every day.

const DAY_TERMS: Array[String] = ["clock", "wave_gap", "hidden_purse"]


static func bind(state: CampaignState, story: StoryCatalog) -> void:
	state.calendar = []
	state.drill = false
	if story == null or not story.nodes.has(state.story_id):
		return
	var node := story.nodes[state.story_id]
	state.calendar = node.get("calendar", [])
	state.drill = DataConvert.to_bool(node.get("drill"))


## The terms of [param day]; empty on a quiet day and outside such a scene.
static func terms(state: CampaignState, day: int) -> Dictionary:
	for raw: Variant in state.calendar:
		var row: Dictionary = raw
		if DataConvert.to_int(row.get("day")) == day:
			return row
	return {}


static func quiet(state: CampaignState) -> bool:
	return not state.calendar.is_empty() and terms(state, state.day).is_empty()


## Days until the next battle of the calendar, today's included (0); -1 without one.
static func days_left(state: CampaignState) -> int:
	for day in range(state.day, state.duration + 1):
		if not terms(state, day).is_empty():
			return day - state.day
	return -1


## Whether today's battle has a task of its own: no old barn draws the few squads aside.
static func errand(state: CampaignState) -> bool:
	return str(terms(state, state.day).get("goal", "stand")) != "stand"


## Whether the morning should say that food runs out tomorrow: a scene of a calendar goes on
## for days, and a town without a market feeds nobody from the second one.
static func warns_hunger(state: CampaignState) -> bool:
	return (
		state.phase == CampaignState.Phase.MORNING
		and not state.calendar.is_empty()
		and state.day < state.duration
		and TownLife.rules_of(state) != null
		and not state.working("market")
	)


## Puts the day's terms into a battle's [param settings]: its clock, the director's own small
## purse ("vanguard") and the columns by the clock. The level scales the enemy's numbers from
## the easy one, as it does his gold.
static func configure(state: CampaignState, db: GameDB, settings: Dictionary) -> void:
	var row := terms(state, state.day)
	if row.is_empty():
		return
	for key in DAY_TERMS:
		if row.has(key):
			settings[key] = row[key]
	var levels := db.rules.director.challenge_budget_percent
	var percent := db.rules.director.by_challenge(levels, state.challenge) * 100 / levels[0]
	var vanguard := DataConvert.to_int(row.get("vanguard"), 1000) * percent / 100
	# The road west is the way out: a purse of one coin opens that front and hires nobody.
	settings["west_budget"] = 1
	settings["story_budget"] = maxi(1, vanguard - 1)
	if vanguard == 0:
		settings["waves"] = 1  # the columns are the whole enemy
	if row.has(ScriptedBattle.EXACT_KEY):
		# The positive west-front flag preserves the four-sided geometry. Its
		# purse and the ordinary director never buy a squad in exact mode.
		settings["story_budget"] = 1
		settings["waves"] = 1
	settings["extra_squads"] = 0
	settings["extra_ladders"] = 0
	settings[ScriptedBattle.KEY] = ScriptedBattle.setting(row, percent, db)


## A day without a battle: evening comes, and the enemy's camp grows a day older.
static func rest(state: CampaignState) -> void:
	state.phase = CampaignState.Phase.NIGHT
	state.raided = true
	pass_day(state)
	state.summary = "A quiet day."


## What a day leaves for the next one even when nobody fought: the enemy has seen the walls
## and his camp has stood a day. Without them the C++ owner refuses the next morning.
static func pass_day(state: CampaignState) -> void:
	if state.story_assault or state.day >= state.duration:
		return
	var walls: Array = state.fort.get("walls", [])
	var seen := AssaultIntel.new()
	seen.lanes.resize(walls.size())
	state.assault_intel = seen.write()
	state.enemy_camp["day"] = state.day


## The end of a training battle: whoever fell gets up, the walls were never really broken.
static func settle_drill(state: CampaignState, won: bool) -> void:
	state.phase = CampaignState.Phase.NIGHT
	state.scene_end = "won" if won else "lost"
	state.summary = (
		"The exercise is over: the castle held. Everyone gets up and shakes hands."
		if won
		else "The exercise is over: the castle fell, but only in play. Everyone gets up."
	)


## The end of a won errand: the squads were lent, so nothing is counted, paid or carried on.
static func settle_errand(state: CampaignState) -> void:
	state.phase = CampaignState.Phase.NIGHT
	state.scene_end = "won"
	state.summary = "The task is done. The squads go back to Bruno."


static func valid(row: Dictionary, db: GameDB) -> bool:
	if not row.has("calendar"):
		return not row.has("drill")
	if not row["calendar"] is Array or (row["calendar"] as Array).is_empty():
		return false
	var last := 0
	for raw: Variant in row["calendar"]:
		if not raw is Dictionary:
			return false
		var terms_row: Dictionary = raw
		var day := DataConvert.to_int(terms_row.get("day"))
		if day <= last or day > DataConvert.to_int(row.get("days")):
			return false
		last = day
		if not StoryCatalog.terms_valid(terms_row) or not ScriptedBattle.terms_valid(terms_row, db):
			return false
	# The last day decides the scene; the owner's ordinary terms are the only ones here.
	return (
		last == DataConvert.to_int(row.get("days"))
		and DataConvert.to_int(row.get("difficulty")) == 0
		and DataConvert.to_int(row.get("oaths")) == 0
	)
