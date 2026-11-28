class_name BattlefieldDressing
extends Node2D
## Pastures and landmarks in the same projected space as the siege ground.

enum Kind {
	WET_GRASS,
	FALLOW,
	GARDEN,
	FERNS,
	FIELD,
	MEADOW,
	HEDGE,
	RUBBLE,
	ROCKS,
	REEDS,
	OAKS,
	POPLARS,
	FARM,
	SHED,
	MILL,
	CIDER_BARN,
}

const ART := "res://assets/art/terrain/landscape/"
const MILL_SAILS := preload(ART + "mill_sails.png")
const MILL_AXLE := Vector2(243.0 / 512.0, 389.0 / 800.0)
const MILL_SPEED: float = TAU / 12.0
const FARM_CHIMNEY := Vector2(0.43, 0.02)
const TEXTURES: Array[Texture2D] = [
	preload(ART + "wet_grass.png"),
	preload(ART + "fallow.png"),
	preload(ART + "garden.png"),
	preload(ART + "ferns.png"),
	preload(ART + "furrows.png"),
	preload(ART + "meadow.png"),
	preload(ART + "hedgerow.png"),
	preload(ART + "fallen_wall.png"),
	preload(ART + "limestone.png"),
	preload(ART + "reeds.png"),
	preload(ART + "oak_grove.png"),
	preload(ART + "poplars.png"),
	preload(ART + "farmstead.png"),
	preload(ART + "ruined_shed.png"),
	preload(ART + "mill_tower.png"),
	preload(ART + "cider_barn.png"),
]
const DEPTH_SCALE: Array[float] = [
	0.68, 0.61, 0.58, 0.66, 0.68, 0.66, 0.72, 0.71, 0.79, 0.74, 0.90, 0.93, 1.0, 1.0, 1.0, 1.0
]
const TINTS: Array[Color] = [
	Color(0.88, 0.98, 0.90, 0.61),
	Color(0.95, 0.94, 0.87, 0.79),
	Color(0.95, 0.96, 0.91, 0.91),
	Color(0.87, 0.98, 0.85, 0.68),
	Color(0.96, 0.91, 0.83, 0.85),
	Color(0.93, 0.95, 0.87, 0.87),
	Color(0.90, 0.94, 0.88, 0.88),
	Color(0.91, 0.91, 0.84, 0.93),
	Color(0.91, 0.91, 0.90, 0.95),
	Color(0.92, 0.94, 0.85, 0.92),
	Color.WHITE,
	Color.WHITE,
	Color.WHITE,
	Color.WHITE,
	Color(0.91, 0.90, 0.87),
	Color(0.95, 0.93, 0.89),
]
# Positions run east of the wall. Y is a share of the distance from the road to the edge.
const PASTURES: Array[Vector3] = [
	Vector3(444, -0.50, 229),
	Vector3(735, -0.65, 254),
	Vector3(1110, 0.58, 218),
	Vector3(1391, 0.72, 274),
]
const VERGES: Array[Vector3] = [
	Vector3(199, -0.45, 91),
	Vector3(302, 0.37, 81),
	Vector3(339, -0.83, 130),
	Vector3(422, 0.68, 136),
	Vector3(545, -0.28, 72),
	Vector3(611, 0.45, 106),
	Vector3(639, -0.79, 88),
	Vector3(827, -0.34, 119),
	Vector3(894, 0.81, 129),
	Vector3(1042, -0.69, 143),
	Vector3(1130, 0.36, 118),
	Vector3(1450, -0.43, 111),
	Vector3(1570, 0.82, 138),
	Vector3(1750, 0.53, 130),
	Vector3(1813, -0.86, 134),
	Vector3(1958, 0.38, 111),
	Vector3(2125, -0.43, 146),
	Vector3(2390, 0.72, 136),
	Vector3(2480, -0.73, 120),
	Vector3(2645, 0.43, 119),
	Vector3(2859, -0.57, 124),
]
const BOUNDARY: Array[Vector3] = [
	Vector3(92, -1, 122),
	Vector3(318, 1, 188),
	Vector3(470, -1, 170),
	Vector3(655, 1, 135),
	Vector3(769, -1, 91),
	Vector3(1020, -1, 185),
	Vector3(1141, 1, 176),
	Vector3(1400, -1, 158),
	Vector3(1607, 1, 130),
	Vector3(1860, -1, 159),
	Vector3(2149, 1, 215),
	Vector3(2364, -1, 117),
	Vector3(2600, 1, 178),
	Vector3(2790, -1, 186),
]


class Patch:
	var kind: Kind
	var rect: Rect2

	func _init(p_kind: Kind, p_rect: Rect2) -> void:
		kind = p_kind
		rect = p_rect


var _patches: Array[Patch] = []
var _mill_axis := Node2D.new()
var _mill_sails := Sprite2D.new()
var _farm_smoke := Node2D.new()
var _seconds: float = -1.0


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_mill_axis.scale.y = BattleSpace.HEIGHT
	_mill_axis.hide()
	_mill_sails.texture = MILL_SAILS
	_mill_sails.modulate = Color(0.88, 0.86, 0.82)
	_mill_axis.add_child(_mill_sails)
	add_child(_mill_axis)
	_farm_smoke.hide()
	_farm_smoke.draw.connect(_draw_farm_smoke)
	add_child(_farm_smoke)


## Returns whether the mill yard is present, for the ground material's paths.
func set_layout(wall: SiegeFortress, terrain: String) -> bool:
	_patches = compose(wall, terrain)
	_mill_axis.hide()
	_farm_smoke.hide()
	for patch in _patches:
		if patch.kind == Kind.MILL:
			_mill_axis.position = patch.rect.position + patch.rect.size * MILL_AXLE
			_mill_sails.scale = Vector2.ONE * (patch.rect.size.x * 1.45 / MILL_SAILS.get_width())
			_mill_axis.show()
	if _mill_axis.visible:
		for patch in _patches:
			if patch.kind == Kind.FARM:
				_farm_smoke.position = patch.rect.position + patch.rect.size * FARM_CHIMNEY
				_farm_smoke.show()
				break
	queue_redraw()
	return _mill_axis.visible


func animate(seconds: float) -> void:
	if not _mill_axis.visible or seconds == _seconds:
		return
	_seconds = seconds
	_mill_sails.rotation = fposmod(0.35 + seconds * MILL_SPEED, TAU)
	_farm_smoke.queue_redraw()


func _draw_farm_smoke() -> void:
	CitadelCourt.paint_chimney_smoke(_farm_smoke, Vector2.ZERO, _seconds * SimWorld.TICK_RATE, 0.72)


func _draw() -> void:
	for patch in _patches:
		draw_texture_rect(TEXTURES[patch.kind], patch.rect, false, TINTS[patch.kind])


static func compose(wall: SiegeFortress, terrain: String) -> Array[Patch]:
	var result: Array[Patch] = []
	var field := BattleSpace.PROJECTION * wall.bounds
	var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
	var front := FrontArt.layout_for(terrain, wall.bounds)
	var half_depth := field.size.y * 0.5
	var valley_yards := front == Vector4.ZERO and field.size.y >= 1000.0
	_place(result, Kind.WET_GRASS, gate + Vector2(430, half_depth * 0.71), 335, field, front)
	_place(result, Kind.WET_GRASS, gate - Vector2(373, half_depth * 0.71), 244, field, front)
	_place(result, Kind.WET_GRASS, gate + Vector2(2040, -half_depth * 0.52), 360, field, front)
	_place(result, Kind.FALLOW, gate + Vector2(748, half_depth * 0.53), 261, field, front)
	_place(result, Kind.FALLOW, gate + Vector2(1510, -half_depth * 0.47), 240, field, front)
	_place(result, Kind.FERNS, gate + Vector2(572, -half_depth * 0.80), 202, field, front)
	_place(result, Kind.FERNS, gate + Vector2(1560, half_depth * 0.73), 202, field, front)
	_place(result, Kind.FERNS, gate + Vector2(-239, half_depth * 0.79), 163, field, front)
	_place(result, Kind.GARDEN, gate + Vector2(-460, half_depth * 0.63), 174, field, front)
	_place(result, Kind.GARDEN, gate - Vector2(911, half_depth * 0.56), 154, field, front)
	for seed in PASTURES:
		_place(
			result, Kind.FIELD, gate + Vector2(seed.x, seed.y * half_depth), seed.z, field, front
		)
	_place(result, Kind.RUBBLE, gate + Vector2(336, -half_depth * 0.35), 113, field, front)
	_place(result, Kind.RUBBLE, gate + Vector2(1331, half_depth * 0.53), 118, field, front)
	for index in VERGES.size():
		var seed := VERGES[index]
		if valley_yards and seed.x == 894.0:
			seed.x = 1070.0
		var kind := Kind.HEDGE if index % 3 == 2 else Kind.MEADOW
		_place(result, kind, gate + Vector2(seed.x, seed.y * half_depth), seed.z, field, front)
	_add_front(result, field, front, gate.y)
	var borders: Array[Patch] = []
	for index in BOUNDARY.size():
		var seed := BOUNDARY[index]
		if valley_yards and seed.x in [470.0, 655.0, 1141.0]:
			continue
		var kind := Kind.POPLARS if index % 4 == 0 else Kind.OAKS
		_border(borders, kind, gate.x + seed.x, seed.y < 0, seed.z, field, front)
	if valley_yards:
		_add_valley_yards(result, borders, field, front, gate)
	else:
		_border(borders, Kind.FARM, gate.x + 611, true, 171, field, front)
		_border(borders, Kind.SHED, gate.x + 910, false, 129, field, front)
	_border(borders, Kind.SHED, field.position.x + 510, true, 154, field, front)
	_border(borders, Kind.OAKS, field.position.x + 255, false, 151, field, front)
	borders.sort_custom(func(a: Patch, b: Patch) -> bool: return a.rect.end.y < b.rect.end.y)
	result.append_array(borders)
	return result


static func _add_valley_yards(
	patches: Array[Patch], borders: Array[Patch], field: Rect2, front: Vector4, gate: Vector2
) -> void:
	# Northern mill yard and southern orchard edge. The fields and dirt lanes meet their thresholds.
	_border(borders, Kind.OAKS, gate.x + 352, true, 151, field, front)
	_border(borders, Kind.FARM, gate.x + 526, true, 157, field, front)
	_border(borders, Kind.MILL, gate.x + 687, true, 81, field, front)
	_border(borders, Kind.OAKS, gate.x + 750, false, 144, field, front)
	_border(borders, Kind.CIDER_BARN, gate.x + 970, false, 151, field, front)
	_border(borders, Kind.SHED, gate.x + 1147, false, 133, field, front)
	_border(borders, Kind.POPLARS, gate.x + 1300, false, 107, field, front)
	_place(patches, Kind.GARDEN, Vector2(gate.x + 542, field.position.y + 38), 114, field, front)
	_place(patches, Kind.HEDGE, Vector2(gate.x + 841, field.position.y + 31), 112, field, front)
	_place(patches, Kind.GARDEN, Vector2(gate.x + 839, field.end.y - 37), 116, field, front)
	_place(patches, Kind.HEDGE, Vector2(gate.x + 1160, field.end.y - 37), 149, field, front)


static func _add_front(patches: Array[Patch], field: Rect2, front: Vector4, road: float) -> void:
	if front.x == 1:
		var north := field.position.y + 34
		while north < field.end.y - 18:
			if absf(north - road) > front.w + 60:
				var sway := 7.0 * sin(north * 0.031)
				for side: float in [-1.0, 1.0]:
					var x := front.y + side * (front.z + 19.0) + sway
					_add_in_field(
						patches, _patch(Kind.REEDS, Vector2(x, north + side * 9), 66), field
					)
			north += 109
	elif front.x == 2:
		for x in range(ceili(front.y + 112), floori(field.end.x - 90), 193):
			var y := front.z - 8.0 + 6.0 * sin(x * 0.026)
			_add_in_field(patches, _patch(Kind.REEDS, Vector2(x, y), 84), field)
	elif front.x == 3:
		for i in 9:
			var x := front.y + 105.0 + i * 318.0
			var depth := lerpf(front.w + 37.0, field.size.y * 0.5 - 28.0, 0.22 + (i % 3) * 0.26)
			for side: float in [-1.0, 1.0]:
				var y := road + side * depth
				_add_in_field(patches, _patch(Kind.ROCKS, Vector2(x + side * 49, y), 94), field)


static func _border(
	patches: Array[Patch],
	kind: Kind,
	x: float,
	north: bool,
	width: float,
	field: Rect2,
	front: Vector4
) -> void:
	var patch := _patch(kind, Vector2(x, 0), width)
	var edge := field.position.y if north else field.end.y
	patch.rect.position.y = edge - patch.rect.size.y - 10.0 if north else edge + 9.0
	if patch.rect.position.x < field.position.x or patch.rect.end.x > field.end.x:
		return
	if _on_meadow(patch.rect, front):
		patches.append(patch)


static func _place(
	patches: Array[Patch], kind: Kind, point: Vector2, width: float, field: Rect2, front: Vector4
) -> void:
	var patch := _patch(kind, point, width)
	if _on_meadow(patch.rect, front):
		_add_in_field(patches, patch, field)


static func _on_meadow(rect: Rect2, front: Vector4) -> bool:
	if front.x == 1:
		return rect.end.x < front.y - front.z - 15 or rect.position.x > front.y + front.z + 15
	if front.x == 2:
		return rect.end.x < front.y - 14 or rect.end.y < front.z - 20
	if front.x == 3 and rect.end.x > front.y - 12:
		return rect.position.y > front.z - front.w + 16 and rect.end.y < front.z + front.w - 16
	return true


static func _add_in_field(patches: Array[Patch], patch: Patch, field: Rect2) -> void:
	if field.encloses(patch.rect):
		patches.append(patch)


static func _patch(kind: Kind, point: Vector2, width: float) -> Patch:
	var texture := TEXTURES[kind]
	var size := Vector2(
		width, width * texture.get_height() / texture.get_width() * DEPTH_SCALE[kind]
	)
	return Patch.new(kind, Rect2(point - size * 0.5, size))
