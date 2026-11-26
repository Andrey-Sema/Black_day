class_name CampaignState
extends RefCounted

enum Phase { MORNING, ASSAULT, NIGHT, RAID, VICTORY, DEFEAT }

const DAYS: int = 3
const GOLD_LIMIT: int = 1250
const START_GOLD: int = 675
const BASE_CAP: int = 12
const BASE_POWDER: int = 160
const WAREHOUSE_POWDER: int = 390
const BASE_MANA: int = 80
const GUILD_MANA: int = 200
const UPKEEP: int = 15
const MAX_SEED: int = 2147483647
const START_ARMY: Array[StringName] = [
	&"pikeman",
	&"pikeman",
	&"swordsman",
	&"swordsman",
	&"archer",
	&"archer",
	&"arquebusier",
	&"arquebusier",
	&"sapper",
	&"captain",
	&"medic",
	&"standard"
]
const BUILDINGS: Dictionary[String, int] = {
	"market": 220,
	"smithy": 245,
	"warehouse": 185,
	"guild": 260,
	"infirmary": 180,
	"barracks": 255,
}

var seed_value: int = 1
var difficulty: int = AssaultDirector.Difficulty.VETERAN
var oaths: int = 0
var day: int = 1
var challenge: int = 0
var story_id: String = ""
var duration: int = DAYS
var phase: Phase = Phase.MORNING
var gold: int = START_GOLD
var powder: int = 235
var mana: int = 40
var heraldry: int = 0
var prisoners: int = 0
var next_id: int = 1
var raided: bool = false
var buildings: Dictionary = {"warehouse": true}
var roster: Array[Dictionary] = []
var fort: Dictionary = {}
var summary: String = ""


static func start(db: GameDB, seed_id: int, level: int, active_oaths: int) -> CampaignState:
	var state := CampaignState.new()
	state.seed_value = clampi(seed_id, 0, MAX_SEED)
	state.difficulty = clampi(level, 0, AssaultDirector.Difficulty.OATHBOUND)
	state.oaths = active_oaths & 7
	for kind in START_ARMY:
		state.reinforce(db.get_unit(kind))
	var world := SimWorld.new(db, seed_id, db.siege.march_field())
	SiegeSetup.install(world, false)
	state.fort = CampaignFort.snapshot(world.siege)
	return state


func can_manage() -> bool:
	return phase in [Phase.MORNING, Phase.NIGHT]


func squad_cap() -> int:
	return BASE_CAP + (3 if buildings.has("barracks") else 0)


func powder_cap() -> int:
	return WAREHOUSE_POWDER if buildings.has("warehouse") else BASE_POWDER


func mana_cap() -> int:
	return GUILD_MANA if buildings.has("guild") else BASE_MANA


func fit_count() -> int:
	var count := 0
	for squad in roster:
		count += DataConvert.to_int(squad["fit"])
	return count


func hire(db: GameDB, kind: StringName) -> String:
	if phase != Phase.MORNING:
		return "Hire squads in the morning."
	if not db.has_unit(kind) or roster.size() >= squad_cap():
		return "No space for this squad."
	var def := db.get_unit(kind)
	if not def.is_hireable():
		return "This squad is unavailable."
	var price := def.cost_gold
	if def.has_tag(&"mage") and not buildings.has("guild"):
		price += 70
	if gold < price:
		return "This squad costs %d gold." % price
	gold -= price
	reinforce(def)
	return ""


func reinforce(def: UnitDef) -> void:
	roster.append(
		{
			"id": next_id,
			"kind": String(def.id),
			"fit": def.squad_size,
			"wounded": [],
			"xp": 0,
			"gear": 0
		}
	)
	next_id += 1


func dismiss(id: int) -> bool:
	if can_manage():
		for i in roster.size():
			if DataConvert.to_int(roster[i]["id"]) == id:
				roster.remove_at(i)
				return true
	return false


func build(db: GameDB, kind: String) -> String:
	if not can_manage() or not BUILDINGS.has(kind) or buildings.has(kind):
		return "This building is unavailable."
	var cost: int = BUILDINGS[kind]
	if gold < cost:
		return "This building costs %d gold." % cost
	gold -= cost
	buildings[kind] = true
	if kind == "warehouse":
		fort["warehouse"] = roundi(db.siege.number("powder_hp"))
	return ""


func stock(resource: String) -> String:
	if not can_manage() or resource not in ["powder", "mana"]:
		return "Buy supplies in the morning or at night."
	var market := buildings.has("market")
	var is_powder := resource == "powder"
	var price := (42 if market else 56) if is_powder else (46 if market else 62)
	if gold < price:
		return "This shipment costs %d gold." % price
	if is_powder and powder < powder_cap():
		powder = mini(powder_cap(), powder + 65)
	elif not is_powder and mana < mana_cap():
		mana = mini(mana_cap(), mana + 45)
	else:
		return "Storage is full."
	gold -= price
	return ""


func ransom() -> int:
	if phase != Phase.NIGHT:
		return 0
	var reward := mini(GOLD_LIMIT - gold, prisoners * 12)
	gold += reward
	prisoners = 0
	return reward


func advance() -> bool:
	if phase != Phase.NIGHT:
		return false
	if day == duration:
		phase = Phase.VICTORY
		return true
	day += 1
	phase = Phase.MORNING
	raided = false
	recover_day()
	var income := 275 + (80 if buildings.has("market") else 0)
	gold = mini(GOLD_LIMIT, gold + income)
	gold -= roster.size() * UPKEEP
	if buildings.has("warehouse"):
		powder = mini(powder_cap(), powder + 85)
	if buildings.has("guild"):
		mana = mini(mana_cap(), mana + 45)
	summary = "Income %d gold · upkeep %d gold" % [income, roster.size() * UPKEEP]
	return true


func recover_day() -> void:
	for squad in roster:
		var fit := DataConvert.to_int(squad["fit"])
		var wounded: Array = squad["wounded"]
		var recovering: Array[int] = []
		for raw: Variant in wounded:
			var recovery := DataConvert.to_int(raw)
			if recovery <= day:
				fit += 1
			else:
				recovering.append(recovery)
		squad["fit"] = fit
		squad["wounded"] = recovering
