class_name ProjectilePool
extends RefCounted
## Recycles projectiles ("Object Pool"): sieges fire thousands, allocation churn adds up.
## Released objects are fully reset so stale data never leaks into a new shot.

var active: Array[SimProjectile] = []
var total_created: int = 0

var _free: Array[SimProjectile] = []


func acquire() -> SimProjectile:
	var projectile: SimProjectile
	if _free.is_empty():
		projectile = SimProjectile.new()
		total_created += 1
	else:
		projectile = _free.pop_back()
	active.append(projectile)
	return projectile


## Keeps projectiles for which [param keep] returns true; recycles the rest (order kept).
func retain(keep: Callable) -> void:
	var write := 0
	for projectile in active:
		if keep.call(projectile):
			active[write] = projectile
			write += 1
		else:
			projectile.reset()
			_free.append(projectile)
	active.resize(write)


func free_count() -> int:
	return _free.size()


func expire(tick: int) -> void:
	var write := 0
	for shot in active:
		if shot.arrive_tick > tick:
			active[write] = shot
			write += 1
		else:
			shot.reset()
			_free.append(shot)
	active.resize(write)
