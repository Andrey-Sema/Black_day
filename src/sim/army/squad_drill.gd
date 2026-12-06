class_name SquadDrill
extends RefCounted
## Lasting drill of one squad (0.16.0): what a tiltyard or a school of bow and powder taught a
## garrison squad, and what the attackers' camp (tents, smithy, guild) lends theirs. Most
## squads have none (SimSquad.drill is null), so the hooks cost nothing for them.

## Blows and shots: + this many percent, then + [member flat_damage].
var damage_percent: int = 0
var flat_damage: int = 0
## Damage taken: divided by (100 + [member guard_percent]) percent, then - [member armor].
var guard_percent: int = 0
var armor: int = 0
## Resolve on top of the squad's own.
var resolve: int = 0
## Shooters' spread this many percent smaller, crit chance + [member crit].
var aim_percent: int = 0
var crit: int = 0
## Effects of the ranged school's research, carried by the squad or its launched shot.
var powder_save: int = 0
var school_crit: int = 0
var shot_percent: int = 0
var kill_gold: int = 0
var extra_reach: int = 0
var engine_percent: int = 0
## The undead do not frighten it.
var fearless: bool = false
## Town (0.17.0, TownDrill): blows and dread of the undead this many percent weaker (cathedral),
## and this many percent of every blow to its resolve shrugged off (a book of the art of war).
var undead_ward: int = 0
var steady: int = 0


static func of(world: SimWorld, unit: SimUnit) -> SquadDrill:
	var squad := world.get_squad(unit.squad_id)
	return squad.drill if squad != null else null


## The drill of [param squad], created on first use.
static func ensure(squad: SimSquad) -> SquadDrill:
	if squad.drill == null:
		squad.drill = SquadDrill.new()
	return squad.drill


func strike(damage: int) -> int:
	return maxi(1, damage * (100 + damage_percent) / 100 + flat_damage)


func endure(damage: int) -> int:
	return maxi(1, damage * 100 / maxi(10, 100 + guard_percent) - armor)


## [param damage] of a blow or shot by [param attacker] on a soldier of [param victim_squad]
## after the cathedral's ward against the undead.
static func ward(attacker: UnitDef, victim_squad: SimSquad, damage: int) -> int:
	if victim_squad == null or victim_squad.drill == null or victim_squad.drill.undead_ward == 0:
		return damage
	if not attacker.has_tag(&"undead"):
		return damage
	return maxi(1, damage * (100 - victim_squad.drill.undead_ward) / 100)


func spread(value: float) -> float:
	return value * (100 - aim_percent) / 100.0


func checksum() -> int:
	var data: Array = [
		damage_percent, flat_damage, guard_percent, armor, resolve, aim_percent, crit, fearless
	]
	if undead_ward != 0 or steady != 0:  # older drills keep their checksums
		data.append_array([undead_ward, steady])
	if powder_save or school_crit or shot_percent or kill_gold or extra_reach or engine_percent:
		data.append_array(
			[powder_save, school_crit, shot_percent, kill_gold, extra_reach, engine_percent]
		)
	return hash(data)
