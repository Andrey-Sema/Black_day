class_name SimSquad
extends RefCounted
## A squad: the unit you hire, select and command (Total War style). Members keep slots in
## ranks around [member anchor] (centre of the front rank) facing [member facing].
## When members die the remaining ones close ranks: slots are assigned by list index.

enum Order { NONE, MOVE }
enum Mode { ADVANCE, ENGAGE, HOLD, BRACE, RETREAT }

const SPACING_FACTOR: float = 2.4  ## distance between files/ranks in body radii

var id: int
var team: int
var def: UnitDef
var members: Array[SimUnit] = []
var anchor: Vector2
var prev_anchor: Vector2
var facing: Vector2  ## unit vector, the direction the front rank looks at
var order: Order = Order.NONE
var order_point: Vector2 = Vector2.ZERO
var order_facing: Vector2 = Vector2.RIGHT
var mode: Mode = Mode.ADVANCE
var target_squad_id: int = -1
var retarget_phase: int = 0

# Formation cache, rebuilt by refresh_formation() whenever facing or membership changes.
# slot_position() is called for every soldier every tick, so it must stay cheap.
var _files: int = 1
var _right: Vector2 = Vector2.DOWN
var _spacing: float = 1.0


func _init(p_id: int, p_team: int, p_def: UnitDef, p_anchor: Vector2, p_facing: Vector2) -> void:
	id = p_id
	team = p_team
	def = p_def
	anchor = p_anchor
	prev_anchor = p_anchor
	facing = p_facing.normalized()


func is_alive() -> bool:
	return not members.is_empty()


func spacing() -> float:
	return def.radius * SPACING_FACTOR


func files() -> int:
	return maxi(1, ceili(float(members.size()) / float(maxi(1, def.ranks))))


func width() -> float:
	return float(files()) * spacing()


## Must be called after changing [member facing] or [member members].
func refresh_formation() -> void:
	_files = files()
	_right = Vector2(-facing.y, facing.x)
	_spacing = spacing()


func formation_cache_valid() -> bool:
	return _files == files() and _right.is_equal_approx(Vector2(-facing.y, facing.x))


## World position of the slot with [param index] in the current (possibly thinned) formation.
func slot_position(index: int) -> Vector2:
	var rank := index / _files
	var file := index % _files
	var lateral := (float(file) - float(_files - 1) * 0.5) * _spacing
	return anchor + _right * lateral - facing * (float(rank) * _spacing)


## Average distance of members to their slots: how scattered the formation is.
func cohesion_error() -> float:
	if members.is_empty():
		return 0.0
	var total := 0.0
	for i in members.size():
		total += members[i].pos.distance_to(slot_position(i))
	return total / float(members.size())


func anchor_velocity(tick_rate: int) -> Vector2:
	return (anchor - prev_anchor) * float(tick_rate)
