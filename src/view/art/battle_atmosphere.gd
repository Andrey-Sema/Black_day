class_name BattleAtmosphere
extends Node2D
## Grades the world under the HUD and telegraphs, with weather anchored to the battlefield.

enum Mood { CLEAR, NIGHT, FOG, RAIN, WINTER, WIND }

const SURFACE := preload("res://src/view/art/battle_atmosphere.gdshader")

var _surface := ShaderMaterial.new()
var _area: Rect2


func _ready() -> void:
	z_as_relative = false
	z_index = 2
	_surface.shader = SURFACE
	material = _surface
	hide()


func render(camera: Rect2, world: SimWorld, time: float) -> void:
	var mood := mood_for(world)
	visible = mood != Mood.CLEAR
	if not visible:
		return
	_surface.set_shader_parameter("mood", int(mood))
	_surface.set_shader_parameter("battle_seconds", time / SimWorld.TICK_RATE)
	var gate := BattleSpace.project(world.bounds.get_center())
	var keep := gate - Vector2(300, 0)
	if world.siege != null:
		var wall := world.siege.fortress
		gate = BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
		keep = Vector2(world.siege.objective_x - 29, gate.y + 18)
	_surface.set_shader_parameter("gate", gate)
	_surface.set_shader_parameter("keep", keep)
	var west := west_entrances(world.siege) if mood == Mood.NIGHT else Vector3.ZERO
	_surface.set_shader_parameter("west_gate", west)
	var doors := PackedVector2Array()
	if mood == Mood.NIGHT and world.siege != null:
		doors = CourtTown.lamps(world.siege, not world.attacker_controlled)
	_surface.set_shader_parameter("home_count", doors.size())
	doors.resize(CourtTown.HOMES)
	_surface.set_shader_parameter("homes", doors)
	var cover := camera.grow(28)
	if not _area.is_equal_approx(cover):
		_area = cover
		queue_redraw()


## Rear gate lights use the actual gate openings; absent lights have nonpositive y.
static func west_entrances(siege: SiegeBattle) -> Vector3:
	if siege == null or not siege.fortress.west_field:
		return Vector3.ZERO
	var wall := siege.fortress
	var gates := Vector3(wall.ring.rear_x, 0.0, 0.0)
	var rear: Array[SiegeSegment] = []
	for piece in wall.ring.rear_sections():
		if piece.gate:
			rear.append(piece)
	if rear.is_empty():
		return gates
	# The shader lights two: a castle's northmost and southmost gates.
	if rear[0].hp > 0:
		gates.y = BattleSpace.project(wall.center(rear[0])).y
	if rear.size() > 1 and rear[-1].hp > 0:
		gates.z = BattleSpace.project(wall.center(rear[-1])).y
	return gates


static func mood_for(world: SimWorld) -> Mood:
	if world.siege != null and world.siege.phase == SiegeBattle.Phase.NIGHT:
		return Mood.NIGHT
	if world.commander != null:
		if world.commander.raid:
			return Mood.NIGHT
		if world.commander.camp != null and world.commander.camp.in_truce():
			return Mood.NIGHT
	if world.front == null:
		return Mood.CLEAR
	match world.front.weather:
		"night":
			return Mood.NIGHT
		"fog":
			return Mood.FOG
		"rain":
			return Mood.RAIN
		"winter":
			return Mood.WINTER
		"wind":
			return Mood.WIND
	return Mood.CLEAR


static func lamplight(canvas: Node2D, world: SimWorld, time: float) -> void:
	if world.siege == null or mood_for(world) != Mood.NIGHT:
		return
	var wall := world.siege.fortress
	var entrance := wall.segments[wall.gate_index]
	var foot := BattleSpace.project(wall.center(entrance))
	if entrance.hp > 0:
		_gate_lamps(canvas, foot, time, 1.0)
	var rear := west_entrances(world.siege)
	for y: float in [rear.y, rear.z]:
		if y > 0.0:
			_gate_lamps(canvas, Vector2(rear.x, y), time, -1.0)
	for door in CourtTown.lamps(world.siege, not world.attacker_controlled):
		_lamp(canvas, door, time + door.x)
	var keep := Vector2(world.siege.objective_x - 35, foot.y)
	_lamp(canvas, keep + Vector2(-37, -36), time + 8.4)
	_lamp(canvas, keep + Vector2(38, -36), time + 2.2)


static func _gate_lamps(canvas: Node2D, foot: Vector2, time: float, outward: float) -> void:
	_lamp(canvas, foot + Vector2(32.0 * outward, -42.0), time)
	_lamp(canvas, foot + Vector2(32.0 * outward, 23.0), time + 3.6)


static func _lamp(canvas: Node2D, at: Vector2, time: float) -> void:
	var flicker := sin(time * .82) * sin(time * .39)
	for shell in range(3, 0, -1):
		canvas.draw_circle(at, 4.3 * shell + flicker, Color(1.0, 0.51, 0.20, 0.068), true, -1, true)
	canvas.draw_line(at + Vector2(0, 7), at + Vector2(0, 2), Color("534236"), 2.5, true)
	canvas.draw_circle(at, 2.3 + flicker * .5, Color("f4b859"), true, -1, true)
	canvas.draw_circle(at + Vector2(0, -1.8), 1.2, Color("fff0bd"), true, -1, true)


func _draw() -> void:
	draw_rect(_area, Color.WHITE)
