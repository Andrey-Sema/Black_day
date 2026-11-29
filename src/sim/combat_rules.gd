class_name CombatRules
extends RefCounted
## Pure combat math. No state, no randomness. Easy to unit test and reuse in tools.

## Share of a full charge needed before it counts as a charge at all.
const MIN_CHARGE: float = 0.3
## Damage multiplier of set pikes against a charging rider.
const BRACE_COUNTER_MULT: float = 2.0


## Integer damage of [param attacker]'s main weapon after bonuses and armor.
## The strongest matching bonus applies (no stacking), so tags never create runaway multipliers.
## A critical hit passes its [param crit_mult] and the share of armor it slips past.
static func compute_damage(
	attacker: UnitDef, target: UnitDef, crit_mult: float = 1.0, armor_ignore: float = 0.0
) -> int:
	var mult := 1.0
	for tag: StringName in attacker.bonus_vs:
		if target.has_tag(tag):
			mult = maxf(mult, attacker.bonus_vs[tag])
	var pierce := attacker.armor_pierce
	if armor_ignore > 0.0:  # untouched otherwise, so ordinary hits round exactly as before
		pierce = 1.0 - (1.0 - pierce) * (1.0 - armor_ignore)
	return armor_reduce(float(attacker.damage) * mult * crit_mult, pierce, target)


## Damage of a tower or engine shot of [param damage] on a soldier of [param target]: the
## strongest matching bonus (or, with none, the strongest malus), then the armour the shot
## does not pierce. A shot that pierces
## everything (1.0) with no bonus deals its damage unchanged, as every tower shot did before.
static func siege_damage(
	damage: int, pierce: float, bonus_vs: Dictionary[StringName, float], target: UnitDef
) -> int:
	# The strongest bonus applies; with none, the strongest malus (a factor below 1, such as
	# shell fragments on plate).
	var up := 1.0
	var down := 1.0
	for tag: StringName in bonus_vs:
		if target.has_tag(tag):
			up = maxf(up, bonus_vs[tag])
			down = minf(down, bonus_vs[tag])
	var mult := up if up > 1.0 else down
	if pierce >= 1.0 and mult == 1.0:
		return damage
	return armor_reduce(float(damage) * mult, pierce, target)


## Damage of a shooter's backup melee weapon (no bonuses, no armor piercing).
static func compute_backup_damage(attacker: UnitDef, target: UnitDef) -> int:
	return armor_reduce(float(attacker.melee_damage), 0.0, target)


static func armor_reduce(raw: float, armor_pierce: float, target: UnitDef) -> int:
	var effective_armor := float(target.armor) * (1.0 - armor_pierce)
	return maxi(1, roundi(raw - effective_armor))


## Share of a missile's damage that gets through the target's shield and armour.
## [param cover]: the shield's front cover factor when it applies (a shield bearer facing the
## shot), 1.0 otherwise. [param ward]: the passive arrow factor (rules combat.arrow_ward_factor),
## which only [param arrow] shots meet, on a target tagged armored or shield. The two are one
## shield, so the stronger wins; armour and shield together still give the arrow factor once.
static func missile_factor(target: UnitDef, arrow: bool, cover: float, ward: float) -> float:
	var factor := cover
	if arrow and (target.has_tag(&"armored") or target.has_tag(&"shield")):
		factor = minf(factor, ward)
	return factor


## [param damage] times [param factor] as a whole number whose average is exact: the fraction
## becomes one more point when [param roll] (0..1) falls below it. Plain rounding swallowed a
## tenth off the 4-5 point arrow hits on armour entirely. Never below 1.
static func scale_damage(damage: int, factor: float, roll: float) -> int:
	var exact := float(damage) * factor
	var whole := floori(exact)
	if roll < exact - float(whole):
		whole += 1
	return maxi(1, whole)


## Whether a shot from [param origin] meets a soldier at [param victim_pos] of a squad facing
## [param facing] from the front (the half-plane the shield covers).
static func from_front(facing: Vector2, victim_pos: Vector2, origin: Vector2) -> bool:
	return facing.dot(origin - victim_pos) > 0.0


## True when a melee blow of [param attacker] lands on a rider who fights it from the saddle:
## foot soldiers without a polearm (rules.combat.mounted_guard_factor of their damage).
static func mounted_guard(attacker: UnitDef, target: UnitDef) -> bool:
	return (
		target.has_tag(&"cavalry")
		and attacker.has_tag(&"infantry")
		and not attacker.has_tag(&"polearm")
	)


## Damage multiplier of a charge at [param charge] (0..1 of full speed build-up).
static func charge_multiplier(attacker: UnitDef, charge: float) -> float:
	if charge < MIN_CHARGE:
		return 1.0
	return 1.0 + attacker.charge_bonus * charge


## Gap between two bodies (negative when they overlap).
static func gap_between(a_pos: Vector2, a_radius: float, b_pos: Vector2, b_radius: float) -> float:
	return a_pos.distance_to(b_pos) - a_radius - b_radius
