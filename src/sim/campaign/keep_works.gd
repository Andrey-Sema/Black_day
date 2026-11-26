class_name KeepWorks
extends RefCounted
## Story keep upgrades. The profile earns renown for every scene won (one more for a boss)
## and spends it on three branches of three ranks; the ranks travel with each scene's
## CampaignState. Numbers come from the "keep" section of rules.json.
##   masonry   1: walls take less damage   2: repairs restore more   3: walls take less again
##   artillery 1: towers hit harder         2: towers reach further   3: towers hit harder again
##   garrison  1: more squad slots          2: recruits arrive drilled 3: armour for everyone

const BRANCHES: Array[String] = ["masonry", "artillery", "garrison"]
const MAX_RANK: int = 3


static func rank(ranks: Dictionary, branch: String) -> int:
	return clampi(DataConvert.to_int(ranks.get(branch)), 0, MAX_RANK)


## Renown the next rank of [param branch] costs (0 when the branch is complete).
static func next_cost(rules: KeepRules, ranks: Dictionary, branch: String) -> int:
	var next := rank(ranks, branch)
	return rules.rank_cost[next] if next < MAX_RANK else 0


## Renown spent on [param ranks].
static func spent(rules: KeepRules, ranks: Dictionary) -> int:
	var total := 0
	for branch in BRANCHES:
		for i in rank(ranks, branch):
			total += rules.rank_cost[i]
	return total


## Ranks read from a save: known branches, ranks 0..3. Null when anything else is there.
static func read(raw: Variant) -> Variant:
	if raw == null:
		return {}
	if not raw is Dictionary:
		return null
	var ranks := {}
	for key: Variant in raw:
		var value := DataConvert.to_int((raw as Dictionary)[key], -1)
		if str(key) not in BRANCHES or value < 0 or value > MAX_RANK:
			return null
		if value > 0:
			ranks[str(key)] = value
	return ranks


static func wall_guard(rules: KeepRules, ranks: Dictionary) -> int:
	var masonry := rank(ranks, "masonry")
	return rules.wall_guard_percent * (int(masonry >= 1) + int(masonry >= 3))


static func repair_bonus(rules: KeepRules, ranks: Dictionary) -> int:
	return rules.repair_bonus_percent if rank(ranks, "masonry") >= 2 else 0


static func tower_damage(rules: KeepRules, ranks: Dictionary) -> int:
	var artillery := rank(ranks, "artillery")
	return rules.tower_damage_percent * (int(artillery >= 1) + int(artillery >= 3))


static func tower_reach(rules: KeepRules, ranks: Dictionary) -> int:
	return rules.tower_reach_percent if rank(ranks, "artillery") >= 2 else 0


static func squad_slots(rules: KeepRules, ranks: Dictionary) -> int:
	return rules.squad_slots if rank(ranks, "garrison") >= 1 else 0


static func recruit_xp(rules: KeepRules, ranks: Dictionary) -> int:
	return rules.recruit_xp if rank(ranks, "garrison") >= 2 else 0


static func armor(rules: KeepRules, ranks: Dictionary) -> int:
	return rules.armor if rank(ranks, "garrison") >= 3 else 0
