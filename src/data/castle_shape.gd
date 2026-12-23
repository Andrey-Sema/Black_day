class_name CastleShape
extends RefCounted
## One castle of data/siege.json "castles": which modules of its rear curtain are gates and
## where solid bastions stand out of it. Modules count from the north (0) to the south; a
## bastion thickens its modules, from [from] on, each by its own [depths] px towards the west
## field, so a pointed or a round work stands in the battle as it is drawn
## (tools/art/castles/plan.py works them out).

## Rear modules a gate must keep from the corners, bastions from each other, and plain
## curtain between a gate and a bastion (a gate crowded against a bastion's flank is both a
## poor gate and a cluttered picture).
const CORNER_GAP: int = 2
const BASTION_GAP: int = 1
const GATE_GAP: int = 1
const DEPTHS := Vector2(16.0, 240.0)

## A module whose walk one of the castle's own towers takes: nobody can be posted there.
const CLOSED: float = -999.0
const PLACES := Vector2(-60.0, 760.0)
## A stretch between two towers is shared out evenly, so a place can lie beside its module.
const ALONG := Vector2(-128.0, 192.0)
## How far a side wall may step out of the castle's front band.
const SWELL := Vector2(0.0, 600.0)
const PLAIN: Array[float] = [16.0, 16.0, -16.0, -16.0, 16.0, 48.0, 16.0, 48.0]
const RUNS: Array[String] = ["north", "rear", "south"]

var rear_gates := PackedInt32Array()
## The module of the north and of the south wall that is a gate, counted from the west; -1: none.
var side_gate: int = -1
## The garrison's places by run and module where they differ from the plain curtain's.
var places: Dictionary[String, Dictionary] = {}
## The drawn towers that shoot (RingTurrets) beside those of the corners and the gates.
var towers: Array[Watch] = []
## x = first module, y = last module, z = the greatest depth (px).
var bastions: Array[Vector3] = []
## The side walls' outlines by run ("north", "south"): x = how far each module's wall line
## stands out of the straight curtain, y = how much deeper than the curtain its masonry reaches
## back into the castle (a step of the wall, or the slope of a slanting one). Absent: straight.
var swells: Dictionary[String, PackedVector2Array] = {}
## The walls of the court, field walls a campaign starts with: from the middle of the court,
## z = 1 for one that lies west to east.
var inner: Array[Vector3] = []
## The towers at the ends of those walls: x, y from the middle of the court, 1 for a great one.
var guards: Array[Vector3] = []
## How far each module stands out, by module (absent: the plain curtain).
var _reach: Dictionary[int, float] = {}


## Reads one castle's shape; [param modules] rear modules; errors go to [param errors].
static func parse(
	row: Variant, modules: int, path: String, errors: PackedStringArray
) -> CastleShape:
	if not row is Dictionary:
		errors.append("%s must be an object" % path)
		return null
	var shape := CastleShape.new()
	var data: Dictionary = row
	var gates: Variant = data.get("rear_gates")
	if not gates is Array or (gates as Array).is_empty():
		errors.append("%s.rear_gates must list at least one module" % path)
		return null
	for raw: Variant in gates as Array:
		var module := DataConvert.to_int(raw, -1)
		if module < CORNER_GAP or module >= modules - CORNER_GAP or module in shape.rear_gates:
			errors.append("%s.rear_gates: bad module %s" % [path, str(raw)])
			return null
		shape.rear_gates.append(module)
	shape.rear_gates.sort()
	shape.side_gate = DataConvert.to_int(data.get("side_gate", -1), -2)
	if shape.side_gate < -1 or (shape.side_gate >= 0 and shape.side_gate < CORNER_GAP):
		errors.append("%s.side_gate: bad module" % path)
		return null
	var rows: Variant = data.get("bastions", [])
	if not rows is Array:
		errors.append("%s.bastions must be an array" % path)
		return null
	var last := -BASTION_GAP - 1
	for raw: Variant in rows as Array:
		var item: Dictionary = raw if raw is Dictionary else {}
		var first := DataConvert.to_int(item.get("from"), -1)
		var depths := _numbers(item.get("depths"))
		var end := first + depths.size() - 1
		var where := "%s.bastions[%d]" % [path, shape.bastions.size()]
		if first < 0 or end >= modules or end < first:
			errors.append("%s: modules %d..%d outside the curtain" % [where, first, end])
			return null
		var deepest := 0.0
		for i in depths.size():
			if not (depths[i] >= DEPTHS.x and depths[i] <= DEPTHS.y):
				errors.append("%s.depths outside %s..%s" % [where, DEPTHS.x, DEPTHS.y])
				return null
			deepest = maxf(deepest, depths[i])
			shape._reach[first + i] = depths[i]
		if first - last - 1 < BASTION_GAP:
			errors.append("%s: too close to the previous bastion (or out of order)" % where)
			return null
		for gate in shape.rear_gates:
			if gate >= first - GATE_GAP and gate <= end + GATE_GAP:
				errors.append("%s: gate %d inside or too near the bastion" % [where, gate])
				return null
		shape.bastions.append(Vector3(first, end, deepest))
		last = end
	for raw: Variant in data.get("inner", []) as Array:
		var cells := _numbers(raw)
		if cells.size() != 3:
			errors.append("%s.inner: a wall takes x, y and its way" % path)
			return null
		shape.inner.append(Vector3(cells[0], cells[1], cells[2]))
	for raw: Variant in data.get("guards", []) as Array:
		var cells := _numbers(raw)
		if cells.size() != 3:
			errors.append("%s.guards: a tower takes x, y and its size" % path)
			return null
		shape.guards.append(Vector3(cells[0], cells[1], cells[2]))
	if not shape._take_swells(data, path, errors):
		return null
	if not shape._take_towers(data.get("towers", []), path, errors):
		return null
	return shape if shape._take_places(data.get("places", {}), path, errors) else null


func _take_towers(raw: Variant, path: String, errors: PackedStringArray) -> bool:
	for item: Variant in raw as Array if raw is Array else []:
		var cells: Array = item if item is Array else []
		if cells.size() != 5 or not str(cells[3]) in RUNS:
			errors.append("%s.towers: a tower takes x, y, radius, run and module" % path)
			return false
		var tower := Watch.new()
		tower.at = Vector2(DataConvert.to_float(cells[0]), DataConvert.to_float(cells[1]))
		tower.radius = DataConvert.to_float(cells[2])
		tower.run = RUNS.find(str(cells[3]))
		tower.module = DataConvert.to_int(cells[4])
		towers.append(tower)
	return true


## A side wall's row: {"out": [...], "deep": [...]}, one number a module.
func _take_swells(data: Dictionary, path: String, errors: PackedStringArray) -> bool:
	for run: String in ["north", "south"]:
		if not data.has(run):
			continue
		var row: Dictionary = data[run] if data[run] is Dictionary else {}
		var out := _numbers(row.get("out"))
		var deep := _numbers(row.get("deep"))
		var rows := PackedVector2Array()
		var bad := out.is_empty() or out.size() != deep.size()
		for i in mini(out.size(), deep.size()):
			# The masonry never reaches into the straight castle behind the wall.
			bad = bad or not (out[i] >= SWELL.x and out[i] <= SWELL.y)
			bad = bad or not (deep[i] >= 0.0 and deep[i] <= out[i])
			rows.append(Vector2(out[i], deep[i]))
		if bad:
			errors.append("%s.%s: bad outline of the side wall" % [path, run])
			return false
		swells[run] = rows
	return true


## Module [param module] of [param run]: x = out, y = deep (zero on a straight wall).
func swell(run: String, module: int) -> Vector2:
	var rows: PackedVector2Array = swells.get(run, PackedVector2Array())
	return rows[module] if module < rows.size() else Vector2.ZERO


## [param raw]: by run, by module, four px outside the wall's line (the outer rank first), then
## the same four's px along the module; none where a tower takes the walk.
func _take_places(raw: Variant, path: String, errors: PackedStringArray) -> bool:
	var runs: Dictionary = raw if raw is Dictionary else {}
	for run in RUNS:
		var kept: Dictionary[int, PackedFloat32Array] = {}
		var rows: Variant = runs.get(run, {})
		if rows is Dictionary:
			for key: Variant in rows as Dictionary:
				var four := _numbers((rows as Dictionary)[key])
				var bad := four.size() != 8 and not four.is_empty()
				for i in four.size():
					var limits := PLACES if i < 4 else ALONG
					bad = bad or four[i] < limits.x or four[i] > limits.y
				if bad:
					errors.append("%s.places.%s: bad places of module %s" % [path, run, str(key)])
					return false
				kept[int(str(key))] = four
		places[run] = kept
	return true


## Whether nobody of [param module] stands at the parapet: a tower of the castle is in his way,
## and in the way of a ladder. [param places_of]: as seats() returns them.
static func behind_a_tower(places_of: PackedFloat32Array, module: int) -> bool:
	for i in 4:
		if places_of[module * 4 + i] >= 0.0:
			return false
	return true


## Every ring module's places in the order of SiegeRing.pieces: how far out each of the four
## stands, all modules, then how far along his module.
func seats(side: int, rear: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var along := PackedFloat32Array()
	for run in RUNS:
		var rows: Dictionary = places.get(run, {})
		for module in rear if run == "rear" else side:
			var plain := 0.0 if run == "rear" else swell(run, module).x
			var four: PackedFloat32Array = rows.get(module, PackedFloat32Array(PLAIN))
			for i in 4:
				if four.is_empty():
					out.append(CLOSED)
					along.append(PLAIN[4 + i])
				else:
					out.append(four[i] if rows.has(module) else plain + four[i])
					along.append(four[4 + i])
	out.append_array(along)
	return out


static func _numbers(raw: Variant) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if raw is Array:
		for value: Variant in raw as Array:
			out.append(DataConvert.to_float(value))
	return out


## How far module [param module] stands out of the curtain (0 off any bastion).
func reach(module: int) -> float:
	return _reach.get(module, 0.0)


## One drawn tower: [member at] from the middle of the court; it stands or falls with module
## [member module] of [member run] (an index of RUNS).
class Watch:
	var at: Vector2
	var radius: float
	var run: int
	var module: int
