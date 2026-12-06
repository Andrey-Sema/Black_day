class_name BuildingRules
extends RefCounted
## Small battle effects of the keep's buildings (0.15.0): the "buildings" section of
## rules.json. A building counts once however many of it stand, so nothing stacks.

## Barracks (drill yard): a routed squad of the garrison may rally this many more times.
var barracks_rallies: int
var barracks_drill_squads: int
var barracks_drill_damage: int
var barracks_drill_armor: int
## Infirmary (dressing station): wounded defenders falling back regain this much health a
## second, and rejoin the line at [member infirmary_return_percent] of their health.
var infirmary_heal: int
var infirmary_return_percent: int
## Warehouse (stone magazine): stray sparks set the powder store alight this much less often.
var warehouse_spark_factor: float
## Mages' guild (seers): ill omens come this much less often.
var guild_omen_factor: float
## School of War: the garrison's damage and protection, percent (SquadDrill).
var war_school_damage_percent: int
var war_school_guard_percent: int
