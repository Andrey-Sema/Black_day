class_name CriticalHits
extends RefCounted
## Critical hits: a blow or a missile that finds a gap. The chance starts from the weapon
## (UnitDef.crit_chance; 0 means the weapon never crits, e.g. spells and grenades) and moves
## with the situation (numbers in the "combat" section of data/rules.json):
##   + flank or rear     the victim's squad faces away from the blow
##   + busy              in melee the victim is fighting someone else
##   + broken            the victim's squad is routed or the victim falls back wounded
##   + aimed             a shooter who stood still before the shot; far shots halve the chance
##   - armor             each armor point closes a share of the gaps
##   - elite guard       elites, heroes and bosses know how to cover themselves
## A shield facing the blow never lets a crit through, and a charge is never a crit (the
## charge is already the big hit). A crit multiplies the raw damage by UnitDef.crit_mult,
## slips past part of the armor and shocks the victim's squad.

## The victim's squad faces the blow when the facing and the blow's direction agree this much.
const FRONT_DOT: float = 0.25
## Below this the blow comes from behind.
const REAR_DOT: float = -0.5


## Chance (percent) that [param attacker]'s melee blow on [param victim] is a crit.
static func melee_chance(world: SimWorld, attacker: SimUnit, victim: SimUnit) -> int:
	if attacker.def.crit_chance <= 0:
		return 0
	var rules := world.db.rules.combat
	var chance := attacker.def.crit_chance
	if victim.engaged_ticks > 0 and victim.target_id >= 0 and victim.target_id != attacker.id:
		chance += rules.crit_busy
	var drill := SquadDrill.of(world, attacker)
	if drill != null:
		chance += drill.crit  # a doctrine's killing blows (0 for every other drill)
	return _situation(world, chance, attacker.pos, victim)


## Situation-free part of a shot's crit chance, decided when the shooter lets loose: aimed
## shots gain, shots past crit_far_share of the range lose half.
static func aim_chance(
	world: SimWorld, shooter: SimUnit, distance: float, extra_reach: int = 0
) -> int:
	if shooter.def.crit_chance <= 0:
		return 0
	var rules := world.db.rules.combat
	var chance := shooter.def.crit_chance
	if shooter.still_ticks >= rules.crit_aim_ticks:
		chance += rules.crit_aimed
	if distance > (shooter.def.attack_range + extra_reach) * rules.crit_far_share:
		chance /= 2
	return chance


## Chance (percent) that [param projectile] landing on [param victim] is a crit.
static func shot_chance(world: SimWorld, projectile: SimProjectile, victim: SimUnit) -> int:
	if projectile.crit_aim <= 0:
		return 0
	return _situation(world, projectile.crit_aim, projectile.origin, victim)


## Rolls [param chance] percent on the world's generator (no draw for a zero chance).
static func roll(world: SimWorld, chance: int) -> bool:
	return chance > 0 and world.rng.randi_range(0, 99) < chance


## Damage of a crit by [param attacker] on [param victim] (bonuses and armor as usual).
static func damage(world: SimWorld, attacker: UnitDef, victim: UnitDef) -> int:
	return CombatRules.compute_damage(
		attacker, victim, attacker.crit_mult, world.db.rules.combat.crit_armor_ignore
	)


## The squad of a crit's victim flinches.
static func shock(world: SimWorld, victim: SimUnit) -> void:
	var squad := world.get_squad(victim.squad_id)
	var rules := world.db.rules.combat
	if squad != null and squad.shock < rules.crit_shock_cap:
		squad.shock = mini(rules.crit_shock_cap, squad.shock + rules.crit_shock)


## Where the blow comes from relative to the victim's squad: 1 front, 0 flank, -1 rear.
static func side(victim_facing: Vector2, victim_pos: Vector2, source: Vector2) -> int:
	var dot := victim_facing.dot((source - victim_pos).normalized())
	if dot > FRONT_DOT:
		return 1
	return -1 if dot < REAR_DOT else 0


static func _situation(world: SimWorld, chance: int, source: Vector2, victim: SimUnit) -> int:
	var rules := world.db.rules.combat
	var squad := world.get_squad(victim.squad_id)
	var facing := squad.facing if squad != null else Vector2.ZERO
	var from := side(facing, victim.pos, source) if facing != Vector2.ZERO else 1
	if from == 1 and victim.def.has_tag(&"shield"):
		return 0
	if from == 0:
		chance += rules.crit_flank
	elif from == -1:
		chance += rules.crit_rear
	if victim.withdrawing or (squad != null and squad.routed):
		chance += rules.crit_broken
	chance -= roundi(float(victim.def.armor) * rules.crit_armor_guard)
	for tag: StringName in [&"elite", &"hero", &"boss"]:
		if victim.def.has_tag(tag):
			chance -= rules.crit_elite_guard
			break
	return clampi(chance, 0, rules.crit_cap)
