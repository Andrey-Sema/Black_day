class_name FactionDoctrine
extends RefCounted
## One signature trait per enemy faction, so the five hosts play differently beyond their
## unit lists. Stateless; every number comes from the "traits" section of data/rules.json.
## Traits only apply on a battlefront (campaign and endless battles) to the attacking team.
##   barons — paid in advance: extra resolve during the first part of the assault;
##   empire — drill: tighter aim for every shooter;
##   horde  — frenzy: wounded soldiers surge forward faster;
##   undead — endless ranks: necromancers may raise more of the fallen;
##   beasts — terror: fearsome monsters press harder on morale.

const ATTACKERS: int = 1
const TRAITS: Dictionary[String, String] = {
	"barons": "Paid in advance",
	"empire": "Imperial drill",
	"horde": "Blood frenzy",
	"undead": "Endless ranks",
	"beasts": "Terror",
}


static func faction(world: SimWorld) -> String:
	return world.front.faction_id if world.front != null else ""


static func trait_name(faction_id: String) -> String:
	return TRAITS.get(faction_id, "")


## Multiplier of aim spread for [param shooter].
static func spread_factor(world: SimWorld, shooter: SimUnit) -> float:
	if shooter.team == ATTACKERS and faction(world) == "empire":
		return world.db.rules.traits.empire_drill_spread
	return 1.0


## Morale pressure a fearsome [param squad] puts on nearby enemies.
static func fear_pressure(world: SimWorld, squad: SimSquad) -> int:
	if squad.team == ATTACKERS and faction(world) == "beasts":
		return world.db.rules.traits.beasts_terror_pressure
	return world.db.rules.morale.fear_pressure


## Extra corpses the attackers' necromancers may raise in one battle.
static func raise_bonus(world: SimWorld) -> int:
	return world.db.rules.traits.undead_raise_bonus if faction(world) == "undead" else 0


## Movement multiplier of [param unit] (frenzied horde soldiers run faster when wounded).
static func speed_factor(world: SimWorld, unit: SimUnit) -> float:
	if unit.team != ATTACKERS or faction(world) != "horde":
		return 1.0
	var rules := world.db.rules.traits
	if unit.hp * 100 <= unit.def.max_hp * rules.horde_frenzy_hp_percent:
		return rules.horde_frenzy_speed
	return 1.0


## Resolve the doctrine adds to [param squad] right now.
static func resolve_bonus(world: SimWorld, squad: SimSquad) -> int:
	if squad.team != ATTACKERS or faction(world) != "barons":
		return 0
	var rules := world.db.rules.traits
	return rules.barons_pay_resolve if world.tick <= rules.barons_pay_ticks else 0
