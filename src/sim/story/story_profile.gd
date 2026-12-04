class_name StoryProfile
extends RefCounted

const VETERAN_NAMES: Array[String] = [
	"Ada",
	"Bren",
	"Cera",
	"Dain",
	"Enna",
	"Fenn",
	"Garin",
	"Hale",
	"Iria",
	"Joss",
	"Kerr",
	"Lina",
	"Mara",
	"Nell",
	"Oren",
	"Pell",
]

## A scene's garrison is topped up with fresh squads to this many fit soldiers (_carry).
const RELIEF_SOLDIERS: int = 54

var name: String = "default"
var completed: PackedStringArray = []
var choices: PackedStringArray = []
var relics: PackedStringArray = []
var equipped: String = ""
var specialty: String = ""
## Keep upgrade ranks per KeepWorks branch, bought with renown.
var keep: Dictionary = {}
var battle: CampaignState
## False once any scene of this profile was unverified (edited save, failed economy audit) or
## the profile came from an unsigned file. Sticky: later scenes inherit it.
var verified: bool = true


func unlocked(catalog: StoryCatalog) -> PackedStringArray:
	if completed.is_empty():
		return catalog.next_after("")
	return catalog.next_after(completed[completed.size() - 1])


func research_options(catalog: StoryCatalog) -> Array:
	if choices.size() >= catalog.research.size():
		return []
	var pair: Array = catalog.research[choices.size()]
	var first: Dictionary = pair[0]
	return pair if completed.size() >= DataConvert.to_int(first["at"]) else []


func research(catalog: StoryCatalog, id: String) -> bool:
	for option: Dictionary in research_options(catalog):
		if option["id"] == id:
			choices.append(id)
			return true
	return false


func specialize(catalog: StoryCatalog, id: String) -> bool:
	if not specialty.is_empty() or not catalog.specialties.has(id) or completed.size() < 4:
		return false
	specialty = id
	return true


## Renown from won scenes: one each, one more for a scene with a boss.
func renown_earned(catalog: StoryCatalog) -> int:
	var total := 0
	for id in completed:
		total += 1
		if catalog.nodes.has(id) and DataConvert.to_bool(catalog.nodes[id].get("boss")):
			total += 1
	return total


func renown(rules: KeepRules, catalog: StoryCatalog) -> int:
	return renown_earned(catalog) - KeepWorks.spent(rules, keep)


## Buys the next rank of [param branch] between scenes. True when bought.
func upgrade_keep(rules: KeepRules, catalog: StoryCatalog, branch: String) -> bool:
	if branch not in KeepWorks.BRANCHES:
		return false
	if battle != null and battle.phase != CampaignState.Phase.VICTORY:
		return false  # between scenes only: a scene takes the ranks it started with
	var cost := KeepWorks.next_cost(rules, keep, branch)
	if cost <= 0 or renown(rules, catalog) < cost:
		return false
	keep[branch] = KeepWorks.rank(keep, branch) + 1
	return true


func equip(id: String) -> bool:
	if not relics.has(id):
		return false
	equipped = id
	return true


func prepare(db: GameDB, id: String) -> CampaignState:
	if id not in unlocked(db.story):
		return null
	if battle != null and battle.phase != CampaignState.Phase.VICTORY:
		return null
	var node := db.story.nodes[id]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(node["seed"]),
		DataConvert.to_int(node["difficulty"]),
		DataConvert.to_int(node["oaths"])
	)
	state.story_id = id
	state.duration = DataConvert.to_int(node["days"])
	state.days_before = completed.size()  # one day a scene: the hard mode's reinforcements
	state.keep = keep.duplicate()
	if battle != null:
		verified = verified and battle.verified
		_carry(state, db)
		var previous := db.story.nodes[battle.story_id]
		_effect(state, db, str(previous["reward"]))
	for effect in boons(db.story):
		_effect(state, db, effect)
		if StoryBoons.LASTING.has(effect) and effect not in state.boons:
			state.boons.append(effect)
	if battle != null:
		LimitsReset.dawn(state, db)  # each scene of the story is the next day
	Doctrine.grant(state, db)
	state.verified = verified
	battle = state
	return state


## Effects of the chosen research, the equipped relic and the specialty, in that order. Each
## grants something when a scene starts and lasts the whole scene (StoryBoons).
func boons(catalog: StoryCatalog) -> PackedStringArray:
	var effects := PackedStringArray()
	for index in choices.size():
		var pair: Array = catalog.research[index]
		for item: Dictionary in pair:
			if item["id"] == choices[index]:
				effects.append(str(item["effect"]))
	if catalog.relics.has(equipped):
		effects.append(str(catalog.relics[equipped]["effect"]))
	if catalog.specialties.has(specialty):
		effects.append(str(catalog.specialties[specialty]["effect"]))
	return effects


## Gold the next scene opens with: base gold, the last battle's reward whole (so its rating
## counts) and a share of the rest. Before 0.14.0 only a third of everything carried.
static func carried_gold(state: CampaignState, progress: ProgressRules) -> int:
	var economy := state.economy
	var reward := mini(state.gold, last_reward(state))
	var whole := reward * progress.story_reward_carry_percent / 100
	return (
		economy.story_base_gold + whole + (state.gold - reward) / economy.story_gold_carry_divisor
	)


## The reward of the last battle [param state] won (0 before one).
static func last_reward(state: CampaignState) -> int:
	for index in range(state.ledger.entries.size() - 1, -1, -1):
		var entry := state.ledger.entries[index]
		if str(entry["reason"]) in ["assault", "raid"]:
			return DataConvert.to_int(entry["amount"])
	return 0


func _carry(state: CampaignState, db: GameDB) -> void:
	state.roster = battle.roster.duplicate(true)
	state.next_id = battle.next_id
	state.heraldry = battle.heraldry
	state.mana = battle.mana  # crystals and doctrines travel through the whole story
	state.limits_quiet = battle.limits_quiet
	state.doctrine = battle.doctrine.duplicate()
	# "Hire like yesterday" repeats the previous scene's hires: 39 of 42 scenes last one day,
	# and without this the button stayed disabled for the whole story.
	var last_hires := (
		battle.hires_today if not battle.hires_today.is_empty() else battle.hires_yesterday
	)
	state.hires_yesterday = last_hires.duplicate()
	state.fort_plan = battle.fort_plan.duplicate(true)
	for building: String in battle.buildings:
		if building != "warehouse":
			state.buildings[building] = battle.buildings[building]
	var economy := state.economy
	state.open_balance("carry", carried_gold(battle, db.rules.progress))
	# A warehouse that stood to the end sends its stores on; a lost one only cost powder.
	if battle.buildings.has("warehouse"):
		state.earn("stores", db.rules.progress.story_warehouse_gold)
	# A scene opens on a new dawn. Day-one scenes (39 of 42) never reach advance(), so the
	# keep's market and guild would yield nothing in the story: they yield here instead.
	if state.working("market"):
		state.earn("income", economy.market_income)
	# 0.20.0, a player: "the crystals never pile up". The guild's crystal of the new dawn was
	# left out here, so in the story it never paid one.
	if state.working("guild") and state.doctrine_rules != null:
		state.mana = mini(state.mana_cap(), state.mana + state.doctrine_rules.guild_crystals)
	_carry_town(state, battle)
	for entry in state.roster:
		var wounded: Array = entry["wounded"]
		for i in wounded.size():
			wounded[i] = maxi(1, DataConvert.to_int(wounded[i]) - battle.duration)
	state.recover_day()
	var relief: Array[StringName] = [&"pikeman", &"archer", &"swordsman", &"arquebusier", &"sapper"]
	for i in 15:
		# 54 soldiers: the relief of 0.16.0 (27) in the twice bigger squads of 0.17.0.
		if state.fit_count() >= RELIEF_SOLDIERS or state.roster.size() >= state.squad_cap():
			break
		state.reinforce(db.get_unit(relief[i % relief.size()]))


## The town goes on into the next scene (0.17.0): its people, kits, books and vouchers, and the
## new dawn's taxes, food (hunger without a market) and arrivals.
static func _carry_town(state: CampaignState, previous: CampaignState) -> void:
	state.reserve = previous.reserve
	state.quarry_crew = previous.quarry_crew
	state.kits = previous.kits
	state.books = previous.books.duplicate(true)
	state.vouchers = previous.vouchers.duplicate()
	Settlement.dawn(state)
	TownLife.feed(state)
	TownLife.morning(state)


func record_victory(db: GameDB) -> bool:
	if battle == null or battle.phase != CampaignState.Phase.VICTORY:
		return false
	if battle.story_id not in unlocked(db.story):
		return false
	verified = verified and battle.check_integrity()
	completed.append(battle.story_id)
	var scene := db.story.nodes[battle.story_id]
	var relic := str(scene["relic"])
	if not relic.is_empty() and not relics.has(relic):
		relics.append(relic)
	for entry in battle.roster:
		if DataConvert.to_int(entry.get("xp")) >= HeroProgress.LEVEL_XP and not entry.has("name"):
			var id := DataConvert.to_int(entry["id"])
			entry["name"] = "%s of %s" % [VETERAN_NAMES[id % VETERAN_NAMES.size()], scene["name"]]
	return true


static func _effect(state: CampaignState, db: GameDB, which: String) -> void:
	match which:
		"powder":
			state.powder = mini(state.powder_cap(), state.powder + state.economy.relic_powder)
		"mana":
			state.buildings["guild"] = true
			state.mana = mini(state.mana_cap(), state.mana + db.rules.doctrine.relic_crystals)
		"gold":
			state.earn("relic", state.economy.relic_gold)
		"troops", "horses":
			var kind := &"scout_rider" if which == "horses" else &"swordsman"
			if state.roster.size() >= state.squad_cap() and state.can_build("barracks"):
				state.buildings["barracks"] = state.building_count("barracks") + 1
			if state.roster.size() < state.squad_cap():
				state.reinforce(db.get_unit(kind))
		"medicine":
			state.buildings["infirmary"] = true
		"training":
			for entry in state.roster:
				HeroProgress.experience(entry, state.economy.relic_training_xp)
		"armor":
			state.buildings["smithy"] = true
