class_name SoldierGait
extends RefCounted
## When a soldier is drawn walking. Shared by SoldierArt and MotionProbe so the meter counts
## exactly the animation switches the player sees. Pure rule over the simulated velocity.

## Moving faster than this (px/s, squared) starts or keeps the walk cycle.
const WALK_SPEED_SQ: float = 28.0
## Ticks the walk cycle keeps playing after the soldier slowed down: a soldier nudged on one
## tick and standing on the next no longer flickers between the walk and stand poses.
const HOLD_TICKS: int = 0


## Remaining walk ticks after this tick; the soldier is drawn walking while it is above 0.
static func next_hold(hold: int, velocity: Vector2) -> int:
	if velocity.length_squared() > WALK_SPEED_SQ:
		return HOLD_TICKS + 1
	return maxi(0, hold - 1)
