class_name TroopRules
extends RefCounted
## Troop behaviour that is not a unit stat: routed squads rallying, field medics and the
## garrison's own answer to siege engines. The "troops" section of rules.json, read by
## RulesCatalog.

## A routed squad rallies after this long with no unbroken enemy squad within
## [member rally_distance] of its soldiers (calm time counts [member rally_support_pace] times
## faster near a friendly hero, banner or drum).
var rally_ticks: int
var rally_distance: float
var rally_support_pace: int
## Rallied squads are steadied (morale.rally_support) this long, so the first blow does not
## break them again at once.
var rally_grace_ticks: int
## How often one squad may rally in a battle.
var rally_limit: int
## 1: attackers of a fortress rally too; 0: only its defenders (the player's side).
var rally_attackers: int
## Routed attackers of a fortress calm down this much faster (percent) and so rally sooner.
var attacker_rally_percent: int
## A squad whose resolve fell to this or below when it broke flees for good (never rallies).
var broken_resolve: int
## Loose ranks (formation "loose", which takes less missile damage) cost this much resolve.
var loose_resolve_penalty: int
## Field medics: every medic tends the most wounded soldier within reach on its own level,
## each this often.
var medic_interval_ticks: int
var medic_range: float
var medic_heal: int
## Garrison response (squads that are not aggressive and have no order): a ladder or siege
## tower that has stood at the section this long is pushed off, then the squad rests
## [member push_cooldown_ticks]; a wooden engine at work in reach is set alight, then the squad
## rests [member ignite_cooldown_ticks]. Sappers walk to dig against a mine this close.
var response_ticks: int
var push_delay_ticks: int
var push_cooldown_ticks: int
var ignite_cooldown_ticks: int
## 1: the garrison also sets engines alight on its own. Off by default: fire at the wall
## spreads to the gate and towers, and the surveys held fewer keeps with it on.
var auto_ignite: int
var countermine_range: float
