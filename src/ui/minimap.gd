class_name Minimap
extends Control
## A read-only view of the field, squad anchors and the current camera rectangle.
##
## Three canvases, each redrawn on its own cadence: the map itself (ground, walls, towers,
## engines) on a simulation tick; the camera frame above it as the camera moves (every frame
## while the player pans); the squads and heroes on top on a tick or a new selection. The
## camera used to redraw the whole map (docs/performance/FRAME_GAP.md).

signal centered(point: Vector2)

## Arrows at the walls: a column on the field (red), the wall the next wave's second column will
## come to (amber), and the two of which it will choose one (hollow).
enum Arrow { COLUMN, EXPECTED, POSSIBLE }

const INSET: float = 7.0
const NO_WATER: Array[Rect2] = []
const TEAM_COLORS: Array[Color] = [Color("80aaff"), Color("ff765f")]
const ARROW_COLORS: Array[Color] = [Color("ff4634"), Color("ffc24a"), Color("ffc24a")]
const ARROW: float = 11.0

var _terrain_uv: Rect2
var _terrain := ""
var _water_areas: Array[Rect2] = []
var _towers := PackedVector2Array()
var _heroes := PackedVector2Array()
var _bounds: Rect2
var _visible: Rect2
var _points: Array[Vector2] = []
var _teams: PackedInt32Array = []
var _selected: PackedInt32Array = []
var _wall_lines: Array[Vector2] = []
var _engines: Array[Vector2] = []
## Pairs of the place on the wall and the direction out of it, and the kind of each arrow.
var _arrows := PackedVector2Array()
var _arrow_kinds := PackedInt32Array()
## Where an evacuation leads (ScriptText.exit); Vector2.INF without one.
var _exit := Vector2.INF
var _world_id: int = 0
var _world_tick: int = -1
var _squad_ids: PackedInt32Array = []
## Where each section of the castle's ring starts and ends on the map (SiegeFortress.position_on):
## the walls do not move, so a world's are worked out once, not on every tick.
var _ring_ends: Dictionary[SiegeSegment, PackedVector2Array] = {}
var _ring_world: int = 0
var _selection_ids: PackedInt32Array = []
## The camera rectangle, and the squads and heroes over it (children: drawn after the map).
var _frame := Layer.new(_draw_frame)
var _marks := Layer.new(_draw_marks)


## A see-through canvas over the whole map, drawn by [member paint].
class Layer:
	extends Control
	var paint: Callable

	func _init(painter: Callable) -> void:
		paint = painter
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		paint.call(self)


func _init() -> void:
	_frame.name = "Frame"
	_marks.name = "Marks"
	add_child(_frame)
	add_child(_marks)


func _ready() -> void:
	resized.connect(queue_redraw)


func update_map(world: SimWorld, visible_world: Rect2, ids: PackedInt32Array) -> void:
	update_view(visible_world)
	var world_id := world.get_instance_id()
	if _world_id != world_id or _world_tick != world.tick:
		_world_id = world_id
		_world_tick = world.tick
		var bounds := _bounds
		var ground := _ground_key()
		_capture_world(world)
		if _bounds != bounds:
			_frame.queue_redraw()
		if _ground_key() != ground:
			queue_redraw()
		_update_selection(ids)
	elif ids != _selection_ids:
		_update_selection(ids)


## Also used while the simulation worker owns the world; only the copied camera rectangle changes.
func update_view(visible_world: Rect2) -> void:
	if _visible != visible_world:
		_visible = visible_world
		_frame.queue_redraw()


func _capture_world(world: SimWorld) -> void:
	var bounds := world.bounds
	var siege := world.siege
	var team := int(world.attacker_controlled)
	_bounds = bounds
	_terrain = world.front.terrain if world.front != null else ""
	_water_areas = world.water.areas if world.water != null else NO_WATER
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
			if _ring_world != world.get_instance_id():
				_ring_world = world.get_instance_id()
				_ring_ends.clear()
			for section in wall.ring.pieces:
				if not section.passable():
					var ends: PackedVector2Array = _ring_ends.get(section, PackedVector2Array())
					if ends.is_empty():
						ends.append(wall.position_on(section, section.band.x))
						ends.append(wall.position_on(section, section.band.y))
						_ring_ends[section] = ends
					_wall_lines.append(ends[0])
					_wall_lines.append(ends[1])
		for machine in siege.machines:
			if machine.active():
				_engines.append(machine.pos)
	_exit = ScriptText.exit(world)
	_capture_arrows(world)
	for squad in world.squads:
		_points.append(squad.anchor)
		_teams.append(squad.team)
		_squad_ids.append(squad.id)
		if squad.team == team and squad.def.has_tag(&"hero"):
			for unit in squad.members:
				if unit.is_alive():
					_heroes.append(unit.pos)
					break


func _capture_arrows(world: SimWorld) -> void:
	_arrows.clear()
	_arrow_kinds.clear()
	if not CastleSides.known(world) or world.attacker_controlled:
		return
	var wall := world.siege.fortress
	var taken := PackedInt32Array()
	for column in SideForecast.columns(world):
		taken.append(column.side)
		_arrows.append(wall.center(column.section))
		_arrows.append(CastleSides.outward(column.side))
		_arrow_kinds.append(Arrow.COLUMN)
	var both := SideForecast.both_walls(world)
	for side in SideForecast.expected(world):
		if side not in taken:
			_arrows.append(CastleSides.middle(wall, side))
			_arrows.append(CastleSides.outward(side))
			_arrow_kinds.append(
				Arrow.EXPECTED if both or side == CastleSides.WEST else Arrow.POSSIBLE
			)


## What the map under the frame and the squads shows: it is redrawn only when this changes.
func _ground_key() -> Array:
	# Copies: the capture clears these arrays in place.
	return [
		_bounds,
		_terrain,
		_terrain_uv,
		_water_areas.duplicate(),
		_towers.duplicate(),
		_wall_lines.duplicate(),
		_engines.duplicate(),
	]


func _update_selection(ids: PackedInt32Array) -> void:
	_selection_ids = ids
	_selected.resize(_squad_ids.size())
	for i in _squad_ids.size():
		_selected[i] = int(ids.has(_squad_ids[i]))
	_marks.queue_redraw()


func _draw() -> void:
	if not _bounds.has_area():
		return
	var area := _area()
	draw_rect(Rect2(Vector2.ZERO, size), Color("262b24"))
	draw_rect(area, Color("444a34"))
	var strips := terrain_strips(_terrain_uv, area)
	var tex_size := StonewatchGround.VALLEY.get_size()
	for i in range(0, strips.size(), 2):
		var target := strips[i].abs()
		if strips[i].size.x < 0.0:
			# Mirrored about the strip's own middle: the picture reflected at its edge.
			draw_set_transform(Vector2(target.get_center().x * 2.0, 0.0), 0.0, Vector2(-1.0, 1.0))
		var source := Rect2(strips[i + 1].position * tex_size, strips[i + 1].size * tex_size)
		draw_texture_rect_region(StonewatchGround.VALLEY, target, source, Color("818572"))
		draw_set_transform(Vector2.ZERO)
	_draw_terrain()
	draw_rect(area, Color("ae9a70"), false, 1.4)
	for i in range(0, _wall_lines.size(), 2):
		draw_line(_to_map(_wall_lines[i]), _to_map(_wall_lines[i + 1]), Color("cbbda6"), 2.0)
	for point in _towers:
		draw_rect(Rect2(_to_map(point) - Vector2(2, 2), Vector2(4, 4)), Color("ffdc90"))
	for point in _engines:
		draw_circle(_to_map(point), 3.0, Color("f3a357"))


func _draw_frame(canvas: Control) -> void:
	var camera := _visible.intersection(_bounds)
	if not _bounds.has_area() or not camera.has_area():
		return
	var outline := Rect2(_to_map(camera.position), camera.size / _bounds.size * _area().size)
	canvas.draw_rect(outline, Color("d8dec5"), false, 1.5)


func _draw_marks(canvas: Control) -> void:
	if not _bounds.has_area():
		return
	for index in _points.size():
		var radius := 4.0 if _selected[index] else 2.5
		var color := TEAM_COLORS[posmod(_teams[index], TEAM_COLORS.size())]
		canvas.draw_circle(_to_map(_points[index]), radius, color)
	if _exit != Vector2.INF:
		canvas.draw_arc(_to_map(_exit), 9.0, 0.0, TAU, 24, ScriptText.ZONE, 2.5, true)
	for point in _heroes:
		HeroMarker.draw_on(canvas, _to_map(point), 5.5)
	for i in _arrow_kinds.size():
		_draw_arrow(canvas, _to_map(_arrows[2 * i]), _arrows[2 * i + 1], _arrow_kinds[i])


static func _draw_arrow(canvas: Control, wall: Vector2, out: Vector2, kind: Arrow) -> void:
	var tip := wall + out * 4.0
	var base := tip + out * ARROW
	var half := out.orthogonal() * ARROW * 0.62
	var shape := PackedVector2Array([tip, base + half, base - half])
	var line := PackedVector2Array([tip, base + half, base - half, tip])
	if kind == Arrow.POSSIBLE:
		canvas.draw_colored_polygon(shape, Color(0.0, 0.0, 0.0, 0.55))
		canvas.draw_polyline(line, ARROW_COLORS[kind], 1.6, true)
		return
	canvas.draw_colored_polygon(shape, ARROW_COLORS[kind])
	canvas.draw_polyline(line, Color.BLACK, 1.2, true)


## The part of the valley picture that lies on the map: [destination in [param area], its
## UV rect], or empty. The field can reach past the picture (the courtyard west of the wall);
## drawing the whole [param uv] would smear the picture's edge pixels across that strip.
static func terrain_part(uv: Rect2, area: Rect2) -> Array[Rect2]:
	var inside := uv.intersection(Rect2(0.0, 0.0, 1.0, 1.0))
	if not uv.has_area() or not inside.has_area():
		return []
	var start := area.position + (inside.position - uv.position) / uv.size * area.size
	return [Rect2(start, inside.size / uv.size * area.size), inside]


## The valley picture over the whole map: pairs of [destination, UV rect]. Past the
## picture's west or east edge (the field west of the wall) it goes on reflected, as a mirror
## repeat would: a destination with a negative width is drawn flipped, spanning
## [code]end.x .. position.x[/code].
static func terrain_strips(uv: Rect2, area: Rect2) -> Array[Rect2]:
	var strips := terrain_part(uv, area)
	if strips.is_empty() or strips[0].size.x < 1.0:
		return strips  # a sliver of picture would take a thousand strips
	var dest := strips[0]
	var inside := strips[1]
	var px_per_uv := area.size.x / uv.size.x
	for side: float in [-1.0, 1.0]:
		var edge := dest.position.x if side < 0.0 else dest.end.x
		var limit := area.position.x if side < 0.0 else area.end.x
		var flipped := true
		while (limit - edge) * side > 0.01:
			var width := minf((limit - edge) * side, dest.size.x)
			var span := width / px_per_uv
			# A flipped strip next to an edge shows the columns at that edge.
			var near_start := (side < 0.0) == flipped
			var from := inside.position.x if near_start else inside.end.x - span
			var target := Rect2(
				minf(edge, edge + side * width), dest.position.y, width, dest.size.y
			)
			if flipped:
				target = Rect2(target.end.x, target.position.y, -width, target.size.y)
			strips.append(target)
			strips.append(Rect2(from, inside.position.y, span, inside.size.y))
			edge += side * width
			flipped = not flipped
	return strips


func _draw_terrain() -> void:
	var water := Color("518d8a")
	var shape := FrontArt.layout_for(_terrain, _bounds)
	for area in _water_areas:
		_draw_zone(area.position, area.end, water)
	if _terrain == "pass":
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
