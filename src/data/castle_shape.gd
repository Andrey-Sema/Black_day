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
const BASTION_GAP: int = 2
const GATE_GAP: int = 2
const DEPTHS := Vector2(16.0, 192.0)

var rear_gates := PackedInt32Array()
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
	return shape


static func _numbers(raw: Variant) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if raw is Array:
		for value: Variant in raw as Array:
			out.append(DataConvert.to_float(value))
	return out


## How far module [param module] stands out of the curtain (0 off any bastion).
func reach(module: int) -> float:
	return _reach.get(module, 0.0)
