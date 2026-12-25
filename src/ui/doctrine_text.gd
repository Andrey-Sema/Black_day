class_name DoctrineText
extends RefCounted
## Words of the doctrine window: what each effect of a rank does, and what a branch is about.

## What a rank's effect does, by effect key (DoctrineCatalog.EFFECTS).
const EFFECT_TEXT: Dictionary[String, String] = {
	"income": "+%d gold every morning",
	"crystal_percent": "market crystals %d%% cheaper",
	"bounty_percent": "+%d%% kill bounty",
	"upkeep_percent": "upkeep %d%% cheaper",
	"hire_percent": "hiring %d%% cheaper",
	"building_percent": "buildings %d%% cheaper",
	"repair_percent": "repairs %d%% cheaper",
	"fort_percent": "towers and traps %d%% cheaper",
	"reward_percent": "+%d%% battle reward",
	"battle_gold": "+%d gold after every battle won",
	"battle_crystals": "+%d crystals after every battle won",
	"squad_slots": "+%d squad slots",
	"hero_xp": "+%d experience for heroes after a battle",
	"damage": "+%d damage",
	"damage_percent": "+%d%% damage",
	"health": "+%d health",
	"armor": "+%d armour",
	"morale": "+%d morale",
	"crit": "+%d%% critical chance",
	"ranged_aim": "shooters %d%% more accurate",
	"ranged_damage_percent": "shooters +%d%% damage",
	"cavalry_damage_percent": "cavalry +%d%% damage",
	"hero_damage": "heroes +%d%% damage",
	"hero_health": "heroes +%d%% health",
	"hero_armor": "heroes +%d armour",
	"hero_morale": "heroes +%d morale",
	"hero_crit": "heroes +%d%% critical chance",
	"hero_aura": "hero aura +%d morale",
	"hero_cooldown": "hero abilities %d%% faster",
	"hero_cleave": "heroes sweep %d more foes",
	"wall_guard": "walls take %d%% less damage",
	"masonry_repair": "+%d%% wall health restored per repair",
	"tower_damage": "towers +%d%% damage",
	"tower_reach": "towers +%d%% range",
	"tower_health": "towers +%d%% health",
	"keep_health": "castle +%d%% health",
	"enemy_budget": "the enemy has %d%% less gold",
	"enemy_damage": "the enemy deals %d%% less damage",
	"enemy_health": "the enemy is %d%% frailer",
	"enemy_aim": "enemy shooters %d%% less accurate",
	"enemy_morale": "enemy morale -%d",
	"camp_tents": "the enemy camp has %d tents fewer",
	"camp_buildings": "the enemy camp has %d buildings fewer",
	"enemy_ladders": "the enemy brings %d ladders fewer",
	"enemy_purse": "the enemy's hidden gold is known",
}
## What each branch is about, under its name.
const BLURBS: Dictionary[String, String] = {
	"ledger": "Cheaper hiring, buildings and repairs, more gold and crystals from every battle.",
	"war": "Your garrison hits harder, lives longer and holds its nerve; new squads join it.",
	"castle": "Hold the breach: stronger curtains, better repairs and tougher stone towers.",
	"lies": "Spies and rumours weaken the enemy army before it reaches the walls.",
	"house": "Your heroes grow stronger and tougher and use their abilities more often.",
}


## The text of rank [param index] of [param branch]: its effects, joined by commas.
static func describe(catalog: DoctrineCatalog, branch: String, index: int) -> String:
	return ", ".join(effect_lines(catalog, branch, index))


## The effects of rank [param index] of [param branch], one line each.
static func effect_lines(catalog: DoctrineCatalog, branch: String, index: int) -> PackedStringArray:
	var parts: PackedStringArray = []
	var rank := catalog.rank_of(branch, index)
	if rank == null:
		return parts
	for key: String in rank.effects:
		var template: String = EFFECT_TEXT[key] if EFFECT_TEXT.has(key) else key
		var words := str(TranslationServer.translate(template))
		parts.append(words % rank.effects[key] if "%d" in words else words)
	for key: String in rank.texts:
		var name := rank.texts[key]
		if key == "free_squad":
			parts.append(TranslationServer.translate("a free squad: %s") % _unit_name(name))
		else:
			parts.append(TranslationServer.translate("a free building: %s") % _building(name))
	return parts


static func _unit_name(id: String) -> String:
	return TranslationServer.translate(id.capitalize())


static func _building(id: String) -> String:
	return TranslationServer.translate(id.capitalize())


## What [param branch] is about, translated (empty for an unknown branch).
static func blurb(branch: String) -> String:
	return TranslationServer.translate(BLURBS[branch]) if BLURBS.has(branch) else ""
