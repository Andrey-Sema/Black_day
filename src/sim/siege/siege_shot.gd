class_name SiegeShot
extends RefCounted
## A deterministic artillery flight. Cannonballs may make one ground bounce.

enum Target { AREA, WALL, TOWER, MACHINE, RICOCHET }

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
## Soldiers' armour the shot ignores and its bonuses by target tag (from the tower profile;
## engines' shots ignore armour as before).
var pierce: float = 1.0
var bonus_vs: Dictionary[StringName, float] = {}
var shock: int = 0
## View only: which picture the flight uses (the tower or engine profile id).
var look: StringName = &""
## Snapshot of the launcher at release, not the way it is pointing on a later frame.
var weapon_side: float = 0.0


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
