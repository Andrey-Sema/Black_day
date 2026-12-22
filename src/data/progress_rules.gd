class_name ProgressRules
extends RefCounted
## Campaign progression: hero levels over the whole story, what carries between story scenes,
## lasting research and relic boons, the warehouse and the infirmary. The "progress" section
## of rules.json, read by RulesCatalog (ranges in RulesLimits).

## Highest hero level and the most experience a saved squad may hold (save format bounds:
## CampaignCodec rejects more; the level curve in rules.json must stay within them).
const MAX_LEVEL: int = 10
const MAX_XP: int = 2000

## Experience a squad needs for levels 2..MAX_LEVEL (rising, cumulative).
var hero_level_xp: Array[int] = []
## Experience for every squad that fought in a won assault / raid.
var battle_xp: int
var raid_xp: int
## Level 7 perk: the hero's ability recharges in this share of its cooldown (percent).
var tactician_level: int
var tactician_cooldown_percent: int
## Level 10 perk: the hero's aura reaches further (percent of its range) and adds resolve.
var paragon_level: int
var paragon_range_percent: int
var paragon_resolve: int
## Share of the last battle's reward carried into the next scene (percent); other savings
## carry at 1 / economy.story_gold_carry_divisor, subject to the same contribution cap.
var story_reward_carry_percent: int
## Maximum total contribution from the previous scene, including warehouse stores.
var story_gold_carry_cap: int
## Story: gold the next scene gets from the stores of a warehouse that stood to the end.
var story_warehouse_gold: int
## A blown-up warehouse is rebuilt for this share of its price (percent).
var warehouse_rebuild_percent: int
## Per-rank share of fallen recovered from each surviving squad, then global caps per battle.
var infirmary_saved_percent: Array[int] = []
var infirmary_rescue_cap: Array[int] = []
## Paid return of one wounded soldier, a share of his squad's hire price (Clinic): squads of
## at most clinic_small_squad soldiers pay the larger one.
var clinic_soldier_percent: int
var clinic_small_squad_percent: int
var clinic_small_squad: int
## Lasting boons of research, relics and specialties (see StoryBoons).
var boon_hire_percent: int
var boon_reward_percent: int
var boon_xp_percent: int
var boon_wall_guard_percent: int


## Problems the per-field ranges cannot catch (the level curve must rise).
func problems() -> PackedStringArray:
	var found: PackedStringArray = []
	for i in range(1, hero_level_xp.size()):
		if hero_level_xp[i] <= hero_level_xp[i - 1]:
			found.append("rules.progress.hero_level_xp: levels must cost more and more")
			break
	if (
		infirmary_saved_percent.size() == 2
		and infirmary_saved_percent[1] < infirmary_saved_percent[0]
	):
		found.append("rules.progress.infirmary_saved_percent: rank 2 must not be weaker")
	if infirmary_rescue_cap.size() == 2 and infirmary_rescue_cap[1] < infirmary_rescue_cap[0]:
		found.append("rules.progress.infirmary_rescue_cap: rank 2 must not be weaker")
	return found
