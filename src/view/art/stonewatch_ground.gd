class_name StonewatchGround
extends Node2D
## Gate-centred illustrated valley. Wind follows the same clock as the troops.

const VALLEY := preload("res://assets/art/terrain/march/valley.png")
const SURFACE := preload("res://src/view/art/stonewatch_ground.gdshader")
const WEATHER := {
	"winter": Color(0.81, 0.88, 0.93, 0.32),
	"night": Color(0.09, 0.14, 0.30, 0.47),
	"fog": Color(0.68, 0.72, 0.68, 0.26),
	"rain": Color(0.27, 0.41, 0.48, 0.26),
}

var _surface := ShaderMaterial.new()
var _area: Rect2
var _siege: SiegeBattle
var _weather := ""


func _ready() -> void:
	z_index = -20
	hide()
	_surface.shader = SURFACE
	_surface.set_shader_parameter("valley", VALLEY)
	_surface.set_shader_parameter(
		"paving", preload("res://assets/art/terrain/march/fortress_paving.png")
	)
	material = _surface


func render_battle(camera: Rect2, world: SimWorld, alpha: float) -> void:
	var weather := world.front.weather if world.front != null else ""
	render(camera, world.siege, world.tick + alpha, weather)


func render(camera: Rect2, siege: SiegeBattle, time: float, weather: String) -> void:
	visible = siege != null
	if not visible:
		_siege = null
		return
	if _siege != siege:
		_siege = siege
		var wall := siege.fortress
		_surface.set_shader_parameter(
			"extent", (BattleSpace.PROJECTION * siege.fortress.bounds).size
		)
		var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
		_surface.set_shader_parameter("landmarks", Vector3(wall.x, gate.y, siege.objective_x))
	if weather != _weather:
		_weather = weather
		_surface.set_shader_parameter("weather_tint", WEATHER.get(weather, Color.TRANSPARENT))
	_surface.set_shader_parameter("battle_seconds", time / SimWorld.TICK_RATE)
	var cover := camera.grow(32.0)
	if not _area.is_equal_approx(cover):
		_area = cover
		queue_redraw()


func _draw() -> void:
	draw_rect(_area, Color.WHITE)
