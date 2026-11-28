class_name CaptainRules
extends RefCounted
## Enemy captains (0.15.0): the "captains" section of rules.json, read by RulesCatalog.
## A captain (units tagged "captain": drill, war and shield captains) marches with an escort
## squad of his faction (factions.json "retinue"); both are paid from the wave's gold.

## Ordinary difficulties: chance (percent) that an assault brings one captain, rolled once per
## assault from the battle seed, apart from the combat dice.
var chance_percent: int
## Hard difficulty (oathbound): captains present from the start, and the chance (percent) of
## [member hard_extra] more.
var hard_guaranteed: int
var hard_extra_chance_percent: int
var hard_extra: int
## 1: night raids may bring captains too.
var in_raids: int
## Reach of a captain's command: support, focus, war cry, rallying.
var command_range: float
## Resolve a captain lends to allied squads within morale support range (like a banner).
var support: int
## Drill captains: allied squads near him count his enemy this much nearer (focus).
var focus_pull: float
## War captains: when an allied squad breaks near him, his war cry takes this much shock off
## the squads around him, at most once per [member cry_cooldown_ticks].
var cry_shock: int
var cry_cooldown_ticks: int
## Shield captains: routed attackers near him may rally (attackers otherwise never rally).
var bulwark_rallies: int
## A fallen leader shakes allies near another living captain only this share as much.
var chain_share: float
## Defenders count an enemy captain's squad this much nearer when choosing whom to fight.
var target_pull: float
## Drill and shield captains walk this far behind their escort until it reaches the fight.
var escort_gap: float
