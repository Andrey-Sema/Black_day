class_name SiegeShot
extends RefCounted
## A deterministic artillery flight. Cannonballs may make one ground bounce.

enum Target { AREA, WALL, TOWER, MACHINE, RICOCHET }
## Shared ammunition identities for siege and troop rendering. They do not affect damage.
enum Payload {
	ARROW,
	BOLT,
	HEAVY_BOLT,
	BULLET,
	CANNONBALL,
	STONE,
	MORTAR_SHELL,
	TAR_POT,
	ARCANE,
	FROST,
	EMBER,
	GRENADE,
	SLING_STONE,
}

var kind: Target
var team: int
var origin: Vector2
var point: Vector2
var start_tick: int
var hit_tick: int
var section: int = -1
var target_id: int = -1
var damage: int
var radius: float = 0.0
var bounces: bool = false
var lob: bool = false
var arrow: bool = false
var effect: StringName = &""
var elevation: float = 0.0
## A ballista bolt flies on through the target: everyone near the line from the aim point
## ([member skewer_from]) to [member point] is hit.
var skewer: bool = false
var skewer_from: Vector2 = Vector2.ZERO
## View only: which ammunition model the flight draws, and the wall tower that fired it.
var payload: Payload = Payload.BOLT
var source_site: int = -1


func _init(
	p_kind: Target, p_team: int, start: Vector2, end: Vector2, at: int, delay: int, strength: int
) -> void:
	kind = p_kind
	team = p_team
	origin = start
	point = end
	start_tick = at
	hit_tick = at + maxi(1, delay)
	damage = strength


func progress(tick: float) -> float:
	return clampf(inverse_lerp(float(start_tick), float(hit_tick), tick), 0.0, 1.0)


## Base projectiles serve several unit types. Use the ammunition or spell they carry.
static func for_unit(def: UnitDef) -> Payload:
	if def == null:
		return Payload.BOLT
	if def.projectile == UnitDef.Projectile.ARROW:
		return Payload.ARROW
	if def.projectile == UnitDef.Projectile.BULLET:
		return Payload.BULLET
	if def.has_tag(&"grenade"):
		return Payload.GRENADE
	if def.has_tag(&"magic_fire"):
		return Payload.EMBER
	if def.has_tag(&"magic_frost"):
		return Payload.FROST
	if def.has_tag(&"magic_curse") or def.has_tag(&"mage"):
		return Payload.ARCANE
	return Payload.SLING_STONE if def.id == &"slinger" else Payload.BOLT
