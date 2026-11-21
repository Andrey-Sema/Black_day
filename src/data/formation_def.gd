class_name FormationDef
extends RefCounted
## Data-driven spacing and movement factors for an individual squad's ranks.

enum Kind { TIGHT, LOOSE, TURTLE }

const IDS: Array[StringName] = [&"tight", &"loose", &"turtle"]

var spacing: float = 1.0
var speed: float = 1.0
var projectile_damage: float = 1.0
