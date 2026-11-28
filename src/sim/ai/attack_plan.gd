class_name AttackPlan
extends RefCounted
## How an assault wave forms up in front of the wall (AssaultDirector): seven attack
## formations. Each squad of the wave is hired straight into its place in the formation, and
## its own ranks follow it (shields close up under the screen, shooters spread out). The
## director picks the formation from what the defenders field (see choose()).

enum Kind { COLUMN, LINE, WEDGE, ECHELON, CRESCENT, PINCER, SCREEN }

## English names for notices (data/i18n has them).
const NAMES: Array[String] = [
	"column", "line", "wedge", "echelon", "crescent", "pincer", "shield screen"
]
## Distance between squads standing abreast (px across the field) ...
const FILE_GAP: float = 95.0
## ... and between rows (px from the wall).
const ROW_GAP: float = 85.0
## The front row stands this far from the wall.
const FRONT: float = 140.0
## Pincer jaws close on the sections on either side of the main one (px off its middle).
const JAW: float = 170.0
## Squads abreast in a row of the line and the crescent.
const ROW_WIDTH: int = 5

var kind: Kind
var _placed: int = 0
var _rows: Dictionary[int, int] = {}  ## screen: squads placed per row


func _init(p_kind: Kind) -> void:
	kind = p_kind


func title() -> String:
	return NAMES[kind]


## The formation for the next wave: a screen against many shooters, a line of braced pikes
## against riders, a wedge at an open or broken entrance, pincers when two fronts are
## sworn, else the drill of the day ([param turn] rotates it deterministically).
static func choose(threat: Vector2i, opening: bool, two_fronts: bool, turn: int) -> Kind:
	if threat.x >= 6 and threat.x > threat.y * 2:
		return Kind.SCREEN
	if threat.y >= 3:
		return Kind.LINE
	if opening:
		return Kind.WEDGE
	if two_fronts:
		return Kind.PINCER
	var drill: Array[Kind] = [Kind.COLUMN, Kind.ECHELON, Kind.CRESCENT, Kind.LINE, Kind.WEDGE]
	return drill[posmod(turn, drill.size())]


## Offset of the next squad ([param def]) from the middle of its lane: x is the distance
## from the wall, y the shift across the field. [param distance] is where the plain column
## would have put it.
func place(def: UnitDef, distance: float) -> Vector2:
	var index := _placed
	_placed += 1
	var spot := Vector2(distance, 0.0)
	match kind:
		Kind.LINE:
			spot = Vector2(FRONT + (index / ROW_WIDTH) * ROW_GAP, _abreast(index % ROW_WIDTH))
		Kind.WEDGE:
			spot = _wedge(index)
		Kind.ECHELON:
			spot = Vector2(FRONT + index * ROW_GAP * 0.6, (index - 2) * FILE_GAP * 0.7)
		Kind.CRESCENT:
			var file := _abreast(index % ROW_WIDTH) / FILE_GAP
			var horns := absf(file) * ROW_GAP * 0.55
			var depth := FRONT + ROW_GAP * 1.1 - horns + (index / ROW_WIDTH) * ROW_GAP
			spot = Vector2(depth, file * FILE_GAP)
		Kind.PINCER:
			var side := -1.0 if index % 2 == 0 else 1.0
			var rank := index / 2
			spot = Vector2(FRONT + rank * ROW_GAP * 0.7, side * JAW + ((rank % 2) - 0.5) * 30.0)
		Kind.SCREEN:
			spot = _screen(def)
	return spot


## Wedge: one squad at the point, then rows of two, three, ... behind it.
static func _wedge(index: int) -> Vector2:
	var row := 0
	var first := 0
	while first + row + 1 <= index:
		first += row + 1
		row += 1
	var across := float(index - first) - row * 0.5
	return Vector2(FRONT + row * ROW_GAP * 0.8, across * FILE_GAP)


## Shield screen: shields and foot in front, shooters behind them, the rest in reserve.
func _screen(def: UnitDef) -> Vector2:
	var row := 2
	if def.has_tag(&"shield") or (not def.is_ranged() and def.has_tag(&"infantry")):
		row = 0
	elif def.is_ranged():
		row = 1
	var count: int = _rows.get(row, 0)
	_rows[row] = count + 1
	var depth := FRONT + row * ROW_GAP + (count / ROW_WIDTH) * ROW_GAP * 0.6
	return Vector2(depth, _abreast(count % ROW_WIDTH))


## Squad formation the wave's [param def] squads take in this plan.
func formation_for(def: UnitDef) -> FormationDef.Kind:
	if kind == Kind.SCREEN and def.has_tag(&"shield"):
		return FormationDef.Kind.TURTLE
	if def.is_ranged() and kind in [Kind.SCREEN, Kind.CRESCENT, Kind.PINCER, Kind.LINE]:
		return FormationDef.Kind.LOOSE
	return FormationDef.Kind.TIGHT


## Shift across the field of file [param file] of a row: 0, +1, -1, +2, -2 gaps.
static func _abreast(file: int) -> float:
	var step := (file + 1) / 2
	return float(step if file % 2 == 1 else -step) * FILE_GAP
