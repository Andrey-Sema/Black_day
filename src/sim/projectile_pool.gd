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
	var still_active: Array[SimProjectile] = []
	for projectile in active:
		if keep.call(projectile):
			still_active.append(projectile)
		else:
			projectile.reset()
			_free.append(projectile)
	active = still_active


func free_count() -> int:
	return _free.size()
