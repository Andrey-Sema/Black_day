class_name CourtTown
extends RefCounted
## The living town inside the player's castle (0.41.0): ten homes of the residents along the
## lanes under the north and the south walls, avenue trees, gardens and the things people leave
## by their doors. Pure decoration: nothing here is in the simulation, so whatever the player
## builds, or a tower he raises, takes the place and the piece that stood there is gone. The
## ground shader cobbles the court and leaves the turf of [member Town.greens]; the pieces are
## drawn in one depth order with the buildings (FieldWorksArt).

const HOMES: int = 10
## People of those homes out and about in peaceful hours, besides the player's own townsfolk.
const RESIDENTS: int = 12
## Most beds of turf the ground shader takes (stonewatch_ground.gdshader, `court_greens`).
const MOST_GREENS: int = 40
## Where the homes stand along the lanes (field px from the middle of the court) and how far
## their doors keep from the lane. The south ones stand past their own height, so that no roof
## covers the lane.
const NORTH_ROW: Array[float] = [-470.0, -310.0, -150.0, 150.0, 310.0, 470.0]
const SOUTH_ROW: Array[float] = [-460.0, -300.0, 300.0, 460.0]
const NORTH_DOOR: float = -34.0
const SOUTH_DOOR: float = 222.0
## Ground a home needs between its foot and the wall (the south wall hides its own foot).
const NORTH_ROOM: float = 215.0
const SOUTH_ROOM: float = 120.0
## Pictures in turn: texture, drawn width, pivot, chimney (shares of the picture).
const NORTH_LOOKS: Array[int] = [1, 2, 0, 3, 0, 1]
const SOUTH_LOOKS: Array[int] = [2, 3, 1, 0]
## The alleys along the east and the west lane, and the trees round the keep and the homes.
const ALLEY_X: float = 588.0
const ALLEY_NORTH: Array[float] = [-590.0, -480.0, -370.0, -290.0]
const ALLEY_SOUTH: Array[float] = [310.0, 410.0, 510.0]
const TREES: Dictionary[String, Array] = {
	"summer": ["oak", "beech", "poplar", "birch"],
	"autumn": ["oak_autumn", "beech_autumn", "birch_autumn", "oak"],
	"winter": ["pine_snow", "dead", "pine_snow"],
	"ash": ["dead", "charred", "oak_autumn"],
}
const TREE_CLEAR: float = 22.0

static var _of: int = 0
static var _key: int = 0
static var _town: Town = null
static var _season_laid: String = "summer"


## One piece: a home (with a [member texture]) or a cell of the environment kit.
class Piece:
	extends RefCounted
	var point: Vector2  ## field px: the depth it is drawn at
	var foot: Vector2  ## projected px
	var texture: Texture2D = null
	var width: float = 0.0
	var pivot: float = 0.5
	var chimney := Vector2.INF
	var sheet: String = ""
	var cell: int = 0
	var size: float = 1.0

	func body() -> Rect2:
		if texture != null:
			return CitadelBuildings.sprite_bounds(texture, foot, width, pivot)
		return Rect2(foot - Vector2(14.0, 20.0), Vector2(28.0, 24.0))


class Town:
	extends RefCounted
	var homes: Array[Piece] = []
	var pieces: Array[Piece] = []  ## homes, trees and props, by depth
	var greens := PackedVector4Array()  ## projected centre and radii of each bed of turf


## The town of [param siege]'s castle; empty in an open fort and in an enemy's castle.
static func of(siege: SiegeBattle, season: String = "summer", friendly: bool = true) -> Town:
	var key := hash([siege.works.revision, siege.works.buildings.size(), season, friendly])
	if _town != null and _of == siege.get_instance_id() and _key == key:
		return _town
	_of = siege.get_instance_id()
	_key = key
	_season_laid = season
	_town = _lay(siege, season, friendly)
	return _town


## The season the town was last laid for.
static func laid_for() -> String:
	return _season_laid


static func _lay(siege: SiegeBattle, season: String, friendly: bool) -> Town:
	var town := Town.new()
	var ring := siege.fortress.ring
	if ring == null or not friendly:
		return town
	var court := siege.court
	var north := ring.courtyard.position.y + CastleWays.VERGE - court.y
	var south := ring.courtyard.end.y - CastleWays.SOUTH_VERGE - court.y
	var taken := _taken(siege)
	for i in NORTH_ROW.size():
		var at := Vector2(NORTH_ROW[i], north + NORTH_DOOR)
		var wall := ring.wall_line(ring.side_section_at(court.x + at.x, true)) - court.y
		if at.y - wall >= NORTH_ROOM:
			_home(town, court + at, NORTH_LOOKS[i], taken)
	for i in SOUTH_ROW.size():
		var at := Vector2(SOUTH_ROW[i], south + SOUTH_DOOR)
		var wall := ring.wall_line(ring.side_section_at(court.x + at.x, false)) - court.y
		if wall - at.y >= SOUTH_ROOM:
			_home(town, court + at, SOUTH_LOOKS[i], taken)
	for home in town.homes:
		taken.append(home.body().grow_individual(6.0, -30.0, 6.0, 8.0))
	_plant(town, siege, season, taken, north, south)
	town.pieces.append_array(town.homes)
	town.pieces.sort_custom(func(a: Piece, b: Piece) -> bool: return a.point.y < b.point.y)
	town.greens.resize(mini(town.greens.size(), MOST_GREENS))
	return town


## What the player has built, as the pictures on the ground (ruins keep their plots).
static func _taken(siege: SiegeBattle) -> Array[Rect2]:
	var taken: Array[Rect2] = []
	for plot in CitadelBuildings.fit_plots(siege, {}, true):
		taken.append(plot.body().grow_individual(6.0, -12.0, 6.0, 8.0))
	for wall in siege.works.walls:
		taken.append((BattleSpace.PROJECTION * siege.works.wall_rect(wall)).grow(10.0))
	for tower in siege.works.towers:
		taken.append((BattleSpace.PROJECTION * siege.works.tower_rect(tower)).grow(14.0))
	var point := CitadelBuildings.court_point(siege)
	taken.append(CitadelBuildings.footprint("keep", point + CitadelBuildings.KEEP_FOOT))
	for i in 2:
		taken.append(
			Rect2(point + CitadelCourt.SURFACES[i].position, CitadelCourt.SURFACES[i].size)
		)
	return taken


static func _home(town: Town, point: Vector2, look: int, taken: Array[Rect2]) -> void:
	var piece := Piece.new()
	piece.point = point
	piece.foot = BattleSpace.project(point)
	match look:
		1:
			piece.texture = CitadelBuildings.HOUSE_EXTENDED
			piece.width = 108.0
			piece.pivot = 0.43
			piece.chimney = Vector2(0.14, 0.02)
		2:
			piece.texture = CitadelBuildings.HOUSE_TALL
			piece.width = 80.0
			piece.chimney = Vector2(0.17, 0.02)
		3:
			piece.texture = CitadelBuildings.TENEMENTS[1]
			piece.width = 96.0
			piece.chimney = Vector2(0.16, 0.02)
		_:
			piece.texture = CitadelBuildings.HOMES[0]
			piece.width = 76.0
			piece.chimney = Vector2(0.24, 0.02)
	var body := piece.body()
	for other in taken:
		if other.intersects(body):
			return
	town.homes.append(piece)


static func _plant(
	town: Town, siege: SiegeBattle, season: String, taken: Array[Rect2], north: float, south: float
) -> void:
	var court := siege.court
	var dice := RandomNumberGenerator.new()
	dice.seed = hash("court town")
	var ways := CastleWays.of(siege.fortress, court)
	for side: float in [-1.0, 1.0]:
		for y: float in ALLEY_NORTH + ALLEY_SOUTH:
			_tree(town, dice, court + Vector2(side * ALLEY_X, y), season, taken, ways)
		_tree(town, dice, court + Vector2(side * 205.0, -148.0), season, taken, ways)
		_tree(town, dice, court + Vector2(side * 380.0, -150.0), season, taken, ways)
		# The homes' gardens behind the north row and before the south one.
		if town.homes.is_empty():
			continue
		for bed: Vector4 in [
			Vector4(160.0, north - 285.0, 100.0, 74.0),
			Vector4(330.0, north - 262.0, 96.0, 58.0),
			Vector4(465.0, north - 238.0, 72.0, 50.0),
			Vector4(235.0, south + 325.0, 88.0, 60.0),
			Vector4(385.0, south + 312.0, 100.0, 54.0),
		]:
			_green(town, court + Vector2(side * bed.x, bed.y), Vector2(bed.z, bed.w))
		for spot: Vector2 in [
			Vector2(95.0, north - 320.0),
			Vector2(175.0, north - 262.0),
			Vector2(228.0, north - 330.0),
			Vector2(300.0, north - 292.0),
			Vector2(385.0, north - 240.0),
			Vector2(470.0, north - 262.0),
			Vector2(190.0, south + 335.0),
			Vector2(300.0, south + 318.0),
			Vector2(440.0, south + 300.0),
		]:
			_tree(town, dice, court + Vector2(side * spot.x, spot.y), season, taken, ways, false)
		for spot: Vector2 in [
			Vector2(130.0, north - 262.0),
			Vector2(262.0, north - 270.0),
			Vector2(345.0, north - 232.0),
			Vector2(250.0, south + 300.0),
			Vector2(350.0, south + 345.0),
			Vector2(245.0, -128.0),
			Vector2(165.0, -160.0),
		]:
			var bushes := EnvironmentKit.cells("small", "bush")
			_stand(
				town,
				"small",
				bushes,
				court + Vector2(side * spot.x, spot.y),
				1.0,
				taken,
				dice.randi()
			)
		_tree(town, dice, court + Vector2(side * 560.0, north - 60.0), season, taken, ways)
		_tree(town, dice, court + Vector2(side * 560.0, south + 130.0), season, taken, ways)
		_tree(town, dice, court + Vector2(side * 75.0, south + 130.0), season, taken, ways)
	for row: Array in [
		["yard", "crates_sacks", Vector2(-232.0, north - 22.0)],
		["small", "barrels", Vector2(228.0, north - 24.0)],
		["yard", "woodpile", Vector2(-388.0, north - 26.0)],
		["yard", "laundry_line", Vector2(236.0, north - 215.0)],
		["yard", "beehives", Vector2(-330.0, north - 330.0)],
		["yard", "wheelbarrow", Vector2(392.0, north - 24.0)],
		["yard", "well", Vector2(-75.0, north - 130.0)],
		["yard", "market_stall", Vector2(88.0, north - 60.0)],
		["yard", "market_stall", Vector2(-215.0, south + 95.0)],
		["yard", "crates_sacks", Vector2(-165.0, south + 100.0)],
		["yard", "cart", Vector2(215.0, south + 90.0)],
		["yard", "pumpkins", Vector2(-380.0, south + 275.0)],
		["yard", "chicken_coop", Vector2(385.0, south + 285.0)],
		["yard", "trough", Vector2(-85.0, south + 215.0)],
	]:
		if not town.homes.is_empty():
			var at: Vector2 = court + (row[2] as Vector2)
			_stand(
				town, str(row[0]), EnvironmentKit.cells(str(row[0]), str(row[1])), at, 1.25, taken
			)


## A tree in its own round bed of turf ([param bed]) or in a garden laid already.
static func _tree(
	town: Town,
	dice: RandomNumberGenerator,
	point: Vector2,
	season: String,
	taken: Array[Rect2],
	ways: Array[CastleWays.Way],
	bed: bool = true
) -> void:
	var at := point + Vector2(dice.randf_range(-10.0, 10.0), dice.randf_range(-8.0, 8.0))
	var size := dice.randf_range(0.66, 0.84)
	var kinds: Array = TREES.get(season, TREES["summer"])
	var cells := EnvironmentKit.cells("trees", str(kinds[dice.randi() % kinds.size()]))
	if CastleWays.distance(ways, at) < TREE_CLEAR:
		return
	if _stand(town, "trees", cells, at, size, taken, dice.randi()) and bed:
		_green(town, at, Vector2(38.0, 30.0))


static func _green(town: Town, point: Vector2, radii: Vector2) -> void:
	var at := BattleSpace.project(point)
	var reach: Vector2 = BattleSpace.project(radii) - BattleSpace.project(Vector2.ZERO)
	town.greens.append(Vector4(at.x, at.y, reach.x, reach.y))


static func _stand(
	town: Town,
	sheet: String,
	cells: PackedInt32Array,
	point: Vector2,
	size: float,
	taken: Array[Rect2],
	pick: int = 0
) -> bool:
	if cells.is_empty():
		return false
	var piece := Piece.new()
	piece.point = point
	piece.foot = BattleSpace.project(point)
	piece.sheet = sheet
	piece.cell = cells[pick % cells.size()]
	piece.size = size
	var body := piece.body()
	for other in taken:
		if other.intersects(body):
			return false
	town.pieces.append(piece)
	return true


static func paint(canvas: Node2D, piece: Piece, tick: int, light: Color) -> void:
	var tint := Color(light, 1.0)
	if piece.texture == null:
		EnvironmentKit.stamp(
			canvas, EnvironmentKit.sheet(piece.sheet), piece.cell, piece.foot, piece.size, tint
		)
		return
	CitadelBuildings.paint(canvas, piece.texture, piece.foot, piece.width, tint, piece.pivot)
	var body := piece.body()
	# Every other hearth is lit.
	if absi(roundi(piece.point.x)) % 20 < 10:
		CitadelCourt.paint_chimney_smoke(canvas, body.position + body.size * piece.chimney, tick)


## The homes' lit doors at night, as the battle's air takes them (BattleAtmosphere).
static func lamps(siege: SiegeBattle, friendly: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	if siege.fortress.ring != null and friendly:
		for home in of(siege, laid_for(), friendly).homes:
			out.append(home.foot + Vector2(home.width * 0.3, -24.0))
	return out
