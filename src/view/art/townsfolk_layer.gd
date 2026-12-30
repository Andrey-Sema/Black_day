class_name TownsfolkLayer
extends Node2D
## The keep's townsfolk going about their day (0.17.0): as many people as the houses hold walk,
## hurry and run between the keep's buildings on errands of their own (haggling at the market,
## fetching water, carrying sacks, chatting, praying, running to the keep) and the quarry's
## crew works its yard. Only in the morning and at night: when the assault begins they run for
## cover. Pure decoration: own dice, own clock, never touches the battle. The world is read only
## in [method show_town] (after SimRunner.collect); every frame draws from its own copies.
## Figures are drawn by hand until the painted townsfolk sheet comes (TownsfolkArt).

enum Errand { STROLL, TRADE, WATER, CARRY, CHAT, PRAY, HURRY, WORK, HIDE, OUT }

## Most people on screen (the houses hold 24, the quarry 8, the castle's homes send out 12).
const MAX_FOLK: int = 44
## Walking speeds (projected px per second) and how long a stop lasts.
const WALK: float = 26.0
const RUN: float = 70.0
const STOP_MIN: float = 2.0
const STOP_MAX: float = 7.0
## The paved service street east of the keep and the lanes just before the building rows
## (court-relative, projected; CitadelCourt.SURFACES). Someone walking behind a building is
## hidden by it ([member _covers]): this layer is drawn over the whole courtyard.
const STREET_X: float = 205.0
const LANE_GAP: float = 9.0
const GATE_ROAD := Vector2(560.0, 0.0)
const FIGURE_HEIGHT: float = 34.0
## How far past a door or gate someone going out walks before stopping (projected px), and
## the share of errands that lead out of the walls (0.26.0: the decorative doors, WallDoors).
const OUT_REACH := Vector2(40.0, 150.0)
const OUT_SHARE: float = 0.08
## Ground px between a passage's ends and the masonry.
const PASSAGE_CLEARANCE: float = 14.0
const CLOTHES: Array[Color] = [
	Color("6f5a3e"),
	Color("51603f"),
	Color("7a4b3a"),
	Color("4b5566"),
	Color("8a7a55"),
	Color("5e4a5e")
]
const SKIN: Array[Color] = [Color("e0b890"), Color("c99a72"), Color("a8774f"), Color("efcaa2")]


class Walker:
	extends RefCounted
	var pos := Vector2.ZERO
	var path: PackedVector2Array = []
	var errand: Errand = Errand.STROLL
	var speed: float = WALK
	var wait: float = 0.0
	var step: float = 0.0  ## leg phase
	var clock: float = 0.0  ## seconds alive (gestures)
	var facing: float = 1.0
	var clothes: Color
	var skin: Color
	var hood: bool = false
	var variant: int = 0  ## painted sheet (TownsfolkArt)
	var load: int = 0  ## 0 nothing, 1 sack, 2 bucket, 3 basket on the head
	var worker: bool = false
	var gone: bool = false


var walkers: Array[Walker] = []
var _dice := RandomNumberGenerator.new()
var _court := Vector2.ZERO
var _doors: Dictionary[String, Vector2] = {}
var _homes: PackedVector2Array = []
## Pictures of the courtyard's buildings (Rect2) and their foot lines (y in the rect's w):
## a figure behind one, overlapping it, is not drawn.
var _covers: Array[Rect2] = []
var _cover_feet: PackedFloat32Array = []
## The ways through the walls (projected): the inner and the outer end of each passage (doors,
## the rear gates, the front gate), and the outward direction of each. Townsfolk cross the
## walls only there; inside the masonry (and beyond the far north wall) nobody is drawn.
var _passages: Array[PackedVector2Array] = []
var _passage_out: PackedVector2Array = []
var _courtyard := Rect2()
var _masonry: Array[Rect2] = []
var _revision: int = -1
var _peaceful: bool = false
var _hostile: bool = false  ## an enemy's castle: no homes of ours in it
var _wanted: int = 0
var _crew: int = 0


func _init() -> void:
	_dice.seed = 1709


## Takes what the town looks like this frame: [param folk] townsfolk and [param crew] quarry
## workers, out in [param peaceful] times (morning, night) and hiding otherwise.
func show_town(
	world: SimWorld,
	folk: int,
	crew: int,
	peaceful: bool,
	plots: Array[CitadelBuildings.Plot] = [],
	replotted: bool = false
) -> void:
	if world == null or world.siege == null:
		_wanted = 0
		_crew = 0
		walkers.clear()
		return
	_hostile = world.attacker_controlled
	if world.siege.works.revision != _revision or _doors.is_empty() or replotted:
		_revision = world.siege.works.revision
		_read_places(world.siege, plots)
	_peaceful = peaceful
	_wanted = clampi(folk, 0, MAX_FOLK) if not _homes.is_empty() else 0
	_crew = clampi(crew, 0, MAX_FOLK - _wanted) if _doors.has("quarry") else 0


func _read_places(siege: SiegeBattle, plots: Array[CitadelBuildings.Plot]) -> void:
	_court = CitadelBuildings.court_point(siege)
	_doors.clear()
	_homes.clear()
	_covers.clear()
	_cover_feet.clear()
	var keep_foot := _court + CitadelBuildings.KEEP_FOOT
	_cover(CitadelBuildings.footprint("keep", keep_foot), keep_foot.y)
	for prop: Array in [
		[CitadelCourt.STABLE, CitadelCourt.STABLE_FOOT, CitadelCourt.STABLE_WIDTH],
		[CitadelCourt.SUPPLY_CART, CitadelCourt.CART_FOOT, CitadelCourt.CART_WIDTH],
		[CitadelCourt.WELL, CitadelCourt.WELL_FOOT, CitadelCourt.WELL_WIDTH],
		[CitadelCourt.BAKEHOUSE, CitadelCourt.BAKEHOUSE_FOOT, CitadelCourt.BAKEHOUSE_WIDTH],
	]:
		var foot: Vector2 = _court + (prop[1] as Vector2)
		var width: float = prop[2]
		_cover(CitadelCourt.footprint(prop[0] as Texture2D, foot, width), foot.y)
	var placed := plots if not plots.is_empty() else CitadelBuildings.fit_plots(siege)
	for plot in placed:
		var building := plot.building
		if building.hp <= 0:
			continue
		var base := BattleSpace.project(building.point)
		var door := base + Vector2(0.0, 6.0)
		_cover(plot.body(), base.y)
		if not _doors.has(building.kind):
			_doors[building.kind] = door
		if building.kind in ["house", "tenement"]:
			_homes.append(door)
	var town := CourtTown.of(siege, CourtTown.laid_for(), not _hostile)
	if not siege.residences_initialized:
		for home in town.homes:
			_cover(home.body(), home.foot.y)
	_doors["keep"] = _court + CitadelBuildings.KEEP_FOOT + Vector2(14.0, 8.0)
	_doors["well"] = _court + CitadelCourt.WELL_FOOT + Vector2(-26.0, 6.0)
	_doors["bakehouse"] = _court + CitadelCourt.BAKEHOUSE_FOOT + Vector2(-30.0, 6.0)
	_doors["stable"] = _court + CitadelCourt.STABLE_FOOT + Vector2(-40.0, 6.0)
	_doors["gate"] = _court + GATE_ROAD
	_read_passages(siege.fortress)
	# The row under the southern wall stands below the paving the lanes know: nobody walks out
	# of it, or he would go round through the gate.
	for home in town.homes:
		if inside(home.foot + Vector2(0.0, 6.0)):
			_homes.append(home.foot + Vector2(0.0, 6.0))


## The ways in and out of the walls, and the masonry that hides whoever is inside a passage.
func _read_passages(wall: SiegeFortress) -> void:
	_passages.clear()
	_passage_out.clear()
	_masonry.clear()
	_courtyard = Rect2()
	var ring := wall.ring
	if ring == null:
		return
	_courtyard = BattleSpace.PROJECTION * ring.courtyard
	for door in WallDoors.points(wall):
		var ends := WallDoors.passage(wall, door, PASSAGE_CLEARANCE)
		_add_passage(ends[0], ends[1])
	var depth := ring.half_width + PASSAGE_CLEARANCE
	for piece in ring.rear_sections():
		if piece.gate:
			var middle := ring.center(piece)
			_add_passage(middle + Vector2(depth, 0.0), middle - Vector2(depth, 0.0))
	var front := wall.center(wall.segments[wall.gate_index])
	_add_passage(front - Vector2(depth, 0.0), front + Vector2(depth, 0.0))
	for piece in ring.pieces:
		var band := BattleSpace.PROJECTION * ring.rect(piece)
		if ring.run_of(piece) == SiegeRing.TOP:
			band = band.expand(band.position - Vector2(0.0, 4000.0))  # behind the far wall
		_masonry.append(band)
	var front_band := Rect2(
		Vector2(wall.x - ring.half_width, ring.north_y), Vector2(ring.half_width * 2.0, 0.0)
	)
	front_band.size.y = ring.south_y - ring.north_y
	_masonry.append(BattleSpace.PROJECTION * front_band)


func _add_passage(inner: Vector2, outer: Vector2) -> void:
	var near := BattleSpace.project(inner)
	var far := BattleSpace.project(outer)
	_passages.append(PackedVector2Array([near, far]))
	_passage_out.append((far - near).normalized())


func _cover(picture: Rect2, foot_y: float) -> void:
	_covers.append(picture)
	_cover_feet.append(foot_y)


## Whether a figure standing at [param foot] is behind a building that hides it.
func hidden(foot: Vector2) -> bool:
	for band in _masonry:
		if band.has_point(foot):
			return true
	var figure := Rect2(foot - Vector2(6.0, FIGURE_HEIGHT), Vector2(12.0, FIGURE_HEIGHT))
	for i in _covers.size():
		if foot.y < _cover_feet[i] and _covers[i].intersects(figure):
			return true
	return false


func _process(delta: float) -> void:
	_populate()
	var left := false  # one pass, no closures: this runs every frame
	for walker in walkers:
		_advance(walker, minf(delta, 0.1))
		left = left or walker.gone
	var before := walkers.size()
	if left:
		walkers = walkers.filter(func(walker: Walker) -> bool: return not walker.gone)
	if not walkers.is_empty() or before > 0:
		queue_redraw()  # an empty courtyard is drawn once, then left alone


## Brings people out of the houses until there are as many as the town holds; in times of
## battle sends everyone home.
func _populate() -> void:
	var folk := 0
	var crew := 0
	for walker in walkers:
		if walker.errand == Errand.HIDE:
			continue
		if (
			not _peaceful
			or (walker.worker and crew >= _crew)
			or (not walker.worker and folk >= _wanted)
		):
			_hide(walker)
		elif walker.worker:
			crew += 1
		else:
			folk += 1
	if not _peaceful:
		return
	while folk < _wanted and walkers.size() < MAX_FOLK * 2:
		walkers.append(_born(false))
		folk += 1
	while crew < _crew and walkers.size() < MAX_FOLK * 2:
		walkers.append(_born(true))
		crew += 1


func _born(worker: bool) -> Walker:
	var walker := Walker.new()
	walker.worker = worker
	walker.clothes = CLOTHES[_dice.randi() % CLOTHES.size()]
	walker.skin = SKIN[_dice.randi() % SKIN.size()]
	walker.hood = _dice.randf() < 0.35
	walker.variant = TownsfolkArt.pick(_dice, worker)
	var home := _homes[_dice.randi() % _homes.size()] if not _homes.is_empty() else _doors["keep"]
	walker.pos = _doors.get("quarry", home) if worker else home
	walker.pos += Vector2(_dice.randf_range(-14.0, 14.0), _dice.randf_range(-2.0, 4.0))
	walker.wait = _dice.randf_range(0.0, 2.5)
	walker.errand = Errand.WORK if worker else Errand.STROLL
	return walker


func _hide(walker: Walker) -> void:
	walker.errand = Errand.HIDE
	walker.speed = RUN
	walker.load = 0
	walker.wait = 0.0
	var shelter := _nearest_home(walker.pos)
	walker.path = _route(walker.pos, shelter)


func _advance(walker: Walker, delta: float) -> void:
	walker.clock += delta
	if not walker.path.is_empty():
		var target := walker.path[0]
		var offset := target - walker.pos
		var stride := walker.speed * delta
		if absf(offset.x) > 0.5:
			walker.facing = signf(offset.x)
		walker.step += delta * walker.speed * 0.32
		if offset.length() <= stride:
			walker.pos = target
			walker.path.remove_at(0)
		else:
			walker.pos += offset / offset.length() * stride
		if walker.path.is_empty():
			_arrive(walker)
		return
	walker.wait -= delta
	if walker.wait <= 0.0:
		_next_errand(walker)


func _arrive(walker: Walker) -> void:
	if walker.errand == Errand.HIDE:
		walker.gone = true
		return
	walker.wait = _dice.randf_range(STOP_MIN, STOP_MAX)
	match walker.errand:
		Errand.WATER:
			walker.load = 2
		Errand.TRADE:
			walker.load = 3 if _dice.randf() < 0.5 else 1
		Errand.CARRY:
			walker.load = 0
		Errand.HURRY:
			walker.wait *= 0.4


## Chooses what the walker does next and where it goes.
func _next_errand(walker: Walker) -> void:
	walker.speed = WALK * _dice.randf_range(0.85, 1.15)
	if walker.worker:
		walker.errand = Errand.WORK
		var yard: Vector2 = _doors.get("quarry", walker.pos)
		var spot := yard + Vector2(_dice.randf_range(-38.0, 38.0), _dice.randf_range(0.0, 10.0))
		walker.path = PackedVector2Array([spot])
		walker.load = 1 if _dice.randf() < 0.3 else 0
		return
	var roll := _dice.randf()
	var goal := walker.pos
	if roll < 0.24 and _doors.has("market"):
		walker.errand = Errand.TRADE
		goal = (
			_doors["market"] + Vector2(_dice.randf_range(-30.0, 30.0), _dice.randf_range(2.0, 12.0))
		)
	elif roll < 0.38:
		walker.errand = Errand.WATER
		goal = _doors["well"]
	elif roll < 0.52:
		walker.errand = Errand.CARRY
		walker.load = 1
		var from: Vector2 = _doors.get("warehouse", _doors["bakehouse"])
		walker.path = _route(walker.pos, from)
		goal = _doors.get("barracks", _doors["keep"])
		walker.path.append_array(_route(from, goal))
		return
	elif roll < 0.62 and (_doors.has("cathedral") or _doors.has("chapel")):
		walker.errand = Errand.PRAY
		goal = _doors.get("cathedral", _doors.get("chapel"))
	elif roll < 0.74:
		walker.errand = Errand.HURRY
		walker.speed = RUN * _dice.randf_range(0.8, 1.1)
		goal = _doors["keep"] if _dice.randf() < 0.6 else _doors["gate"]
	elif roll < 0.80:
		walker.errand = Errand.CHAT
		goal = _meeting_point(walker)
	elif roll < 0.80 + OUT_SHARE and not _passages.is_empty():
		_go_out(walker)
		return
	else:
		walker.errand = Errand.STROLL
		var homes := _homes if not _homes.is_empty() else PackedVector2Array([_doors["keep"]])
		goal = homes[_dice.randi() % homes.size()]
	if walker.errand != Errand.WATER and walker.errand != Errand.TRADE:
		walker.load = 0
	walker.path = _route(walker.pos, goal)


## Sends [param walker] out through one of the passages to stand a while beyond the walls (the
## village, the fields), from where its next errand brings it back in.
func _go_out(walker: Walker) -> void:
	walker.errand = Errand.OUT
	walker.load = 1 if _dice.randf() < 0.3 else 0
	var pick := _dice.randi() % _passages.size()
	var outer := _passages[pick][1]
	var outward := _passage_out[pick]
	var aside := outward.orthogonal() * _dice.randf_range(-30.0, 30.0)
	var goal := outer + outward * _dice.randf_range(OUT_REACH.x, OUT_REACH.y) + aside
	walker.path = _route(walker.pos, goal)


## Somewhere beside another townsman, or the well.
func _meeting_point(walker: Walker) -> Vector2:
	for other in walkers:
		if (
			other != walker
			and not other.worker
			and other.path.is_empty()
			and other.errand != Errand.HIDE
		):
			return other.pos + Vector2(18.0 * (1.0 if _dice.randf() < 0.5 else -1.0), 2.0)
	return _doors["well"] + Vector2(20.0, 4.0)


## The way from [param from] to [param to]: within the walls along the courtyard's paving,
## outside them round the castle, and between the two through the nearest door or gate.
func _route(from: Vector2, to: Vector2) -> PackedVector2Array:
	var start_in := inside(from)
	if _passages.is_empty() or start_in == inside(to):
		return (
			_court_route(from, to) if start_in or _passages.is_empty() else _field_route(from, to)
		)
	var best := 0
	var best_cost := INF
	for i in _passages.size():
		var near := _passages[i][0 if start_in else 1]
		var far := _passages[i][1 if start_in else 0]
		var cost := from.distance_to(near) + to.distance_to(far)
		if cost < best_cost:
			best_cost = cost
			best = i
	var near_end := _passages[best][0 if start_in else 1]
	var far_end := _passages[best][1 if start_in else 0]
	var path := _court_route(from, near_end) if start_in else _field_route(from, near_end)
	path.append(far_end)
	path.append_array(_field_route(far_end, to) if start_in else _court_route(far_end, to))
	return path


## Whether [param point] (projected) is within the walls.
func inside(point: Vector2) -> bool:
	return _courtyard.size == Vector2.ZERO or _courtyard.has_point(point)


## The way between two points outside the walls: out along the nearer side of the castle first,
## so that the walk goes round the masonry, not over it.
func _field_route(from: Vector2, to: Vector2) -> PackedVector2Array:
	var path := PackedVector2Array()
	if from.x < _courtyard.position.x and to.x < _courtyard.position.x:
		path.append(Vector2(minf(from.x, to.x), from.y))
		path.append(Vector2(minf(from.x, to.x), to.y))
	elif from.x > _courtyard.end.x and to.x > _courtyard.end.x:
		path.append(Vector2(maxf(from.x, to.x), from.y))
		path.append(Vector2(maxf(from.x, to.x), to.y))
	path.append(to)
	return path


## The way from [param from] to [param to] along the courtyard's paving: down to the lane before
## its own row, along it to the service street, along the street to the goal's lane, then up.
func _court_route(from: Vector2, to: Vector2) -> PackedVector2Array:
	var street := _court.x + STREET_X + _dice.randf_range(-6.0, 6.0)
	var near_lane := from.y + LANE_GAP
	var far_lane := to.y + LANE_GAP
	var path := PackedVector2Array()
	if absf(from.y - to.y) < 30.0:
		path.append(Vector2(from.x, near_lane))
		path.append(Vector2(to.x, far_lane))
	else:
		path.append(Vector2(from.x, near_lane))
		path.append(Vector2(street, near_lane))
		path.append(Vector2(street, far_lane))
		path.append(Vector2(to.x, far_lane))
	path.append(to)
	return path


func _nearest_home(point: Vector2) -> Vector2:
	var best: Vector2 = _doors.get("keep", point)
	for home in _homes:
		if home.distance_squared_to(point) < best.distance_squared_to(point):
			best = home
	return best


func _draw() -> void:
	var order := walkers.duplicate()
	order.sort_custom(func(a: Walker, b: Walker) -> bool: return a.pos.y < b.pos.y)
	for walker: Walker in order:
		if hidden(walker.pos):
			continue
		TownsfolkArt.figure(self, walker.pos, walker.facing, walker.step, _pose(walker), walker)


static func _pose(walker: Walker) -> int:
	if not walker.path.is_empty():
		return TownsfolkArt.Pose.RUN if walker.speed > WALK * 1.6 else TownsfolkArt.Pose.WALK
	match walker.errand:
		Errand.TRADE, Errand.CHAT:
			return TownsfolkArt.Pose.TALK
		Errand.WORK:
			return TownsfolkArt.Pose.WORK
		Errand.PRAY:
			return TownsfolkArt.Pose.PRAY
	return TownsfolkArt.Pose.STAND
