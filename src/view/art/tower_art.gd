class_name TowerArt
extends RefCounted
## Full painted elevations and their ground shadows share the same site pivot.

enum Kind { ARROW, GUN, WATCH, BOLT, ARCANE, VAT, INFIRMARY, RUIN }

const ART := "res://assets/art/fortress/grounded/"
const STRUCTURES := preload(ART + "towers.png")
const SHADOWS := preload(ART + "tower_shadows.png")
const CATAPULT := preload(ART + "catapult_tower.png")
const BALLISTA := preload(ART + "ballista_tower.png")
const CELL := Vector2(360, 492)
const FOOT := Vector2(174, 435)
const SHADOW_CELL := Vector2(528, 192)
const SHADOW_FOOT := Vector2(180, 48)
const HEIGHTS: Array[float] = [138.0, 115.0, 144.0, 113.0, 145.0, 122.0, 137.0, 91.0]
const PIXEL_SCALE: float = 1.0 / 3.0


static func kind_for(profile: StringName) -> Kind:
	match profile:
		&"cannon", &"mortar", &"bombard", &"arquebus":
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


static func cast(canvas: Node2D, foot: Vector2, entry: SiegeTower, light: Color) -> void:
	var tone := BattleLight.SHADOW_INK * Color(light, 1.0)
	canvas.draw_texture_rect_region(
		SHADOWS,
		rect(foot, SHADOW_CELL, SHADOW_FOOT, scale_for(entry)),
		region(variant(entry), SHADOW_CELL),
		Color(tone, light.a)
	)


static func paint(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, light: Color
) -> void:
	var kind := variant(entry)
	var scale := scale_for(entry)
	var worn := entry.hp > 0 and entry.hp * 2 < entry.max_hp(siege.catalog)
	var tint := Color("baa190") if worn else Color.WHITE
	var model := artillery_model(entry.profile.id) if entry.hp > 0 else null
	if model != null:
		var body := _artillery_rect(foot, entry, model)
		canvas.draw_texture_rect(model, body, false, tint * Color(light, 1.0))
	else:
		canvas.draw_texture_rect_region(
			STRUCTURES, rect(foot, CELL, FOOT, scale), region(kind, CELL), tint * Color(light, 1.0)
		)
	if worn:
		_crack(canvas, foot, scale * 3.0)


static func banner_anchor(foot: Vector2, entry: SiegeTower) -> Vector2:
	if artillery_model(entry.profile.id) != null:
		return foot + Vector2(-42.0, -92.0) * scale_for(entry) / PIXEL_SCALE
	var rise := (HEIGHTS[variant(entry)] - 6.0) * scale_for(entry) * 3.0
	return foot - Vector2(4.0, rise)


static func artillery_model(kind: StringName) -> Texture2D:
	match kind:
		&"catapult":
			return CATAPULT
		&"ballista":
			return BALLISTA
	return null


static func _artillery_rect(foot: Vector2, entry: SiegeTower, model: Texture2D) -> Rect2:
	var size := model.get_size()
	var catapult := entry.profile.id == &"catapult"
	var anchor := Vector2(0.501, 0.989) if catapult else Vector2(0.490, 0.985)
	var scale := scale_for(entry) / PIXEL_SCALE * 98.0 / size.x
	return rect(foot, size, size * anchor, scale)


static func launch_point(foot: Vector2, entry: SiegeTower, model: Texture2D) -> Vector2:
	return TowerWeaponArt.launch(entry.profile.id, _artillery_rect(foot, entry, model))


static func paint_weapon(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, time: float, light: Color
) -> void:
	var model := artillery_model(entry.profile.id) if entry.hp > 0 else null
	if model == null:
		return
	var worn := entry.hp * 2 < entry.max_hp(siege.catalog)
	var tint := (Color("baa190") if worn else Color.WHITE) * Color(light, 1.0)
	var operable := not siege.fortress.segments[entry.section].captured
	TowerWeaponArt.paint(canvas, entry, _artillery_rect(foot, entry, model), time, operable, tint)


static func _crack(canvas: Node2D, foot: Vector2, scale: float) -> void:
	var start := foot + Vector2(11, -83) * scale
	var turn := foot + Vector2(4, -65) * scale
	var end := foot + Vector2(10, -47) * scale
	var split := foot + Vector2(-6, -51) * scale
	var grit := Color(0.24, 0.22, 0.18, 0.8)
	canvas.draw_polyline(PackedVector2Array([start, turn, end]), grit, 1.65, true)
	canvas.draw_line(turn, split, grit, 1.1, true)
