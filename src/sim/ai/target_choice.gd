class_name TargetChoice
extends RefCounted
## How much nearer or further an enemy squad counts when a squad picks whom to fight (morale
## battles; the "tactics" section of rules.json). Before 0.15.0 a squad took the nearest enemy:
## knights rode into set pikes beside a militia band, archers shot plate while bowmen stood
## open, and a squad kept chasing a broken enemy past fresh ones. A squad only weighs enemies
## it can see (SquadAI's reach), so nobody knows more than the field shows.


## Multiplier on the squared distance to [param other] for [param squad]: below 1 = preferred.
## The part that depends only on the two unit types is worked out once per pair (fit_pair):
## the weapon math and tag checks for every candidate on every retarget doubled SquadAI's cost.
static func weight(world: SimWorld, squad: SimSquad, other: SimSquad) -> float:
	return weigh(world, world.db.rules.tactics, pairs_of(world, squad.def), squad.def, other)


## weight() with the rules and the attacker's row of pairs (pairs_of) already at hand: the
## form SquadAI calls in its loop over the enemy squads.
static func weigh(
	world: SimWorld, rules: TacticsRules, pairs: Dictionary, def: UnitDef, other: SimSquad
) -> float:
	var cached: Variant = pairs.get(other.def)
	var pair: Vector3 = cached if cached != null else fit_pair(world, def, other.def)
	var factor := pair.x
	if pair.y > 0.0 and not in_melee(other):
		factor *= rules.pike_avoid * rules.pike_avoid
	if other.initial_members > 1 and other.members.size() * 2 <= other.initial_members:
		factor *= rules.weakened_pull * rules.weakened_pull
	if pair.z > 0.0 and other.members.size() >= 3:
		factor *= rules.crowd_pull * rules.crowd_pull
	if other.routed:
		factor *= rules.routed_push * rules.routed_push
	return factor


## The cached pairs of attacker type [param def] (target type -> Vector3, see fit_pair).
static func pairs_of(world: SimWorld, def: UnitDef) -> Dictionary:
	if not world.fit_cache.has(def):
		world.fit_cache[def] = {}
	return world.fit_cache[def]


## (squared weapon-fit factor, with the pull towards enemy captains; 1 when cavalry meets
## pikes that could brace; 1 when an area weapon meets a crowd), cached per pair in the world.
static func fit_pair(world: SimWorld, def: UnitDef, target: UnitDef) -> Vector3:
	var row: Dictionary = world.fit_cache.get(def, {})
	if row.has(target):
		return row[target]
	var rules := world.db.rules.tactics
	var factor := 1.0
	if def.damage > 0:
		var fit := float(CombatRules.compute_damage(def, target)) / float(def.damage)
		factor = 1.0 / clampf(fit, rules.fit_min, rules.fit_max)
	if target.has_tag(&"captain"):
		factor *= world.db.rules.captains.target_pull
	var cavalry := def.has_tag(&"cavalry") and not def.is_ranged() and target.can_brace()
	var area := def.has_tag(&"magic_fire") or def.has_tag(&"grenade")
	var pair := Vector3(factor * factor, float(cavalry), float(area))
	row[target] = pair
	world.fit_cache[def] = row
	return pair


## Any soldier of [param squad] trading blows (set pikes in a melee cannot meet a charge).
static func in_melee(squad: SimSquad) -> bool:
	for member in squad.members:
		if member.is_engaged():
			return true
	return false


## Squads a holding line guards: shooters, mages and healers.
static func vulnerable(squad: SimSquad) -> bool:
	var def := squad.def
	return def.is_ranged() or def.has_tag(&"mage") or def.has_tag(&"healer")
