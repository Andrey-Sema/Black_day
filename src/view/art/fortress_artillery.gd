class_name FortressArtillery
extends RefCounted
## The stationary tower and a separately lit weapon share explicit Blender anchors.
## Coordinates in field pixels follow tools/art/fortress_artillery.json.

const ROOT := "res://assets/art/fortress/grounded/"
const BASE_FOOT := Vector2(72.0, 140.0)
const SHADOW_FOOT := Vector2(72.0, 36.0)
const WEAPON_PIVOT := Vector2(60.0, 45.0)
const BASE_SIZE := Vector2(144.0, 160.0)
const SHADOW_SIZE := Vector2(192.0, 96.0)
const WEAPON_SIZE := Vector2(120.0, 60.0)
const BASES: Array[Texture2D] = [
	preload(ROOT + "cannon_base.png"),
	preload(ROOT + "mortar_base.png"),
	preload(ROOT + "catapult_base.png"),
]
const SHADOWS: Array[Texture2D] = [
	preload(ROOT + "cannon_shadow.png"),
	preload(ROOT + "mortar_shadow.png"),
	preload(ROOT + "catapult_shadow.png"),
]
const EAST: Array[Texture2D] = [
	preload(ROOT + "cannon_weapon_right.png"),
	preload(ROOT + "mortar_weapon_right.png"),
	preload(ROOT + "catapult_weapon_right.png"),
]
const WEST: Array[Texture2D] = [
	preload(ROOT + "cannon_weapon_left.png"),
	preload(ROOT + "mortar_weapon_left.png"),
	preload(ROOT + "catapult_weapon_left.png"),
]
const ICONS: Array[Texture2D] = [
	preload(ROOT + "cannon_icon.png"),
	preload(ROOT + "mortar_icon.png"),
	preload(ROOT + "catapult_icon.png"),
]
const PROFILES: Array[StringName] = [&"cannon", &"mortar", &"catapult"]
const BASE_WIDTH: Array[float] = [76.0, 89.0, 80.0]
const RISE: Array[float] = [99.0, 75.0, 88.0]
const CANNON_EXIT := Vector2(38.0, -47.0 / 3.0)
const MORTAR_EXIT := Vector2(14.0, -22.0)
const CATAPULT_AXLE := Vector2(0.5, -18.25)


## A composed right-facing card image of the same body and weapon drawn on the field.
static func icon(profile: StringName) -> Texture2D:
	var slot := PROFILES.find(profile)
	return ICONS[slot] if slot >= 0 else null


static func index(entry: SiegeTower) -> int:
	return PROFILES.find(entry.profile.id)


static func fit(slot: int, width: float) -> Vector2:
	return Vector2(minf(1.0, width / BASE_WIDTH[slot]), 1.0)


static func body(foot: Vector2, applied: Vector2) -> Rect2:
	return Rect2(foot - BASE_FOOT * applied, BASE_SIZE * applied)


static func pick(foot: Vector2, slot: int, width: float) -> Rect2:
	var applied := fit(slot, width)
	var half := BASE_WIDTH[slot] * 0.5 * applied.x
	return Rect2(foot + Vector2(-half, -RISE[slot] - 17.0), Vector2(half * 2.0, RISE[slot] + 26.0))


static func shadow_rect(foot: Vector2, applied: Vector2) -> Rect2:
	return Rect2(foot - SHADOW_FOOT * applied, SHADOW_SIZE * applied)


static func mount(foot: Vector2, slot: int) -> Vector2:
	return foot - Vector2(0.0, RISE[slot])


static func paint(
	canvas: Node2D,
	foot: Vector2,
	slot: int,
	width: float,
	direction: float,
	tint: Color,
	damage_body: Texture2D = null
) -> void:
	var applied := fit(slot, width)
	var picture := BASES[slot] if damage_body == null else damage_body
	canvas.draw_texture_rect(picture, body(foot, applied), false, tint)
	paint_weapon(canvas, foot, slot, width, direction, tint)


static func paint_weapon(
	canvas: Node2D, foot: Vector2, slot: int, width: float, direction: float, tint: Color
) -> void:
	var applied := fit(slot, width)
	var at := mount(foot, slot)
	var frame := Rect2(at - WEAPON_PIVOT * applied, WEAPON_SIZE * applied)
	canvas.draw_texture_rect(EAST[slot] if direction > 0.0 else WEST[slot], frame, false, tint)


static func cast(canvas: Node2D, foot: Vector2, slot: int, width: float, light: Color) -> void:
	var tone := BattleLight.SHADOW_INK * Color(light, 1.0)
	canvas.draw_texture_rect(
		SHADOWS[slot], shadow_rect(foot, fit(slot, width)), false, Color(tone, light.a)
	)


static func launch(foot: Vector2, slot: int, width: float, direction: float) -> Vector2:
	var applied := fit(slot, width)
	var origin := mount(foot, slot)
	var facing := Vector2(direction, 1.0)
	if slot == 2:
		var axle := origin + CATAPULT_AXLE * applied * facing
		return TowerWeaponArt.fitted_cup(axle, applied, direction, TowerWeaponArt.RELEASE_ANGLE)
	var muzzle := CANNON_EXIT if slot == 0 else MORTAR_EXIT
	return origin + muzzle * applied * facing


static func paint_catapult(
	canvas: Node2D,
	foot: Vector2,
	entry: SiegeTower,
	width: float,
	direction: float,
	time: float,
	operable: bool,
	tint: Color
) -> void:
	var applied := fit(2, width)
	var axle := mount(foot, 2) + CATAPULT_AXLE * applied * Vector2(direction, 1.0)
	TowerWeaponArt.paint_fitted_lever(canvas, entry, axle, applied, direction, time, operable, tint)
