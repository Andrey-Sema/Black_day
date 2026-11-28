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


## Damage of a shooter's backup melee weapon (no bonuses, no armor piercing).
static func compute_backup_damage(attacker: UnitDef, target: UnitDef) -> int:
	return armor_reduce(float(attacker.melee_damage), 0.0, target)


static func armor_reduce(raw: float, armor_pierce: float, target: UnitDef) -> int:
	var effective_armor := float(target.armor) * (1.0 - armor_pierce)
	return maxi(1, roundi(raw - effective_armor))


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
