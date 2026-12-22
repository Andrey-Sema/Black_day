class_name RingTurretLayout
extends RefCounted
## Authored anchors shared by the simulation and the castle artwork.
## Texture resources stay in CastleDress. No drawing state influences the battle.

const INDEX_PATH: String = "res://assets/art/fortress/castle/castles.json"
const ACTS: int = 9
const CORNER_CELLS: Array[String] = ["ne", "nw", "sw", "se"]
const CORNER_OUT: Array[Vector2] = [Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1)]
const GATE_CLEARANCE: float = 92.0
## A castle drawn whole (tools/art/castles/plan.py) has its corner towers here, off the corner.
const CASTLE_CORNER_REACH: float = 18.0
## The two equal towers of a gatehouse stand this far out and to either side of its axis.
const GATE_TOWER_REACH: float = 74.0
const GATE_TOWER_SPREAD: float = 47.0

static var _index: Dictionary = {}


class Placed:
	var cell: String
	var ground: Vector2
	var outward: Vector2
	var pennon: bool
	var phase: int
	var section: int

	func _init(kind: String, at: Vector2, normal: Vector2, order: int, anchor: int) -> void:
		cell = kind
		ground = at
		outward = normal.normalized()
		pennon = kind in CORNER_CELLS
		phase = order
		section = anchor


static func act_key(act: int) -> int:
	return act if act >= 1 and act <= ACTS else 1


static func entry(act: int) -> Dictionary:
	if _index.is_empty():
		var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(INDEX_PATH))
		if raw is Dictionary:
			_index = raw
	return _index.get(str(act_key(act)), {})


static func corners(wall: SiegeFortress, act: int) -> Array[Placed]:
	var placed: Array[Placed] = []
	var ring := wall.ring
	if ring == null:
		return placed
	var corner_reach := DataConvert.to_float(entry(act).get("corner_reach"))
	if ring.shape_id > 0:
		corner_reach = CASTLE_CORNER_REACH
	for index in ring.corners.size():
		var corner := ring.corners[index]
		var outward := CORNER_OUT[index]
		var section := (
			wall.section_at(corner.y) if outward.x > 0.0 else ring.rear_section_at(corner.y)
		)
		placed.append(
			Placed.new(
				CORNER_CELLS[index], corner + outward * corner_reach, outward, index, section.index
			)
		)
	return placed


static func live_positions(wall: SiegeFortress, act: int) -> Array[Placed]:
	var placed := corners(wall, act)
	if wall.ring == null:
		return placed
	for gate in wall.gates:
		var outward := wall.outward(gate)
		var ground := wall.center(gate)
		ground += outward * (GATE_TOWER_REACH + wall.half_width - 2.0) * 0.5
		var spread := maxf(GATE_TOWER_SPREAD, wall.gate_half_opening + 20.0)
		for side: float in [1.0, -1.0]:
			var foot := ground + Vector2(0.0, spread * side)
			placed.append(Placed.new("gate", foot, outward, placed.size(), gate.index))
	return placed


static func positions(wall: SiegeFortress, act: int, postern: Vector2) -> Array[Placed]:
	var placed := corners(wall, act)
	var ring := wall.ring
	if ring == null:
		return placed
	var plan := entry(act)
	var flank_reach := DataConvert.to_float(plan.get("flank_reach"))
	var west := ring.rear_x
	var east := wall.x
	var sides := DataConvert.to_int(plan.get("sides"))
	for k in sides:
		var x := lerpf(west, east, float(k + 1) / float(sides + 1))
		if postern.is_finite() and absf(postern.x - x) < GATE_CLEARANCE:
			continue
		for run: int in [SiegeRing.TOP, SiegeRing.BOTTOM]:
			var north := run == SiegeRing.TOP
			var outward := Vector2.UP if north else Vector2.DOWN
			var y := ring.north_y if north else ring.south_y
			for piece in ring.pieces:
				if ring.run_of(piece) == run and piece.contains(x):
					placed.append(
						Placed.new(
							"n" if north else "s",
							Vector2(x, y) + outward * flank_reach,
							outward,
							placed.size(),
							piece.index
						)
					)
					break
	var gates: Array[float] = []
	for piece in ring.rear_sections():
		if piece.gate:
			gates.append(piece.center())
	# A bastioned curtain has no flanking towers in the authored profile.
	var rear := DataConvert.to_int(plan.get("rear")) if ring.bastion_blocks.is_empty() else 0
	for y in rear_places(ring, gates, rear):
		var at := Vector2(west - flank_reach, y)
		placed.append(
			Placed.new("w", at, Vector2.LEFT, placed.size(), ring.rear_section_at(y).index)
		)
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
