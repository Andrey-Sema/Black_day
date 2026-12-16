class_name LandscapeLayer
extends Node2D
## The field, walls, towers, traps and siege engines, on three canvases of their own:
## - the ground under the fortress (an open field's sky follows the camera), redrawn on a new
##   tick;
## - the fortress itself (this node), redrawn only when its state changes (masonry_key), not on
##   each of the 20 ticks a second: its pennons, flames and smoke are recorded once as
##   CanvasLoops that the renderer plays by its own clock;
## - what moves over it (the camp's engines, the powder store, the gates' state), redrawn on a
##   new tick.
## The townsfolk walking the courtyard are a child layer of their own (TownsfolkLayer), redrawn
## every frame.


## The landscape's labels (engine names, breaches), drawn over it and clear of its cover.
class Labels:
	extends Node2D
	var held: Array[Array] = []

	func _draw() -> void:
		var layer := get_parent() as LandscapeLayer
		if layer != null:
			held = layer._masonry_labels.duplicate()
			held.append_array(layer._live_labels)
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


## Draws what moves over the fortress, over its parent's fortress.
class Live:
	extends Node2D
	var layer: LandscapeLayer

	func _draw() -> void:
		layer._draw_live(self)


## How many times the fortress has been drawn (for tests and profiling).
var redraws: int = 0
## How many times the ground and the moving works have been drawn (on a new tick).
var live_redraws: int = 0
## The townsfolk walking the courtyard (TownsfolkLayer).
var town := TownsfolkLayer.new()
var galleries := ArquebusGallery.new()
## The season whose cover lies on the walls, towers and buildings (CountryScene.SEASONS).
var season: String = "summer"
## The campaign act whose castle towers dress the ring (CastleDress; 0 outside the story).
var castle: int = 0
## Shared fitted art for drawing, courtyard cover and input.
var plots: Array[CitadelBuildings.Plot] = []
var _world: SimWorld
var _tick: int = -1
var _palette := Vector2i(-1, -1)
var _camera := Rect2()
var _weather := ""
var _buildings: Dictionary = {}
var _masonry: int = 0
var _works: int = -1
var _labels := Labels.new()
var _ground := Ground.new()
var _live := Live.new()
var _masonry_key: int = 0
var _masonry_labels: Array[Array] = []
## The fortress's health bars (SiegeView.held_bars), drawn over it on every tick.
var _bars: Array[Callable] = []
var _live_labels: Array[Array] = []
var _capped := "summer"
var _castle: int = 0
var _doors_open: bool = false


func _ready() -> void:
	z_index = -1  # above the meadow shader, below the battle overlays and soldiers
	_ground.layer = self
	_ground.show_behind_parent = true
	_ground.use_parent_material = true
	_live.layer = self
	_live.use_parent_material = true
	add_child(_ground)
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
	campaign: CampaignState = null
) -> void:
	var peaceful := campaign != null and campaign.can_manage()
	if campaign != null and campaign.bow_school_stage >= CitadelBuildings.SCHOOL_DRESSED:
		buildings = buildings.duplicate()
		buildings["school"] = 2  # the research shows on the school (CitadelBuildings)
	var folk := campaign.reserve if campaign != null else 0
	var crew := campaign.quarry_crew if campaign != null else 0
	var moved := world.siege == null and camera != _camera
	var weather := world.front.weather if world.front != null else ""
	var works := world.siege.works.revision if world.siege != null else -1
	var built := buildings.hash() != _buildings.hash() or works != _works
	var replotted := world != _world or built
	if not replotted and world.siege != null and world.tick != _tick:
		# A raid can destroy a building without changing the field works revision.
		replotted = plots.any(
			func(plot: CitadelBuildings.Plot) -> bool: return plot.building.hp <= 0
		)
	if replotted:
		if world.siege != null:
			plots = CitadelBuildings.fit_plots(world.siege, buildings)
		else:
			plots.clear()
	town.show_town(world, folk, crew, peaceful, plots, replotted)
	var key := masonry_key(world)
	var rebuilt := (
		world != _world
		or palette != _palette
		or weather != _weather
		or replotted
		or masonry != _masonry
		or season != _capped
		or castle != _castle
		or peaceful != _doors_open
		or key != _masonry_key
	)
	if not rebuilt and world.tick == _tick and not moved:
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
	if rebuilt:
		queue_redraw()
	_ground.queue_redraw()
	_live.queue_redraw()


## Every state the fortress's own canvas shows, as one hash: the stages of damage its art
## shows, not the hit points (the health bars are drawn on every tick); the tick only while a
## relief convoy rides (it is drawn between the walls). A painter of SiegeView.masonry_works
## that reads a new field of the simulation must add it here, or the fortress keeps its old
## look until something else changes (tools/check_landscape_cache.gd finds such a field).
static func masonry_key(world: SimWorld) -> int:
	var siege := world.siege
	if siege == null:
		return 0
	var tick := world.tick
	var catalog := siege.catalog
	var data: Array = [
		WallGrowth.look_of(world),
		world.attacker_controlled,
		siege.keep.destroyed,
		siege.works.revision,
	]
	for section in siege.fortress.segments:
		data.append(_section_row(section, tick))
	if siege.fortress.ring != null:
		# The ring's north and south runs are sections of their own, not in segments.
		for section in siege.fortress.ring.pieces:
			data.append(_section_row(section, tick))
	for tower: SiegeTower in siege.towers.values():
		data.append(_tower_row(tower, tick, catalog))
	if siege.ring_turrets != null:
		for tower in siege.ring_turrets.towers:
			data.append(_tower_row(tower, tick, catalog))
		for tower: SiegeTower in siege.ring_turrets.gatehouses.values():
			data.append(_tower_row(tower, tick, catalog))
	for trap: SiegeTrap in siege.traps.values():
		data.append([trap.section, trap.profile.id, trap.spent, trap.heat_until > tick])
	for trap in siege.works.traps:
		data.append([trap.position, trap.spent, trap.heat_until > tick])
	for wall in siege.works.walls:
		# FieldWorksArt wears a wall in three stages, by thirds of its hit points.
		data.append([wall.id, wall.level, wall.hp * 3 > wall.max_hp * 2, wall.hp * 3 > wall.max_hp])
	for building in siege.works.buildings:
		data.append([building.kind, building.point, building.hp > 0])
	var events := siege.castle_events
	if events != null:
		data.append(events.postern_open(world))
		for ordinal in CastleSiegeEvents.CAVALRY_COUNT:
			if events.convoy_point(world, ordinal).is_finite():
				data.append(tick)
				break
	return hash(data)


static func _section_row(section: SiegeSegment, tick: int) -> Array:
	return [
		section.state(),
		section.level,
		section.dismantled,
		section.leaves_open,
		section.grate_raised,
		section.captured,
		section.heat_until > tick,
		section.tower_profile,
	]


## A tower's art changes when it falls, below half and below a fifth of its hit points
## (TowerArt, GatehouseTurretArt, SiegeView._gate_tower_has_flag).
static func _tower_row(tower: SiegeTower, tick: int, catalog: SiegeCatalog) -> Array:
	var most := tower.max_hp(catalog)
	return [
		tower.section,
		tower.site,
		tower.profile.id,
		tower.hp > 0,
		tower.hp * 2 < most,
		tower.hp * 2 > most,
		tower.hp * 5 > most,
		tower.level,
		tower.branch,
		tower.aim,
		tower.heat_until > tick,
		tower.ring_masked,
		tower.ground,
	]


func _draw() -> void:
	if _world == null:
		return
	redraws += 1
	_dress()
	SiegeView.held_bars.clear()
	SiegeView.hold_bars = true
	CanvasLoop.begin(_world.tick)
	BattleLandscape.paint_masonry(self, _world, _palette, plots, _masonry)
	CanvasLoop.end()
	SiegeView.hold_bars = false
	_bars = SiegeView.held_bars.duplicate()
	SiegeView.held_bars.clear()
	_masonry_labels = _undress()


func _draw_ground(canvas: Node2D) -> void:
	if _world != null:
		live_redraws += 1
		BattleLandscape.paint_ground(canvas, _camera, _world)


func _draw_live(canvas: Node2D) -> void:
	if _world == null:
		return
	_dress()
	for bar in _bars:
		bar.call(canvas)
	var store := DataConvert.to_int(_buildings.get("warehouse"), 1)
	BattleLandscape.paint_live(canvas, _world, store)
	_live_labels = _undress()


## Sets the painters' shared state for a draw and holds the labels back for their own layer.
func _dress() -> void:
	SiegeView.held_labels.clear()
	SiegeView.hold_labels = true
	WallGrowth.bare = season in ["winter", "ash"]
	MarchFortress.cover = SeasonCap.CAPS.get(season, Color.TRANSPARENT)
	WallDoors.open = _doors_open
	CitadelBuildings.keep_rank = DataConvert.to_int(_buildings.get("castle"), 0)
	CastleDress.act = _castle


## Clears what _dress set and returns the labels held back.
func _undress() -> Array[Array]:
	CastleDress.act = 0
	MarchFortress.cover = Color.TRANSPARENT
	WallDoors.open = false
	CitadelBuildings.keep_rank = 0
	WallGrowth.bare = false
	SiegeView.hold_labels = false
	var held: Array[Array] = SiegeView.held_labels.duplicate()
	SiegeView.held_labels.clear()
	_labels.queue_redraw()
	return held
