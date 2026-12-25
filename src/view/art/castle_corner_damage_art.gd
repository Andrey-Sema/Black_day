extends RefCounted
## Registered expanded corner ruins. The intact/light/heavy coordinates remain the authored
## tower rectangle; only the fallen sprite may include a small piece of ground below it.

const ROOT := StructureDamageArt.ROOT + "keeps/"
## How far a ruin may reach past the sides of its tower.
const SPILL: float = 4.0


static func read(
	id: int, density: float, whole: Rect2, authored: Dictionary[String, Rect2]
) -> Dictionary[String, Rect2]:
	var path := ROOT + "castle_%d_corner_ruins.json" % id
	if not FileAccess.file_exists(path):
		return {}
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	if not raw is Dictionary:
		return {}
	# The sheets are cut to their ink, a pixel or two closer with every bake: a ruin that spills
	# over its tower's sides may pass their edge.
	var room := whole.grow_individual(SPILL, 0.0, SPILL, 0.0)
	return decode(raw as Dictionary, id, density, room, authored)


## [param whole] with the ground its fallen corner towers cover.
static func with_ruins(whole: Rect2, ruins: Dictionary[String, Rect2]) -> Rect2:
	for side in ruins:
		whole = whole.merge(ruins[side])
	return whole


static func decode(
	document: Dictionary, id: int, density: float, whole: Rect2, authored: Dictionary[String, Rect2]
) -> Dictionary[String, Rect2]:
	var out: Dictionary[String, Rect2] = {}
	if DataConvert.to_float(document.get("density"), -1.0) != density:
		return out
	var raw: Variant = document.get("corners")
	if not raw is Dictionary:
		return out
	var rows: Dictionary = raw
	for side: String in RingTurretLayout.CORNER_CELLS:
		var row: Variant = rows.get(side)
		if not row is Dictionary or not authored.has(side):
			continue
		var entry: Dictionary = row
		if str(entry.get("path")) != "castle_%d_%s_ruin.png" % [id, side]:
			continue
		var area := CastleGatePairArt._rect(entry.get("world_rect"))
		var old := authored[side]
		# This is a narrow extension of the previous envelope, not a new arbitrary wall
		# patch. Reject a wrong orientation, sheet, or accidental registration of a gate.
		if (
			not area.has_area()
			or not area.encloses(old)
			or not whole.encloses(area)
			or area.position.y != old.position.y
			or old.position.x - area.position.x > SPILL
			or area.end.x - old.end.x > SPILL
			or area.end.y - old.end.y > 72.0
		):
			continue
		out[side] = area
	return out


## The bake can round a half-raster-pixel down or up, never resize or shift the artwork.
## Only the registered corner path uses this allowance. All other assets are exact sizes.
static func picture(
	key: String, damage: StructureDamageArt.Stage, area: Rect2, density: float
) -> Texture2D:
	if damage == StructureDamageArt.Stage.INTACT:
		return null
	var target := area.size * density
	for x: float in [floorf(target.x), ceilf(target.x)]:
		for y: float in [floorf(target.y), ceilf(target.y)]:
			var image := StructureDamageArt.texture(key, damage, Vector2(x, y))
			if image != null:
				return image
	return null
