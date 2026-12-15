class_name LandscapeLayer
extends Node2D
## The field, walls, towers, traps and siege engines. They change only when the simulation
## ticks (20 times a second) but were redrawn every frame, about 0.4 ms each at hundreds of
## frames a second. This layer redraws on a new tick, a new battle or palette, and in an open
## field (whose sky follows the camera) when the view moves. The townsfolk walking the
## courtyard are a child layer of their own (TownsfolkLayer), redrawn every frame.


## The landscape's labels (engine names, breaches), drawn over it and clear of its cover.
class Labels:
	extends Node2D
	var held: Array[Array] = []

	func _draw() -> void:
		for label in held:
			var point: Vector2 = label[0]
			var message: String = label[1]
			var colour: Color = label[2]
			var size: int = label[3]
			SiegeView._label(self, point, message, colour, size)


## How many times the layer has been drawn (for tests and profiling).
var redraws: int = 0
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
var _capped := "summer"
var _castle: int = 0
var _doors_open: bool = false


func _ready() -> void:
	z_index = -1  # above the meadow shader, below the battle overlays and soldiers
	add_child(galleries)
	add_child(town)
	add_child(_labels)


## Experiment only (perf/h1-landscape-per-tick): with --probe-landscape-hold-ticks a new tick
## alone does not repaint the landscape. Damage drawn on the walls then lags; never ship this.
static var hold_ticks: bool = OS.get_cmdline_user_args().has("--probe-landscape-hold-ticks")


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
	if (
		world == _world
		and (world.tick == _tick or hold_ticks)
		and palette == _palette
		and weather == _weather
		and not moved
		and not replotted
		and masonry == _masonry
		and season == _capped
		and castle == _castle
		and peaceful == _doors_open
	):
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
	galleries.sync(world)
	queue_redraw()


func _draw() -> void:
	var probe_at := Time.get_ticks_usec()
	_probe_draw()
	DrawProbe.add(DrawProbe.Slot.LANDSCAPE, probe_at)


func _probe_draw() -> void:
	if _world != null:
		redraws += 1
		var store := DataConvert.to_int(_buildings.get("warehouse"), 1)
		SiegeView.held_labels.clear()
		SiegeView.hold_labels = true
		WallGrowth.bare = season in ["winter", "ash"]
		MarchFortress.cover = SeasonCap.CAPS.get(season, Color.TRANSPARENT)
		WallDoors.open = _doors_open
		CitadelBuildings.keep_rank = DataConvert.to_int(_buildings.get("castle"), 0)
		CastleDress.act = _castle
		BattleLandscape.paint_scene(self, _camera, _world, _palette, plots, _masonry, store)
		CastleDress.act = 0
		MarchFortress.cover = Color.TRANSPARENT
		WallDoors.open = false
		CitadelBuildings.keep_rank = 0
		WallGrowth.bare = false
		SiegeView.hold_labels = false
		_labels.held = SiegeView.held_labels.duplicate()
		SiegeView.held_labels.clear()
		_labels.queue_redraw()
