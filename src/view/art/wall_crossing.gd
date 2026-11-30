class_name WallCrossing
extends RefCounted
## The simulation moves a squad onto or off the wall walk in one tick (SiegeBattle.mount and
## dismount). Drawn that way, whole squads teleported over the wall. This view-only tracker
## notices such jumps and draws each soldier climbing along an arc instead, one after another
## by formation slot, so a squad visibly files up the ladder or drops down inside.

## A drawn move longer than this in one frame is a jump, not a step (px on screen).
const JUMP: float = 48.0
## Climb length and the delay between consecutive soldiers (ticks).
const CLIMB_TICKS: float = 9.0
const STAGGER_TICKS: float = 0.7
const MAX_STAGGER_SLOTS: int = 14
## How high the arc rises above the higher end point (px).
const LIFT: float = 26.0

var _last: Dictionary[int, Vector2] = {}
var _climbs: Dictionary[int, Climb] = {}


class Climb:
	extends RefCounted
	var from: Vector2
	var start: float

	func _init(p_from: Vector2, p_start: float) -> void:
		from = p_from
		start = p_start


func reset() -> void:
	_last.clear()
	_climbs.clear()


## Where to draw soldier [param id] (formation slot [param slot]) whose simulated screen
## position is [param target] at time [param now] (ticks, with the interpolation fraction).
func place(id: int, slot: int, target: Vector2, now: float) -> Vector2:
	var last: Vector2 = _last.get(id, target)
	_last[id] = target
	if last.distance_to(target) > JUMP:
		var from := position_of(id, last, now)
		var delay := float(slot % MAX_STAGGER_SLOTS) * STAGGER_TICKS
		_climbs[id] = Climb.new(from, now + delay)
	return position_of(id, target, now)


## The drawn position of soldier [param id] heading for [param target].
func position_of(id: int, target: Vector2, now: float) -> Vector2:
	var climb: Climb = _climbs.get(id)
	if climb == null:
		return target
	var t := (now - climb.start) / CLIMB_TICKS
	if t >= 1.0:
		_climbs.erase(id)
		return target
	if t <= 0.0:
		return climb.from
	var eased := t * t * (3.0 - 2.0 * t)
	var peak := (climb.from + target) * 0.5
	peak.y = minf(climb.from.y, target.y) - LIFT
	return climb.from.lerp(peak, eased).lerp(peak.lerp(target, eased), eased)


func climbing(id: int) -> bool:
	return _climbs.has(id)


## Forgets soldiers that are no longer drawn (dead or culled).
func prune(drawn: Dictionary[int, Vector2]) -> void:
	for id: int in _last.keys():
		if not drawn.has(id):
			_last.erase(id)
			_climbs.erase(id)
