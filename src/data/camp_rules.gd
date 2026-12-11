class_name CampRules
extends RefCounted
## The attackers' field camp (0.16.0): the "camp" section of rules.json, run by EnemyCamp.
## Lists per difficulty are recruit, veteran, oathbound.

## Camp buildings (copies of the keep's, weaker): up to [member free_buildings] new ones each
## day for free, at most [member max_buildings]. Their effects on the attackers:
## barracks +[member barracks_rallies] rally, infirmary +1 hp every [member infirmary_ticks]
## for soldiers out of melee, smithy -[member smithy_armor] damage taken, market
## +[member market_gold_percent] percent wave gold, guild +[member guild_magic_percent] percent
## damage of mages, warehouse engines reload [member warehouse_reload_percent] percent faster.
var free_buildings: int
var max_buildings: int
var building_hp: int
var barracks_rallies: int
var infirmary_ticks: int
## Local support in a player expedition (camp.infirmary_ticks is the pulse interval).
var field_support_radius: int
var field_heal: int
var field_defense_radius: int
var field_defense_squads: int
var field_engine_repair: int
var field_powder_delivery: int
var smithy_armor: int
var market_gold_percent: int
var guild_magic_percent: int
var warehouse_reload_percent: int
## Tents (pavilions of a troop branch), bought with the assault's gold: price, upgrade price
## (+1 level, up to [member tent_levels]), at most [member tent_cap] per difficulty, and the
## share of an assault's budget the camp may spend at most.
var tent_cost: int
var tent_upgrade_cost: int
var tent_levels: int
var tent_cap: Array[int] = []
var camp_budget_percent: Array[int] = []
## A tent has [member tent_hp], + [member tent_level_hp_percent] percent per level above 1;
## soldiers (not artillery) do [member tent_troop_percent] percent damage to it; a tent
## destroyed pays the defenders [member tent_spoils_percent] percent of the gold spent on it.
var tent_hp: int
var tent_level_hp_percent: int
var tent_troop_percent: int
var tent_spoils_percent: int
## Soldiers of a tent's branch fight [member tent_damage_percent] percent harder and take
## [member tent_guard_percent] percent less damage, + [member tent_level_percent] per level.
var tent_damage_percent: int
var tent_guard_percent: int
var tent_level_percent: int
## Palisade stakes before the camp: price, most per difficulty; each hurts defenders within
## [member stake_reach] for [member stake_damage] every [member stake_ticks] and slows them.
var stake_cost: int
var stake_cap: Array[int] = []
var stake_reach: float
var stake_damage: int
var stake_ticks: int
var stake_slow: float
## Every attacking squad of an assault fights [member vigor_damage_percent] percent harder and
## takes [member vigor_guard_percent] percent less damage: veterans of the march. Story missions
## only, per challenge (story, standard, hard).
var vigor_damage_percent: Array[int] = []
var vigor_guard_percent: Array[int] = []
## The war hardens as the story goes on (0.18.0): every ten story scenes already won add this
## much to the attackers' damage and guard percent, per challenge (story, standard, hard). It
## answers the doctrines a player gathers.
var escalation_damage: Array[int] = []
var escalation_guard: Array[int] = []
## Where the camp stands: this far beyond the wall (px).
var distance: float
