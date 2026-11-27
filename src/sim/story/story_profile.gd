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
	state.keep = keep.duplicate()
	if battle != null:
		verified = verified and battle.verified
		_carry(state, db)
		var previous := db.story.nodes[battle.story_id]
		_effect(state, db, str(previous["reward"]))
	for index in choices.size():
		var pair: Array = db.story.research[index]
		for item: Dictionary in pair:
			if item["id"] == choices[index]:
				_effect(state, db, str(item["effect"]))
	if db.story.relics.has(equipped):
		_effect(state, db, str(db.story.relics[equipped]["effect"]))
	if db.story.specialties.has(specialty):
		_effect(state, db, str(db.story.specialties[specialty]["effect"]))
	state.verified = verified
	battle = state
	return state


func _carry(state: CampaignState, db: GameDB) -> void:
	state.roster = battle.roster.duplicate(true)
	state.next_id = battle.next_id
	state.heraldry = battle.heraldry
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
	state.open_balance(
		"carry", economy.story_base_gold + battle.gold / economy.story_gold_carry_divisor
	)
	# A scene opens on a new dawn. Day-one scenes (39 of 42) never reach advance(), so the
	# keep's market and guild would yield nothing in the story: they yield here instead.
	if state.buildings.has("market"):
		state.earn("income", economy.market_income)
	if state.buildings.has("guild"):
		state.mana = mini(state.mana_cap(), state.mana + economy.guild_mana_daily)
	for entry in state.roster:
		var wounded: Array = entry["wounded"]
		for i in wounded.size():
			wounded[i] = maxi(1, DataConvert.to_int(wounded[i]) - battle.duration)
	state.recover_day()
	var relief: Array[StringName] = [&"pikeman", &"archer", &"swordsman", &"arquebusier", &"sapper"]
	for i in 15:
		if state.fit_count() >= 27 or state.roster.size() >= state.squad_cap():
			break
		state.reinforce(db.get_unit(relief[i % relief.size()]))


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
			state.mana = mini(state.mana_cap(), state.mana + state.economy.relic_mana)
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
