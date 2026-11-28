class_name StoryBoons
extends RefCounted
## Lasting boons of story research, the equipped relic and the keep's specialty. Each names a
## StoryCatalog effect; besides its grant when a scene starts (StoryProfile), the effect holds
## for the whole scene (CampaignState.boons). Numbers: the "progress" section of rules.json.
##   powder: gunpowder squads, mana: mages, horses: cavalry hire for boon_hire_percent
##   gold: battle rewards x boon_reward_percent     training: battle experience x boon_xp_percent
##   armor: walls take boon_wall_guard_percent less damage
##   medicine: the infirmary carries off boon_saved_percent more of the fallen

## Effects that last a scene and the unit tag whose hire they make cheaper (if any).
const LASTING: Dictionary[String, StringName] = {
	"powder": &"gunpowder",
	"mana": &"mage",
	"horses": &"cavalry",
	"gold": &"",
	"training": &"",
	"armor": &"",
	"medicine": &"",
}


## Hiring price of [param def] at [param base] gold with the boons of [param state].
static func hire_price(state: CampaignState, def: UnitDef, base: int) -> int:
	if state.progress_rules == null:
		return base
	for boon in state.boons:
		var tag: StringName = LASTING.get(boon, &"")
		if not tag.is_empty() and def.has_tag(tag):
			return base * state.progress_rules.boon_hire_percent / 100
	return base


## Percent of a battle reward paid with [param boons].
static func reward_percent(rules: ProgressRules, boons: PackedStringArray) -> int:
	return rules.boon_reward_percent if "gold" in boons else 100


## Percent of battle experience earned with [param boons].
static func xp_percent(rules: ProgressRules, boons: PackedStringArray) -> int:
	return rules.boon_xp_percent if "training" in boons else 100


## Percent less damage walls take with [param boons].
static func wall_guard(rules: ProgressRules, boons: PackedStringArray) -> int:
	return rules.boon_wall_guard_percent if "armor" in boons else 0


## Percent of a squad's fallen an infirmary carries off as wounded with [param boons].
static func saved_percent(rules: ProgressRules, boons: PackedStringArray) -> int:
	var bonus := rules.boon_saved_percent if "medicine" in boons else 0
	return mini(100, rules.infirmary_saved_percent + bonus)


## Boons read from a save: known lasting effects, each once. Null for anything else; saves
## from before boons existed have none.
static func read(raw: Variant) -> Variant:
	var boons := PackedStringArray()
	if raw == null:
		return boons
	if not raw is Array or (raw as Array).size() > LASTING.size():
		return null
	for value: Variant in raw as Array:
		var boon := str(value)
		if not value is String or not LASTING.has(boon) or boon in boons:
			return null
		boons.append(boon)
	return boons
