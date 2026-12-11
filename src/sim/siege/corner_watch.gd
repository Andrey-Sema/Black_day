class_name CornerWatch
extends RefCounted
## The castle's corner towers shoot (0.26.0): each standing corner of the ring holds
## siege.json corner_archers archers who fire actual archer shots out of the tower's windows
## without spawning soldiers, as the keep's battlements do (KeepDefense). Their reach is a ground
## archer's own: no wall or tower bonus. A corner falls silent once a curtain beside it is
## breached or captured.

const SHOOTER: StringName = &"archer"

## Between the windows of one face: across it (px) and up it (px), for each archer in turn.
const WINDOW_SPREAD: float = 11.0
const WINDOW_STEP: float = 14.0

## Ticks of each corner's last volley (-1: none yet) and where it went (field px).
var fired_at: PackedInt32Array = [-1, -1, -1, -1]
var aims: PackedVector2Array = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var archers: int
## Ticks between an archer's shots (the archer's own attack interval).
var interval: int
var _height: float
var _window: float
var _def: UnitDef
var _emitters: Array[SimUnit] = []
var _ready: PackedInt32Array = [0, 0, 0, 0]
var _targets: Array[SimUnit] = []


func _init(world: SimWorld) -> void:
	var catalog := world.db.siege
	archers = roundi(catalog.number("corner_archers"))
	_height = catalog.number("corner_archer_height")
	_window = catalog.number("corner_window_reach")
	_def = world.db.get_unit(SHOOTER)
	interval = _def.attack_interval_ticks
	for index in 4:
		# A private attack origin, never in the world, target grid, pick list or cap.
		var emitter := SimUnit.new(-1, _def, 0, Vector2.ZERO)
		emitter.z = _height
		_emitters.append(emitter)


## Only a ring castle the player defends has archers in its corners (not one he storms).
static func serves(world: SimWorld, siege: SiegeBattle) -> bool:
	return siege.fortress.ring != null and world.assault_player == null


## Each corner with archers and a target in reach looses a volley once per archer interval.
func fire(world: SimWorld, siege: SiegeBattle) -> void:
	var wall := siege.fortress
	if wall.ring == null or archers <= 0:
		return
	for index in mini(4, wall.ring.corners.size()):
		if world.tick < _ready[index]:
			continue
		var corner := wall.ring.corners[index]
		if not manned(wall, corner):
			_ready[index] = world.tick + SquadAI.RETARGET_PERIOD
			continue
		var emitter := _emitters[index]
		emitter.pos = corner
		emitter.z = _height
		var target := _target(world, emitter)
		if target == null:
			_ready[index] = world.tick + SquadAI.RETARGET_PERIOD
			continue
		var launched := false
		var out := (target.pos - corner).normalized()
		for shot in archers:
			# Each archer looses from his own window on the face turned to the target.
			var side := float(shot % 3 - 1)
			emitter.pos = corner + out * _window + out.orthogonal() * side * WINDOW_SPREAD
			emitter.z = _height - float(shot % 2) * WINDOW_STEP
			launched = Combat.fire(world, emitter, target) or launched
		if launched:
			fired_at[index] = world.tick
			aims[index] = target.pos
		_ready[index] = world.tick + interval


## A corner is manned while a curtain beside it stands and neither is held by the enemy.
static func manned(wall: SiegeFortress, corner: Vector2) -> bool:
	if is_equal_approx(corner.x, wall.x):
		var front := wall.section_at(corner.y)
		if front.hp > 0 and not front.captured and not front.dismantled:
			return true
	var joint := corner + Vector2(0.0, signf(wall.bounds.get_center().y - corner.y))
	for piece: SiegeSegment in wall.ring.pieces:
		if piece.captured or piece.dismantled or piece.hp <= 0:
			continue
		if wall.ring.rect(piece).has_point(joint):
			return true
	return false


## A corner still stands (drawn) while a curtain beside it does, captured or not.
static func stands(wall: SiegeFortress, corner: Vector2) -> bool:
	if is_equal_approx(corner.x, wall.x) and wall.section_at(corner.y).hp > 0:
		return true
	# At the boundary of a vertical band, Rect2 excludes its far endpoint. Sample slightly
	# toward the attached rear section so a standing return is not mistaken for a breach.
	var joint := corner + Vector2(0.0, signf(wall.bounds.get_center().y - corner.y))
	for piece: SiegeSegment in wall.ring.pieces:
		if piece.hp > 0 and wall.ring.rect(piece).has_point(joint):
			return true
	return false


func _target(world: SimWorld, emitter: SimUnit) -> SimUnit:
	_targets.clear()
	var reach := emitter.def.attack_range
	world.grid.query_opponents(
		emitter.pos, reach + emitter.def.radius + world.max_body_radius, 0, _targets
	)
	var best: SimUnit
	var distance := reach
	for target in _targets:
		if target.team == 0 or not target.is_alive():
			continue
		var gap := CombatRules.gap_between(
			emitter.pos, emitter.def.radius, target.pos, target.def.radius
		)
		if gap <= distance and (best == null or gap < distance or target.id < best.id):
			best = target
			distance = gap
	return best


func checksum() -> int:
	return hash([_ready, fired_at])
