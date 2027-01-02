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
const WoyensTransition = preload("res://src/sim/story/story_woyens_transition.gd")

var name: String = "default"
## Player-only persistent formations shared by the story's carried roster.
var group_layout := SquadGroupLayout.new()
var completed: PackedStringArray = []
var opening_pending: int
## The scenes before the campaign already played or declined, and how the prologue ended:
## "held" or "evacuated".
var prologue_done: PackedStringArray = []
var prologue_end: String = ""
## Only the isolated experimental prologue records a checked native disposition.
var strategic_prologue := false
var strategic_receipt: Dictionary = {}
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
	var last := completed[-1]
	var next := catalog.next_after(last)
	var sibling := catalog.paired_with(last)
	if not sibling.is_empty():
		if completed.has(sibling):
			for exit_id in catalog.next_after(sibling):
				if exit_id not in next:
					next.append(exit_id)
		else:
			next.append(sibling)
	return next


## Existing signed legacy siege history selects the original route. A profile
## that has not yet entered that siege can use the new strategic opening.
func prologue_path(catalog: StoryCatalog) -> Array[String]:
	var legacy := (
		StoryCatalog.LEGACY_WOYENS in prologue_done
		or (battle != null and battle.story_id == StoryCatalog.LEGACY_WOYENS)
	)
	return catalog.prologue_path(strategic_prologue, legacy)


## The scene before the campaign that is offered now, or "" (none left, or the campaign has
## already begun without them).
func prologue_scene(catalog: StoryCatalog) -> String:
	if completed.is_empty():
		for id in prologue_path(catalog):
			if id not in prologue_done:
				return id
	return ""


func available(catalog: StoryCatalog, id: String) -> bool:
	if strategic_prologue:
		return not id.is_empty() and id == prologue_scene(catalog)
	return id in unlocked(catalog) or (not id.is_empty() and id == prologue_scene(catalog))


## Refuses a training battle or an errand; the scene after it is offered next.
func decline(catalog: StoryCatalog, id: String) -> bool:
	if id != prologue_scene(catalog) or not catalog.refusable(id):
		return false
	if battle != null and battle.phase != CampaignState.Phase.VICTORY:
		return false
	prologue_done.append(id)
	return true


## A paired fork awards its stage credit to the first completed sibling only.
func _credited_routes(catalog: StoryCatalog) -> PackedStringArray:
	var credited := PackedStringArray()
	var counted: Dictionary[String, bool] = {}
	for id: String in completed:
		if counted.has(id):
			continue
		counted[id] = true
		var sibling := catalog.paired_with(id)
		if not sibling.is_empty():
			counted[sibling] = true
		credited.append(id)
	return credited


func route_progress(catalog: StoryCatalog) -> int:
	return _credited_routes(catalog).size()


func research_options(catalog: StoryCatalog) -> Array:
	if choices.size() >= catalog.research.size():
		return []
	var pair: Array = catalog.research[choices.size()]
	var first: Dictionary = pair[0]
	return pair if route_progress(catalog) >= DataConvert.to_int(first["at"]) else []


func research(catalog: StoryCatalog, id: String) -> bool:
	for option: Dictionary in research_options(catalog):
		if option["id"] == id:
			choices.append(id)
			return true
	return false


func specialize(catalog: StoryCatalog, id: String) -> bool:
	if not specialty.is_empty() or not catalog.specialties.has(id) or route_progress(catalog) < 4:
		return false
	specialty = id
	return true


## Renown from won scenes: one each, one more for a scene with a boss.
func renown_earned(catalog: StoryCatalog) -> int:
	var total := 0
	for id: String in _credited_routes(catalog):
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
	if not available(db.story, id):
		return null
	if not StoryCatalog.WorldGeometry.authored(
		db.story.nodes[id], db.siege, db.story.is_assault(id)
	):
		return null
	if battle != null and battle.phase != CampaignState.Phase.VICTORY:
		return null
	if id == StoryCatalog.SECOND_WOYENS:
		return _continue_woyens(db)
	if battle != null and db.story.apart(battle.story_id):
		battle = null  # an exercise or errand costs and gives nothing: the siege starts afresh
	var node := db.story.nodes[id]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(node["seed"]),
		DataConvert.to_int(node["difficulty"]),
		DataConvert.to_int(node["oaths"])
	)
	state.story_id = id
	if id in db.story.strategic_sieges:
		state.strategic_prologue = strategic_prologue
	StoryAssault.bind_state(state, db)
	if not state.story_assault:
		state.fort["west_field"] = true
		state.fort[CampaignFort.WEST_MARCH] = true
		state.fort[CampaignFort.CASTLE] = db.story.castle(id)
		CampaignFort.refit(state, db)
	SceneCalendar.bind(state, db.story)
	if node.has("purse"):
		state.open_balance("drill", DataConvert.to_int(node["purse"]))
	if node.has("party"):
		state.roster.clear()
		for kind: String in node["party"]:
			state.reinforce(db.get_unit(StringName(kind)))
	state.duration = DataConvert.to_int(node["days"])
	state.days_before = route_progress(db.story)  # one day a scene: the hard mode's reinforcements
	state.keep = keep.duplicate()
	var act := DataConvert.to_int(node["act"], 1)
	var grant := 0 if state.story_assault else db.rules.director.story_defense_grant[act - 1]
	if battle != null:
		verified = verified and battle.verified
		_carry(state, db, grant)
		var previous := db.story.nodes[battle.story_id]
		_effect(state, db, str(previous["reward"]))
	elif grant > 0:
		state.open_balance("carry", state.economy.story_base_gold + grant)
	for effect in boons(db.story):
		_effect(state, db, effect)
		if StoryBoons.LASTING.has(effect) and effect not in state.boons:
			state.boons.append(effect)
	if battle != null:
		LimitsReset.dawn(state, db)  # each scene of the story is the next day
	Doctrine.grant(state, db)
	if state.story_assault:
		StoryAssault.fund(state, db)
	var support := StoryOpening.SUPPLY if state.story_assault else StoryOpening.PASS
	if (opening_pending & support) != 0:
		opening_pending &= ~support
		state.opening_support = support
		if support == StoryOpening.SUPPLY:
			state.powder = mini(
				state.powder_cap(), state.powder + StoryOpening.reward(db, StoryOpening.SALT)
			)
	CourtResidences.initialize(state, db)
	state.verified = verified
	battle = state
	return state


## The first victory is a checkpoint at this castle, not permission to create
## a new army or opening purse. Reject a synthetic/missing first preparation.
func _continue_woyens(db: GameDB) -> CampaignState:
	if (
		not strategic_prologue
		or not verified
		or prologue_done.is_empty()
		or prologue_done[-1] != StoryCatalog.FIRST_WOYENS
	):
		return null
	var continued := WoyensTransition.continue_at_home(battle, db)
	if continued != null:
		battle = continued
	return continued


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


## A local treasury plus a bounded contribution from the last reward and other savings.
## Leave room for an earned warehouse bonus inside the same cap (see _carry).
static func carried_gold(state: CampaignState, progress: ProgressRules) -> int:
	var economy := state.economy
	var reward := mini(state.gold, last_reward(state))
	var rated := reward * progress.story_reward_carry_percent / 100
	var savings := (state.gold - reward) / economy.story_gold_carry_divisor
	return economy.story_base_gold + mini(progress.story_gold_carry_cap, rated + savings)


## The reward of the last battle [param state] won (0 before one).
static func last_reward(state: CampaignState) -> int:
	for index in range(state.ledger.entries.size() - 1, -1, -1):
		var entry := state.ledger.entries[index]
		if str(entry["reason"]) in ["assault", "raid"]:
			return DataConvert.to_int(entry["amount"])
	return 0


func _carry(state: CampaignState, db: GameDB, grant: int = 0) -> void:
	state.roster = battle.roster.duplicate(true)
	state.captains.copy_to_next_scene(battle.captains, db, battle)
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
	# Plans and orders to repeat hires are recipes, not free physical works or troops.
	if not battle.story_assault:
		state.fort_plan = battle.fort_plan.duplicate(true)
	state.books = battle.books.duplicate(true)
	var progress := db.rules.progress
	var opening := (
		state.economy.story_base_gold if battle.story_assault else carried_gold(battle, progress)
	)
	state.open_balance("carry", opening + grant)
	if not battle.story_assault and battle.buildings.has("warehouse"):
		var room := state.economy.story_base_gold + progress.story_gold_carry_cap - opening
		var stores := mini(progress.story_warehouse_gold, room)
		if stores > 0:
			state.earn("stores", stores)
	# The new site's first day is provisioned, just like the opening mission. Feeding and
	# upkeep begin at its second dawn, after the player has had time to build a market.
	for entry in state.roster:
		entry.erase(Tiltyard.PROMOTED_DAY)
		entry.erase(CampaignDeployment.SPOT)
		entry.erase(CampaignDeployment.WALL)
		entry.erase(CampaignDeployment.MODULES)
		entry.erase(CampaignDeployment.SEATS)
		var wounded: Array = entry["wounded"]
		for i in wounded.size():
			wounded[i] = maxi(1, DataConvert.to_int(wounded[i]) - battle.day)
	state.recover_day()
	var relief: Array[StringName] = [&"pikeman", &"archer", &"swordsman", &"arquebusier", &"sapper"]
	for i in 15:
		# 54 soldiers: the relief of 0.16.0 (27) in the twice bigger squads of 0.17.0.
		if state.fit_count() >= RELIEF_SOLDIERS or state.roster.size() >= state.squad_cap():
			break
		state.reinforce(db.get_unit(relief[i % relief.size()]))


func record_victory(db: GameDB) -> bool:
	if battle == null or battle.phase != CampaignState.Phase.VICTORY:
		return false
	if not available(db.story, battle.story_id):
		return false
	verified = verified and battle.check_integrity()
	if db.story.is_prologue(battle.story_id):
		prologue_done.append(battle.story_id)
		prologue_end = "" if battle.story_id == StoryCatalog.FIRST_WOYENS else battle.scene_end
		return true
	completed.append(battle.story_id)
	if battle.story_id == StoryOpening.SALT and battle.opening_convoy_saved:
		opening_pending |= StoryOpening.SUPPLY
	elif battle.story_id == StoryOpening.RIDGE:
		opening_pending |= StoryOpening.PASS
	var scene := db.story.nodes[battle.story_id]
	var relic := str(scene.get("relic", ""))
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
