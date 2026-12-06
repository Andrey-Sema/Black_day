class_name Minimap
extends Control
## A read-only view of the field, squad anchors and the current camera rectangle.

signal centered(point: Vector2)

const INSET: float = 7.0
const TEAM_COLORS: Array[Color] = [Color("80aaff"), Color("ff765f")]

var _terrain_uv: Rect2
var _terrain := ""
var _towers := PackedVector2Array()
var _heroes := PackedVector2Array()
var _bounds: Rect2
var _visible: Rect2
var _points: Array[Vector2] = []
var _teams: PackedInt32Array = []
var _selected: PackedInt32Array = []
var _wall_lines: Array[Vector2] = []
var _engines: Array[Vector2] = []
var _world_id: int = 0
var _world_tick: int = -1
var _squad_ids: PackedInt32Array = []
var _selection_ids: PackedInt32Array = []


func _ready() -> void:
	resized.connect(queue_redraw)


func update_map(world: SimWorld, visible_world: Rect2, ids: PackedInt32Array) -> void:
	update_view(visible_world)
	var world_id := world.get_instance_id()
	if _world_id != world_id or _world_tick != world.tick:
		_world_id = world_id
		_world_tick = world.tick
		_capture_world(world)
		_update_selection(ids)
	elif ids != _selection_ids:
		_update_selection(ids)


## Also used while the simulation worker owns the world; only the copied camera rectangle changes.
func update_view(visible_world: Rect2) -> void:
	if _visible != visible_world:
		_visible = visible_world
		queue_redraw()


func _capture_world(world: SimWorld) -> void:
	var bounds := world.bounds
	var siege := world.siege
	var team := int(world.attacker_controlled)
	_bounds = bounds
	_terrain = world.front.terrain if world.front != null else ""
	_points.clear()
	_teams.clear()
	_squad_ids.clear()
	_wall_lines.clear()
	_engines.clear()
	_towers.clear()
	_heroes.clear()
	_terrain_uv = Rect2()
	if siege != null:
		var wall := siege.fortress
		var projected := BattleSpace.PROJECTION * bounds
		var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
		var extent := projected.size + Vector2(380, 300)
		if wall.west_field:
			extent.x = siege.catalog.march_field().size.x + 380.0
		_terrain_uv = Rect2(
			(projected.position - gate) / extent + Vector2(0.275, 0.5), projected.size / extent
		)
		for entry: SiegeTower in siege.towers.values():
			if entry.hp > 0:
				_towers.append(entry.point(wall))
		for section in wall.segments:
			if not section.passable():
				_wall_lines.append(Vector2(wall.x, section.band.x))
				_wall_lines.append(Vector2(wall.x, section.band.y))
		if wall.west_field:
			for section in wall.ring.pieces:
				if not section.passable():
					_wall_lines.append(wall.position_on(section, section.band.x))
					_wall_lines.append(wall.position_on(section, section.band.y))
		for machine in siege.machines:
			if machine.active():
				_engines.append(machine.pos)
	for squad in world.squads:
		_points.append(squad.anchor)
		_teams.append(squad.team)
		_squad_ids.append(squad.id)
		if squad.team == team and squad.def.has_tag(&"hero"):
			for unit in squad.members:
				if unit.is_alive():
					_heroes.append(unit.pos)
					break


func _update_selection(ids: PackedInt32Array) -> void:
	_selection_ids = ids
	_selected.resize(_squad_ids.size())
	for i in _squad_ids.size():
		_selected[i] = int(ids.has(_squad_ids[i]))
	queue_redraw()


func _draw() -> void:
	if not _bounds.has_area():
		return
	var area := _area()
	draw_rect(Rect2(Vector2.ZERO, size), Color("262b24"))
	draw_rect(area, Color("444a34"))
	if _terrain_uv.has_area():
		var tex_size := StonewatchGround.VALLEY.get_size()
		draw_texture_rect_region(
			StonewatchGround.VALLEY,
			area,
			Rect2(_terrain_uv.position * tex_size, _terrain_uv.size * tex_size),
			Color("818572")
		)
	_draw_terrain()
	draw_rect(area, Color("ae9a70"), false, 1.4)
	for i in range(0, _wall_lines.size(), 2):
		draw_line(_to_map(_wall_lines[i]), _to_map(_wall_lines[i + 1]), Color("cbbda6"), 2.0)
	for point in _towers:
		draw_rect(Rect2(_to_map(point) - Vector2(2, 2), Vector2(4, 4)), Color("ffdc90"))
	for point in _engines:
		draw_circle(_to_map(point), 3.0, Color("f3a357"))
	var camera := _visible.intersection(_bounds)
	if camera.has_area():
		var outline := Rect2(_to_map(camera.position), camera.size / _bounds.size * area.size)
		draw_rect(outline, Color("d8dec5"), false, 1.5)
	for index in _points.size():
		var radius := 4.0 if _selected[index] else 2.5
		var color := TEAM_COLORS[posmod(_teams[index], TEAM_COLORS.size())]
		draw_circle(_to_map(_points[index]), radius, color)

	for point in _heroes:
		HeroMarker.draw_on(self, _to_map(point), 5.5)


func _draw_terrain() -> void:
	var water := Color("518d8a")
	var shape := FrontArt.layout_for(_terrain, _bounds)
	if _terrain == "ford":
		var left := shape.y - shape.z
		var right := shape.y + shape.z
		var crossing := shape.w / BattleSpace.DEPTH
		var mid := _bounds.get_center().y
		_draw_zone(Vector2(left, _bounds.position.y), Vector2(right, mid - crossing), water)
		_draw_zone(Vector2(left, mid + crossing), Vector2(right, _bounds.end.y), water)
	elif _terrain == "port":
		_draw_zone(Vector2(shape.y, shape.z / BattleSpace.DEPTH), _bounds.end, water)
	elif _terrain == "pass":
		var upper := Vector2(shape.y, (shape.z - shape.w) / BattleSpace.DEPTH)
		var lower := Vector2(shape.y, (shape.z + shape.w) / BattleSpace.DEPTH)
		var stone := Color("7a7463")
		_draw_zone(Vector2(shape.y, _bounds.position.y), Vector2(_bounds.end.x, upper.y), stone)
		_draw_zone(lower, _bounds.end, stone)


func _draw_zone(from: Vector2, to: Vector2, tint: Color) -> void:
	var clipped := Rect2(from, to - from).intersection(_bounds)
	if clipped.has_area():
		var corner := _to_map(clipped.position)
		draw_rect(Rect2(corner, _to_map(clipped.end) - corner), tint)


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
