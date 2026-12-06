class_name Misfortune
extends RefCounted
## The defenders' random misfortunes (0.15.0; numbers in rules.json "misfortune" and
## "buildings"). Every chance goes through chance(): a standing arcane tower multiplies it by
## misfortune.arcane_ward ONCE however many arcane towers stand (P_final = P x 0.7), and some
## keep buildings shave single kinds. Hits, crits and other dice of the battle never pass
## here: only these events do.
##   MISFIRE — a matchlock (handgun or gun tower) misfires in the rain;
##   JAM     — a gunpowder tower jams instead of firing;
##   OMEN    — once per assault, an ill omen shakes the garrison;
##   SPARK   — a stray spark sets the powder store alight;
##   CRACK   — an enemy stone cracks the wall for extra damage.
## Only the defenders (team 0) meet misfortunes, and only they are warded.

enum Kind { MISFIRE, JAM, OMEN, SPARK, CRACK }

## Towers that fire gunpowder and may jam.
const GUN_TOWERS: Array[StringName] = [&"cannon", &"bombard", &"arquebus"]


## Chance of a [param kind] misfortune for [param team] whose plain chance is [param base].
static func chance(world: SimWorld, kind: Kind, base: float, team: int = 0) -> float:
	if team != 0 or base <= 0.0:
		return base
	var result := base * ward(world)
	var buildings := world.db.rules.buildings
	if kind == Kind.SPARK and has_building(world, "warehouse"):
		result *= buildings.warehouse_spark_factor
	if kind == Kind.OMEN and has_building(world, "guild"):
		result *= buildings.guild_omen_factor
	return result


## Rolls a [param kind] misfortune (the battle's own dice, only when there is a chance at all).
static func strikes(world: SimWorld, kind: Kind, base: float, team: int = 0) -> bool:
	var odds := chance(world, kind, base, team)
	return odds > 0.0 and world.rng.randf() < odds


## The arcane ward on the defenders' misfortunes: misfortune.arcane_ward while at least one
## arcane tower stands on a held section, else 1. Never stacks.
static func ward(world: SimWorld) -> float:
	if world.siege == null:
		return 1.0
	var siege := world.siege
	var wall := siege.fortress
	for tower: SiegeTower in siege.towers.values():
		if tower.profile.mode != &"magic" or tower.hp <= 0:
			continue
		if not siege.west_support_v2 and tower.section >= wall.segments.size():
			continue
		var section := wall.segment(tower.section)
		if section != null and not section.captured:
			return world.db.rules.misfortune.arcane_ward
	return 1.0


## Whether the campaign keep fighting this battle has [param building].
static func has_building(world: SimWorld, building: String) -> bool:
	return world.supplies != null and building in world.supplies.buildings


## Once per assault, on its first tick: the ill omen.
static func update(world: SimWorld) -> void:
	if world.siege == null or world.morale == null or world.tick != 1:
		return
	var rules := world.db.rules.misfortune
	var dark := world.front != null and world.front.weather in ["night", "fog"]
	if not strikes(world, Kind.OMEN, rules.omen_dark_chance if dark else rules.omen_chance):
		return
	for squad in world.squads:
		if squad.team == 0 and not squad.def.has_tag(&"undead"):
			squad.shock += rules.omen_shock
	world.siege.message("An ill omen: crows circle the keep")
	world.report("Misfortune: ill omen")
