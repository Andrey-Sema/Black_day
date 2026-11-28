class_name TacticsRules
extends RefCounted
## Squad tactics that are not unit stats (the "tactics" section of rules.json, 0.15.0): how a
## squad values its possible enemies, the cycle charge of shock cavalry, line troops guarding
## shooters, wild troops that do not wait for stragglers, and the blow of a fallen leader.

## Target choice (morale battles): a squad weighs an enemy squad's distance by how well its
## weapon wounds it (damage after armour and bonuses over the weapon's raw damage), clamped to
## [member fit_min]..[member fit_max]; cavalry facing set pikes not yet in melee weighs them
## [member pike_avoid] times further; a squad down to half strength counts
## [member weakened_pull] times nearer; area weapons (fire, grenades) count a dense squad
## [member crowd_pull] times nearer. Fleeing squads count [member routed_push] times further.
var fit_min: float
var fit_max: float
var pike_avoid: float
var weakened_pull: float
var crowd_pull: float
var routed_push: float
## Cycle charge: shock cavalry (charge_bonus at least [member recharge_min_bonus]) locked in
## melee for [member recharge_after_ticks] rides [member recharge_distance] clear for at most
## [member recharge_ticks] and charges again.
var recharge_min_bonus: float
var recharge_after_ticks: int
var recharge_ticks: int
var recharge_distance: float
## A holding melee squad also meets an enemy up to [member guard_reach] away when that enemy is
## within [member guard_threat] of a friendly shooter, mage or healer squad near it.
var guard_reach: float
var guard_threat: float
## Wild troops (tag "wild": orcs, trolls, giants, harpies...) never slow down for stragglers and
## advance [member wild_pace] times faster; their ranks are looser.
var wild_pace: float
## A fallen hero, captain or boss: friendly squads within [member leader_loss_range] take
## [member leader_loss_shock] shock (veteran and disciplined squads less), enemy squads near the
## spot shed [member leader_kill_relief] shock.
var leader_loss_range: float
var leader_loss_shock: int
var leader_kill_relief: int
