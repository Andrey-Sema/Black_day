class_name DoctrineCatalog
extends RefCounted
## Doctrines (0.18.0, data/doctrine.json): five branches of ten ranks bought with mana
## crystals between battles (Doctrine). Each rank holds effects; [constant EFFECTS] names every
## key the game knows and the most one rank may give (a typo or a runaway number is a load
## error). Text keys ([constant TEXT_EFFECTS]) name a unit or a building.
##   Campaign: income (gold each morning), crystal_percent (market crystals cheaper), bounty_percent
##     (kill bounty), upkeep_percent, hire_percent, building_percent, repair_percent,
##     fort_percent (towers, traps and field works cheaper), reward_percent (battle reward),
##     battle_gold (gold after every battle won), battle_crystals (crystals after every battle
##     won), squad_slots, hero_xp (experience for every hero after a battle), free_squad (a squad
##     of this kind stands in every new campaign or scene, once lost it comes back next time),
##     free_building (stands for free from the next morning on).
##   Garrison in battle: damage (flat), damage_percent, health (flat), armor (flat), morale
##     (flat resolve), crit (+%), ranged_aim (shooters' spread smaller, %), ranged_damage_percent,
##     cavalry_damage_percent.
##   Heroes in battle: hero_damage (%), hero_health (%), hero_armor, hero_morale, hero_crit,
##     hero_aura (resolve of the command aura), hero_cooldown (ability cooldown shorter, %),
##     hero_cleave (more foes swept).
##   Fortress: wall_guard, tower_damage, tower_reach, tower_health, keep_health (all %).
##   Enemy: enemy_budget (% less gold for the assault), enemy_damage, enemy_health, enemy_aim
##     (all % worse), enemy_morale (flat), camp_tents, camp_buildings, enemy_ladders (fewer),
##     enemy_purse (his gold is shown where a scene hides it).

const PATH: String = "res://data/doctrine.json"
const RANKS: int = 10
const BRANCHES: Array[String] = ["ledger", "war", "castle", "lies", "house"]
const EFFECTS: Dictionary[String, int] = {
	"income": 1000,
	"crystal_percent": 50,
	"bounty_percent": 100,
	"upkeep_percent": 50,
	"hire_percent": 40,
	"building_percent": 40,
	"repair_percent": 60,
	"fort_percent": 40,
	"reward_percent": 100,
	"battle_gold": 5000,
	"battle_crystals": 10,
	"squad_slots": 3,
	"hero_xp": 100,
	"damage": 10,
	"damage_percent": 50,
	"health": 100,
	"armor": 10,
	"morale": 40,
	"crit": 30,
	"ranged_aim": 60,
	"ranged_damage_percent": 50,
	"cavalry_damage_percent": 50,
	"hero_damage": 100,
	"hero_health": 100,
	"hero_armor": 20,
	"hero_morale": 60,
	"hero_crit": 40,
	"hero_aura": 40,
	"hero_cooldown": 60,
	"hero_cleave": 3,
	"masonry_repair": 60,
	"wall_guard": 40,
	"tower_damage": 60,
	"tower_reach": 40,
	"tower_health": 80,
	"keep_health": 80,
	"enemy_budget": 30,
	"enemy_damage": 30,
	"enemy_health": 30,
	"enemy_aim": 50,
	"enemy_morale": 30,
	"camp_tents": 3,
	"camp_buildings": 3,
	"enemy_ladders": 3,
	"enemy_purse": 1,
}
const TEXT_EFFECTS: Array[String] = ["free_squad", "free_building"]
## Effects that act inside a battle (copied into the battle's replay, BattleSupplies).
const BATTLE_EFFECTS: Array[String] = [
	"damage",
	"damage_percent",
	"health",
	"armor",
	"morale",
	"crit",
	"ranged_aim",
	"ranged_damage_percent",
	"cavalry_damage_percent",
	"hero_damage",
	"hero_health",
	"hero_armor",
	"hero_morale",
	"hero_crit",
	"hero_aura",
	"hero_cooldown",
	"hero_cleave",
	"wall_guard",
	"tower_damage",
	"tower_reach",
	"tower_health",
	"keep_health",
	"enemy_budget",
	"enemy_damage",
	"enemy_health",
	"enemy_aim",
	"enemy_morale",
	"camp_tents",
	"camp_buildings",
	"enemy_ladders",
	"enemy_purse",
]


## One rank: its display name, effects and whether it only works in hard battles.
class Rank:
	extends RefCounted
	var name: String = ""
	var hard: bool = false
	var effects: Dictionary[String, int] = {}
	var texts: Dictionary[String, String] = {}


var names: Dictionary[String, String] = {}
var ranks: Dictionary[String, Array] = {}
var errors: PackedStringArray = []


static func load_default(db: GameDB) -> DoctrineCatalog:
	var catalog := DoctrineCatalog.new()
	var data: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(PATH))
	catalog.read(data, db)
	return catalog


func read(data: Variant, db: GameDB) -> void:
	if not data is Dictionary or not (data as Dictionary).get("branches") is Array:
		errors.append("%s: no branches" % PATH)
		return
	for raw: Variant in (data as Dictionary)["branches"]:
		if not raw is Dictionary:
			errors.append("%s: a branch is not an object" % PATH)
			continue
		var branch: Dictionary = raw
		var id := str(branch.get("id", ""))
		if id not in BRANCHES or ranks.has(id):
			errors.append("%s: unknown or repeated branch '%s'" % [PATH, id])
			continue
		names[id] = str(branch.get("name", id))
		var list: Array = []
		var raw_ranks: Variant = branch.get("ranks")
		if not raw_ranks is Array or (raw_ranks as Array).size() != RANKS:
			errors.append("%s: branch %s needs %d ranks" % [PATH, id, RANKS])
			continue
		for row: Variant in raw_ranks:
			list.append(_rank(id, row, db))
		ranks[id] = list
	for id in BRANCHES:
		if not ranks.has(id):
			errors.append("%s: branch %s is missing" % [PATH, id])


## Rank [param index] (0-based) of [param branch]; null when there is none.
func rank_of(branch: String, index: int) -> Rank:
	if not ranks.has(branch) or index < 0 or index >= ranks[branch].size():
		return null
	return ranks[branch][index]


func _rank(branch: String, raw: Variant, db: GameDB) -> Rank:
	var rank := Rank.new()
	if not raw is Dictionary:
		errors.append("%s: a rank of %s is not an object" % [PATH, branch])
		return rank
	var row: Dictionary = raw
	rank.name = str(row.get("name", ""))
	rank.hard = DataConvert.to_bool(row.get("hard"))
	if rank.name.is_empty():
		errors.append("%s: a rank of %s has no name" % [PATH, branch])
	var effects: Variant = row.get("effects")
	if not effects is Dictionary or (effects as Dictionary).is_empty():
		errors.append("%s: %s has no effects" % [PATH, rank.name])
		return rank
	for key: Variant in effects:
		var name := str(key)
		var value: Variant = (effects as Dictionary)[key]
		if name in TEXT_EFFECTS:
			var text := str(value)
			var known := (
				db.has_unit(StringName(text))
				if name == "free_squad"
				else db.rules.economy.building_cost.has(text)
			)
			if not known:
				errors.append("%s: %s names unknown '%s'" % [PATH, rank.name, text])
			rank.texts[name] = text
		elif EFFECTS.has(name):
			var number := DataConvert.to_int(value, -1)
			if number < 1 or number > EFFECTS[name]:
				errors.append("%s: %s.%s out of 1..%d" % [PATH, rank.name, name, EFFECTS[name]])
			rank.effects[name] = clampi(number, 0, EFFECTS[name])
		else:
			errors.append("%s: %s has unknown effect '%s'" % [PATH, rank.name, name])
	return rank
