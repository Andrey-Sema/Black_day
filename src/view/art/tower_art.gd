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
## Muzzle / bolt tip on the grounded GUN and BOLT atlas cells.
const GUN_EXIT := Vector2(327.0, 140.0) / CELL
const BOLT_EXIT := Vector2(315.0, 132.0) / CELL
const POWDER_LOOKS: Array[StringName] = [&"arquebus", &"cannon", &"bombard", &"mortar"]
## Towers whose weapon moves over the tower and is painted on its own layer (paint_weapon).
const WEAPONS: Array[StringName] = [&"catapult", &"ballista"]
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
	if not inset(siege.fortress, entry, block):
		return INF
	return minf(siege.fortress.half_width * 2.0, block.band.y - block.band.x)


## The original inset site must survive the wall HP bonus being removed at collapse.
## A durable ruin keeps its purchased mounting even after the next morning loads.
static func inset(wall: SiegeFortress, entry: SiegeTower, block: SiegeSegment) -> bool:
	return (
		entry != null
		and block != null
		and (entry.in_wall or block.tower_profile != &"")
		and centered(wall, entry, block)
	)


## Whether the placement uses the module itself rather than a separate terrace.
static func centered(wall: SiegeFortress, entry: SiegeTower, block: SiegeSegment) -> bool:
	var point := entry.point(wall)
	var axis := wall.outward(block).orthogonal().abs()
	return is_equal_approx(point.dot(axis), roundf(wall.center(block).dot(axis)))


## Art fits about the same ground point on either side. Non-directional structures keep their
## original silhouette and the ground shadows still fall in the global sunlight direction.
static func bearing(wall: SiegeFortress, entry: SiegeTower) -> float:
	return _standing_bearing(wall, entry) if entry.hp > 0 else 1.0


static func _standing_bearing(wall: SiegeFortress, entry: SiegeTower) -> float:
	if kind_for(entry.profile.id) not in [Kind.GUN, Kind.BOLT]:
		return 1.0
	if entry.on_field() or entry.aim != 0:
		return entry.weapon_side()
	var block := wall.segment(entry.section)
	return -1.0 if block != null and wall.outward(block).x < 0.0 else 1.0


static func tower_body(foot: Vector2, entry: SiegeTower, width_limit := INF) -> Rect2:
	var layered := FortressArtillery.index(entry) if entry.hp > 0 else -1
	if layered >= 0:
		return FortressArtillery.body(foot, FortressArtillery.fit(layered, width_limit))
	var picture := own_picture(entry.profile.id) if entry.hp > 0 else null
	if picture != null:
		return artillery_body(foot, entry.profile.id, picture, width_limit)
	return atlas_body(foot, variant(entry), scale_for(entry), width_limit)


static func atlas_body(foot: Vector2, kind: Kind, scale: float, width_limit: float) -> Rect2:
	if not is_finite(width_limit):
		return rect(foot, CELL, FOOT, scale)
	var silhouette := CELL_SILHOUETTES[kind]
	var x_scale := minf(scale, width_limit / (silhouette.y - silhouette.x))
	var anchor := Vector2((silhouette.x + silhouette.y) * 0.5, FOOT.y)
	var fit := Vector2(x_scale, scale)
	return Rect2(foot - anchor * fit, CELL * fit)


static func pick_bounds(
	foot: Vector2, tower: SiegeTower, width_limit := INF, direction := 1.0
) -> Rect2:
	var layered := FortressArtillery.index(tower) if tower.hp > 0 else -1
	if layered >= 0:
		return FortressArtillery.pick(foot, layered, width_limit)
	var body := tower_body(foot, tower, width_limit)
	if direction < 0.0 and not (tower.hp > 0 and tower.profile.id == ArquebusGallery.PROFILE):
		body.position.x = 2.0 * foot.x - body.end.x
	if is_finite(width_limit):
		body = body.intersection(
			Rect2(foot.x - width_limit * 0.5, body.position.y, width_limit, body.size.y)
		)
	return body.grow(-7.0)


static func cast(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, light: Color, width_limit := INF
) -> void:
	var layered := FortressArtillery.index(entry) if entry.hp > 0 else -1
	if entry.hp > 0 and entry.profile.id == ArquebusGallery.PROFILE:
		ArquebusGallery.cast(canvas, tower_body(foot, entry, width_limit), light)
		return
	if layered >= 0:
		FortressArtillery.cast(canvas, foot, layered, width_limit, light)
		return
	var tone := Color(BattleLight.SHADOW_INK * Color(light, 1.0), light.a)
	var scale := scale_for(entry)
	var own := own_picture(entry.profile.id) if entry.hp > 0 else null
	if own != null:
		if entry.profile.id == &"ballista":
			var shadow := DefenseTowerDress.ballista_shadow_rect(
				foot, Vector2(minf(ARTILLERY_WIDTH, width_limit), ARTILLERY_WIDTH), own.get_width()
			)
			canvas.draw_texture_rect(DefenseTowerDress.BALLISTA_SHADOW, shadow, false, tone)
			return
		scale = ARTILLERY_WIDTH / CELL.x
	var silhouette := CELL_SILHOUETTES[variant(entry)]
	var x_scale := minf(scale, width_limit / (silhouette.y - silhouette.x))
	var fit := Vector2(x_scale, scale)
	var caster := TowerCasterArt.index(entry.profile.id) if entry.hp > 0 else -1
	var dressed := DefenseTowerDress.cell_for(entry.profile.id) if entry.hp > 0 else -1
	var secondary := DefenseTowerDress.secondary_cell_for(entry.profile.id) if entry.hp > 0 else -1
	var source := region(variant(entry), SHADOW_CELL)
	var sheet: Texture2D = SHADOWS
	if dressed >= 0:
		source = DefenseTowerDress.region(dressed, SHADOW_CELL)
		sheet = DefenseTowerDress.SHADOWS
	elif secondary >= 0:
		source = DefenseTowerDress.region(secondary, SHADOW_CELL)
		sheet = DefenseTowerDress.SECONDARY_SHADOWS
	elif caster >= 0:
		source = TowerCasterArt.source(caster, SHADOW_CELL)
		sheet = TowerCasterArt.SHADOWS
	canvas.draw_texture_rect_region(
		sheet, Rect2(foot - SHADOW_FOOT * fit, SHADOW_CELL * fit), source, tone
	)


static func paint(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, light: Color
) -> void:
	if WallTowerArt.shows(siege, entry):
		var whole := entry.hp * 2 >= entry.max_hp(siege.catalog)
		var shade := (Color.WHITE if whole else Color("baa190")) * Color(light, 1.0)
		var own_sheet := WallTowerArt.sheet(siege.fortress)
		WallTowerArt.paint(canvas, foot, entry.profile.id, own_sheet, shade)
		var gun := FortressArtillery.index(entry)
		if gun >= 0:
			var side := bearing(siege.fortress, entry)
			FortressArtillery.paint_weapon(canvas, foot, gun, INF, side, shade)
			WallTowerArt.paint(canvas, foot, entry.profile.id, own_sheet, shade, true)
		if not whole:
			_crack(canvas, foot, scale_for(entry) * 3.0)
		return
	var stage := StructureDamageArt.stage(entry.hp, entry.max_hp(siege.catalog))
	if (
		stage != StructureDamageArt.Stage.INTACT
		and _paint_damage(canvas, foot, entry, siege, light, stage)
	):
		return
	var kind := variant(entry)
	var worn := entry.hp > 0 and entry.hp * 2 < entry.max_hp(siege.catalog)
	var tint := Color("baa190") if worn else Color.WHITE
	var width := module_width(siege, entry)
	if entry.hp > 0 and entry.profile.id == ArquebusGallery.PROFILE:
		var masonry := tower_body(foot, entry, width)
		canvas.draw_texture_rect(ArquebusGallery.BODY, masonry, false, tint * Color(light, 1.0))
		if worn:
			_crack(canvas, foot, scale_for(entry) * 3.0)
		return
	var direction := bearing(siege.fortress, entry)
	var layered := FortressArtillery.index(entry) if entry.hp > 0 else -1
	if layered >= 0:
		FortressArtillery.paint(canvas, foot, layered, width, direction, tint * Color(light, 1.0))
		if worn:
			_crack(canvas, foot, 1.0)
		return
	var own := own_picture(entry.profile.id) if entry.hp > 0 else null
	var body := tower_body(foot, entry, width)
	if direction < 0.0:
		canvas.draw_set_transform(Vector2(2.0 * foot.x, 0.0), 0.0, Vector2(-1.0, 1.0))
	var dressed := DefenseTowerDress.cell_for(entry.profile.id) if entry.hp > 0 else -1
	if dressed >= 0:
		canvas.draw_texture_rect_region(
			DefenseTowerDress.STRUCTURES,
			DefenseTowerDress.body(body, scale_for(entry)),
			DefenseTowerDress.region(dressed, DefenseTowerDress.CELL),
			tint * Color(light, 1.0)
		)
		if worn:
			_crack(canvas, foot, scale_for(entry) * 3.0)
	elif own != null:
		canvas.draw_texture_rect(own, body, false, tint * Color(light, 1.0))
		if worn:
			_crack(canvas, foot, ARTILLERY_WIDTH / (CELL.x * PIXEL_SCALE))
	else:
		var secondary := (
			DefenseTowerDress.secondary_cell_for(entry.profile.id) if entry.hp > 0 else -1
		)
		var sheet: Texture2D = DefenseTowerDress.SECONDARY if secondary >= 0 else STRUCTURES
		var source := (
			DefenseTowerDress.region(secondary, CELL) if secondary >= 0 else region(kind, CELL)
		)
		var caster := TowerCasterArt.index(entry.profile.id) if entry.hp > 0 else -1
		if caster >= 0:
			sheet = TowerCasterArt.DECKS
			source = TowerCasterArt.source(caster, CELL)
		canvas.draw_texture_rect_region(sheet, body, source, tint * Color(light, 1.0))
		if worn:
			_crack(canvas, foot, scale_for(entry) * 3.0)
	if direction < 0.0:
		canvas.draw_set_transform(Vector2.ZERO)


## The replacement uses the live body's canvas and fitted anchor in all three states. Never
## draw the old shared ruin or an active weapon over a custom ruined footing.
static func _paint_damage(
	canvas: Node2D,
	foot: Vector2,
	entry: SiegeTower,
	siege: SiegeBattle,
	light: Color,
	stage: StructureDamageArt.Stage
) -> bool:
	var id := entry.profile.id
	var width := module_width(siege, entry)
	var direction := _standing_bearing(siege.fortress, entry)
	var layered := FortressArtillery.index(entry)
	var framed := _damage_frame(foot, entry, width)
	var picture := StructureDamageArt.texture("towers/" + String(id), stage, framed.size_px)
	if picture == null:
		return false
	var tint := Color(light, 1.0)
	if layered >= 0 and stage != StructureDamageArt.Stage.RUIN:
		FortressArtillery.paint(canvas, foot, layered, width, direction, tint, picture)
		return true
	var flip := direction < 0.0 and id != ArquebusGallery.PROFILE and layered < 0
	if flip:
		canvas.draw_set_transform(Vector2(2.0 * foot.x, 0.0), 0.0, Vector2(-1.0, 1.0))
	canvas.draw_texture_rect(picture, framed.body, false, tint)
	if flip:
		canvas.draw_set_transform(Vector2.ZERO)
	return true


class DamageFrame:
	var size_px: Vector2
	var body: Rect2


static func _damage_frame(foot: Vector2, entry: SiegeTower, width: float) -> DamageFrame:
	var out := DamageFrame.new()
	var id := entry.profile.id
	var layered := FortressArtillery.index(entry)
	if layered >= 0:
		out.size_px = FortressArtillery.BASES[layered].get_size()
		out.body = FortressArtillery.body(foot, FortressArtillery.fit(layered, width))
		return out
	var own := own_picture(id)
	if own != null:
		out.size_px = own.get_size()
		out.body = artillery_body(foot, id, own, width)
		return out
	var scale := scale_for(entry)
	out.body = atlas_body(foot, kind_for(id), scale, width)
	out.size_px = CELL
	if DefenseTowerDress.cell_for(id) >= 0:
		out.body = DefenseTowerDress.body(out.body, scale)
		out.size_px = DefenseTowerDress.CELL
	return out


static func banner_anchor(
	foot: Vector2, entry: SiegeTower, width_limit := INF, direction := 1.0
) -> Vector2:
	if entry.hp > 0 and entry.profile.id == ArquebusGallery.PROFILE:
		var frame := tower_body(foot, entry, width_limit)
		return frame.position + frame.size * (Vector2(62, 150) / CELL)
	var own := own_picture(entry.profile.id) if entry.hp > 0 else null
	if own != null:
		var body := artillery_body(foot, entry.profile.id, own, width_limit)
		return BattleSpace.facing_x(
			body.position + body.size * Vector2(0.15, 0.22), foot.x, direction
		)
	var rise := (HEIGHTS[variant(entry)] - 6.0) * scale_for(entry) * 3.0
	return foot - Vector2(4.0 * direction, rise)


## A fixed footprint reserves room between towers and keeps an in-flight launch anchor stable.
static func artillery_body(
	foot: Vector2, kind: StringName, model: Texture2D, width_limit := INF
) -> Rect2:
	var size := model.get_size()
	var anchor := Vector2(0.501, 0.989) if kind == &"catapult" else Vector2(0.490, 0.985)
	var fit := Vector2(minf(ARTILLERY_WIDTH, width_limit), ARTILLERY_WIDTH)
	return Rect2(foot - anchor * (size / size.x) * fit, (size / size.x) * fit)


## Whether [param entry] shows a moving weapon (paint_weapon): a standing catapult or ballista.
static func has_weapon(entry: SiegeTower) -> bool:
	return entry.hp > 0 and entry.profile.id in WEAPONS


## A standing catapult or ballista on the wall or the field: the weapon layer has work.
static func any_weapon(siege: SiegeBattle) -> bool:
	for tower: SiegeTower in siege.towers.values():
		if has_weapon(tower):
			return true
	for tower in siege.works.towers:
		if has_weapon(tower):
			return true
	return false


static func paint_weapon(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, time: float, light: Color
) -> void:
	if not has_weapon(entry):
		return
	var width := WallTowerArt.weapon_width(siege, entry)
	var block := siege.fortress.segment(entry.section)
	var operable := entry.on_field() or (block != null and not block.captured)
	operable = operable and entry.sabotaged_until <= int(time)
	var tint := Color("baa190") if entry.hp * 2 < entry.max_hp(siege.catalog) else Color.WHITE
	tint *= Color(light, 1.0)
	var direction := bearing(siege.fortress, entry)
	if entry.profile.id == &"catapult":
		FortressArtillery.paint_catapult(
			canvas, foot, entry, width, direction, time, operable, tint
		)
		return
	var own := own_picture(entry.profile.id)
	if own == null:
		return
	var body := artillery_body(foot, entry.profile.id, own, width)
	var facing := Transform2D(
		Vector2(direction, 0.0), Vector2.DOWN, Vector2(foot.x * (1.0 - direction), 0.0)
	)
	TowerWeaponArt.paint(canvas, entry, body, time, operable, tint, facing)


static func _crack(canvas: Node2D, foot: Vector2, scale: float) -> void:
	var start := foot + Vector2(11, -83) * scale
	var turn := foot + Vector2(4, -65) * scale
	var end := foot + Vector2(10, -47) * scale
	var split := foot + Vector2(-6, -51) * scale
	var grit := Color(0.24, 0.22, 0.18, 0.8)
	canvas.draw_polyline(PackedVector2Array([start, turn, end]), grit, 1.65, true)
	canvas.draw_line(turn, split, grit, 1.1, true)
