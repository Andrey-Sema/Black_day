class_name CastleShape
extends RefCounted
## The rear curtain of one act's castle (data/siege.json "castles"): which of its modules are
## gates and where solid bastions stand out of it. Modules count from the north (0) to the
## south; a bastion thickens modules [from, to] by [depth] px towards the west field, so the
## wall keeps its sections (and the campaign its saves) while its outline gains salients.

## Rear modules a gate or bastion must keep from the corners, bastions from each other, and
## plain curtain between a gate and a bastion (a gate crowded against a bastion's flank is
## both a poor gate and a cluttered picture).
const CORNER_GAP: int = 2
const BASTION_GAP: int = 2
const GATE_GAP: int = 2
const DEPTHS := Vector2(64.0, 192.0)

var rear_gates := PackedInt32Array()
## x = first module, y = last module, z = depth (px).
var bastions: Array[Vector3] = []


## Reads one act's shape; [param modules] rear modules; errors go to [param errors].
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
		var end := DataConvert.to_int(item.get("to"), -1)
		var depth := DataConvert.to_float(item.get("depth"), 0.0)
		var where := "%s.bastions[%d]" % [path, shape.bastions.size()]
		if first < CORNER_GAP or end >= modules - CORNER_GAP or end < first:
			errors.append("%s: modules %d..%d outside the curtain" % [where, first, end])
			return null
		if depth < DEPTHS.x or depth > DEPTHS.y:
			errors.append("%s.depth outside %s..%s" % [where, DEPTHS.x, DEPTHS.y])
			return null
		if first - last - 1 < BASTION_GAP:
			errors.append("%s: too close to the previous bastion (or out of order)" % where)
			return null
		for gate in shape.rear_gates:
			if gate >= first - GATE_GAP and gate <= end + GATE_GAP:
				errors.append("%s: gate %d inside or too near the bastion" % [where, gate])
				return null
		shape.bastions.append(Vector3(first, end, depth))
		last = end
	return shape


## How far module [param module] stands out of the curtain (0 off any bastion).
func reach(module: int) -> float:
	for bastion in bastions:
		if module >= int(bastion.x) and module <= int(bastion.y):
			return bastion.z
	return 0.0
