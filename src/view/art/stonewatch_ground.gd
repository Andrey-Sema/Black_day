class_name StonewatchGround
extends Node2D
## The meadow, roads and court of a siege field, and the countryside round it (Countryside):
## crop parcels, woods and a haze closing the map, all at 1:1 scale. Wind follows the same
## clock as the troops.

## The field as the minimap shows it (the shader paints its own meadow).
const VALLEY := preload("res://assets/art/terrain/march/valley.png")
const SURFACE := preload("res://src/view/art/stonewatch_ground.gdshader")
const SCREE := preload("res://assets/art/terrain/landscape/scree.png")
const TRACK := preload("res://assets/art/terrain/stonewatch/track.png")
const GRASS := preload("res://assets/art/terrain/stonewatch/grass.png")
## Strips the shader cuts the court into (court_lines in stonewatch_ground.gdshader).
const COURT_STRIPS: int = 64
const WATER := preload("res://assets/art/terrain/stonewatch/water.png")
const CROPS := preload("res://assets/art/environment/ground/crops.png")
const WOODS: Dictionary[String, Texture2D] = {
	"forest": preload("res://assets/art/environment/ground/forest.png"),
	"forest_pine": preload("res://assets/art/environment/ground/forest_pine.png"),
	"forest_birch": preload("res://assets/art/environment/ground/forest_birch.png"),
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
## What the court's town was last laid for (CourtTown).
var _towned: SiegeBattle = null
var _works: int = -1
var _season: String = "summer"
var _friendly: bool = true
## Share of the screen's resolution the ground shader is painted at (set_detail_scale). Below
## 1 the shader paints a smaller off-screen image that this node stretches over the view: on
## a phone the full-screen ground shader is the costliest pass of the frame.
var _detail: float = 1.0
var _port: SubViewport
var _painter: GroundPainter
## Ground-local rect the off-screen image covers (the window), and its size in pixels.
var _shown := Rect2()
## No engine TIME or screen input in the ground shader: identical inputs make the same image.
## Keep the reduced-resolution image while the battle clock and camera stand still, on
## desktop and Android. Full detail still paints directly; the switch is for the A/B tool.
var _reuse_ground_pass: bool = true
var _ground_dirty: bool = true
var _ground_seconds: float = -INF
var _ground_frame: int = -1


func measure_with(history: FrameHistory) -> void:
	_country.history = history


func _ready() -> void:
	z_index = -20
	# After the camera has moved this frame (reduced detail follows the view in _process).
	process_priority = 100
	hide()
	_surface.shader = SURFACE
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
	var moat := FrontArt.moat_for(world)
	if not _reuse_ground_pass or moat != _moat:
		_moat = moat
		_surface.set_shader_parameter("moat", _moat)
		_ground_dirty = true
	_troops.clear()
	for squad in world.squads:
		if not squad.members.is_empty():
			_troops.append(BattleSpace.project(squad.anchor))
	_friendly = not world.attacker_controlled
	_night = BattleAtmosphere.mood_for(world) == BattleAtmosphere.Mood.NIGHT
	render(camera, world.siege, world.tick + alpha, terrain, scene_id)


## The keep's village this frame: house [param level] (CountrysideVillage), [param folk]
## villagers out and about in [param peaceful] times (indoors otherwise).
func set_village(level: int, folk: int, peaceful: bool) -> void:
	_village = Vector2i(level, 0)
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
	if _port != null:
		if not visible:
			_port.render_target_update_mode = SubViewport.UPDATE_DISABLED
		elif not _reuse_ground_pass:
			_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if not visible:
		_ground_dirty = true
		_ground_frame = -1
		_siege = null
		_country.clear()
		return
	var wall := siege.fortress
	var field: Rect2 = BattleSpace.PROJECTION * (bounds if bounds.has_area() else wall.bounds)
	var rebuild := _siege != siege or _field != field
	if rebuild:
		_ground_dirty = true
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
	var layout := FrontArt.layout_for(terrain, siege.fortress.bounds)
	if rebuild or not _layout.is_equal_approx(layout) or scene_id != _dressed_for:
		var seed := absi(hash(scene_id)) if not scene_id.is_empty() else 0
		_dressing.set_layout(siege.fortress, terrain, seed)
		_dressed_for = scene_id
		_layout = layout
		_surface.set_shader_parameter("terrain_shape", layout)
		_ground_dirty = true
	var court := CitadelBuildings.court_point(siege)
	if _country.set_scene(wall, terrain, scene_id, _moat, court, _village, field) or rebuild:
		_scene = scene_id
		_take_countryside(layout)
		_dressing.keep_off(_country.plan)
		_ground_dirty = true
	_meet_town(siege, scene_id)
	var seconds := time / SimWorld.TICK_RATE
	if not _reuse_ground_pass or seconds != _ground_seconds:
		_ground_seconds = seconds
		_surface.set_shader_parameter("battle_seconds", seconds)
		_ground_dirty = true
	_country.life.set_clock(seconds)
	_country.field_life.watch(seconds, _troops, _night)
	var cover := camera.grow(32.0)
	if not _area.is_equal_approx(cover):
		_area = cover
		queue_redraw()
	if _port != null:
		_follow_view()


## The castle's streets (CastleWays) and its court, projected. The turf and the paving inside
## the walls are the shader's own: the painted valley only lies outside them.
func _take_streets(siege: SiegeBattle) -> void:
	var ring := siege.fortress.ring
	_surface.set_shader_parameter("court_paving", CitadelCourt.paving_masks(ring != null))
	var ends := PackedVector4Array()
	var widths := PackedFloat32Array()
	var ways := CastleWays.of(siege.fortress, siege.court)
	if _country.plan != null:
		_meet_lanes(ways, _country.plan.roads)
		ways.append_array(_country.plan.roads)
	for way in ways:
		var from := BattleSpace.project(way.from)
		var to := BattleSpace.project(way.to)
		ends.append(Vector4(from.x, from.y, to.x, to.y))
		widths.append(way.half if way.paved else -way.half)
	_surface.set_shader_parameter("way_count", mini(ends.size(), CastleWays.MOST))
	ends.resize(CastleWays.MOST)
	widths.resize(CastleWays.MOST)
	_surface.set_shader_parameter("ways", ends)
	_surface.set_shader_parameter("way_widths", widths)
	var town := CourtTown.of(siege, _season, _friendly)
	var greens := town.greens.duplicate()
	_surface.set_shader_parameter("court_green_count", greens.size())
	greens.resize(CourtTown.MOST_GREENS)
	_surface.set_shader_parameter("court_greens", greens)
	if ring != null:
		var court: Rect2 = BattleSpace.PROJECTION * ring.courtyard
		_surface.set_shader_parameter(
			"court_rect", Vector4(court.position.x, court.position.y, court.end.x, court.end.y)
		)
		var lines := court_lines(ring)
		_surface.set_shader_parameter("court_strips", lines.size())
		lines.resize(COURT_STRIPS)
		_surface.set_shader_parameter("court_lines", lines)


## A building raised or lost moves the town's beds of turf (CourtTown).
func _meet_town(siege: SiegeBattle, scene_id: String) -> void:
	var season := CountryScene.named(scene_id).season
	if _works == siege.works.revision and _season == season and _towned == siege:
		return
	_works = siege.works.revision
	_season = season
	_towned = siege
	_take_streets(siege)
	_ground_dirty = true


## The streets out of the long walls' passages end at the village lane they come to: neither
## short of it nor past it.
static func _meet_lanes(ways: Array[CastleWays.Way], roads: Array[CastleWays.Way]) -> void:
	for way in ways:
		if way.paved or not is_equal_approx(way.from.x, way.to.x):
			continue
		for road in roads:
			var span := road.to.x - road.from.x
			var share := (way.from.x - road.from.x) / span if absf(span) > 1.0 else -1.0
			var y := lerpf(road.from.y, road.to.y, share)
			if share >= 0.0 and share <= 1.0 and (y - way.from.y) * (way.to.y - way.from.y) > 0.0:
				way.to.y = y


## Where the court ends under the side walls, projected: the north line and the south one of
## each strip of the courtyard's width.
static func court_lines(ring: SiegeRing) -> PackedVector2Array:
	var out := PackedVector2Array()
	var width := ring.courtyard.size.x / COURT_STRIPS
	for i in COURT_STRIPS:
		var x := ring.courtyard.position.x + (i + 0.5) * width
		var north := ring.side_section_at(x, true)
		var south := ring.side_section_at(x, false)
		if north == null or south == null:
			return PackedVector2Array()
		out.append(Vector2(ring.wall_line(north), ring.wall_line(south)) * BattleSpace.DEPTH)
	return out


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
	_surface.set_shader_parameter("forest_wave", plan.forest_wave)
	_surface.set_shader_parameter("wild_depth", plan.wild_depth)
	_surface.set_shader_parameter("forest", WOODS.get(plan.forest, WOODS["forest"]))
	var mixed := CountrysideWilds.mixed(plan, CountryScene.named(_scene))
	_surface.set_shader_parameter("woods_mixed", float(mixed))
	_surface.set_shader_parameter("woods_turn", plan.woods_turn)
	if mixed:
		var kin: Array = CountrysideWilds.TILES[CountrysideWilds.woods_of(
			plan, CountryScene.named(_scene)
		)]
		_surface.set_shader_parameter("forest_second", WOODS[str(kin[0])])
		_surface.set_shader_parameter("forest_third", WOODS[str(kin[1])])
	var glades := plan.glades.duplicate()
	_surface.set_shader_parameter("glade_count", glades.size())
	glades.resize(CountrysideWilds.MOST_GLADES)
	_surface.set_shader_parameter("glades", glades)
	var tint := plan.tint
	_surface.set_shader_parameter("outskirts_tint", Vector3(tint.r, tint.g, tint.b))
	_surface.set_shader_parameter("ground_cover", plan.cover)
	var grade := plan.grade
	_dressing.set_season(CountryScene.named(_scene).season, grade)
	_surface.set_shader_parameter("field_grade", Vector4(grade.r, grade.g, grade.b, grade.a))
	_surface.set_shader_parameter("brook", plan.brook)
	var ends := PackedVector4Array()
	var bends := PackedVector2Array()
	for lane in plan.lanes:
		ends.append(Vector4(lane.from.x, lane.from.y, lane.to.x, lane.to.y))
		bends.append(Vector2(lane.bow, lane.fade))
	_surface.set_shader_parameter("lane_count", ends.size())
	ends.resize(CountryGround.MOST_LANES)
	bends.resize(CountryGround.MOST_LANES)
	_surface.set_shader_parameter("side_lanes", ends)
	_surface.set_shader_parameter("lane_bends", bends)
	var scene := CountryScene.named(_scene)
	_surface.set_shader_parameter("hay_meadow", scene.hay_meadow)
	var cliffs := scene.cliffs
	var tone: Color = CountryScene.CLIFFS.get(cliffs, CountryScene.CLIFFS["rock"])
	_surface.set_shader_parameter("cliff_tone", Vector3(tone.r, tone.g, tone.b))
	_surface.set_shader_parameter("rocky_woods", plan.forest == "crags")
	_take_field_finish(CountryScene.named(_scene), field)
	_take_landform(scene, plan)
	# The default valley's lanes lead to its mill and farm (CountrysideSets).
	var yards := (
		CountryScene.named(_scene).id == "default"
		and layout == Vector4.ZERO
		and field.size.y >= 1000.0
	)
	_surface.set_shader_parameter("valley_yards", yards)


## Existing countryside landmarks are the anchors for local paint, never for simulation.
func _take_field_finish(scene: CountryScene, field: Rect2) -> void:
	_surface.set_shader_parameter("field_finish", int(scene.field_finish))
	var burn_sites := Vector4.ZERO
	if scene.field_finish == CountryScene.FieldFinish.BURNT_GROUND:
		var landmarks: Vector3 = _surface.get_shader_parameter("landmarks")
		var plan := _country.plan
		if not plan.roads.is_empty():
			var north: Vector2 = plan.anchors.get("ruins", Vector2.ZERO)
			var south: Vector2 = plan.anchors.get("ruins south", Vector2.ZERO)
			burn_sites = Vector4(north.x, north.y, south.x, south.y)
		for site: CountryScene.SetPiece in scene.sets if plan.roads.is_empty() else []:
			if site.kind == "ruins":
				if site.north:
					burn_sites.x = landmarks.x + site.x
					burn_sites.y = field.position.y - CountrysideSets.NORTH_DEPTH
				else:
					burn_sites.z = landmarks.x + site.x
					burn_sites.w = field.end.y + CountrysideSets.SOUTH_DEPTH
	_surface.set_shader_parameter("burn_sites", burn_sites)


## Anchor the material under an existing decorative landmark; do not move that landmark.
func _take_landform(scene: CountryScene, plan: CountrysideLayout.Plan) -> void:
	var origin := Vector2.ZERO
	if scene.landform != CountryScene.Landform.ORIGINAL:
		var landmarks: Vector3 = _surface.get_shader_parameter("landmarks")
		origin = plan.anchors.get(scene.landform_anchor, Vector2.ZERO)
		for site: CountryScene.SetPiece in scene.sets if plan.roads.is_empty() else []:
			if site.kind == scene.landform_anchor:
				var y := plan.field.position.y - CountrysideSets.NORTH_DEPTH
				if not site.north:
					y = plan.field.end.y + CountrysideSets.SOUTH_DEPTH
				origin = Vector2(landmarks.x + site.x, y)
				if site.kind == "bridge" and plan.brook.x > 0.0:
					origin = Vector2(plan.brook.y, plan.field.position.y - plan.brook.z - 120.0)
				break
	_surface.set_shader_parameter("landform", int(scene.landform) if origin != Vector2.ZERO else 0)
	_surface.set_shader_parameter("landform_origin", origin)
	_surface.set_shader_parameter("landform_turf", scene.landform_turf)
	_surface.set_shader_parameter("landform_earth", scene.landform_earth)
	_surface.set_shader_parameter(
		"landform_amount", Vector2(scene.landform_strength, scene.landform_reach)
	)


## Paints the ground shader at [param share] of the screen's resolution (1 the full one; 0.5
## to 1). The picture is the same ground, only softer; the countryside, decals and everything
## above stay at full resolution.
func set_detail_scale(share: float) -> void:
	var detail := clampf(share, 0.5, 1.0)
	if is_equal_approx(detail, _detail):
		return
	_detail = detail
	_ground_dirty = true
	_ground_frame = -1
	if _detail >= 1.0:
		if _port != null:
			_port.queue_free()
		_port = null
		_painter = null
		material = _surface
	else:
		if _port == null:
			_port = SubViewport.new()
			_port.disable_3d = true
			_port.transparent_bg = false
			_port.render_target_update_mode = (
				SubViewport.UPDATE_DISABLED if _reuse_ground_pass else SubViewport.UPDATE_ALWAYS
			)
			_painter = GroundPainter.new()
			_painter.material = _surface
			_port.add_child(_painter)
			add_child(_port)
			if DisplayServer.get_name() != "headless" and RenderingServer.is_on_render_thread():
				RenderingServer.viewport_set_measure_render_time(_port.get_viewport_rid(), true)
		material = null
		_shown = Rect2()
		if is_inside_tree() and (visible or not _reuse_ground_pass):
			_follow_view()
	queue_redraw()


func measured_viewport() -> RID:
	# FrameHistory observes the preceding render. A cached image has no fresh GPU timing.
	if (
		_reuse_ground_pass
		and (_ground_frame < 0 or _ground_frame != Engine.get_process_frames() - 1)
	):
		return RID()
	return _port.get_viewport_rid() if _port != null and visible else RID()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		_ground_dirty = true
		_ground_frame = -1


func detail_scale() -> float:
	return _detail


func _process(_delta: float) -> void:
	if _port != null and visible:
		_follow_view()


## Keeps the off-screen ground under the camera: its canvas is this node's canvas, scaled to
## the image's size, and this node stretches the image back over the window.
func _follow_view() -> void:
	var view := get_viewport()
	var window := view.get_visible_rect().size * view.get_final_transform().get_scale()
	if window.x < 1.0 or window.y < 1.0:
		return
	var size := Vector2i(ceili(window.x * _detail), ceili(window.y * _detail))
	if _port.size != size:
		_port.size = size
		_ground_dirty = true
	var shrink := Transform2D.IDENTITY.scaled(Vector2(size) / window)
	# The painter stands where this node does, so the shader's field coordinates are the same.
	var canvas := shrink * view.get_final_transform() * get_canvas_transform()
	if not _reuse_ground_pass or _port.canvas_transform != canvas:
		_port.canvas_transform = canvas
		_ground_dirty = true
	if not _reuse_ground_pass or _painter.transform != global_transform:
		_painter.transform = global_transform
		_ground_dirty = true
	if not _reuse_ground_pass or not _painter.area.is_equal_approx(_area):
		_painter.area = _area
		_ground_dirty = true
	if _reuse_ground_pass and _ground_dirty:
		_port.render_target_update_mode = SubViewport.UPDATE_ONCE
		_ground_dirty = false
		_ground_frame = Engine.get_process_frames()
	var to_window := view.get_final_transform() * get_global_transform_with_canvas()
	var shown := to_window.affine_inverse() * Rect2(Vector2.ZERO, window)
	if not shown.is_equal_approx(_shown):
		_shown = shown
		queue_redraw()


func _draw() -> void:
	if _port == null:
		draw_rect(_area, Color.WHITE)
	elif _shown.has_area():
		draw_texture_rect(_port.get_texture(), _shown, false)
