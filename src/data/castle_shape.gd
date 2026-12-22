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
const PLACES := Vector2(-40.0, 280.0)
const PLAIN: Array[float] = [16.0, 16.0, -16.0, -16.0]
const RUNS: Array[String] = ["north", "rear", "south"]

var rear_gates := PackedInt32Array()
## The garrison's places by run and module where they differ from the plain curtain's.
var places: Dictionary[String, Dictionary] = {}
## x = first module, y = last module, z = the greatest depth (px).
var bastions: Array[Vector3] = []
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
	return shape if shape._take_places(data.get("places", {}), path, errors) else null


## [param raw]: by run, by module, four px outside the wall's line (the outer rank first), or
## none where a tower takes the walk.
func _take_places(raw: Variant, path: String, errors: PackedStringArray) -> bool:
	var runs: Dictionary = raw if raw is Dictionary else {}
	for run in RUNS:
		var kept: Dictionary[int, PackedFloat32Array] = {}
		var rows: Variant = runs.get(run, {})
		if rows is Dictionary:
			for key: Variant in rows as Dictionary:
				var four := _numbers((rows as Dictionary)[key])
				var bad := four.size() != 4 and not four.is_empty()
				for value in four:
					bad = bad or value < PLACES.x or value > PLACES.y
				if bad:
					errors.append("%s.places.%s: bad places of module %s" % [path, run, str(key)])
					return false
				kept[int(str(key))] = four
		places[run] = kept
	return true


## Every ring module's places in the order of SiegeRing.pieces.
func seats(side: int, rear: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for run in RUNS:
		var rows: Dictionary = places.get(run, {})
		for module in rear if run == "rear" else side:
			var four: PackedFloat32Array = rows.get(module, PackedFloat32Array(PLAIN))
			for i in 4:
				out.append(CLOSED if four.is_empty() else four[i])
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
