class_name CitadelBuildings
extends RefCounted
## Courtyard modules share a straight front elevation and use ground-level anchors.
## Where they stand first is the simulation's to say (CampaignBuildings.DEFAULT_PLOTS).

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
const KEEP_FOOT := Vector2(0.0, 50.0)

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
static func fit_plots(
	siege: SiegeBattle, buildings: Dictionary = {}, include_ruins: bool = false
) -> Array[Plot]:
	var ordered: Array[SiegeBuilding] = siege.works.buildings.duplicate()
	ordered.sort_custom(
		func(a: SiegeBuilding, b: SiegeBuilding) -> bool: return a.point.y < b.point.y
	)
	var plots: Array[Plot] = []
	var houses := 0
	var homes := 0
	for building in ordered:
		var nth := homes if building.kind == "house" else houses
		houses += int(building.kind == "tenement")
		homes += int(building.kind == "house")
		if building.hp <= 0 and not include_ruins:
			continue
		var plot := Plot.new()
		plot.building = building
		plot.foot = BattleSpace.project(building.point)
		plot.texture = plot_texture(
			building.kind, DataConvert.to_int(buildings.get(building.kind), 1), nth
		)
		plot.width = plot_width(building.kind)
		plot.pivot = 0.5
		if building.kind == CourtResidences.KIND:
			_residence_picture(plot, CourtResidences.look(siege, building.point))
		elif plot.texture == MARKET_UPGRADED:
			plot.width = 148.0
			plot.pivot = 0.36
		elif plot.texture == HOUSE_EXTENDED:
			plot.width = 112.0
			plot.pivot = 0.43
		elif plot.texture == HOUSE_TALL:
			plot.width = 83.0
		elif plot.texture == UPGRADED.get(building.kind):
			plot.width = upgraded_width(building.kind)
		plots.append(plot)
	return plots


## Existing homes retain their authored variant, not the rank of purchased housing.
static func _residence_picture(plot: Plot, look: int) -> void:
	match look:
		1:
			plot.texture = HOUSE_EXTENDED
			plot.width = 108.0
			plot.pivot = 0.43
		2:
			plot.texture = HOUSE_TALL
			plot.width = 80.0
		3:
			plot.texture = TENEMENTS[1]
			plot.width = 96.0
		_:
			plot.texture = HOMES[0]
			plot.width = 76.0


## People and picking do not use ruins as active buildings or as the old standing cover.
static func life_key(plots: Array[Plot]) -> int:
	var standing := 0
	for plot in plots:
		standing = standing * 31 + int(plot.building.hp > 0)
	return standing


## The keep at its own place, with its health bar.
static func keep(canvas: Node2D, siege: SiegeBattle, light: Color) -> void:
	var foot := court_point(siege) + KEEP_FOOT
	var castle := siege.keep
	StonewatchStructures.keep_at(
		canvas, foot, light, keep_rank, StructureDamageArt.stage(castle.hp, castle.max_hp)
	)
	SiegeView.health_bar(canvas, func(on: Node2D) -> void: _keep_health(on, castle, foot))


## The condition of the castle once it is hurt (SiegeKeep).
static func _keep_health(canvas: Node2D, castle: SiegeKeep, foot: Vector2) -> void:
	var at := foot + Vector2(-60.0, -190.0)
	SiegeView.condition_bar(canvas, at, 120.0, castle.hp, castle.max_hp)


## The keep's court: where the road from the gate meets the keep (projected).
static func court_point(siege: SiegeBattle) -> Vector2:
	return BattleSpace.project(siege.court)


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


static func building_at(canvas: Node2D, plot: Plot, tick: int, light: Color) -> void:
	var building := plot.building
	var damage := StructureDamageArt.stage(building.hp, building.max_hp)
	var picture := damage_picture(plot.texture, damage)
	if picture == null and damage == StructureDamageArt.Stage.RUIN:
		return
	var foot := plot.foot
	var painted := picture if picture != null else plot.texture
	paint(canvas, painted, foot, plot.width, Color(light, 1.0), plot.pivot)
	if damage == StructureDamageArt.Stage.HEAVY or damage == StructureDamageArt.Stage.RUIN:
		SmokeArt.smoulder(canvas, plot.body(), tick, building.hp <= 0)
	if (
		building.hp > 0
		and building.kind == CourtResidences.KIND
		and absi(roundi(building.point.x)) % 20 < 10
	):
		var body := plot.body()
		CitadelCourt.paint_chimney_smoke(
			canvas, body.position + body.size * Vector2(0.17, 0.02), tick
		)
	if building.hp > 0 and building.kind == "smithy":
		var hearth := foot + Vector2(19, -27)
		if plot.texture == UPGRADED["smithy"]:
			hearth = foot + UPGRADED_HEARTH * plot.width
		_forge(canvas, hearth, tick)
	var health := func(on: Node2D) -> void:
		var at := foot + Vector2(-21.0, -78.0)
		SiegeView.condition_bar(on, at, 42.0, building.hp, building.max_hp)
	SiegeView.health_bar(canvas, health)


## Distinct plots include house variations, research levels, and upgraded shops.
static func damage_picture(pristine: Texture2D, damage: StructureDamageArt.Stage) -> Texture2D:
	var key := "buildings/" + pristine.resource_path.get_file().get_basename()
	return StructureDamageArt.texture(key, damage, pristine.get_size())


## Upgrades keep their plot and ground anchor; leveled buildings take their second-level
## picture at rank 2. Houses and tenements are buildings of their own: the [param nth] one of
## its kind (in drawing order) wears the next of their pictures, so a street of them varies.
static func plot_texture(key: String, rank: int, nth: int = 0) -> Texture2D:
	match key:
		CourtResidences.KIND:
			return HOMES[0]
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
