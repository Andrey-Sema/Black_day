class_name CitadelBuildings
extends RefCounted
## Courtyard modules share a straight front elevation and use ground-level anchors.
## The keep's outbuildings stand in two straight rows, one behind and one in front of the
## keep, on shared foundation lines and with even gaps (PLOTS, projected px from the keep's
## court). They used to be scattered through the yard between the keep and the wall, where
## the garrison forms up: soldiers stood inside the market.

const ROOT := "res://assets/art/fortress/citadel/"
## The painted keep is shared with the field (lit, with its own cast shadow).
const KEEP := StonewatchStructures.KEEP
const CAMP := preload(ROOT + "camp.png")
const STORE := preload(ROOT + "warehouse.png")
const MARKET_UPGRADED := preload(ROOT + "market_2.png")
const HOUSE_EXTENDED := preload(ROOT + "house_2.png")
const HOUSE_TALL := preload(ROOT + "house_3.png")
## The townsfolk's houses in turn: cottage, extended house, tall house.
const HOMES: Array[Texture2D] = [preload(ROOT + "house.png"), HOUSE_EXTENDED, HOUSE_TALL]
## Second-level pictures of every yard building (tools/art/bake_citadel_upgrades.py, Blender).
## A leveled building (CampaignState.LEVELED) shows its own at rank 2, the bow school from its
## second research stage (SCHOOL_DRESSED); the rest wait in reserve for a second rank (the
## market and the houses have their painted pictures above).
const UPGRADED: Dictionary[String, Texture2D] = {
	"smithy": preload(ROOT + "smithy_2.png"),
	"warehouse": preload(ROOT + "warehouse_2.png"),
	"guild": preload(ROOT + "guild_2.png"),
	"infirmary": preload(ROOT + "infirmary_2.png"),
	"barracks": preload(ROOT + "barracks_2.png"),
	"tenement": preload(ROOT + "tenement_2.png"),
	"quarry": preload(ROOT + "quarry_2.png"),
	"tiltyard": preload(ROOT + "tiltyard_2.png"),
	"school": preload(ROOT + "school_2.png"),
	"war_school": preload(ROOT + "war_school_2.png"),
	"cathedral": preload(ROOT + "cathedral_2.png"),
	"chapel": preload(ROOT + "chapel_2.png"),
	"armory": preload(ROOT + "armory_2.png"),
	"mercenary_camp": preload(ROOT + "mercenary_camp_2.png"),
}
## The bow school wears its second picture from this research stage on (BowSchool, 0.26.0).
const SCHOOL_DRESSED: int = 2
## The forge's sparks rise every 38 ticks (tick / 38.0): one pose a tick.
const FORGE_PERIOD: int = 38
## The upgrades are baked at 4 px per world px and drawn at that size, never narrower than the
## first level's plot width.
const UPGRADED_DENSITY: float = 4.0
## The second smithy's hearth (sparks), as a share of the drawn width from the foot.
const UPGRADED_HEARTH := Vector2(-0.0502, -0.1397)
const TENEMENTS: Array[Texture2D] = [
	preload(ROOT + "income_house.png"), preload(ROOT + "income_house_slate.png")
]
## Residential plots west of the keep, away from the service yard and the gate road.
const TENEMENT_PLOTS: Array[Vector2] = [Vector2(-222, -90), Vector2(-223, 154)]
const BUILDINGS: Dictionary[String, Texture2D] = {
	"market": preload(ROOT + "market.png"),
	"smithy": preload(ROOT + "smithy.png"),
	"warehouse": STORE,
	"guild": preload(ROOT + "guild.png"),
	"infirmary": preload(ROOT + "infirmary.png"),
	"barracks": preload(ROOT + "barracks.png"),
	"tenement": TENEMENTS[0],
	"castle": KEEP,  ## the castle's upgrades: the keep itself, painted at its own place
	"house": preload(ROOT + "house.png"),
	"quarry": preload(ROOT + "quarry.png"),
	"tiltyard": preload(ROOT + "tiltyard.png"),
	"school": preload(ROOT + "school.png"),
	"war_school": preload(ROOT + "war_school.png"),
	"chapel": preload(ROOT + "chapel.png"),
	"cathedral": preload(ROOT + "cathedral.png"),
	"armory": preload(ROOT + "armory.png"),
	"mercenary_camp": preload(ROOT + "mercenary_camp.png"),
}
const BACK_ROW: float = -215.0
const FRONT_ROW: float = 245.0
const PLOTS: Dictionary[String, Vector2] = {
	"guild": Vector2(-195.0, BACK_ROW),
	"barracks": Vector2(-52.0, BACK_ROW),
	"market": Vector2(90.0, BACK_ROW),
	"infirmary": Vector2(-120.0, FRONT_ROW),
	"smithy": Vector2(45.0, FRONT_ROW),
}
## The townsfolk's buildings (0.16.0): a row behind the back row and one before the front row,
## in the same columns (projected; CampaignBuildings.DEFAULT_PLOTS holds them in field px).
const SETTLEMENT_ROW_BACK: float = BACK_ROW - 130.0
const SETTLEMENT_ROW_FRONT: float = FRONT_ROW + 130.0
## The town's buildings (0.17.0): a third row behind the townsfolk's.
const TOWN_ROW: float = SETTLEMENT_ROW_BACK - 130.0
const SETTLEMENT_PLOTS: Dictionary[String, Vector2] = {
	"house": Vector2(-195.0, SETTLEMENT_ROW_BACK),
	"quarry": Vector2(-52.0, SETTLEMENT_ROW_BACK),
	"tiltyard": Vector2(90.0, SETTLEMENT_ROW_BACK),
	"school": Vector2(-120.0, SETTLEMENT_ROW_FRONT),
	"war_school": Vector2(45.0, SETTLEMENT_ROW_FRONT),
	"chapel": Vector2(-338.0, TOWN_ROW),
	"cathedral": Vector2(-195.0, TOWN_ROW),
	"armory": Vector2(-52.0, TOWN_ROW),
	"mercenary_camp": Vector2(90.0, TOWN_ROW),
}
const KEEP_FOOT := Vector2(-30.0, 26.0)

## While set, the ground shadows under painted sprites go into this batch (drawn on a canvas
## below, in one draw call: LandscapeLayer's moving works) instead of two circles each.
static var shadows: MeshBatch = null
## Set around a draw by LandscapeLayer: the castle upgrade's rank (the keep's dress).
static var keep_rank: int = 0


## A fitted sprite stays pinned to its simulation foot, including files with an uneven pivot.
class Plot:
	var building: SiegeBuilding
	var texture: Texture2D
	var foot: Vector2
	var width: float
	var pivot: float

	func body() -> Rect2:
		return CitadelBuildings.sprite_bounds(texture, foot, width, pivot)

	func extent() -> Rect2:
		var center := foot + Vector2(width * (0.59 - pivot), -3.0)
		var radius := width * Vector2(0.59, 0.59 * 0.26)
		return body().merge(Rect2(center - radius, radius * 2.0))


## Every building at its own fixed size on its foundation: a neighbour never resizes it
## (placement keeps building_room clear around each house instead).
static func fit_plots(siege: SiegeBattle, buildings: Dictionary = {}) -> Array[Plot]:
	var ordered: Array[SiegeBuilding] = siege.works.buildings.duplicate()
	ordered.sort_custom(
		func(a: SiegeBuilding, b: SiegeBuilding) -> bool: return a.point.y < b.point.y
	)
	var plots: Array[Plot] = []
	var houses := 0
	var homes := 0
	for building in ordered:
		if building.hp <= 0:
			continue
		var plot := Plot.new()
		plot.building = building
		plot.foot = BattleSpace.project(building.point)
		var nth := homes if building.kind == "house" else houses
		plot.texture = plot_texture(
			building.kind, DataConvert.to_int(buildings.get(building.kind), 1), nth
		)
		plot.width = plot_width(building.kind)
		plot.pivot = 0.5
		if plot.texture == MARKET_UPGRADED:
			plot.width = 148.0
			plot.pivot = 0.36
		elif plot.texture == HOUSE_EXTENDED:
			plot.width = 112.0
			plot.pivot = 0.43
		elif plot.texture == HOUSE_TALL:
			plot.width = 83.0
		elif plot.texture == UPGRADED.get(building.kind):
			plot.width = upgraded_width(building.kind)
		houses += int(building.kind == "tenement")
		homes += int(building.kind == "house")
		plots.append(plot)
	return plots


static func courtyard(
	canvas: Node2D, siege: SiegeBattle, plots: Array[Plot], tick: int, light := Color.WHITE
) -> void:
	var court := court_point(siege)
	for plot in plots:
		if plot.foot.y < court.y:
			_building(canvas, plot, tick, light)
	StonewatchStructures.keep_at(canvas, court + KEEP_FOOT, light, keep_rank)
	var keep := siege.keep
	var foot := court + KEEP_FOOT
	SiegeView.health_bar(canvas, func(on: Node2D) -> void: _keep_health(on, keep, foot))
	for plot in plots:
		if plot.foot.y >= court.y:
			_building(canvas, plot, tick, light)


## A health bar over the castle once it is hurt (SiegeKeep), red while the enemy holds it.
static func _keep_health(canvas: Node2D, keep: SiegeKeep, foot: Vector2) -> void:
	if keep.hp >= keep.max_hp and keep.held_ticks == 0:
		return
	var bar := Rect2(foot + Vector2(-60.0, -190.0), Vector2(120.0, 7.0))
	canvas.draw_rect(bar.grow(1.0), Color("1b1612"))
	var share := float(keep.hp) / float(maxi(1, keep.max_hp))
	var fill := Color("d9483b") if keep.held_ticks > 0 else SiegeView.DAMAGE_BAR
	canvas.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), fill)


## The keep's court: where the road from the gate meets the keep (projected).
static func court_point(siege: SiegeBattle) -> Vector2:
	var wall := siege.fortress
	return BattleSpace.project(
		Vector2(siege.objective_x, wall.center(wall.segments[wall.gate_index]).y)
	)


static func upgraded_width(key: String) -> float:
	return maxf(plot_width(key), UPGRADED[key].get_width() / UPGRADED_DENSITY)


static func plot_width(key: String) -> float:
	match key:
		"barracks":
			return 136.0
		"house":
			return 76.0
		"chapel":
			return 90.0
		"cathedral":
			return 165.0
	return 108.0


## Where [param key]'s picture is drawn around [param foot] (the keep for "keep").
static func footprint(key: String, foot: Vector2) -> Rect2:
	if key == "keep":
		return StonewatchStructures.keep_footprint(foot)
	var texture := BUILDINGS[key]
	var size := texture.get_size() * (plot_width(key) / texture.get_width())
	return Rect2(foot - size * Vector2(0.5, 0.96), size)


static func sprite_bounds(texture: Texture2D, foot: Vector2, width: float, pivot: float) -> Rect2:
	var size := texture.get_size() * (width / texture.get_width())
	return Rect2(foot - size * Vector2(pivot, 0.96), size)


static func _building(canvas: Node2D, plot: Plot, tick: int, light: Color) -> void:
	var building := plot.building
	if building.hp == 0:
		return
	var foot := plot.foot
	paint(canvas, plot.texture, foot, plot.width, Color(light, 1.0), plot.pivot)
	if building.kind == "smithy":
		var hearth := foot + Vector2(19, -27)
		if plot.texture == UPGRADED["smithy"]:
			hearth = foot + UPGRADED_HEARTH * plot.width
		_forge(canvas, hearth, tick)
	var health := func(on: Node2D) -> void:
		if building.hp > 0 and building.hp < building.max_hp:
			var bar := Rect2(foot + Vector2(-21.0, -78.0), Vector2(42.0, 4.0))
			on.draw_rect(bar, Color("1b1612"))
			bar.size.x *= float(building.hp) / building.max_hp
			on.draw_rect(bar, SiegeView.DAMAGE_BAR)
	SiegeView.health_bar(canvas, health)


## Upgrades keep their plot and ground anchor; leveled buildings take their second-level
## picture at rank 2. Houses and tenements are buildings of their own: the [param nth] one of
## its kind (in drawing order) wears the next of their pictures, so a street of them varies.
static func plot_texture(key: String, rank: int, nth: int = 0) -> Texture2D:
	match key:
		"tenement":
			return TENEMENTS[nth % TENEMENTS.size()]
		"market":
			if rank >= 2:
				return MARKET_UPGRADED
		"house":
			return HOMES[nth % HOMES.size()]
		"school":
			if rank >= 2:
				return UPGRADED["school"]  # the bow school's research, not a level
	if rank >= 2 and key in CampaignState.LEVELED and UPGRADED.has(key):
		return UPGRADED[key]
	return BUILDINGS[key]


static func paint(
	canvas: Node2D,
	texture: Texture2D,
	foot: Vector2,
	width: float,
	tint := Color.WHITE,
	pivot: float = 0.5,
	bearing: float = 1.0
) -> void:
	var center := foot + Vector2(width * (0.5 - pivot) * bearing, 0.0)
	var shade := center + Vector2(width * 0.09, -3)
	if shadows != null:
		shadows.ellipse(shade, width * 0.59, Color(0.14, 0.16, 0.12, 0.18), 0.26)
		shadows.ellipse(shade, width * 0.47, Color(0.14, 0.16, 0.12, 0.22), 0.26)
	else:
		canvas.draw_set_transform(shade, 0, Vector2(1, 0.26))
		var outer := Color(0.14, 0.16, 0.12, 0.18)
		canvas.draw_circle(Vector2.ZERO, width * 0.59, outer, true, -1, true)
		canvas.draw_circle(
			Vector2.ZERO, width * 0.47, Color(0.14, 0.16, 0.12, 0.22), true, -1, true
		)
		canvas.draw_set_transform(Vector2.ZERO)
	if bearing < 0.0:
		canvas.draw_set_transform(Vector2(2.0 * foot.x, 0.0), 0.0, Vector2(-1.0, 1.0))
	canvas.draw_texture_rect(texture, sprite_bounds(texture, foot, width, pivot), false, tint)
	if bearing < 0.0:
		canvas.draw_set_transform(Vector2.ZERO)


## The forge's sparks, a CanvasLoop of FORGE_PERIOD ticks.
static func _forge(canvas: Node2D, hearth: Vector2, tick: int) -> void:
	var pose := func(at: float) -> void: _sparks(canvas, hearth, at)
	CanvasLoop.paint(canvas, tick, FORGE_PERIOD, FORGE_PERIOD, pose)


static func _sparks(canvas: Node2D, hearth: Vector2, tick: float) -> void:
	for i in 5:
		var time := fposmod(tick / 38.0 + i * 0.43, 1.0)
		var at := hearth + Vector2(cos(time * 3.5 + i) * time * 13.0, -time * 32.0)
		var spark := Color(1.0, 0.68, 0.29, 0.67 * sin(time * PI))
		canvas.draw_line(at, at + Vector2(-1.0, 2.0), spark, 1.25, true)
