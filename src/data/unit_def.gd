class_name UnitDef
extends RefCounted
## Immutable unit type ("Type Object" pattern). One instance per unit kind, shared by all
## units of that kind. Loaded from data/units.csv; never modified at runtime.

enum Role { MELEE, RANGED }

const BRANCHES: Array[StringName] = [
	&"swords", &"polearms", &"shooters", &"cavalry", &"special", &"mages", &"siege", &"monsters"
]
const DAMAGE_TYPES: Array[StringName] = [&"blade", &"pierce", &"blunt", &"shot", &"fire", &"magic"]

var id: StringName
var branch: StringName
var tier: int
var role: Role
var max_hp: int
var armor: int
var speed: float  ## world px per second
var radius: float  ## body radius in world px
var damage: int
var damage_type: StringName
var armor_pierce: float  ## 0..1 share of target armor ignored
var attack_range: float  ## world px between body edges
var attack_interval_ticks: int
var sight_range: float
var cost_gold: int
var morale: int
var tags: Array[StringName] = []
## Damage multiplier against targets carrying a tag, e.g. {&"cavalry": 2.5}.
var bonus_vs: Dictionary[StringName, float] = {}


func has_tag(tag: StringName) -> bool:
	return tags.has(tag)


func is_ranged() -> bool:
	return role == Role.RANGED
