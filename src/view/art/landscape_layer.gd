class_name LandscapeLayer
extends Node2D
## The field, walls, towers, traps and siege engines, on canvases of their own:
## - the ground under the fortress (an open field's sky follows the camera), redrawn on a new
##   tick;
## - the fortress itself, one canvas per step of FortressChunks (the court, the shadows, each
##   section of the ring and of the curtain, the castle's corners...), each redrawn only when
##   its step's key changes, not on each of the 20 ticks a second: a hit that cracks one
##   section redraws that section. Pennons, flames and smoke are recorded once as CanvasLoops
##   that the renderer plays by its own clock;
## - what moves over it (the camp's engines, the powder store, the gates' state, the health
##   bars), redrawn on a new tick.
## The townsfolk walking the courtyard are a child layer of their own (TownsfolkLayer), redrawn
## every frame.

## Canvases of an unchanged look redrawn per frame after a fortification order (_late).
const LATE_PER_FRAME: int = 12


## The landscape's labels (engine names, breaches), drawn over it and clear of its cover.
class Labels:
	extends Node2D
	var held: Array[Array] = []

	func _draw() -> void:
		var layer := get_parent() as LandscapeLayer
		if layer != null:
			held = layer._held_labels()
		for label in held:
			var point: Vector2 = label[0]
			var message: String = label[1]
			var colour: Color = label[2]
			var size: int = label[3]
			SiegeView._label(self, point, message, colour, size)


## Draws the ground under the fortress, behind its parent's fortress.
class Ground:
	extends Node2D
	var layer: LandscapeLayer

	func _draw() -> void:
		layer._draw_ground(self)


## One step of the fortress (FortressChunks.Step), with the labels and health bars it held back.
class Chunk:
	extends Node2D
	var layer: LandscapeLayer
	var step: FortressChunks.Step
	var labels: Array[Array] = []
	var bars: Array[Callable] = []
	## How many times it has been drawn (for tests).
	var drawn: int = 0

	func _draw() -> void:
		layer._draw_chunk(self)


## Draws what moves over the fortress, over its parent's fortress.
class Live:
	extends Node2D
	var layer: LandscapeLayer

	func _draw() -> void:
		layer._draw_live(self)


## How many times the fortress has been drawn, in part or whole (for tests and profiling).
var redraws: int = 0
## How many of its steps' canvases have been drawn.
var chunk_redraws: int = 0
## How many times the ground and the moving works have been drawn (on a new tick).
var live_redraws: int = 0
## Redraws every step of the fortress on every tick (tools/check_landscape_cache.gd).
var redraw_every_tick: bool = false
## The townsfolk walking the courtyard (TownsfolkLayer).
var town := TownsfolkLayer.new()
var galleries := ArquebusGallery.new()
## The season whose cover lies on the walls, towers and buildings (CountryScene.SEASONS).
var season: String = "summer"
## The campaign act whose castle towers dress the ring (CastleDress; 0 outside the story).
var castle: int = 0
## Whether the health bars of the fortress and the engines show: always while the player
## prepares, in a battle as the options say (GameOptions.battle_bars).
var conditions: bool = true:
	set(value):
		if value != conditions:
			conditions = value
			_live.queue_redraw()
## Shared fitted art for drawing, courtyard cover and input.
var plots: Array[CitadelBuildings.Plot] = []
var camp_kit := CampFactionArt.Kit.LEGACY
var _world: SimWorld
var _tick: int = -1
var _camp_mission: String = ""
var _palette := Vector2i(-1, -1)
var _camera := Rect2()
var _weather := ""
var _buildings: Dictionary = {}
var _masonry: int = 0
var _works: int = -1
var _labels := Labels.new()
var _ground := Ground.new()
var _live := Live.new()
## The ground under the moving works (the engines' shadows and the camp's marks), one triangle
## array that _draw_live fills (MeshBatch), between the fortress and the works.
var _live_ground := Node2D.new()
var _shadows := CampShadows.new()
var _damage := StructureDamageArt.Cache.new()
var _ruins := FieldDamageRuins.new()
var _plot_life: int = 0
var _chunks: Array[Chunk] = []
## Canvases that show the last battle's fortress, waiting for their turn: a fortification order
## rebuilds the battle, and drawing the whole castle in that frame froze the game.
var _late: Array[Chunk] = []
var _masonry_key: int = 0
var _live_labels: Array[Array] = []
var _capped := "summer"
var _castle: int = 0
var _doors_open: bool = false


func _ready() -> void:
	z_index = -1  # above the meadow shader, below the battle overlays and soldiers
	_ground.layer = self
	_ground.use_parent_material = true
	_live.layer = self
	_live.use_parent_material = true
	_live_ground.use_parent_material = true
	add_child(_ground)
	add_child(_live_ground)
	add_child(_live)
	add_child(galleries)
	add_child(town)
	add_child(_labels)


func render(
	world: SimWorld,
	camera: Rect2,
	palette: Vector2i,
	buildings: Dictionary = {},
	masonry: int = 0,
	campaign: CampaignState = null,
	mission: String = ""
) -> void:
	var same_scene := mission == _camp_mission
	var context_changed := world != _world or not same_scene
	if context_changed:
		_camp_mission = mission
		camp_kit = CampFactionArt.scene_kit(mission, world)
	var peaceful := campaign != null and campaign.can_manage()
	if campaign != null and campaign.bow_school_stage >= CitadelBuildings.SCHOOL_DRESSED:
		buildings = buildings.duplicate()
		buildings["school"] = 2  # the research shows on the school (CitadelBuildings)
	var folk := campaign.reserve if campaign != null else 0
	var crew := campaign.quarry_crew if campaign != null else 0
	if campaign != null and world.siege != null and not world.attacker_controlled:
		if (
			not world.siege.residences_initialized
			and not CourtTown.of(world.siege, season).homes.is_empty()
		):
			folk += CourtTown.RESIDENTS
	var moved := world.siege == null and camera != _camera
	var weather := world.front.weather if world.front != null else ""
	var works := world.siege.works.revision if world.siege != null else -1
	var built := buildings.hash() != _buildings.hash() or works != _works
	var replotted := world != _world or built
	if world != _world:
		_damage = StructureDamageArt.Cache.new()
	if replotted:
		if world.siege != null:
			plots = CitadelBuildings.fit_plots(world.siege, buildings, true)
		else:
			plots.clear()
	var life := CitadelBuildings.life_key(plots)
	town.show_town(world, folk, crew, peaceful, plots, replotted or life != _plot_life)
	_plot_life = life
	_ruins.collect(world)
	var key := hash([masonry_key(world), _ruins.revision])
	var rebuilt := (
		world != _world
		or palette != _palette
		or weather != _weather
		or replotted
		or masonry != _masonry
		or season != _capped
		or castle != _castle
		or peaceful != _doors_open
	)
	# Steps whose key stands look the same in the rebuilt battle: they may wait a few frames.
	var orderly := (
		peaceful
		and _doors_open
		and same_scene
		and palette == _palette
		and weather == _weather
		and masonry == _masonry
		and season == _capped
		and castle == _castle
	)
	_draw_late()
	var ticked := world.tick != _tick
	var changed := rebuilt or key != _masonry_key or (redraw_every_tick and ticked)
	if not changed and not ticked and not moved and not context_changed:
		return
	if season != _capped:
		_capped = season
		material = SeasonCap.material(season)
	_castle = castle
	_doors_open = peaceful
	_buildings = buildings.duplicate()
	_masonry = masonry
	_works = works
	_world = world
	_tick = world.tick
	_palette = palette
	_camera = camera
	_weather = weather
	_masonry_key = key
	galleries.sync(world)
	if changed:
		_sort_chunks(rebuilt or redraw_every_tick, orderly and not redraw_every_tick)
	_ground.queue_redraw()
	_live.queue_redraw()


## Every state the fortress's canvases show, as one hash (FortressChunks.key): the stages of
## damage its art shows, not the hit points (the health bars are drawn on every tick); the tick
## only while a relief convoy rides (it is drawn between the walls). A painter of
## SiegeView.masonry_works that reads a new field of the simulation must add it to its step's
## key, or its canvas keeps its old look (tools/check_landscape_cache.gd finds such a field).
static func masonry_key(world: SimWorld) -> int:
	return FortressChunks.key(world)


## Gives each step of the fortress a canvas, in depth order, and redraws those whose step
## changed (all of them when [param all]; with [param late] the unchanged ones over the next
## frames, see _late).
func _sort_chunks(all: bool, late: bool = false) -> void:
	if all:
		_late.clear()
	_set_state()
	var light := BattleLight.at(_world.front)
	var frozen := _weather == "winter"
	var steps := FortressChunks.steps(
		_world, _palette, frozen, light, plots, _masonry, _doors_open, _ruins, season
	)
	_clear_state()
	var queued := 0
	for i in steps.size():
		var step := steps[i]
		if i == _chunks.size():
			var made := Chunk.new()
			made.layer = self
			made.use_parent_material = true
			add_child(made)
			move_child(made, _live_ground.get_index())
			_chunks.append(made)
		var chunk := _chunks[i]
		var old := chunk.step
		var stale := old == null or old.name != step.name or old.key != step.key
		if stale or (all and not late):
			chunk.queue_redraw()
			_late.erase(chunk)
			queued += 1
		elif all:
			_late.append(chunk)
		chunk.step = step
	while _chunks.size() > steps.size():
		var spare: Chunk = _chunks.pop_back()
		_late.erase(spare)
		remove_child(spare)
		spare.queue_free()
	if queued > 0:
		redraws += 1
		chunk_redraws += queued


## The next few canvases of _late; the bars and labels they hold back follow them.
func _draw_late() -> void:
	if _late.is_empty():
		return
	for i in mini(LATE_PER_FRAME, _late.size()):
		var chunk: Chunk = _late.pop_back()
		chunk.queue_redraw()
		chunk_redraws += 1
	_live.queue_redraw()


func _draw_chunk(chunk: Chunk) -> void:
	if _world == null or chunk.step == null:
		return
	chunk.drawn += 1
	_dress()
	SiegeView.held_bars.clear()
	SiegeView.hold_bars = true
	CanvasLoop.begin(_world.tick)
	chunk.step.paint.call(chunk, _world.tick)
	CanvasLoop.end()
	SiegeView.hold_bars = false
	chunk.bars = SiegeView.held_bars.duplicate()
	SiegeView.held_bars.clear()
	chunk.labels = _undress()


func _draw_ground(canvas: Node2D) -> void:
	if _world != null:
		live_redraws += 1
		BattleLandscape.paint_ground(canvas, _camera, _world)


func _draw_live(canvas: Node2D) -> void:
	if _world == null:
		return
	_dress()
	SiegeView.conditions = conditions  # the doors draw their bars here, not in a chunk
	if conditions:
		for chunk in _chunks:
			for bar in chunk.bars:
				bar.call(canvas)
	var store := DataConvert.to_int(_buildings.get("warehouse"), 1)
	_shadows.clear()
	CitadelBuildings.shadows = _shadows
	BattleLandscape.paint_live(canvas, _world, store, camp_kit)
	CitadelBuildings.shadows = null
	SiegeView.conditions = true
	var ground := _live_ground.get_canvas_item()
	_shadows.flush(ground)
	_live_labels = _undress()


## The labels the fortress's steps and the moving works held back, in depth order.
func _held_labels() -> Array[Array]:
	var held: Array[Array] = []
	for chunk in _chunks:
		held.append_array(chunk.labels)
	held.append_array(_live_labels)
	return held


## Sets the painters' shared state for a draw and holds the labels back for their own layer.
func _dress() -> void:
	SiegeView.held_labels.clear()
	SiegeView.hold_labels = true
	_set_state()


## Clears what _dress set and returns the labels held back.
func _undress() -> Array[Array]:
	_clear_state()
	SiegeView.hold_labels = false
	var held: Array[Array] = SiegeView.held_labels.duplicate()
	SiegeView.held_labels.clear()
	_labels.queue_redraw()
	return held


## The painters' shared state for this layer's season, castle and doors.
func _set_state() -> void:
	StructureDamageArt.active = _damage
	WallGrowth.bare = season in ["winter", "ash"]
	MarchFortress.cover = SeasonCap.CAPS.get(season, Color.TRANSPARENT)
	WallDoors.open = _doors_open
	CitadelBuildings.keep_rank = DataConvert.to_int(_buildings.get("castle"), 0)
	CastleDress.act = _castle


func _clear_state() -> void:
	StructureDamageArt.active = null
	CastleDress.act = 0
	MarchFortress.cover = Color.TRANSPARENT
	WallDoors.open = false
	CitadelBuildings.keep_rank = 0
	WallGrowth.bare = false


## Camp shadows usually precede moving engines. Reuse the longest unchanged prefix of
## the triangle array, preserving draw order even when an engine is removed or moves.
class CampShadows:
	extends MeshBatch
	var _item: RID
	var _previous: Array[Array] = []
	var _pending: Array[Array] = []
	var _ends: Array[Vector2i] = [Vector2i.ZERO]

	func clear() -> void:
		_pending.clear()

	func ellipse(center: Vector2, radius: float, color: Color, squash: float = 1.0) -> void:
		_pending.append([center, radius, color, squash])

	func ring(
		center: Vector2, radius: float, width: float, color: Color, squash: float = 1.0
	) -> void:
		_pending.append([center, radius, color, squash, width])

	func stroke(from: Vector2, to: Vector2, width: float, color: Color) -> void:
		_pending.append([from, to, width, color])

	func triangle(a: Vector2, b: Vector2, c: Vector2, color: Color) -> void:
		_pending.append([a, b, c, color])

	func flush(item: RID) -> void:
		var same := 0
		while same < mini(_pending.size(), _previous.size()) and _pending[same] == _previous[same]:
			same += 1
		if same == _pending.size() and same == _previous.size() and item == _item:
			return
		_item = item
		var old := _previous
		_previous = _pending
		_pending = old
		var boundary := _ends[same]
		points.resize(boundary.x)
		colors.resize(boundary.x)
		indices.resize(boundary.y)
		_ends.resize(same + 1)
		for i in range(same, _previous.size()):
			var shape := _previous[i]
			_append_shape(shape)
			_ends.append(Vector2i(points.size(), indices.size()))
		RenderingServer.canvas_item_clear(item)
		super.flush(item)

	# Ellipses and rings have a scalar radius. Lines and triangles start with two points.
	func _append_shape(shape: Array) -> void:
		var center: Vector2 = shape[0]
		if shape[1] is Vector2:
			var end: Vector2 = shape[1]
			var ink: Color = shape[3]
			if shape[2] is float:
				var thickness: float = shape[2]
				super.stroke(center, end, thickness, ink)
			else:
				var third: Vector2 = shape[2]
				super.triangle(center, end, third, ink)
			return
		var radius: float = shape[1]
		var tint: Color = shape[2]
		var squash: float = shape[3]
		if shape.size() == 4:
			super.ellipse(center, radius, tint, squash)
		else:
			var width: float = shape[4]
			super.ring(center, radius, width, tint, squash)
