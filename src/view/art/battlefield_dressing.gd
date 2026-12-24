class_name BattlefieldDressing
extends Node2D
## Low ground decals inside the siege field (wet grass, ferns, gardens, rubble, reeds by a
## ford, rocks on a pass), in the same projected space as the ground. They are flat: nothing
## here stands tall enough to read as cover. Crops are the ground shader's parcels and the
## trees, farms and set pieces round the field are the Countryside's.

enum Kind {
	WET_GRASS,
	GARDEN,
	FERNS,
	MEADOW,
	HEDGE,
	RUBBLE,
	ROCKS,
	REEDS,
}

const ART := "res://assets/art/terrain/landscape/"
const TEXTURES: Array[Texture2D] = [
	preload(ART + "wet_grass.png"),
	preload(ART + "garden.png"),
	preload(ART + "ferns.png"),
	preload(ART + "meadow.png"),
	preload(ART + "hedgerow.png"),
	preload(ART + "fallen_wall.png"),
	preload(ART + "limestone.png"),
	preload(ART + "reeds.png"),
]
const DEPTH_SCALE: Array[float] = [0.68, 0.58, 0.66, 0.66, 0.72, 0.71, 0.79, 0.74]
const TINTS: Array[Color] = [
	Color(0.88, 0.98, 0.90, 0.61),
	Color(0.95, 0.96, 0.91, 0.91),
	Color(0.87, 0.98, 0.85, 0.68),
	Color(0.93, 0.95, 0.87, 0.87),
	Color(0.90, 0.94, 0.88, 0.88),
	Color(0.91, 0.91, 0.84, 0.93),
	Color(0.91, 0.91, 0.90, 0.95),
	Color(0.92, 0.94, 0.85, 0.92),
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

## The scattered patches: kind, offset from the gate (x px, y in half depths) and width.
const SCATTER: Array[Array] = [
	[Kind.WET_GRASS, Vector2(430, 0.71), 335.0],
	[Kind.WET_GRASS, Vector2(-373, -0.71), 244.0],
	[Kind.WET_GRASS, Vector2(2040, -0.52), 360.0],
	[Kind.FERNS, Vector2(572, -0.80), 202.0],
	[Kind.FERNS, Vector2(1560, 0.73), 202.0],
	[Kind.FERNS, Vector2(-239, 0.79), 163.0],
	[Kind.GARDEN, Vector2(-460, 0.63), 174.0],
	[Kind.GARDEN, Vector2(-911, -0.56), 154.0],
	[Kind.RUBBLE, Vector2(336, -0.35), 113.0],
	[Kind.RUBBLE, Vector2(1331, 0.53), 118.0],
]

## Field px round a castle's court without patches: its walls and bastions.
const CASTLE_REACH: float = 260.0


class Patch:
	var kind: Kind
	var rect: Rect2

	func _init(p_kind: Kind, p_rect: Rect2) -> void:
		kind = p_kind
		rect = p_rect


## The decals are painted green; the season grades them like the field (rgb multiplies, alpha
## drains colour) and lays its cover over them (rgb the cover's colour, alpha how much).
const SEASON_SHADER := """
shader_type canvas_item;
uniform vec4 grade = vec4(1.0, 1.0, 1.0, 0.0);
uniform vec4 cover = vec4(1.0, 1.0, 1.0, 0.0);
void fragment() {
	vec4 c = COLOR;  // the texture times the modulate already
	float luma = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	c.rgb = mix(c.rgb, vec3(luma), grade.a) * grade.rgb;
	float lie = cover.a * smoothstep(0.25, 0.7, luma + 0.2);
	c.rgb = mix(c.rgb, cover.rgb * (0.85 + 0.3 * luma), lie);
	COLOR = c;
}
"""
## Cover over the decals per season (the share of the field's own cover is scene data).
const SEASON_COVER: Dictionary[String, Color] = {
	"winter": Color(0.9, 0.93, 0.97, 0.5),
	"ash": Color(0.4, 0.38, 0.36, 0.35),
}

var _patches: Array[Patch] = []
var _plan: CountrysideLayout.Plan
var _season := ShaderMaterial.new()


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var shader := Shader.new()
	shader.code = SEASON_SHADER
	_season.shader = shader
	material = _season


## Grades the decals for [param season_name] with the field's [param grade].
func set_season(season_name: String, grade: Color) -> void:
	var cover: Color = SEASON_COVER.get(season_name, Color(1.0, 1.0, 1.0, 0.0))
	_season.set_shader_parameter("grade", Vector4(grade.r, grade.g, grade.b, grade.a))
	_season.set_shader_parameter("cover", Vector4(cover.r, cover.g, cover.b, cover.a))


func set_layout(wall: SiegeFortress, terrain: String, seed: int = 0) -> void:
	_patches = compose(wall, terrain, seed)
	queue_redraw()


## The countryside whose roads run across the field: no patch lies on one.
func keep_off(plan: CountrysideLayout.Plan) -> void:
	_plan = plan
	queue_redraw()


func _draw() -> void:
	for patch in _patches:
		var reach := patch.rect.size.y * 0.5
		if _plan != null and CountryGround.road_gap(_plan, patch.rect.get_center()) < reach:
			continue
		draw_texture_rect(TEXTURES[patch.kind], patch.rect, false, TINTS[patch.kind])


## The patches of a field. [param seed] 0 lays the stock field; any other (a story scene's)
## mirrors it north to south or not, slides and resizes each patch and leaves some verges
## bare, so no two scenes wear the same meadow.
static func compose(wall: SiegeFortress, terrain: String, seed: int = 0) -> Array[Patch]:
	var result: Array[Patch] = []
	var field := BattleSpace.PROJECTION * wall.bounds
	var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
	var front := FrontArt.layout_for(terrain, wall.bounds)
	var half_depth := field.size.y * 0.5
	var flip := -1.0 if seed != 0 and _h(seed, 1) < 0.5 else 1.0
	for index in SCATTER.size():
		var entry: Array = SCATTER[index]
		var kind: Kind = entry[0]
		var at: Vector2 = entry[1]
		var width: float = entry[2]
		if seed != 0:
			at.x += (_h(seed, 10 + index) - 0.5) * 520.0
			at.y = clampf(at.y + (_h(seed, 30 + index) - 0.5) * 0.3, -0.85, 0.85)
			width *= lerpf(0.8, 1.25, _h(seed, 50 + index))
		_place(result, kind, gate + Vector2(at.x, at.y * flip * half_depth), width, field, front)
	for index in VERGES.size():
		var verge := VERGES[index]
		var kind := Kind.HEDGE if index % 3 == 2 else Kind.MEADOW
		var at := Vector2(verge.x, verge.y * flip)
		var width := verge.z
		if seed != 0:
			if _h(seed, 100 + index) < 0.25:
				continue
			at.x += (_h(seed, 130 + index) - 0.5) * 160.0
			width *= lerpf(0.8, 1.2, _h(seed, 160 + index))
		_place(result, kind, gate + Vector2(at.x, at.y * half_depth), width, field, front)
	_add_front(result, field, front, gate.y)
	if wall.ring == null or wall.ring.shape_id == 0:
		return result
	# A castle has streets, plots and lawns of its own.
	var yard := BattleSpace.PROJECTION * wall.ring.courtyard.grow(CASTLE_REACH)
	return result.filter(func(patch: Patch) -> bool: return not patch.rect.intersects(yard))


static func _h(seed: int, salt: int) -> float:
	return float(absi(hash(Vector2i(seed, salt))) % 100003) / 100003.0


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


static func _place(
	patches: Array[Patch], kind: Kind, point: Vector2, width: float, field: Rect2, front: Vector4
) -> void:
	var patch := _patch(kind, point, width)
	if on_meadow(patch.rect, front):
		_add_in_field(patches, patch, field)


static func on_meadow(rect: Rect2, front: Vector4) -> bool:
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
