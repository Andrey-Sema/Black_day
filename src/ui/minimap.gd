class_name Minimap
extends Control
## A read-only view of the field, squad anchors and the current camera rectangle.

signal centered(point: Vector2)

const INSET: float = 7.0
const TEAM_COLORS: Array[Color] = [Color("80aaff"), Color("ff765f")]

var _bounds: Rect2
var _visible: Rect2
var _points: Array[Vector2] = []
var _teams: PackedInt32Array = []
var _selected: PackedInt32Array = []


func update_map(
	bounds: Rect2, squads: Array[SimSquad], visible_world: Rect2, ids: PackedInt32Array
) -> void:
	_bounds = bounds
	_visible = visible_world
	_points.clear()
	_teams.clear()
	_selected.clear()
	for squad in squads:
		_points.append(squad.anchor)
		_teams.append(squad.team)
		_selected.append(int(ids.has(squad.id)))
	queue_redraw()


func _draw() -> void:
	if not _bounds.has_area():
		return
	var area := _area()
	draw_rect(Rect2(Vector2.ZERO, size), Color("172028"))
	draw_rect(area, Color("313d2e"))
	var camera := _visible.intersection(_bounds)
	if camera.has_area():
		var outline := Rect2(_to_map(camera.position), camera.size / _bounds.size * area.size)
		draw_rect(outline, Color("d8dec5"), false, 1.5)
	for index in _points.size():
		var radius := 4.0 if _selected[index] else 2.5
		var color := TEAM_COLORS[posmod(_teams[index], TEAM_COLORS.size())]
		draw_circle(_to_map(_points[index]), radius, color)


func _gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouseButton
	if mouse == null or not mouse.pressed or mouse.button_index != MOUSE_BUTTON_LEFT:
		return
	if not _bounds.has_area():
		return
	var area := _area()
	var ratio := ((mouse.position - area.position) / area.size).clamp(Vector2.ZERO, Vector2.ONE)
	centered.emit(_bounds.position + ratio * _bounds.size)
	accept_event()


func _area() -> Rect2:
	return Rect2(Vector2.ONE * INSET, (size - Vector2.ONE * INSET * 2.0).max(Vector2.ONE))


func _to_map(point: Vector2) -> Vector2:
	var area := _area()
	return area.position + (point - _bounds.position) / _bounds.size * area.size
