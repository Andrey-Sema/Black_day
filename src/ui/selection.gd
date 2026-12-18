class_name Selection
extends RefCounted
## Local squad selection, screen-space picking and control groups for one team.

const GROUP_DOUBLE_PRESS_MS: int = 350

var _team: int
var _selected: Dictionary[int, bool] = {}
var _groups: Dictionary[int, PackedInt32Array] = {}
var _last_group: int = 0
var _last_group_at: int = 0


func _init(team: int) -> void:
	_team = team


func has(squad_id: int) -> bool:
	return _selected.has(squad_id)


func is_empty() -> bool:
	return _selected.is_empty()


func ids() -> PackedInt32Array:
	return PackedInt32Array(_selected.keys())


func clear() -> void:
	_selected.clear()
	_groups.clear()
	_last_group = 0


func select_rect(
	units: Array[SimUnit], rect: Rect2, projection: Transform2D, alpha: float, toggle: bool
) -> void:
	var hits := _squads_in_rect(units, rect, projection, alpha)
	_replace_or_toggle(hits, toggle)


func select_at(
	units: Array[SimUnit],
	point: Vector2,
	visible: Rect2,
	projection: Transform2D,
	alpha: float,
	toggle: bool,
	same_type: bool
) -> void:
	var unit := unit_at(units, point, projection, alpha, _team, true)
	if unit == null:
		_replace_or_toggle(PackedInt32Array(), toggle)
	elif same_type:
		var hits := _squads_in_rect(units, visible, projection, alpha, unit.def.id)
		if toggle:
			# The first Shift-click already toggled the clicked squad. Apply its state to the type.
			var add := has(unit.squad_id)
			for id in hits:
				_set_selected(id, add)
		else:
			_replace_or_toggle(hits, false)
		_last_group = 0
	else:
		_replace_or_toggle(PackedInt32Array([unit.squad_id]), toggle)


## Replaces the selection with [param squad_ids].
func select_ids(squad_ids: PackedInt32Array) -> void:
	_replace_or_toggle(squad_ids, false)


func assign_group(group: int) -> void:
	_groups[group] = ids()
	_last_group = 0


## Returns true when a second consecutive press should focus the recalled group.
func recall_group(group: int, pressed_at: int) -> bool:
	var group_ids: PackedInt32Array = _groups.get(group, PackedInt32Array())
	if group_ids.is_empty():
		_last_group = 0
		return false
	var focus := _last_group == group and pressed_at - _last_group_at <= GROUP_DOUBLE_PRESS_MS
	_replace_or_toggle(group_ids, false)
	if not focus:
		_last_group = group
		_last_group_at = pressed_at
	return focus


func prune(world: SimWorld) -> void:
	for id: int in _selected.keys():
		var squad := world.get_squad(id)
		if squad == null or squad.autonomous_guard:
			_selected.erase(id)
	for group: int in _groups.keys():
		var group_ids := _groups[group]
		for index in range(group_ids.size() - 1, -1, -1):
			var squad := world.get_squad(group_ids[index])
			if squad == null or squad.autonomous_guard:
				group_ids.remove_at(index)
		if group_ids.is_empty():
			_groups.erase(group)
		else:
			_groups[group] = group_ids


func _replace_or_toggle(hits: PackedInt32Array, toggle: bool) -> void:
	_last_group = 0
	if not toggle:
		_selected.clear()
	for id in hits:
		_set_selected(id, not toggle or not has(id))


func _set_selected(id: int, add: bool) -> void:
	if add:
		_selected[id] = true
	else:
		_selected.erase(id)


static func unit_at(
	units: Array[SimUnit],
	point: Vector2,
	projection: Transform2D,
	alpha: float,
	team: int,
	selectable_only: bool = false
) -> SimUnit:
	var closest: SimUnit
	var closest_distance := INF
	var upright := _upright(projection)
	for unit in units:
		if unit.team != team or (selectable_only and not unit.player_selectable):
			continue
		# Cheap test on the box's half-width first (padded a pixel, so rounding at the box
		# edge cannot differ): the hover hint picks every frame, far from nearly every soldier.
		var reach := maxf(unit.def.radius * 1.2, BattleSpace.MIN_HALF_WIDTH) + 1.0
		if upright and absf(point.x - lerpf(unit.prev_pos.x, unit.pos.x, alpha)) > reach + 1.0:
			continue
		var foot := _foot(unit, projection, alpha)
		if absf(point.x - foot.x) > reach:
			continue
		var body := BattleSpace.body_rect(unit, foot)
		if not body.has_point(point):
			continue
		var distance := point.distance_squared_to(body.get_center())
		if distance < closest_distance:
			closest = unit
			closest_distance = distance
	return closest


## [method unit_at] for both sides in one pass (the hover hint picks every frame): the closest
## soldier of [param team] at [param point] and the closest of the other side (or nulls).
static func units_at(
	units: Array[SimUnit], point: Vector2, projection: Transform2D, alpha: float, team: int
) -> Array[SimUnit]:
	var closest: Array[SimUnit] = [null, null]
	var distances := PackedFloat64Array([INF, INF])
	var upright := _upright(projection)
	for unit in units:
		var side := 0 if unit.team == team else 1
		if side == 1 and unit.team != 1 - team:
			continue
		var reach := maxf(unit.def.radius * 1.2, BattleSpace.MIN_HALF_WIDTH) + 1.0
		if upright and absf(point.x - lerpf(unit.prev_pos.x, unit.pos.x, alpha)) > reach + 1.0:
			continue
		var foot := _foot(unit, projection, alpha)
		if absf(point.x - foot.x) > reach:
			continue
		var body := BattleSpace.body_rect(unit, foot)
		if not body.has_point(point):
			continue
		var distance := point.distance_squared_to(body.get_center())
		if distance < distances[side]:
			closest[side] = unit
			distances[side] = distance
	return closest


## Whether [param projection] keeps a field point's x on screen (BattleSpace.PROJECTION): then a
## soldier's x alone, before its box, tells it is out of reach (with a pixel more for rounding).
static func _upright(projection: Transform2D) -> bool:
	return projection.x == Vector2.RIGHT and projection.y.x == 0.0 and projection.origin.x == 0.0


## Where [param unit] is drawn on screen (see BattleSpace.body_rect).
static func _body(unit: SimUnit, projection: Transform2D, alpha: float) -> Rect2:
	return BattleSpace.body_rect(unit, _foot(unit, projection, alpha))


static func _foot(unit: SimUnit, projection: Transform2D, alpha: float) -> Vector2:
	return (
		projection * unit.prev_pos.lerp(unit.pos, alpha) - Vector2(0.0, unit.z * BattleSpace.HEIGHT)
	)


func _squads_in_rect(
	units: Array[SimUnit],
	rect: Rect2,
	projection: Transform2D,
	alpha: float,
	unit_type: StringName = &""
) -> PackedInt32Array:
	var hits: Dictionary[int, bool] = {}
	for unit in units:
		if unit.team != _team or not unit.player_selectable or hits.has(unit.squad_id):
			continue
		if unit_type != &"" and unit.def.id != unit_type:
			continue
		if rect.intersects(_body(unit, projection, alpha), true):
			hits[unit.squad_id] = true
	return PackedInt32Array(hits.keys())
