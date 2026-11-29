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
## The undead do not frighten it.
var fearless: bool = false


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
	return maxi(1, damage * 100 / (100 + guard_percent) - armor)


func spread(value: float) -> float:
	return value * (100 - aim_percent) / 100.0


func checksum() -> int:
	return hash(
		[damage_percent, flat_damage, guard_percent, armor, resolve, aim_percent, crit, fearless]
	)
