extends RefCounted
## View-only authored polylines for the two registered Road to Reinhard paintings.
## All points live in the same logical 1045×550 chart space as StrategicChapter.point().
## Data/route nodes, travel times and encounter rules are deliberately independent.

const BOARD := Vector2(1045, 550)
const CHART := "road_to_reinhard"
const CLASSIC := {
	"west_fork>river_post":
	[
		Vector2(930, 275),
		Vector2(930, 268),
		Vector2(917, 263),
		Vector2(900, 255),
		Vector2(881, 247),
		Vector2(861, 236),
		Vector2(844, 221),
		Vector2(827, 207),
		Vector2(808, 200),
		Vector2(786, 192),
		Vector2(760, 187),
		Vector2(738, 183),
		Vector2(720, 179),
		Vector2(700, 180),
	],
	"river_post>quarry_post":
	[
		Vector2(700, 180),
		Vector2(679, 178),
		Vector2(654, 178),
		Vector2(631, 182),
		Vector2(617, 180),
		Vector2(604, 175),
		Vector2(592, 174),
		Vector2(584, 181),
		Vector2(580, 194),
		Vector2(573, 212),
		Vector2(564, 230),
		Vector2(555, 240),
		Vector2(543, 249),
		Vector2(526, 253),
		Vector2(505, 252),
		Vector2(482, 262),
		Vector2(462, 274),
		Vector2(440, 288),
		Vector2(420, 300),
	],
	"west_fork>river_mill":
	[
		Vector2(930, 275),
		Vector2(915, 285),
		Vector2(898, 294),
		Vector2(879, 303),
		Vector2(859, 311),
		Vector2(842, 319),
		Vector2(827, 330),
		Vector2(812, 343),
		Vector2(801, 350),
		Vector2(787, 358),
		Vector2(771, 367),
		Vector2(755, 378),
		Vector2(738, 385),
		Vector2(723, 393),
		Vector2(708, 405),
		Vector2(690, 410),
	],
	"river_mill>quarry_post":
	[
		Vector2(690, 410),
		Vector2(672, 406),
		Vector2(651, 397),
		Vector2(628, 385),
		Vector2(605, 374),
		Vector2(581, 364),
		Vector2(560, 353),
		Vector2(549, 352),
		Vector2(525, 346),
		Vector2(497, 336),
		Vector2(469, 335),
		Vector2(441, 335),
		Vector2(425, 315),
		Vector2(420, 300),
	],
	"quarry_post>reinhard_lands":
	[
		Vector2(420, 300),
		Vector2(409, 320),
		Vector2(391, 330),
		Vector2(369, 327),
		Vector2(349, 321),
		Vector2(326, 307),
		Vector2(306, 294),
		Vector2(291, 283),
		Vector2(275, 279),
		Vector2(260, 278),
		Vector2(237, 280),
		Vector2(216, 283),
		Vector2(195, 286),
		Vector2(173, 283),
		Vector2(151, 276),
		Vector2(140, 260),
	],
}
const EXPANDED := {
	"west_fork>north_track":
	[
		Vector2(930, 275),
		Vector2(930, 268),
		Vector2(917, 263),
		Vector2(900, 255),
		Vector2(881, 247),
		Vector2(861, 236),
		Vector2(844, 222),
		Vector2(828, 214),
		Vector2(814, 215),
	],
	"north_track>river_post":
	[
		Vector2(814, 215),
		Vector2(812, 208),
		Vector2(801, 199),
		Vector2(781, 192),
		Vector2(759, 188),
		Vector2(738, 183),
		Vector2(720, 179),
		Vector2(700, 180),
	],
	"river_post>north_ridge":
	[
		Vector2(700, 180),
		Vector2(679, 178),
		Vector2(654, 178),
		Vector2(631, 182),
		Vector2(617, 180),
		Vector2(604, 175),
		Vector2(592, 174),
		Vector2(584, 181),
		Vector2(580, 194),
		Vector2(576, 205),
		Vector2(568, 221),
		Vector2(560, 240),
	],
	"north_ridge>quarry_post":
	[
		Vector2(560, 240),
		Vector2(549, 249),
		Vector2(533, 254),
		Vector2(517, 256),
		Vector2(497, 255),
		Vector2(480, 263),
		Vector2(465, 270),
		Vector2(449, 281),
		Vector2(436, 289),
		Vector2(420, 300),
	],
	"west_fork>south_track":
	[
		Vector2(930, 275),
		Vector2(915, 285),
		Vector2(898, 294),
		Vector2(879, 303),
		Vector2(859, 311),
		Vector2(842, 319),
		Vector2(827, 330),
		Vector2(815, 340),
	],
	"south_track>river_mill":
	[
		Vector2(815, 340),
		Vector2(801, 350),
		Vector2(787, 358),
		Vector2(771, 367),
		Vector2(755, 378),
		Vector2(738, 385),
		Vector2(723, 393),
		Vector2(708, 405),
		Vector2(690, 410),
	],
	"river_mill>south_bank":
	[
		Vector2(690, 410),
		Vector2(672, 406),
		Vector2(651, 397),
		Vector2(628, 385),
		Vector2(605, 374),
		Vector2(581, 364),
		Vector2(560, 353),
		Vector2(546, 351),
	],
	"south_bank>quarry_post":
	[
		Vector2(546, 351),
		Vector2(525, 346),
		Vector2(497, 336),
		Vector2(469, 335),
		Vector2(441, 335),
		Vector2(425, 315),
		Vector2(420, 300),
	],
	"quarry_post>west_road":
	[
		Vector2(420, 300),
		Vector2(409, 320),
		Vector2(391, 330),
		Vector2(369, 327),
		Vector2(349, 321),
		Vector2(326, 307),
		Vector2(306, 294),
		Vector2(291, 283),
		Vector2(280, 280),
	],
	"west_road>reinhard_lands":
	[
		Vector2(280, 280),
		Vector2(260, 278),
		Vector2(237, 280),
		Vector2(216, 283),
		Vector2(195, 286),
		Vector2(173, 283),
		Vector2(151, 276),
		Vector2(140, 260),
	],
}


## Unknown chapter/edge or a changed authored anchor always uses the original straight path.
## Reverse travel gives the exact reversed geometry; callers never mutate the constants.
static func path(
	chapter_id: String,
	expanded: bool,
	from_node: String,
	to_node: String,
	from_at: Vector2,
	to_at: Vector2
) -> PackedVector2Array:
	var straight := PackedVector2Array([from_at, to_at])
	if chapter_id != CHART:
		return straight
	var paths := EXPANDED if expanded else CLASSIC
	var key := "%s>%s" % [from_node, to_node]
	var raw: Array = paths.get(key, [])
	var reverse := raw.is_empty()
	if reverse:
		key = "%s>%s" % [to_node, from_node]
		raw = paths.get(key, [])
	var points := PackedVector2Array(raw)
	if reverse:
		points.reverse()
	if points.size() < 2 or points[0] != from_at or points[-1] != to_at:
		return straight
	return points


## Normalized texture coordinates use the same chart rectangle and aspect ratio as the pins.
static func project(points: PackedVector2Array, rect: Rect2) -> PackedVector2Array:
	var projected := PackedVector2Array()
	projected.resize(points.size())
	for i in points.size():
		projected[i] = rect.position + rect.size * (points[i] / BOARD)
	return projected


static func length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


## The fraction is elapsed / authored road minutes, not a new distance or simulation tick.
## Sampling by chart arc length keeps the moving mark on the same trail used by the renderer.
static func sample(points: PackedVector2Array, fraction: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	if points.size() == 1 or not is_finite(fraction) or fraction <= 0.0:
		return points[0]
	if fraction >= 1.0:
		return points[-1]
	var remaining := length(points) * fraction
	for i in range(1, points.size()):
		var segment := points[i - 1].distance_to(points[i])
		if segment <= 0.0:
			continue
		if remaining <= segment:
			return points[i - 1].lerp(points[i], remaining / segment)
		remaining -= segment
	return points[-1]
