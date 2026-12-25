class_name EventRules
extends RefCounted
## Hard-mode limits and the campaign's battle events (traitors at the gate, saboteurs). The
## "events" section of rules.json, read by RulesCatalog. Chances are in hundredths of a
## percent (250 = 2.5 %). "Hard" is the Hard challenge or the Oathbound difficulty
## (CampaignState.hard()).

## Traitors and saboteurs per story challenge (easy, medium, hard), percent of their chances.
var challenge_event_percent: Array[int] = []
## Hard: attackers get this much more gold on top of every other bonus.
var hard_enemy_gold: int
## Hard: squads the keep holds before barracks and keep works (normal: economy.squad_cap).
var hard_squad_cap: int
## Hard: towers on the wall and on the field together.
var hard_tower_limit: int
## Hard: "Reinforcements are near" (0.19.0). On day [member tier_day] of a campaign (the first
## scene of the story) the squads of [member reinforcements] join the keep for free, on day
## [member upper_tier_day] those of [member upper_reinforcements] (kind -> squads). Before,
## the event barred tiers 3 and up for days, which the buildings each tier needs replaced.
var reinforcements: Dictionary[String, int] = {}
var upper_reinforcements: Dictionary[String, int] = {}
var tier_day: int
var upper_tier_day: int
## Traitors open the gate: a roll every period with this chance (hard and normal), plus
## [member traitor_death_bonus] for every soldier of ours fallen, the whole at most
## [member traitor_chance_cap]. Each morning half of the fallen bonus is forgiven.
var traitor_hard_period_ticks: int
var traitor_hard_chance: int
var traitor_period_ticks: int
var traitor_chance: int
var traitor_death_bonus: int
var traitor_chance_cap: int
## Gold to mend the gate's broken mechanism (between battles).
var gate_repair_cost: int
## Saboteurs blow up a tower or the castle (damage_min..damage_max), silence a tower for
## silence_ticks or put a keep building out of action for the next day.
var saboteur_period_ticks: int
var saboteur_hard_chance: int
var saboteur_chance: int
var saboteur_damage_min: int
var saboteur_damage_max: int
var saboteur_silence_ticks: int

## Relief, loot and repairs granted to the garrison.
var king_loss_threshold: int
var king_period_ticks: int
var king_chance: int
var king_loss_bonus: int
var king_chance_cap: int
var king_march_speed: float
var king_resolve: int
var king_grace_ticks: int
var find_tier: int
var find_chance: int
var find_gold_min: int
var find_gold_max: int
## The purse at the old barn (SiegeIncidents.barn_*): chances in hundredths of a percent.
var barn_chance: int
var barn_gold_min: int
var barn_gold_max: int
var barn_bandit_chance: int
var barn_reach: float
var mason_chance: int
var mason_budget: int
## Castle level II: roll relief and treasury recovery at independent fixed tick periods.
var vassal_period_ticks: int
var vassal_chance: int
var vassal_march_speed: float
var vassal_spacing_ticks: int
var corruption_period_ticks: int
var corruption_chance: int
var corruption_gold_min: int
var corruption_gold_max: int
var guard_lost_walls: int
var guard_hit_towers: int
## "Reset all limits!" (LimitsReset): the chance each new day, in hundredths of a percent, in
## the normal and the hard mode; doubled once the campaign went more than drought_days days
## without it.
var limits_reset_chance: int
var limits_reset_hard_chance: int
var limits_reset_drought_days: int
