class_name FrontRules
extends RefCounted
## Optional campaign rules: tunnels, the risen dead, evacuation and the well
## (the "front" section of data/rules.json, read by RulesCatalog).

var tunnel_ticks: int
var raise_limit: int
var raise_range: float
var raise_cooldown_ticks: int
var evacuate_required: int
## The well inside the walls: enemy soldiers within [member well_radius] poison it, one
## point per soldier per tick; [member well_poison_ticks] points poison it for good. It
## clears [member well_recover] points a tick while no enemy is near.
var well_radius: float
var well_poison_ticks: int
var well_recover: int
## Fortress layouts (Battlefront.layout). "hill": attackers climb a slope [member hill_slope]
## px deep in front of the wall at [member hill_speed]. "river": a river from
## [member river_near] to [member river_far] px out, crossed at [member river_speed] except on
## the causeway to the gate; a water gate opens a second entrance. "double": an outer palisade
## [member palisade_x] px out, [member palisade_depth] px thick, crossed at
## [member palisade_speed] except at the gate.
var hill_slope: float
var hill_speed: float
var river_near: float
var river_far: float
var river_speed: float
var causeway_half: float
var palisade_x: float
var palisade_depth: float
var palisade_speed: float
