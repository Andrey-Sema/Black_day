class_name PackedHover
extends RefCounted
## A read-side hover query. The existing object selector remains the reference.
## Cache geometry once for each validated squad in one native generation.
## Native ownership never mutates a squad's definition (admission checks it;
## new squads are appended with one definition, and death compaction is stable).

const WIDTH: int = PackedBattleRead.ACTOR_WIDTH
const NONE: int = -1

var rebuilt: int = 0
var reused: int = 0
var roster_updates: int = 0

var _frame: PackedBattleRead
var _geometry: Dictionary[int, Geometry] = {}
var _highest_squad: int = 0


class Geometry:
	extends RefCounted
	var definition: UnitDef
	var team: int
	var half: float
	var height: float

	func _init(squad: SimSquad) -> void:
		definition = squad.def
		team = squad.team
		half = maxf(definition.radius * 1.2, BattleSpace.MIN_HALF_WIDTH)
		height = (
			BattleSpace.RIDER_HEIGHT if definition.has_tag(&"cavalry") else BattleSpace.BODY_HEIGHT
		)


## On a gap establish a new ordered metadata snapshot. On contiguous reports
## rows are authoritative: dead actors are absent, newly joined squads append.
## Geometry stays immutable, rather than copying every soldier's definition.
func prepare(world: SimWorld, display: SiegeDisplayFrame) -> bool:
	if _frame != null and _frame.current(world, display):
		return true
	var next := PackedBattleRead.capture(world, display)
	if next == null:
		clear()
		return false
	if next.adjacent_after(_frame) and _advance(world, next):
		reused += 1
	elif not _rebuild(world, next):
		clear()
		return false
	else:
		rebuilt += 1
	_frame = next
	return true


func clear() -> void:
	_frame = null
	_geometry = {}
	_highest_squad = 0


func _rebuild(world: SimWorld, read: PackedBattleRead) -> bool:
	var rows := read._borrow_actors_for_query()
	_geometry = {}
	_highest_squad = 0
	var first := 0
	for squad in world.squads:
		if not _register(world, rows, squad, first):
			return false
		first += squad.members.size()
	return first == world.units.size() and _changed_match(world, read)


func _advance(world: SimWorld, read: PackedBattleRead) -> bool:
	if read.roster_changed_after(_frame):
		var rows := read._borrow_actors_for_query()
		var first := world.units.size()
		var last := world.squads.size() - 1
		var arrivals: Array[SimSquad] = []
		for i in range(last, -1, -1):
			var squad := world.squads[i]
			if squad.id <= _highest_squad:
				break
			arrivals.push_front(squad)
			first -= squad.members.size()
		for squad in arrivals:
			if not _register(world, rows, squad, first):
				return false
			first += squad.members.size()
		if first != world.units.size():
			return false
		roster_updates += 1
	return _changed_match(world, read)


func _register(world: SimWorld, rows: PackedFloat64Array, squad: SimSquad, first: int) -> bool:
	if (
		squad.members.is_empty()
		or squad.id <= _highest_squad
		or first < 0
		or first + squad.members.size() > world.units.size()
	):
		return false
	var shape := Geometry.new(squad)
	for i in squad.members.size():
		var u := squad.members[i]
		var index := first + i
		if world.units[index] != u or not _actor_matches(rows, index, u, shape, squad.id):
			return false
	_geometry[squad.id] = shape
	_highest_squad = squad.id
	return true


## Facts include changes in identity, type, team and squad. Verify changed
## rows against the projected compatibility world before keeping metadata.
func _changed_match(world: SimWorld, read: PackedBattleRead) -> bool:
	var rows := read._borrow_actors_for_query()
	for index in read._borrow_facts_for_query():
		if index < 0 or index >= world.units.size():
			return false
		var u := world.units[index]
		var shape: Geometry = _geometry.get(u.squad_id)
		if shape == null or not _actor_matches(rows, index, u, shape, u.squad_id):
			return false
	return true


static func _actor_matches(
	rows: PackedFloat64Array, index: int, unit: SimUnit, shape: Geometry, squad_id: int
) -> bool:
	var at := index * WIDTH
	return (
		int(rows[at]) == unit.id
		and int(rows[at + 1]) == unit.squad_id
		and int(rows[at + 3]) == unit.team
		and squad_id == unit.squad_id
		and shape.team == unit.team
		and shape.definition == unit.def
	)


## Closest actor id for the player's side, then opposite side. Ties retain
## exact actor row order; empty result signals an unusable metadata snapshot.
func units_at(point: Vector2, alpha: float, team: int) -> PackedInt32Array:
	var closest := PackedInt32Array([NONE, NONE])
	if _frame == null:
		return closest
	var distances := PackedFloat64Array([INF, INF])
	var rows := _frame._borrow_actors_for_query()
	var last_squad := NONE
	var side := -1
	var half := 0.0
	var reach := 0.0
	var height := 0.0
	for at in range(0, rows.size(), WIDTH):
		var id := int(rows[at + 1])
		if id != last_squad:
			last_squad = id
			var shape: Geometry = _geometry.get(id)
			if shape == null or shape.team != int(rows[at + 3]):
				return PackedInt32Array()
			side = 0 if shape.team == team else (1 if shape.team == 1 - team else -1)
			half = shape.half
			reach = half + 1.0
			height = shape.height
		if side < 0:
			continue
		if absf(point.x - lerpf(rows[at + 21], rows[at + 6], alpha)) > reach + 1.0:
			continue
		var previous := Vector2(rows[at + 21], rows[at + 22])
		var pos := Vector2(rows[at + 6], rows[at + 7])
		var foot := BattleSpace.PROJECTION * previous.lerp(pos, alpha)
		foot -= Vector2(0.0, rows[at + 8] * BattleSpace.HEIGHT)
		if absf(point.x - foot.x) > reach:
			continue
		var body := Rect2(foot.x - half, foot.y - height, half * 2.0, height + half * 0.4)
		if not body.has_point(point):
			continue
		var distance := point.distance_squared_to(body.get_center())
		if distance < distances[side]:
			closest[side] = int(rows[at])
			distances[side] = distance
	return closest
