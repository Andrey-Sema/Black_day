class_name StratagemRules
extends RefCounted
## The attackers' stratagems (0.16.0): the "stratagems" section of rules.json, read by
## RulesCatalog. Per-difficulty lists are recruit, veteran, oathbound.

## Counter-battery (EnemyBattery): from wave [member battery_first_wave] on, a wave brings one
## catapult or ballista for every full [member battery_towers] shooting towers of the
## defenders, at most [member battery_engines], paid from the wave's gold
## (director.engine_cost).
var battery_engines: Array[int] = []
var battery_first_wave: Array[int] = []
var battery_towers: int
## 0.19.0, EnemyAdaptation: extra picks of each counter in a wave's reinforcement mix per
## difficulty, and the defenders' ranged soldiers / riders that call for them.
var adapt_counters: Array[int] = []
var adapt_ranged: int
var adapt_riders: int
## Rams against the defenders' field walls: at most breaker_engines per difficulty, one for
## every breaker_walls pieces of wall.
var breaker_engines: Array[int] = []
var breaker_walls: int
## Shield Break (C++ owner only): 1 when, once a defense, a free ram, two ballistae and sappers
## answer two of the player's field walls standing joined, and sappers hit masonry in full.
var shield_break: int
## Sappers ahead of the wave against the defenders' traps: at most sapper_squads per
## difficulty, one for every sapper_traps armed traps (on the wall's foot and the field).
var sapper_squads: Array[int] = []
var sapper_traps: int
## Chance (percent, per difficulty) that a wave opens a second breach on another section.
var second_front_percent: Array[int] = []
## Ruses (AssaultRuses): chance (percent) that a wave tries one, rolled per wave from the
## battle seed apart from the combat dice. A wheeling or splitting wave turns once its head is
## [member ruse_turn_distance] from the wall; a hidden reserve holds
## [member ruse_reserve_percent] of the wave's gold back for [member ruse_reserve_ticks].
var ruse_chance_percent: Array[int] = []
var ruse_turn_distance: float
var ruse_reserve_percent: int
var ruse_reserve_ticks: int
## "Sulkhan's mercenaries!" (EnemyMercenaries): every [member mercenary_period_ticks] of an
## assault the attackers roll [member mercenary_chance]; on success the squads of
## [member mercenary_squads] (unit id: count) join for free where the waves enter.
var mercenary_period_ticks: int
var mercenary_chance: float
var mercenary_squads: Dictionary[String, int] = {}
## "Necronomicon" (EnemyNecronomicon): every [member necronomicon_period_ticks] the attackers
## roll [member necronomicon_chance]; on success the squads of [member necronomicon_squads]
## rise for free in the rearguard and march on the section with the most corpses.
var necronomicon_period_ticks: int
var necronomicon_chance: float
var necronomicon_squads: Dictionary[String, int] = {}
## The present-day event uses the same roll but reinforces the active assault lane.
var crown_reserve_squads: Dictionary[String, int] = {}
## Successful arrivals per story defense, shared across all waves and both fronts.
var crown_reserve_by_act: Array[int] = []
