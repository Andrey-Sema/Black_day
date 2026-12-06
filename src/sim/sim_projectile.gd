class_name SimProjectile
extends RefCounted
## An arrow, bolt or bullet in flight. Its path is analytic (computed from launch data), so
## there is no per-tick accumulation error. It lands at [member target] on [member arrive_tick]
## and hits whoever is there at that moment — or nobody.
## Instances are recycled by ProjectilePool: reset() must clear every field.

const SHOULDER_HEIGHT: float = 30.0

var id: int = -1
var kind: UnitDef.Projectile = UnitDef.Projectile.NONE
var team: int = -1
var source_id: int = -1
var shooter_def: UnitDef = null  ## stats used for damage, valid even if the shooter died
var origin: Vector2 = Vector2.ZERO
var target: Vector2 = Vector2.ZERO
var arc_height: float = 0.0
var origin_height: float = 0.0
var target_height: float = 0.0
var launch_tick: int = 0
var arrive_tick: int = 0
## Crit chance (percent) the shot carries before the victim is known (CriticalHits.aim_chance).
var crit_aim: int = 0
## The shooter's drill (SquadDrill): damage percent and flat damage the shot carries.
var drill_percent: int = 0
var drill_flat: int = 0
var school_shot_percent: int = 0
var school_kill_gold: int = 0


func setup(
	p_id: int, shooter: SimUnit, p_target: Vector2, p_launch_tick: int, p_flight_ticks: int
) -> void:
	id = p_id
	kind = shooter.def.projectile
	team = shooter.team
	source_id = shooter.id
	shooter_def = shooter.def
	drill_percent = 0
	drill_flat = 0
	school_shot_percent = 0
	school_kill_gold = 0
	origin = shooter.pos
	origin_height = shooter.z
	target = p_target
	launch_tick = p_launch_tick
	arrive_tick = p_launch_tick + p_flight_ticks
	arc_height = origin.distance_to(target) * arc_factor(kind)


func reset() -> void:
	id = -1
	kind = UnitDef.Projectile.NONE
	team = -1
	source_id = -1
	shooter_def = null
	crit_aim = 0
	drill_percent = 0
	drill_flat = 0
	school_shot_percent = 0
	school_kill_gold = 0
	origin = Vector2.ZERO
	target = Vector2.ZERO
	arc_height = 0.0
	origin_height = 0.0
	target_height = 0.0
	launch_tick = 0
	arrive_tick = 0


static func arc_factor(p_kind: UnitDef.Projectile) -> float:
	match p_kind:
		UnitDef.Projectile.ARROW:
			return 0.3
		UnitDef.Projectile.BOLT:
			return 0.1
	return 0.0


## Flight progress 0..1 at fractional time [param t] (tick + render alpha).
func progress_at(t: float) -> float:
	var duration := float(arrive_tick - launch_tick)
	return clampf((t - float(launch_tick)) / duration, 0.0, 1.0)


func position_at(t: float) -> Vector2:
	return origin.lerp(target, progress_at(t))


func height_at(t: float) -> float:
	var s := progress_at(t)
	return (
		lerpf(SHOULDER_HEIGHT + origin_height, target_height, s) + arc_height * 4.0 * s * (1.0 - s)
	)


func checksum_target() -> int:
	var x := roundi(target.x * 100.0)
	if school_shot_percent > 0 or school_kill_gold > 0:
		return hash([x, school_shot_percent, school_kill_gold])
	return x
