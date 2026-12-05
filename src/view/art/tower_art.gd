class_name TowerArt
extends RefCounted
## Full painted elevations and their ground shadows share the same site pivot.

enum Kind { ARROW, GUN, WATCH, BOLT, ARCANE, VAT, INFIRMARY, RUIN }

const ART := "res://assets/art/fortress/grounded/"
const STRUCTURES := preload(ART + "towers.png")
const SHADOWS := preload(ART + "tower_shadows.png")
const CELL := Vector2(360, 492)
const FOOT := Vector2(174, 435)
const SHADOW_CELL := Vector2(528, 192)
const SHADOW_FOOT := Vector2(180, 48)
const HEIGHTS: Array[float] = [138.0, 115.0, 144.0, 113.0, 145.0, 122.0, 137.0, 91.0]
const PIXEL_SCALE: float = 1.0 / 3.0
const ARTILLERY_WIDTH: float = 98.0
## Alpha bounds of each grounded atlas cell at source scale. Center the masonry itself,
## not the asymmetric transparent canvas, when a tower replaces a curtain module.
const CELL_SILHOUETTES: Array[Vector2] = [
	Vector2(52, 294),
	Vector2(17, 332),
	Vector2(67, 337),
	Vector2(48, 320),
	Vector2(64, 286),
	Vector2(49, 307),
	Vector2(61, 289),
	Vector2(46, 295)
]

## Towers with their own painted elevation (docs/art/TOWERS_AND_PROJECTILES.md): drawn whole,
## with the same ground point as an atlas cell. The body and weapon use their painted landmarks.
const OWN: Dictionary[StringName, String] = {
	&"catapult": ART + "catapult_tower.png",
	&"ballista": ART + "ballista_tower.png",
}
static var _own: Dictionary[StringName, Texture2D] = {}


static func own_picture(profile: StringName) -> Texture2D:
	if not OWN.has(profile):
		return null
	if not _own.has(profile):
		_own[profile] = load(OWN[profile]) if ResourceLoader.exists(OWN[profile]) else null
	return _own[profile]


static func kind_for(profile: StringName) -> Kind:
	match profile:
		&"cannon", &"mortar", &"bombard", &"arquebus", &"catapult":
			return Kind.GUN
		&"ballista", &"crossbow":
			return Kind.BOLT
		&"arcane", &"frost":
			return Kind.ARCANE
		&"tar", &"flame":
			return Kind.VAT
		&"watch", &"trapper":
			return Kind.WATCH
		&"healing":
			return Kind.INFIRMARY
		_:
			return Kind.ARROW


static func variant(entry: SiegeTower) -> Kind:
	return kind_for(entry.profile.id) if entry.hp > 0 else Kind.RUIN


static func scale_for(entry: SiegeTower) -> float:
	return PIXEL_SCALE * (1.0 + 0.052 * (entry.level - 1))


static func region(kind: Kind, size: Vector2) -> Rect2:
	return Rect2(Vector2(kind % 4, kind / 4) * size, size)


static func rect(foot: Vector2, size: Vector2, anchor: Vector2, scale: float) -> Rect2:
	return Rect2(foot - anchor * scale, size * scale)


## Standalone field towers have their own base. An emplacement in the wall grid instead
## inherits the curtain width, and the sprite, picking and shot anchors share that fit.
static func module_width(siege: SiegeBattle, entry: SiegeTower) -> float:
	if entry.on_field() or siege.fortress.ring == null:
		return INF
	var block := siege.fortress.segment(entry.section)
	if block == null or block.tower_profile == &"" or entry.site != SiegeBattle.default_site(block):
		return INF
	return minf(siege.fortress.half_width * 2.0, block.band.y - block.band.x)


static func tower_body(foot: Vector2, entry: SiegeTower, width_limit := INF) -> Rect2:
	var picture := own_picture(entry.profile.id) if entry.hp > 0 else null
	if picture != null:
		return artillery_body(foot, entry.profile.id, picture, width_limit)
	var scale := scale_for(entry)
	if not is_finite(width_limit):
		return rect(foot, CELL, FOOT, scale)
	var silhouette := CELL_SILHOUETTES[variant(entry)]
	var x_scale := minf(scale, width_limit / (silhouette.y - silhouette.x))
	var anchor := Vector2((silhouette.x + silhouette.y) * 0.5, FOOT.y)
	var fit := Vector2(x_scale, scale)
	return Rect2(foot - anchor * fit, CELL * fit)


static func pick_bounds(foot: Vector2, tower: SiegeTower, width_limit := INF) -> Rect2:
	var body := tower_body(foot, tower, width_limit)
	if is_finite(width_limit):
		body = body.intersection(
			Rect2(foot.x - width_limit * 0.5, body.position.y, width_limit, body.size.y)
		)
	return body.grow(-7.0)


static func cast(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, light: Color, width_limit := INF
) -> void:
	var tone := BattleLight.SHADOW_INK * Color(light, 1.0)
	var scale := scale_for(entry)
	if entry.hp > 0 and own_picture(entry.profile.id) != null:
		scale = ARTILLERY_WIDTH / CELL.x
	var silhouette := CELL_SILHOUETTES[variant(entry)]
	var x_scale := minf(scale, width_limit / (silhouette.y - silhouette.x))
	var fit := Vector2(x_scale, scale)
	canvas.draw_texture_rect_region(
		SHADOWS,
		Rect2(foot - SHADOW_FOOT * fit, SHADOW_CELL * fit),
		region(variant(entry), SHADOW_CELL),
		Color(tone, light.a)
	)


static func paint(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, light: Color
) -> void:
	var kind := variant(entry)
	var worn := entry.hp > 0 and entry.hp * 2 < entry.max_hp(siege.catalog)
	var tint := Color("baa190") if worn else Color.WHITE
	var own := own_picture(entry.profile.id) if entry.hp > 0 else null
	var body := tower_body(foot, entry, module_width(siege, entry))
	if own != null:
		canvas.draw_texture_rect(own, body, false, tint * Color(light, 1.0))
		if worn:
			_crack(canvas, foot, ARTILLERY_WIDTH / (CELL.x * PIXEL_SCALE))
		return
	canvas.draw_texture_rect_region(STRUCTURES, body, region(kind, CELL), tint * Color(light, 1.0))
	if worn:
		_crack(canvas, foot, scale_for(entry) * 3.0)


static func banner_anchor(foot: Vector2, entry: SiegeTower, width_limit := INF) -> Vector2:
	var own := own_picture(entry.profile.id) if entry.hp > 0 else null
	if own != null:
		var body := artillery_body(foot, entry.profile.id, own, width_limit)
		return body.position + body.size * Vector2(0.15, 0.22)
	var rise := (HEIGHTS[variant(entry)] - 6.0) * scale_for(entry) * 3.0
	return foot - Vector2(4.0, rise)


## A fixed footprint reserves room between towers and keeps an in-flight launch anchor stable.
static func artillery_body(
	foot: Vector2, kind: StringName, model: Texture2D, width_limit := INF
) -> Rect2:
	var size := model.get_size()
	var anchor := Vector2(0.501, 0.989) if kind == &"catapult" else Vector2(0.490, 0.985)
	var fit := Vector2(minf(ARTILLERY_WIDTH, width_limit), ARTILLERY_WIDTH)
	return Rect2(foot - anchor * (size / size.x) * fit, (size / size.x) * fit)


static func paint_weapon(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, time: float, light: Color
) -> void:
	var own := own_picture(entry.profile.id) if entry.hp > 0 else null
	if own == null:
		return
	var body := artillery_body(foot, entry.profile.id, own, module_width(siege, entry))
	var block := siege.fortress.segment(entry.section)
	var operable := block != null and not block.captured
	var tint := Color("baa190") if entry.hp * 2 < entry.max_hp(siege.catalog) else Color.WHITE
	TowerWeaponArt.paint(canvas, entry, body, time, operable, tint * Color(light, 1.0))


static func _crack(canvas: Node2D, foot: Vector2, scale: float) -> void:
	var start := foot + Vector2(11, -83) * scale
	var turn := foot + Vector2(4, -65) * scale
	var end := foot + Vector2(10, -47) * scale
	var split := foot + Vector2(-6, -51) * scale
	var grit := Color(0.24, 0.22, 0.18, 0.8)
	canvas.draw_polyline(PackedVector2Array([start, turn, end]), grit, 1.65, true)
	canvas.draw_line(turn, split, grit, 1.1, true)
