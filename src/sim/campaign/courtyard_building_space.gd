class_name CourtyardBuildingSpace
extends RefCounted
## Conservative projected facade envelopes, in world pixels. These are placement
## constraints, not collision bodies or texture loads. The 0.66 projection is
## shared by the authored courtyard artwork; images can only change within
## these envelopes. Keep the permanent service buildings' ground clear as well.

const DEPTH := 0.66
# Width left of foot, right of foot, height above foot, depth below it.
# Includes supported building variants/levels, so later upgrades still fit.
const ENVELOPES: Dictionary[String, Vector4] = {
	"house": Vector4(50, 64, 117, 5),
	"market": Vector4(54, 95, 102, 5),
	"cathedral": Vector4(83, 83, 214, 10),
	"chapel": Vector4(45, 45, 90, 5),
	"barracks": Vector4(68, 68, 118, 5),
	"smithy": Vector4(60, 60, 115, 5),
	"guild": Vector4(60, 60, 120, 5),
	"school": Vector4(61, 61, 115, 5),
	"war_school": Vector4(60, 60, 120, 5),
	"warehouse": Vector4(60, 60, 104, 5),
	"infirmary": Vector4(55, 55, 93, 5),
	"tenement": Vector4(54, 54, 110, 5),
	"quarry": Vector4(59, 59, 85, 5),
	"tiltyard": Vector4(62, 62, 80, 5),
	"armory": Vector4(54, 54, 105, 5),
	"mercenary_camp": Vector4(63, 63, 72, 5),
}
const RESIDENT_ENVELOPES: Array[Vector4] = [
	Vector4(38, 38, 98, 4),
	Vector4(47, 62, 88, 4),
	Vector4(40, 40, 111, 5),
	Vector4(48, 48, 94, 4),
]
# CitadelCourt's stable and bakehouse are permanent scenery, not saleable plots.
# Their offsets are projected pixels; the well and the cart also reserve space.
const SERVICE: Array[Vector4] = [
	Vector4(-204, 66, 151, 66),
	Vector4(204, 66, 110, 100),
	Vector4(-108, 106, 91, 36),
	Vector4(0, 116, 64, 70),
]


static func facade(siege: SiegeBattle, kind: String, point: Vector2) -> Rect2:
	var e: Vector4 = ENVELOPES.get(kind, Vector4(54, 54, 110, 5))
	if kind == CourtResidences.KIND:
		e = RESIDENT_ENVELOPES[CourtResidences.look(siege, point)]
	return Rect2(point * Vector2(1, DEPTH) - Vector2(e.x, e.z), Vector2(e.x + e.y, e.z + e.w))


static func obstructs(siege: SiegeBattle, kind: String, point: Vector2) -> bool:
	var body := facade(siege, kind, point).grow(-3.0)
	for other in siege.works.buildings:
		if other.hp > 0 and body.intersects(facade(siege, other.kind, other.point).grow(-3.0)):
			return true
	var court := siege.court * Vector2(1, DEPTH)
	for prop in SERVICE:
		var foot := court + Vector2(prop.x, prop.y)
		var bounds := Rect2(foot - Vector2(prop.z * 0.5, prop.w), Vector2(prop.z, prop.w + 4))
		if body.intersects(bounds.grow(-3.0)):
			return true
	return false
