class_name CombatRules
extends RefCounted
## Pure combat math. No state, no randomness: callers pass rolls in. Easy to unit test
## and to reuse in the balance simulator.

const RANGED_HIT_CHANCE_NEAR: float = 0.9
const RANGED_HIT_CHANCE_FAR: float = 0.5


## Integer damage after bonuses and armor. The strongest matching bonus applies (no stacking),
## so adding tags never creates runaway multipliers.
static func compute_damage(attacker: UnitDef, target: UnitDef) -> int:
	var mult := 1.0
	for tag: StringName in attacker.bonus_vs:
		if target.has_tag(tag):
			mult = maxf(mult, attacker.bonus_vs[tag])
	var effective_armor := float(target.armor) * (1.0 - attacker.armor_pierce)
	return maxi(1, roundi(float(attacker.damage) * mult - effective_armor))


## Chance to hit for an attack across [param gap] world px (distance between body edges).
static func hit_chance(attacker: UnitDef, gap: float) -> float:
	if not attacker.is_ranged():
		return 1.0
	var t := clampf(gap / attacker.attack_range, 0.0, 1.0)
	return lerpf(RANGED_HIT_CHANCE_NEAR, RANGED_HIT_CHANCE_FAR, t)


## Gap between two bodies (negative when they overlap).
static func gap_between(a_pos: Vector2, a_radius: float, b_pos: Vector2, b_radius: float) -> float:
	return a_pos.distance_to(b_pos) - a_radius - b_radius
