extends RefCounted
## The campaign doctrines a defense on the C++ owner admits (SiegeSessionDefense).

# Garrison drill (DoctrineDrill.equip) is baked into the squads at import: no ordinary
# defense fields a new garrison squad mid-battle. wall_guard is sent with the director;
# enemy_budget is already cut from the director's purse (DoctrineDrill.deceive).
const LIST: Array[String] = [
	"damage",
	"damage_percent",
	"armor",
	"crit",
	"health",
	"morale",
	"wall_guard",
	"enemy_budget",
	"enemy_damage",
	"enemy_health",
	"enemy_aim",
	"enemy_morale",
	# Heroes' drill, set before the roster is captured (DoctrineDrill.equip).
	"hero_damage",
	"hero_armor",
	"hero_morale",
	"hero_crit",
	"hero_health",
	# Shooters' drill, set the same way (DoctrineDrill.equip).
	"ranged_aim",
	"ranged_damage_percent",
	# Every tower row carries its reach with this bonus (TowerLines.reach).
	"tower_reach",
]


static func fits(effects: Dictionary[String, int]) -> bool:
	for key: String in effects:
		if key not in LIST or effects[key] < 0 or effects[key] > 100:
			return false
	return true
