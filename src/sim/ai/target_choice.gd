class_name TargetChoice
extends RefCounted
## How much nearer or further an enemy squad counts when a squad picks whom to fight (morale
## battles; the "tactics" section of rules.json). Before 0.15.0 a squad took the nearest enemy:
## knights rode into set pikes beside a militia band, archers shot plate while bowmen stood
## open, and a squad kept chasing a broken enemy past fresh ones. A squad only weighs enemies
## it can see (SquadAI's reach), so nobody knows more than the field shows.


## Multiplier on the squared distance to [param other] for [param squad]: below 1 = preferred.
static func weight(rules: TacticsRules, squad: SimSquad, other: SimSquad) -> float:
	var def := squad.def
	var factor := 1.0
	if def.damage > 0:
		var fit := float(CombatRules.compute_damage(def, other.def)) / float(def.damage)
		factor = 1.0 / clampf(fit, rules.fit_min, rules.fit_max)
	if (
		def.has_tag(&"cavalry")
		and not def.is_ranged()
		and other.def.can_brace()
		and not in_melee(other)
	):
		factor *= rules.pike_avoid
	if other.initial_members > 1 and other.members.size() * 2 <= other.initial_members:
		factor *= rules.weakened_pull
	if (def.has_tag(&"magic_fire") or def.has_tag(&"grenade")) and other.members.size() >= 3:
		factor *= rules.crowd_pull
	if other.routed:
		factor *= rules.routed_push
	return factor * factor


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
