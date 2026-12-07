class_name StonewatchGround
extends Node2D
## Gate-centred illustrated valley, and the countryside round it (Countryside): crop parcels,
## woods and a haze closing the map, all at 1:1 scale. Wind follows the same clock as the
## troops.

const VALLEY := preload("res://assets/art/terrain/march/valley.png")
const SURFACE := preload("res://src/view/art/stonewatch_ground.gdshader")
const SCREE := preload("res://assets/art/terrain/landscape/scree.png")
const TRACK := preload("res://assets/art/terrain/stonewatch/track.png")
const GRASS := preload("res://assets/art/terrain/stonewatch/grass.png")
const WATER := preload("res://assets/art/terrain/stonewatch/water.png")
const CROPS := preload("res://assets/art/environment/ground/crops.png")
const WOODS: Dictionary[String, Texture2D] = {
	"forest": preload("res://assets/art/environment/ground/forest.png"),
	"forest_pine": preload("res://assets/art/environment/ground/forest_pine.png"),
	"forest_autumn": preload("res://assets/art/environment/ground/forest_autumn.png"),
	"crags": preload("res://assets/art/environment/ground/crags.png"),
}

var _surface := ShaderMaterial.new()
var _dressing := BattlefieldDressing.new()
var _country := Countryside.new()
var _area: Rect2
var _siege: SiegeBattle
var _layout: Vector4
var _field: Rect2
var _scene: String = ""
## The scene whose field the battlefield decals were laid out for.
var _dressed_for: String = ""
## The fortress layout's river or hill for the shader and the countryside (FrontArt.moat_for).
var _moat := Vector4.ZERO
## The village: house level (x), plundered (y 1); see set_village.
var _village := Vector2i(1, 0)
## The troops on the field this frame (projected) and whether it is night, for FieldLife.
var _troops := PackedVector2Array()
var _night: bool = false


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
	_surface.set_shader_parameter("crops", CROPS)
	_surface.set_shader_parameter("rocks", WOODS["crags"])
	material = _surface
	add_child(_dressing)
	add_child(_country)


## [param scene_id] names the story battle whose countryside to lay out ("" for any other).
func render_battle(camera: Rect2, world: SimWorld, alpha: float, scene_id: String = "") -> void:
	var terrain := world.front.terrain if world.front != null else ""
	_moat = FrontArt.moat_for(world)
	_surface.set_shader_parameter("moat", _moat)
	_troops.clear()
	for squad in world.squads:
		if not squad.members.is_empty():
			_troops.append(BattleSpace.project(squad.anchor))
	_night = BattleAtmosphere.mood_for(world) == BattleAtmosphere.Mood.NIGHT
	render(camera, world.siege, world.tick + alpha, terrain, scene_id, world.bounds)


## The keep's village this frame: house [param level] (CountrysideVillage), [param folk]
## villagers out and about in [param peaceful] times (indoors otherwise), and whether last
## night's raid [param plundered] it.
func set_village(level: int, folk: int, peaceful: bool, plundered: bool) -> void:
	_village = Vector2i(level, 1 if plundered else 0)
	_country.villagers.show_folk(folk, peaceful)


## A click on the countryside: animals bolt and birds take wing, villagers come to see.
## Returns whether anything did.
func poke(point: Vector2) -> bool:
	if not visible:
		return false
	var startled := _country.life.poke(point)
	startled = _country.field_life.poke(point) or startled
	return _country.villagers.poke(point) or startled


func render(
	camera: Rect2,
	siege: SiegeBattle,
	time: float,
	terrain: String,
	scene_id: String = "",
	bounds := Rect2()
) -> void:
	visible = siege != null
	if not visible:
		_siege = null
		_country.clear()
		return
	var wall := siege.fortress
	var field: Rect2 = BattleSpace.PROJECTION * (bounds if bounds.has_area() else wall.bounds)
	var rebuild := _siege != siege or _field != field
	if rebuild:
		_siege = siege
		_field = field
		# Keep the gate-centred painted valley at its authored scale. Only the outskirts
		# move when the northwestern approach becomes playable.
		var extent: Vector2 = (BattleSpace.PROJECTION * wall.bounds).size
		if wall.west_field:
			extent.x = siege.catalog.march_field().size.x
		_surface.set_shader_parameter("extent", extent)
		var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
		_surface.set_shader_parameter("landmarks", Vector3(wall.x, gate.y, siege.objective_x))
		_take_gate_roads(wall)
	var layout := FrontArt.layout_for(terrain, siege.fortress.bounds)
	if rebuild or not _layout.is_equal_approx(layout) or scene_id != _dressed_for:
		var seed := absi(hash(scene_id)) if not scene_id.is_empty() else 0
		_dressing.set_layout(siege.fortress, terrain, seed)
		_dressed_for = scene_id
		_layout = layout
		_surface.set_shader_parameter("terrain_shape", layout)
	var court := CitadelBuildings.court_point(siege)
	if _country.set_scene(wall, terrain, scene_id, _moat, court, _village, field) or rebuild:
		_scene = scene_id
		_take_countryside(layout)
	var seconds := time / SimWorld.TICK_RATE
	_surface.set_shader_parameter("battle_seconds", seconds)
	_country.life.set_clock(seconds)
	_country.field_life.watch(seconds, _troops, _night)
	var cover := camera.grow(32.0)
	if not _area.is_equal_approx(cover):
		_area = cover
		queue_redraw()


## Four entrance centerlines are driven by the real gates, not the shadow or marker sprites.
func _take_gate_roads(wall: SiegeFortress) -> void:
	_surface.set_shader_parameter("court_paving", CitadelCourt.paving_masks(wall.ring != null))
	if wall.ring == null:
		_surface.set_shader_parameter("ring_road_x", Vector2.ZERO)
		return
	var front := PackedFloat32Array()
	var rear := PackedFloat32Array()
	for section: SiegeSegment in wall.segments:
		if section.gate:
			front.append(BattleSpace.project(wall.center(section)).y)
	for section: SiegeSegment in wall.ring.rear_sections():
		if section.gate:
			rear.append(BattleSpace.project(wall.center(section)).y)
	if front.size() != 2 or rear.is_empty():
		_surface.set_shader_parameter("ring_road_x", Vector2.ZERO)
		return
	# A castle's rear curtain may have one gate or three (SiegeFortress.reshape): each front
	# road leads to the rear gate nearest across the court.
	var lanes := PackedFloat32Array()
	for y in front:
		var nearest := rear[0]
		for other in rear:
			if absf(other - y) < absf(nearest - y):
				nearest = other
		lanes.append(nearest)
	rear = lanes
	_surface.set_shader_parameter("ring_road_x", Vector2(wall.ring.rear_x, wall.x))
	var west_road := wall.ring.rear_x - _field.position.x + 20.0
	_surface.set_shader_parameter("west_road_reach", west_road if wall.west_field else 140.0)
	_surface.set_shader_parameter("ring_road_y", Vector4(rear[0], rear[1], front[0], front[1]))


## Hands the countryside plan to the ground shader: parcels, woods, season and cover.
func _take_countryside(layout: Vector4) -> void:
	var plan := _country.plan
	var field := plan.field
	var parcels := plan.parcels.duplicate()
	var kinds := plan.kinds.duplicate()
	parcels.resize(CountrysideLayout.MAX_PARCELS)
	kinds.resize(CountrysideLayout.MAX_PARCELS)
	_surface.set_shader_parameter("parcels", parcels)
	_surface.set_shader_parameter("parcel_kinds", kinds)
	_surface.set_shader_parameter("parcel_count", plan.parcels.size())
	_surface.set_shader_parameter(
		"field_rect", Vector4(field.position.x, field.position.y, field.size.x, field.size.y)
	)
	_surface.set_shader_parameter("forest_depth", plan.forest_depth)
	_surface.set_shader_parameter("forest_wave", CountrysideLayout.FOREST_WAVE)
	_surface.set_shader_parameter("forest", WOODS.get(plan.forest, WOODS["forest"]))
	var tint := plan.tint
	_surface.set_shader_parameter("outskirts_tint", Vector3(tint.r, tint.g, tint.b))
	_surface.set_shader_parameter("ground_cover", plan.cover)
	var grade := plan.grade
	_dressing.set_season(CountryScene.named(_scene).season, grade)
	_surface.set_shader_parameter("field_grade", Vector4(grade.r, grade.g, grade.b, grade.a))
	_surface.set_shader_parameter("brook", plan.brook)
	var cliffs := CountryScene.named(_scene).cliffs
	var tone: Color = CountryScene.CLIFFS.get(cliffs, CountryScene.CLIFFS["rock"])
	_surface.set_shader_parameter("cliff_tone", Vector3(tone.r, tone.g, tone.b))
	_surface.set_shader_parameter("rocky_woods", plan.forest == "crags")
	# The default valley's lanes lead to its mill and farm (CountrysideSets).
	var yards := (
		CountryScene.named(_scene).id == "default"
		and layout == Vector4.ZERO
		and field.size.y >= 1000.0
	)
	_surface.set_shader_parameter("valley_yards", yards)


func _draw() -> void:
	draw_rect(_area, Color.WHITE)
