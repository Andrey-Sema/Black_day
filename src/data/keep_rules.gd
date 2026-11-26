class_name KeepRules
extends RefCounted
## Story keep upgrades bought with renown: three branches of three ranks (KeepWorks).
## The "keep" section of rules.json, read by RulesCatalog.

## Renown each rank costs (rank 1, 2, 3).
var rank_cost: Array[int] = []
## Masonry: walls take this much less damage at ranks 1 and 3; repairs restore more at 2.
var wall_guard_percent: int
var repair_bonus_percent: int
## Artillery: tower damage at ranks 1 and 3, tower reach at rank 2.
var tower_damage_percent: int
var tower_reach_percent: int
## Garrison: squad slots at rank 1, training of new recruits at 2, armour for all at 3.
var squad_slots: int
var recruit_xp: int
var armor: int
