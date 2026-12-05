class_name DangerMap
extends RefCounted
## How deadly each part of the field has been for the attackers (0.19.0, a playtest: a wave
## walked round the player's second wall through the one gap left, lined with traps and towers,
## and the gap became a graveyard). Cells of CELL px count the attackers fallen there in this
## battle and visible defenses still armed. FieldWorks.detour weighs a way round by it: once the way
## round costs more than breaking through, the attackers break through.

const CELL: float = 64.0
## Rebuilt this often (ticks): the dead and the traps change slowly.
const REFRESH: int = SimWorld.TICK_RATE * 2
## Danger points of an attacker fallen in a cell and of an armed trap.
const DEATH: int = 3
const TRAP: int = 12
## Px of walking one danger point is worth when a way is weighed.
const POINT_COST: float = 9.0
## Brief observation of actual nonlethal long-range hits; no extra enemy information.
const FIRE_WINDOW: int = 8 * SimWorld.TICK_RATE
const FIRE_CAP: int = 18
const FIRE_SHOT_RANGE: float = 144.0

var _cells: Dictionary[Vector2i, int] = {}
var _observed_losses: Dictionary[Vector2i, int] = {}
var _built_at: int = -REFRESH
## x: last hit tick, y: capped observed pressure. Sized by cells hit, not by projectiles.
var _fire: Dictionary[Vector2i, Vector2i] = {}
var _current_fire: Dictionary[Vector2i, int] = {}


## Recounts the dead and the traps (every REFRESH ticks).
func refresh(world: SimWorld, siege: SiegeBattle) -> void:
	if world.tick - _built_at < REFRESH:
		return
	_built_at = world.tick
	_cells.clear()
	_observed_losses.clear()
	for corpse in world.corpses:
		if corpse.team != 1 or corpse.tick < world.tick - AssaultIntel.LOSS_WINDOW:
			continue
		if not siege.fortress.open_approach(corpse.pos):
			continue
		var cell := _cell(corpse.pos)
		var losses: int = _observed_losses.get(cell, 0) + DEATH
		_observed_losses[cell] = losses
		_cells[cell] = losses
	_refresh_fire(world.tick)
	for trap: SiegeTrap in siege.traps.values():
		if trap.scouted_from_front(siege.fortress):
			_add(trap.position, TRAP)
	for trap in siege.works.traps:
		if trap.scouted_from_front(siege.fortress):
			_add(trap.position, TRAP)


## Record the location hit, even if the unit later moves. No enemy roster or source
## identity is consulted; this measures how hard our own men were hit.
func observe_fire(victim: SimUnit, damage: int, tick: int) -> void:
	var cell := _cell(victim.pos)
	var prior := _fire.get(cell, Vector2i(-FIRE_WINDOW, 0)) as Vector2i
	var left := maxi(0, prior.y - (tick - prior.x) / SimWorld.TICK_RATE)
	var points := clampi(ceili(8.0 * damage / maxi(1, victim.max_hp)), 1, 3)
	_fire[cell] = Vector2i(tick, mini(FIRE_CAP, left + points))


func _refresh_fire(tick: int) -> void:
	_current_fire.clear()
	if _fire.is_empty():
		return
	for cell: Vector2i in _fire.keys():
		var hit := _fire[cell]
		var age := tick - hit.x
		var remaining := hit.y - age / SimWorld.TICK_RATE
		if age >= FIRE_WINDOW or remaining <= 0:
			_fire.erase(cell)
			continue
		_current_fire[cell] = remaining
		_cells[cell] = _cells.get(cell, 0) + remaining


func fire_along(from: Vector2, to: Vector2) -> int:
	return _along(from, to, _current_fire)


func fire_checksum() -> int:
	if _fire.is_empty():
		return 0
	var keys := _fire.keys()
	keys.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y)
	)
	var data := PackedInt32Array()
	for cell: Vector2i in keys:
		data.append(cell.x)
		data.append(cell.y)
		data.append(_fire[cell].x)
		data.append(_fire[cell].y)
	return hash(data)


## Danger points of the cell holding [param point].
func at(point: Vector2) -> int:
	return _cells.get(_cell(point), 0)


## Danger points along the straight way from [param from] to [param to], one look a cell.
func along(from: Vector2, to: Vector2) -> int:
	return _along(from, to, _cells)


## Local infantry observes its own recent casualties and hits, not hidden traps.
func observed_along(from: Vector2, to: Vector2) -> int:
	return _along(from, to, _observed_losses) + fire_along(from, to)


static func _along(from: Vector2, to: Vector2, cells: Dictionary[Vector2i, int]) -> int:
	if cells.is_empty():
		return 0
	var steps := maxi(1, ceili(from.distance_to(to) / CELL))
	var total := 0
	for step in range(1, steps + 1):
		total += cells.get(_cell(from.lerp(to, float(step) / steps)), 0)
	return total


## The way through [param waypoint] weighed in px: its length plus its danger.
func cost(from: Vector2, waypoint: Vector2, to: Vector2) -> float:
	var length := from.distance_to(waypoint) + waypoint.distance_to(to)
	return length + (along(from, waypoint) + along(waypoint, to)) * POINT_COST


func _add(point: Vector2, points: int) -> void:
	var cell := _cell(point)
	_cells[cell] = _cells.get(cell, 0) + points


static func _cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / CELL), floori(point.y / CELL))
