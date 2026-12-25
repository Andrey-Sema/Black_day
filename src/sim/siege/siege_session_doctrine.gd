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
	# The director reduces only its cap for buying new camp tents.
	"camp_tents",
	# Its cap for raising camp buildings is cut the same way (SiegeSessionDirector.inputs).
	"camp_buildings",
	# Already taken off the director's extra ladders (DoctrineDrill.deceive).
	"enemy_ladders",
	# Shown to the player only (AssaultDirector.purse_hidden): no rule of the battle reads it.
	"enemy_purse",
	# Heroes' drill, set before the roster is captured (DoctrineDrill.equip).
	"hero_damage",
	"hero_armor",
	"hero_morale",
	"hero_crit",
	"hero_health",
	# The rally's cooldown is sent with the general, the aura with every hero's row and the
	# wider sweep with the champions' numbers.
	"hero_cooldown",
	"hero_aura",
	"hero_cleave",
	# Shooters' drill, set the same way (DoctrineDrill.equip).
	"ranged_aim",
	"ranged_damage_percent",
	# The riders' drill too: the third day of the author's White Mill was refused for it.
	"cavalry_damage_percent",
	# Every tower row carries its reach with this bonus (TowerLines.reach).
	"tower_reach",
	# The combined damage bonus already travels in the emplacements header.
	"tower_damage",
	# Their actual current and maximum HP already travel in the tower and keep packets.
	"tower_health",
	"keep_health",
]


static func fits(effects: Dictionary[String, int]) -> bool:
	for key: String in effects:
		if key not in LIST or effects[key] < 0 or effects[key] > 100:
			return SiegeRefusal.no("doctrine %s +%d" % [key, effects[key]])
	return true


## CampaignBattle.install clamps the grand total (keep works plus doctrine) to this range.
## The existing artillery and support code both apply it through emplacements[7].
static func tower_damage_fits(siege: SiegeBattle) -> bool:
	return siege.tower_damage >= 0 and siege.tower_damage <= 200


## Allow only durability already applied to the starting fort by DoctrineDrill.fortify.
## Existing wall towers and fixed turrets keep their actual caps in the native rows.
## Field works and new construction during battle remain separate admission contracts.
static func fortification_fits(w: SimWorld) -> bool:
	var s := w.siege
	var effects := w.supplies.doctrine
	var tower_health := Doctrine.amount(effects, "tower_health")
	if tower_health != s.tower_health:
		return false
	if tower_health > 0:
		if s.works == null or s.works.tower_health != tower_health:
			return false
		for t: SiegeTower in s.towers.values():
			if t.health_percent != tower_health:
				return false
		for t in s.works.ring_towers:
			if t.health_percent != tower_health:
				return false
	var keep_health := Doctrine.amount(effects, "keep_health")
	if keep_health <= 0:
		return true
	var base := SiegeKeep.capacity(s.catalog, s.keep.level)
	var extra := base * keep_health / 100
	return s.keep.max_hp == base + extra and s.keep.hp > extra
