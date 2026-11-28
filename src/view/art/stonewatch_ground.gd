class_name StonewatchGround
extends Node2D
## Gate-centred illustrated valley. Wind follows the same clock as the troops.

const VALLEY := preload("res://assets/art/terrain/march/valley.png")
const SURFACE := preload("res://src/view/art/stonewatch_ground.gdshader")
const SCREE := preload("res://assets/art/terrain/landscape/scree.png")
const TRACK := preload("res://assets/art/terrain/stonewatch/track.png")
const GRASS := preload("res://assets/art/terrain/stonewatch/grass.png")
const WATER := preload("res://assets/art/terrain/stonewatch/water.png")

var _surface := ShaderMaterial.new()
var _dressing := BattlefieldDressing.new()
var _area: Rect2
var _siege: SiegeBattle
var _layout: Vector4


func _ready() -> void:
	z_index = -20
	hide()
	_surface.shader = SURFACE
	_surface.set_shader_parameter("valley", VALLEY)
	_surface.set_shader_parameter("water", WATER)
	_surface.set_shader_parameter("track", TRACK)
	_surface.set_shader_parameter("grass", GRASS)
	_surface.set_shader_parameter("scree", SCREE)
	_surface.set_shader_parameter(
		"paving", preload("res://assets/art/terrain/march/fortress_paving.png")
	)
	_surface.set_shader_parameter("court_paving", CitadelCourt.paving_masks())
	material = _surface
	add_child(_dressing)


func render_battle(camera: Rect2, world: SimWorld, alpha: float) -> void:
	var terrain := world.front.terrain if world.front != null else ""
	render(camera, world.siege, world.tick + alpha, terrain)


func render(camera: Rect2, siege: SiegeBattle, time: float, terrain: String) -> void:
	visible = siege != null
	if not visible:
		_siege = null
		return
	var rebuild := _siege != siege
	if rebuild:
		_siege = siege
		var wall := siege.fortress
		_surface.set_shader_parameter(
			"extent", (BattleSpace.PROJECTION * siege.fortress.bounds).size
		)
		var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
		_surface.set_shader_parameter("landmarks", Vector3(wall.x, gate.y, siege.objective_x))
	var layout := FrontArt.layout_for(terrain, siege.fortress.bounds)
	if rebuild or not _layout.is_equal_approx(layout):
		var valley_yards := _dressing.set_layout(siege.fortress, terrain)
		_layout = layout
		_surface.set_shader_parameter("terrain_shape", layout)
		_surface.set_shader_parameter("valley_yards", valley_yards)
	var seconds := time / SimWorld.TICK_RATE
	_surface.set_shader_parameter("battle_seconds", seconds)
	_dressing.animate(seconds)
	var cover := camera.grow(32.0)
	if not _area.is_equal_approx(cover):
		_area = cover
		queue_redraw()


func _draw() -> void:
	draw_rect(_area, Color.WHITE)
