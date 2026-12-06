class_name SimEvent
extends RefCounted
## Something that happened during a tick, for views (sound, VFX, UI). Carries data BY VALUE:
## the units involved may already be removed when the view reads it.
## Views only read events; they never feed anything back into the simulation.

enum Type {
	SWING,  ## melee blow started
	FIRE,  ## projectile launched (muzzle flash / bow twang)
	HIT,  ## damage dealt
	MISS,  ## projectile landed on empty ground
	CHARGE,  ## cavalry charge connected
	BRACED,  ## charge broken on set pikes, attacker took counter damage
	DIED,
	IMPACT,
	BREATH,  ## a dragon's fire line from [member from] to [member to]
	TALK,  ## squad [member source_id] says [member line] (BattleTalk); amount = bubble style
}

var type: Type
var source_id: int = -1
var source_team: int = -1
var target_id: int = -1
var from: Vector2 = Vector2.ZERO
var to: Vector2 = Vector2.ZERO
var amount: int = 0
var ranged: bool = false
var critical: bool = false  ## a HIT that was a critical hit
var source_z: float = 0.0
var target_z: float = 0.0
var projectile_kind: UnitDef.Projectile
## TALK: the line (English msgid), a serious alternative for players who switched the winks
## off, and how important the moment was (bigger bubbles win when there is no room).
var line: String = ""
var plain: String = ""
var priority: int = 0
## TALK: the line winks at the player (meta humour; hidden when the player switched it off).
var wink: bool = false


static func between(p_type: Type, source: SimUnit, target: SimUnit, p_amount: int = 0) -> SimEvent:
	var event := SimEvent.new()
	event.type = p_type
	event.amount = p_amount
	event.source_id = source.id
	event.source_z = source.z
	event.target_z = target.z
	event.projectile_kind = source.def.projectile
	event.source_team = source.team
	event.from = source.pos
	event.target_id = target.id
	event.to = target.pos
	return event


## Animation cue for a real strike on an object, not a soldier. Never uses the
## object's ID as target_id: squad and structure IDs do not share a namespace.
static func weapon_at(source: SimUnit, point: Vector2, shoot: bool) -> SimEvent:
	var event := SimEvent.new()
	event.type = Type.FIRE if shoot else Type.SWING
	event.ranged = shoot
	event.source_id = source.id
	event.source_team = source.team
	event.source_z = source.z
	event.projectile_kind = source.def.projectile if shoot else UnitDef.Projectile.NONE
	event.from = source.pos
	event.to = point
	return event


static func from_projectile(
	p_type: Type, projectile: SimProjectile, target: SimUnit, p_amount: int = 0
) -> SimEvent:
	var event := SimEvent.new()
	event.type = p_type
	event.amount = p_amount
	event.ranged = true
	event.source_id = projectile.source_id
	event.source_team = projectile.team
	event.from = projectile.origin
	event.to = projectile.target
	if target != null:
		event.target_id = target.id
		event.target_z = target.z
		event.to = target.pos
	return event
