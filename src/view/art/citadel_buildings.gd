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
	"cathedral": Vector2(-195.0, TOWN_ROW),
	"armory": Vector2(-52.0, TOWN_ROW),
	"mercenary_camp": Vector2(90.0, TOWN_ROW),
}
const KEEP_FOOT := Vector2(-30.0, 26.0)


static func courtyard(
	canvas: Node2D, siege: SiegeBattle, buildings: Dictionary, tick: int, light := Color.WHITE
) -> void:
	var court := court_point(siege)
	var ordered: Array[SiegeBuilding] = siege.works.buildings.duplicate()
	ordered.sort_custom(
		func(a: SiegeBuilding, b: SiegeBuilding) -> bool: return a.point.y < b.point.y
	)
	var houses := 0
	for building in ordered:
		if building.point.y * BattleSpace.DEPTH < court.y:
			_building(canvas, building, tick, light, houses, buildings)
			houses += int(building.kind == "tenement")
	StonewatchStructures.keep_at(canvas, court + KEEP_FOOT, light)
	_keep_health(canvas, siege.keep, court + KEEP_FOOT)
	for building in ordered:
		if building.point.y * BattleSpace.DEPTH >= court.y:
			_building(canvas, building, tick, light, houses, buildings)
			houses += int(building.kind == "tenement")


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


static func plot_width(key: String) -> float:
	match key:
		"barracks":
			return 136.0
		"house":
			return 76.0
	return 108.0


## Where [param key]'s picture is drawn around [param foot] (the keep for "keep").
static func footprint(key: String, foot: Vector2) -> Rect2:
	if key == "keep":
		return StonewatchStructures.keep_footprint(foot)
	var texture := BUILDINGS[key]
	var size := texture.get_size() * (plot_width(key) / texture.get_width())
	return Rect2(foot - size * Vector2(0.5, 0.96), size)


static func _building(
	canvas: Node2D,
	building: SiegeBuilding,
	tick: int,
	light: Color,
	house: int,
	buildings: Dictionary
) -> void:
	if building.hp == 0:
		return
	var foot := BattleSpace.project(building.point)
	var key := building.kind
	var rank := DataConvert.to_int(buildings.get(key), 1)
	var texture := plot_texture(key, rank, house)
	var width := plot_width(key)
	var pivot := 0.5
	if texture == MARKET_UPGRADED:
		width = 148.0
		pivot = 0.36
	elif texture == HOUSE_EXTENDED:
		width = 112.0
		pivot = 0.43
	elif texture == HOUSE_TALL:
		width = 83.0
	paint(canvas, texture, foot, width, Color(light, 1.0), pivot)
	if key == "smithy":
		_forge(canvas, foot, tick)
	if building.hp < building.max_hp:
		var bar := Rect2(foot + Vector2(-21.0, -78.0), Vector2(42.0, 4.0))
		canvas.draw_rect(bar, Color("1b1612"))
		bar.size.x *= float(building.hp) / building.max_hp
		canvas.draw_rect(bar, SiegeView.DAMAGE_BAR)


## Upgrades keep their plot and ground anchor. Housing changes appearance twice across six ranks.
static func plot_texture(key: String, rank: int, house: int = 0) -> Texture2D:
	match key:
		"tenement":
			return TENEMENTS[house % TENEMENTS.size()]
		"market":
			if rank >= 2:
				return MARKET_UPGRADED
		"house":
			if rank >= 5:
				return HOUSE_TALL
			if rank >= 3:
				return HOUSE_EXTENDED
	return BUILDINGS[key]


static func paint(
	canvas: Node2D,
	texture: Texture2D,
	foot: Vector2,
	width: float,
	tint := Color.WHITE,
	pivot: float = 0.5
) -> void:
	var size := texture.get_size() * (width / texture.get_width())
	var center := foot + Vector2(width * (0.5 - pivot), 0.0)
	canvas.draw_set_transform(center + Vector2(width * 0.09, -3), 0, Vector2(1, 0.26))
	canvas.draw_circle(Vector2.ZERO, width * 0.59, Color(0.14, 0.16, 0.12, 0.18), true, -1, true)
	canvas.draw_circle(Vector2.ZERO, width * 0.47, Color(0.14, 0.16, 0.12, 0.22), true, -1, true)
	canvas.draw_set_transform(Vector2.ZERO)
	canvas.draw_texture_rect(texture, Rect2(foot - size * Vector2(pivot, 0.96), size), false, tint)


static func _forge(canvas: Node2D, foot: Vector2, tick: int) -> void:
	var hearth := foot + Vector2(19, -27)
	for i in 5:
		var time := fposmod(tick / 38.0 + i * 0.43, 1.0)
		var at := hearth + Vector2(cos(time * 3.5 + i) * time * 13.0, -time * 32.0)
		var spark := Color(1.0, 0.68, 0.29, 0.67 * sin(time * PI))
		canvas.draw_line(at, at + Vector2(-1.0, 2.0), spark, 1.25, true)
