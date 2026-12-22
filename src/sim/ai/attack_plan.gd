class_name AttackPlan
extends RefCounted
## How an assault wave forms up in front of the wall (AssaultDirector): attack
## formations. Each squad of the wave is hired straight into its place in the formation, and
## its own ranks follow it (shields close up under the screen, shooters spread out). The
## director picks the formation from what the defenders field (see choose()).

enum Kind {COLUMN, LINE, WEDGE, ECHELON, CRESCENT, PINCER, SCREEN, W, A, T, DIAMOND, SPADE, CLOVER}

## English names for notices (data/i18n has them).
const NAMES: Array[String] = [
	"column",
	"line",
	"wedge",
	"echelon",
	"crescent",
	"pincer",
	"shield screen",
	"W",
	"A",
	"T",
	"diamond",
	"spade",
	"clover"
]
## Distance between squads standing abreast (px across the field) ...
const FILE_GAP: float = 150.0
## ... and between rows (px from the wall).
const ROW_GAP: float = 110.0
## The front row stands this far from the wall.
const FRONT: float = 140.0
## Pincer jaws close on the sections on either side of the main one (px off its middle).
const JAW: float = 170.0
## Squads abreast in a row of the line and the crescent.
const ROW_WIDTH: int = 5
## Where scouts judge overlapping tower fire in front of a section.
const FORMATION_SCOUT_DEPTH: float = 180.0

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
		Kind.W:
			var file := _abreast(index % ROW_WIDTH) / FILE_GAP
			spot = Vector2(
				FRONT + (index / ROW_WIDTH) * ROW_GAP + fposmod(absf(file), 2.0) * ROW_GAP,
				file * FILE_GAP
			)
		Kind.A:
			spot = _wedge(index)
			if index >= 3 and index % 3 == 0:
				spot.y *= 0.5
		Kind.T:
			spot = (
				Vector2(FRONT, _abreast(index))
				if index < ROW_WIDTH
				else Vector2(FRONT + (index - 4) * ROW_GAP, _abreast(index % 2) * 0.6)
			)
		Kind.DIAMOND:
			spot = _diamond(index)
		Kind.SPADE:
			spot = _wedge(index)
			if index < 6:
				spot.y *= 1.2
			else:
				spot = Vector2(FRONT + (index - 3) * ROW_GAP, _abreast(index % 3) * 0.55)
		Kind.CLOVER:
			var petal := index % 3
			var rank := index / 3
			spot = Vector2(
				FRONT + rank * ROW_GAP + (ROW_GAP if petal != 0 else 0.0),
				_abreast(petal) * 1.8 + _abreast(rank % 3) * 0.6
			)
	if kind != Kind.SCREEN:
		spot += _role_offset(def, index)
	spot.x = minf(spot.x, 780.0)
	spot.y = clampf(spot.y, -390.0, 390.0)
	return spot


## Heavier foot lead; light foot follow. Shooters work from behind them and riders cover the sides.
static func _role_offset(def: UnitDef, index: int) -> Vector2:
	if def.has_tag(&"cavalry"):
		return Vector2(90.0, -110.0 if index % 2 == 0 else 110.0)
	if def.is_ranged() or def.has_tag(&"healer"):
		return Vector2(155.0, 0.0)
	if def.has_tag(&"shield") or def.has_tag(&"armored") or def.has_tag(&"polearm"):
		return Vector2.ZERO
	return Vector2(45.0, 0.0)


static func _diamond(index: int) -> Vector2:
	var ring := index / 8
	var spot := (
		[
			Vector2(0, 0),
			Vector2(1, -1),
			Vector2(1, 1),
			Vector2(2, -2),
			Vector2(2, 2),
			Vector2(3, -1),
			Vector2(3, 1),
			Vector2(4, 0)
		]
		as Array[Vector2]
	)
	var cell := spot[index % spot.size()]
	return Vector2(FRONT + (cell.x + ring * 4.0) * ROW_GAP, cell.y * FILE_GAP)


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
	var row := 1
	if def.has_tag(&"shield") or def.has_tag(&"armored") and not def.has_tag(&"cavalry"):
		row = 0
	elif def.is_ranged() or def.has_tag(&"healer"):
		row = 2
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


## Place a squad at a shared distance from its own rally marker, with a common march pace.
func mark_march(
	world: SimWorld,
	squad: SimSquad,
	point: Vector2,
	spawn_depth: float,
	release_distance: float,
	pace: float
) -> void:
	var wall := world.siege.fortress
	var edge := world.bounds.end.x - spawn_depth + 8.0
	var release := wall.x + release_distance + squad.lane_offset.x
	squad.assault_marker = Vector2(release, point.y)
	squad.anchor = Vector2(edge + squad.lane_offset.x, point.y).clamp(
		wall.bounds.position + Vector2(30, 30), wall.bounds.end - Vector2(40, 30)
	)
	var water := world.water if not squad.def.flyer else null
	if water != null:
		squad.anchor = water.dry(squad.anchor, squad.def.radius)
		squad.assault_marker = water.dry(squad.assault_marker, squad.def.radius)
	squad.prev_anchor = squad.anchor
	for unit in squad.members:
		unit.pos = world.clamp_to_field(squad.slot_position(unit.slot_index))
		if water != null:
			unit.pos = water.step(squad.anchor, unit.pos, unit.def.radius)
		unit.prev_pos = unit.pos
		world.grid.move(unit)
	squad.march_speed = (
		pace * SideStats.enemy_soldier_pace(world) / (squad.def.speed * squad.speed_factor)
	)


static func march_to_marker(world: SimWorld, squad: SimSquad) -> bool:
	if not squad.assault_marker.is_finite():
		return false
	if squad.anchor.x > squad.assault_marker.x + 4.0 and squad.mode != SimSquad.Mode.ENGAGE:
		SquadAI.move_for_siege(world, squad, squad.assault_marker, 3.0)
		return true
	squad.assault_marker = Vector2.INF
	squad.lane_offset = Vector2.ZERO
	squad.march_speed = 1.0
	return false


## Pick a compatible drill for the force being sent. The position within the short list
## varies by wave, so the defenders can still exploit openings in the plan.
static func variants(world: SimWorld, initial: Kind) -> Array[Kind]:
	match initial:
		Kind.SCREEN, Kind.LINE:
			return [initial]
		Kind.WEDGE:
			return [Kind.WEDGE, Kind.A, Kind.SPADE]
		Kind.PINCER:
			return [Kind.PINCER, Kind.W, Kind.CLOVER]
	if world.front == null:
		return [Kind.COLUMN, Kind.ECHELON, Kind.CRESCENT, Kind.T]
	return _faction_formations(world)


static func _faction_formations(world: SimWorld) -> Array[Kind]:
	var doctrine := world.front.faction
	var special := world.db.get_unit(StringName(str(doctrine["special"])))
	var line := world.db.get_unit(StringName(str(doctrine["line"])))
	if special.is_ranged():
		return [Kind.T, Kind.ECHELON, Kind.DIAMOND]
	if line.has_tag(&"armored") or line.has_tag(&"shield"):
		return [Kind.DIAMOND, Kind.A, Kind.WEDGE]
	var choices: Array[Kind] = [Kind.COLUMN, Kind.ECHELON, Kind.CRESCENT]
	if special.flyer or special.has_tag(&"cavalry"):
		choices = [Kind.CRESCENT, Kind.CLOVER, Kind.W]
	return choices


## Nearby towers can hit this approach even when the section itself has an empty slot. Only
## towers the attackers can see count (0.21.0): those on the wall and those out on the field
## before it, not one hidden in the courtyard; and a sector tower only when the approach lies in
## its field of fire (its blind side is a way in).
static func crossfire(siege: SiegeBattle, section: SiegeSegment) -> float:
	var cost := 0.0
	var wall := siege.fortress
	var west := wall.west_section(section.index)
	var center := wall.face(section, 1, FORMATION_SCOUT_DEPTH)
	for tower: SiegeTower in siege.towers.values():
		if tower.section != section.index:
			cost += _tower_pressure(siege, tower, center)
	for tower in siege.works.towers:
		var visible := tower.ground.x <= wall.ring.rear_x if west else seen(wall, tower)
		if visible:
			cost += _tower_pressure(siege, tower, center)
	return minf(220.0, cost)


## Whether the attackers outside can see [param tower]: every tower on the wall, a field tower
## only before the keep's wall (one in the courtyard shows only by its shots, DangerMap).
static func seen(wall: SiegeFortress, tower: SiegeTower) -> bool:
	return not tower.on_field() or tower.ground.x >= wall.x


static func _tower_pressure(siege: SiegeBattle, tower: SiegeTower, at: Vector2) -> float:
	if tower.hp <= 0 or tower.profile.damage <= 0:
		return 0.0
	var point := tower.point(siege.fortress)
	if not tower.covers(point, at):
		return 0.0
	var distance := point.distance_to(at)
	var reach := TowerLines.reach(siege, tower) * 0.8
	return clampf(1.0 - distance / reach, 0.0, 1.0) * 100.0
