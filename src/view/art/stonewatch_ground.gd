class_name StonewatchGround
extends Node2D
## World-anchored field textures, applied behind the tactical overlays.

const PATH: String = "res://assets/art/terrain/stonewatch/"
const MEADOW := preload(PATH + "grass.png")
const TRACK := preload(PATH + "track.png")
const LIMESTONE := preload(PATH + "limestone.png")
const SURFACE := preload("res://src/view/art/stonewatch_ground.gdshader")

var _surface := ShaderMaterial.new()
var _area: Rect2
var _siege: SiegeBattle


func _ready() -> void:
	z_index = -20
	hide()
	_surface.shader = SURFACE
	_surface.set_shader_parameter("meadow", MEADOW)
	_surface.set_shader_parameter("track", TRACK)
	_surface.set_shader_parameter("limestone", LIMESTONE)
	material = _surface


func render(camera: Rect2, bounds: Rect2, siege: SiegeBattle) -> void:
	visible = siege != null
	if not visible:
		_siege = null
		return
	if _siege != siege:
		_siege = siege
		var field := BattleSpace.PROJECTION * bounds
		var wall := siege.fortress
		var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
		_surface.set_shader_parameter(
			"field", Vector4(field.position.x, field.position.y, field.end.x, field.end.y)
		)
		_surface.set_shader_parameter("landmarks", Vector3(wall.x, gate.y, siege.objective_x))
	var cover := camera.grow(32.0)
	if not _area.is_equal_approx(cover):
		_area = cover
		queue_redraw()


func _draw() -> void:
	draw_rect(_area, Color.WHITE)
