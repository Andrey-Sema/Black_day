class_name UnitDef
extends RefCounted
## Immutable unit type ("Type Object" pattern). One instance per unit kind, shared by all
## units of that kind. Loaded from data/units.csv; never modified at runtime.

enum Role { MELEE, RANGED }
enum Projectile { NONE, ARROW, BOLT, BULLET }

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
var march_speed: float  ## nominal pace in current gameplay; 0 keeps the legacy speed
var radius: float  ## body radius in world px
var damage: int
var damage_type: StringName
var armor_pierce: float  ## 0..1 share of target armor ignored
var attack_range: float  ## world px between body edges
var attack_interval_ticks: int
var sight_range: float
var projectile: Projectile = Projectile.NONE
var projectile_speed: float = 0.0  ## world px per second
var spread: float = 0.0  ## aim error radius in px at max range (scales with distance)
var melee_damage: int = 0  ## backup melee weapon of ranged units (0 for melee units)
var charge_bonus: float = 0.0  ## extra damage share of a full-speed charge (1.0 = double)
var crit_chance: int = 0  ## base critical hit chance, percent (0: the weapon never crits)
var crit_mult: float = 1.0  ## raw damage multiplier of a critical hit
var squad_size: int = 1  ## soldiers hired together as one squad
var ranks: int = 1  ## ranks the squad forms (files = ceil(size / ranks))
var cost_gold: int  ## price of the whole squad
var morale: int
var tags: Array[StringName] = []:
	set(value):
		tags = value
		flyer = value.has(&"flyer")
		burrower = value.has(&"burrower")
		civilian = value.has(&"civilian")
		champion = value.has(&"champion")
## Cached has_tag(&"flyer") / has_tag(&"burrower") / has_tag(&"civilian") /
## has_tag(&"champion"), kept in step by the
## [member tags] setter: movement asks for them on every step of every soldier (a has_tag()
## call costs ~0.25 us).
var flyer: bool = false
var burrower: bool = false
var civilian: bool = false
var champion: bool = false
## A holy order (tag "order") while rules.json orders.open is 0: hidden from the player
## everywhere, hired by no one (GameDB.load_default sets it).
var hidden: bool = false
## Damage multiplier against targets carrying a tag, e.g. {&"cavalry": 2.5}.
var bonus_vs: Dictionary[StringName, float] = {}


func has_tag(tag: StringName) -> bool:
	return tags.has(tag)


func is_ranged() -> bool:
	return role == Role.RANGED


func can_brace() -> bool:
	return tags.has(&"brace")


func is_hireable() -> bool:
	return cost_gold > 0 and not has_tag(&"enemy_only") and not hidden


## Story commanders and champions remain valid units but are not on current hire lists.
func is_player_offer() -> bool:
	return is_hireable() and not has_tag(&"hero")


## A copy of this type with its speed, health, armor and damage scaled by these percents
## (SideStats: the two sides of a battle march and fight differently since 0.20.0).
func scaled(
	speed_percent: int, health_percent: int, armor_percent: int, damage_percent: int
) -> UnitDef:
	var copy := UnitDef.new()
	for property in get_property_list():
		if DataConvert.to_int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var name: String = property["name"]
			copy.set(name, get(name))
	copy.speed = speed * speed_percent / 100.0
	copy.max_hp = maxi(1, roundi(max_hp * health_percent / 100.0))
	copy.armor = roundi(armor * armor_percent / 100.0)
	copy.damage = maxi(1, roundi(damage * damage_percent / 100.0)) if damage > 0 else 0
	copy.melee_damage = (
		maxi(1, roundi(melee_damage * damage_percent / 100.0)) if melee_damage > 0 else 0
	)
	return copy
