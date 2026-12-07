class_name CastleDress
extends RefCounted
## The towers that make the keep's ring a castle: one design per campaign act
## (tools/art/paint_castle.py, assets/art/fortress/castle/castles.json). Corner towers stand at
## the ring's four corners pushed out along the diagonal, flanking towers along the rear curtain
## (and the side ones if a design asks: `sides`, none since the playtest), clear of the gates,
## the postern and the garrison's own towers. View only: the walls, gates and rules of the
## siege stay as they are.

## What one [method paint] call draws: every tower, or only the flanks or the corners (the far
## corners go over the ring's corner closures, which are drawn after the far flanks).
enum Part { ALL, FLANKS, CORNERS }

const INDEX_PATH: String = "res://assets/art/fortress/castle/castles.json"
const ACTS: int = 9
## The ring's corners in SiegeRing.corners order and their outward diagonals.
const CORNER_CELLS: Array[String] = ["ne", "nw", "sw", "se"]
const CORNER_OUT: Array[Vector2] = [Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1)]
## Atlas px per screen px (as the ramparts atlas).
const ATLAS_SCALE: float = 2.0
## How close (field px along the curtain) a flanking tower may come to a gate's or the
## postern's centre, and (screen px) to the foot of a tower the garrison built.
const GATE_CLEARANCE: float = 92.0
const TOWER_CLEARANCE: float = 64.0

## The act whose castle the landscape draws now (0: the first act's); set around a draw
## by LandscapeLayer, as WallGrowth.bare.
static var act: int = 0
static var _designs: Dictionary[int, Design] = {}


class Design:
	var name: String = ""
	var atlas: Texture2D
	var rects: Dictionary[String, Rect2] = {}
	var feet: Dictionary[String, Vector2] = {}
	var finials: Dictionary[String, Vector2] = {}
	## How far a corner tower's body reaches south of its foot (field px).
	var fronts: Dictionary[String, float] = {}
	var sides: int = 0
	var rear: int = 0
	var corner_reach: float = 0.0
	var flank_reach: float = 0.0


## One tower where it stands: its atlas cell, ground point and whether it flies a pennon.
class Placed:
	var cell: String
	var ground: Vector2
	var pennon: bool
	var phase: int

	func _init(kind: String, at: Vector2, flag: bool, order: int) -> void:
		cell = kind
		ground = at
		pennon = flag
		phase = order


## The act of a story scene (0 outside the story).
static func act_of(story: StoryCatalog, scene_id: String) -> int:
	if story == null or scene_id.is_empty() or not story.nodes.has(scene_id):
		return 0
	return DataConvert.to_int(story.nodes[scene_id].get("act"), 0)


## The design of [param for_act] (an act outside 1..ACTS gets the first act's).
static func design(for_act: int) -> Design:
	var key := for_act if for_act >= 1 and for_act <= ACTS else 1
	if _designs.has(key):
		return _designs[key]
	var result := Design.new()
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(INDEX_PATH))
	var index: Dictionary = raw if raw is Dictionary else {}
	var entry: Dictionary = index.get(str(key), {})
	result.name = str(entry.get("name", ""))
	var path := INDEX_PATH.get_base_dir().path_join(str(entry.get("atlas", "")))
	if ResourceLoader.exists(path, "Texture2D"):
		result.atlas = load(path) as Texture2D
	result.sides = DataConvert.to_int(entry.get("sides"), 0)
	result.rear = DataConvert.to_int(entry.get("rear"), 0)
	result.corner_reach = DataConvert.to_float(entry.get("corner_reach"), 0.0)
	result.flank_reach = DataConvert.to_float(entry.get("flank_reach"), 0.0)
	var cells: Dictionary = entry.get("cells", {})
	for cell: String in cells:
		var row: Dictionary = cells[cell]
		var rect: Array = row.get("rect", [0, 0, 0, 0])
		var foot: Array = row.get("foot", [0, 0])
		var finial: Array = row.get("finial", [0, 0])
		result.rects[cell] = Rect2(
			DataConvert.to_float(rect[0]),
			DataConvert.to_float(rect[1]),
			DataConvert.to_float(rect[2]),
			DataConvert.to_float(rect[3])
		)
		result.feet[cell] = Vector2(DataConvert.to_float(foot[0]), DataConvert.to_float(foot[1]))
		result.finials[cell] = Vector2(
			DataConvert.to_float(finial[0]), DataConvert.to_float(finial[1])
		)
		if row.has("front"):
			result.fronts[cell] = DataConvert.to_float(row["front"])

	_designs[key] = result
	return result


## Where the towers of [param plan] stand round the ring of [param siege] (none on a single
## wall). [param postern] is the north postern's ground point, if the scene has one.
static func placements(siege: SiegeBattle, plan: Design, postern := Vector2.INF) -> Array[Placed]:
	var placed: Array[Placed] = []
	var wall := siege.fortress
	var ring := wall.ring
	if ring == null:
		return placed
	for index in ring.corners.size():
		var at := ring.corners[index] + CORNER_OUT[index] * plan.corner_reach
		placed.append(Placed.new(CORNER_CELLS[index], at, true, index))
	var built := _built_feet(siege)
	var west := ring.rear_x
	var east := wall.x
	for k in plan.sides:
		var x := lerpf(west, east, float(k + 1) / float(plan.sides + 1))
		for run: int in [SiegeRing.TOP, SiegeRing.BOTTOM]:
			var north := run == SiegeRing.TOP
			var y := ring.north_y if north else ring.south_y
			var at := Vector2(x, y + (-plan.flank_reach if north else plan.flank_reach))
			if postern.is_finite() and absf(postern.x - x) < GATE_CLEARANCE:
				continue
			if _clear(at, built):
				placed.append(Placed.new("n" if north else "s", at, false, placed.size()))
	var gates: Array[float] = []
	for piece in ring.rear_sections():
		if piece.gate:
			gates.append(piece.center())
	# Bastions flank a castle's rear curtain themselves: it gets no towers besides them.
	var rear := plan.rear if ring.bastion_blocks.is_empty() else 0
	for y in rear_places(ring, gates, rear):
		var at := Vector2(west - plan.flank_reach, y)
		if _clear(at, built):
			placed.append(Placed.new("w", at, false, placed.size()))
	return placed


## [param count] places along the rear curtain: the stretches between and beyond its
## [param gates] (kept GATE_CLEARANCE from a gate and the corners) share them, the longest
## first, each spreading its own evenly.
static func rear_places(ring: SiegeRing, gates: Array[float], count: int) -> Array[float]:
	var blocked: Array[Vector2] = [Vector2(ring.north_y, ring.north_y)]
	for gate in gates:
		blocked.append(Vector2(gate, gate))
	blocked.append(Vector2(ring.south_y, ring.south_y))
	blocked.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var stretches: Array[Vector2] = []
	for i in blocked.size() - 1:
		var from := blocked[i].y + GATE_CLEARANCE
		var to := blocked[i + 1].x - GATE_CLEARANCE
		if to >= from:
			stretches.append(Vector2(from, to))
	var shares: Array[int] = []
	shares.resize(stretches.size())
	shares.fill(0)
	for k in count:
		var best := -1
		var room := -1.0
		for i in stretches.size():
			var length := stretches[i].y - stretches[i].x + GATE_CLEARANCE * 2.0
			var each := length / float(shares[i] + 1)
			if each > room:
				room = each
				best = i
		if best < 0 or room < GATE_CLEARANCE:
			break
		shares[best] += 1
	var places: Array[float] = []
	for i in stretches.size():
		for k in shares[i]:
			var t := float(k + 1) / float(shares[i] + 1)
			places.append(lerpf(stretches[i].x, stretches[i].y, t))
	places.sort()
	return places


static func _built_feet(siege: SiegeBattle) -> Array[Vector2]:
	var feet: Array[Vector2] = []
	for tower: SiegeTower in siege.towers.values():
		feet.append(MarchFortress.tower_foot(siege, tower.site))
	return feet


static func _clear(at: Vector2, built: Array[Vector2]) -> bool:
	var foot := BattleSpace.project(at)
	for other in built:
		if foot.distance_to(other) < TOWER_CLEARANCE:
			return false
	return true


## Paints the towers on the far side ([param near] false: north and rear) or the near side
## (south corners and flanks) of the ring, where the curtain beside them still stands;
## [param part] narrows it to the flanks or the corners.
static func paint(
	canvas: Node2D,
	siege: SiegeBattle,
	near: bool,
	tick: int,
	heraldry: int,
	light: Color,
	postern := Vector2.INF,
	part := Part.ALL
) -> void:
	var wall := siege.fortress
	if wall.ring == null:
		return
	var plan := design(act)
	if plan.atlas == null:
		return
	var middle := wall.bounds.get_center().y
	var tint := MarchFortress.stone_tint(light)
	for tower in placements(siege, plan, postern):
		var south := tower.ground.y > middle and tower.cell != "w"
		if south != near or not plan.rects.has(tower.cell) or not _stands(wall, tower):
			continue
		var corner := tower.cell in CORNER_CELLS
		if (part == Part.FLANKS and corner) or (part == Part.CORNERS and not corner):
			continue
		var rect := plan.rects[tower.cell]
		var foot := BattleSpace.project(tower.ground)
		var origin := foot - plan.feet[tower.cell] / ATLAS_SCALE
		canvas.draw_texture_rect_region(
			plan.atlas, Rect2(origin, rect.size / ATLAS_SCALE), rect, tint
		)
		if tower.pennon:
			MarchFortress.pennon(
				canvas,
				foot + plan.finials[tower.cell] + Vector2(0.0, 24.0),
				tick,
				heraldry,
				40 + tower.phase,
				light
			)


## Where the curtain running down the screen from the far corner [param index] (0 north-east,
## 1 north-west) comes out of its tower (field y), or INF if no tower stands there.
static func front_line(siege: SiegeBattle, index: int) -> float:
	var wall := siege.fortress
	if wall.ring == null:
		return INF
	var plan := design(act)
	var cell := CORNER_CELLS[index]
	if plan.atlas == null or not plan.fronts.has(cell):
		return INF
	if not MarchFortress.corner_stands(wall, wall.ring.corners[index]):
		return INF
	var ground := wall.ring.corners[index] + CORNER_OUT[index] * plan.corner_reach
	return ground.y + plan.fronts[cell]


## The door in a corner tower where a wall walk ends against it: a stone arch, two oak leaves
## and their rings, standing on the walk at screen [param sill] (its middle), sized to a walk
## [param half_width] wide.
static func door(canvas: Node2D, sill: Vector2, half_width: float, light: Color) -> void:
	var tint := MarchFortress.stone_tint(light)
	var half := half_width * 0.42
	var high := half_width * 0.85
	var arch := PackedVector2Array()
	var frame := PackedVector2Array()
	for step in 9:
		var angle := PI + PI * float(step) / 8.0
		var rim := Vector2(cos(angle), sin(angle))
		arch.append(sill + Vector2(0.0, -high + half) + rim * half)
		frame.append(sill + Vector2(0.0, -high + half) + rim * (half + 3.0))
	arch.append(sill + Vector2(half, 0.0))
	arch.append(sill + Vector2(-half, 0.0))
	frame.append(sill + Vector2(half + 3.0, 1.0))
	frame.append(sill + Vector2(-half - 3.0, 1.0))
	canvas.draw_colored_polygon(frame, Color("8d7c64") * tint)
	canvas.draw_colored_polygon(arch, Color("4b3320") * tint)
	var plank := Color(Color("2c1d12") * tint, 0.7)
	for k: float in [-0.5, 0.5]:
		var x := sill.x + half * k
		canvas.draw_line(Vector2(x, sill.y - high + half * 0.6), Vector2(x, sill.y), plank, 1.0)
	canvas.draw_line(Vector2(sill.x, sill.y - high), Vector2(sill.x, sill.y), plank, 1.4)
	var iron := Color("2a2622") * tint
	for band: float in [0.35, 0.75]:
		var y := sill.y - high * band
		canvas.draw_line(Vector2(sill.x - half, y), Vector2(sill.x + half, y), iron, 1.0)
	for side: float in [-1.0, 1.0]:
		canvas.draw_circle(sill + Vector2(side * 2.6, -high * 0.5), 1.1, Color("b09a66") * tint)
	# The arch's shade on the walk before the door.
	canvas.draw_rect(
		Rect2(sill + Vector2(-half - 3.0, 0.0), Vector2(half * 2.0 + 6.0, 3.0)),
		Color(0.08, 0.06, 0.04, 0.25)
	)


## A tower stands while the curtain it is built into stands (a corner: either curtain).
static func _stands(wall: SiegeFortress, tower: Placed) -> bool:
	var ring := wall.ring
	var probe := tower.ground
	match tower.cell:
		"n":
			probe.y = ring.north_y
		"s":
			probe.y = ring.south_y
		"w":
			probe.x = ring.rear_x
		_:
			var index := CORNER_CELLS.find(tower.cell)
			return MarchFortress.corner_stands(wall, ring.corners[index])
	for piece in ring.pieces:
		if ring.rect(piece).has_point(probe):
			return piece.hp > 0 and not piece.dismantled
	return true
