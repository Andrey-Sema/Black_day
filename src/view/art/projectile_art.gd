class_name ProjectileArt
extends RefCounted
## Every missile in flight, ours and the enemy's: arrows, bolts, bullets, spells, grenades,
## and the siege shots of towers and engines. A look names the picture; a painted sprite at
## assets/art/vfx/projectiles/<look>.png (docs/art/TOWERS_AND_PROJECTILES.md) is drawn along
## the flight, nose to the right in the file. Until a sprite exists the look is drawn here.

const ROOT := "res://assets/art/vfx/projectiles/"
## Drawn length of each look in projected px (a sprite is scaled to it, keeping its ratio).
const LENGTH: Dictionary[StringName, float] = {
	&"arrow": 15.0,
	&"bolt": 12.0,
	&"bullet": 8.0,
	&"sling_stone": 6.0,
	&"fire_orb": 13.0,
	&"frost_shard": 12.0,
	&"curse_bolt": 12.0,
	&"arcane_orb": 12.0,
	&"grenade": 8.0,
	&"cannonball": 9.0,
	&"shell": 10.0,
	&"stone": 15.0,
	&"boulder": 21.0,
	&"ballista_bolt": 34.0,
	&"tar_pot": 12.0,
}
## The look of each siege profile's shot (towers and enemy engines by profile id).
const SIEGE_LOOKS: Dictionary[StringName, StringName] = {
	&"arrow": &"arrow",
	&"crossbow": &"bolt",
	&"arquebus": &"bullet",
	&"cannon": &"cannonball",
	&"bombard": &"cannonball",
	&"mortar": &"shell",
	&"ballista": &"ballista_bolt",
	&"catapult": &"stone",
	&"trebuchet": &"boulder",
	&"tar": &"tar_pot",
	&"arcane": &"arcane_orb",
	&"frost": &"frost_shard",
	&"flame": &"fire_orb",
}
const SPELLS: Dictionary[StringName, StringName] = {
	&"magic_fire": &"fire_orb",
	&"magic_frost": &"frost_shard",
	&"magic_curse": &"curse_bolt",
	&"grenade": &"grenade",
}
const GLOW: Dictionary[StringName, Color] = {
	&"fire_orb": Color("ff8a3d"),
	&"frost_shard": Color("9fdcff"),
	&"curse_bolt": Color("b07cff"),
	&"arcane_orb": Color("8fb8ff"),
}

static var _sprites: Dictionary[StringName, Texture2D] = {}
static var _checked: Dictionary[StringName, bool] = {}


## The look of a soldier's missile.
static func unit_look(def: UnitDef) -> StringName:
	for tag: StringName in SPELLS:
		if def.has_tag(tag):
			return SPELLS[tag]
	if def.damage_type == &"blunt":
		return &"sling_stone"
	match def.projectile:
		UnitDef.Projectile.BOLT:
			return &"bolt"
		UnitDef.Projectile.BULLET:
			return &"bullet"
	return &"arrow"


## The look of a siege shot (its tower or engine profile), "" for a plain one.
static func siege_look(profile: StringName) -> StringName:
	return SIEGE_LOOKS.get(profile, &"")


## The painted sprite of [param look], or null while the art does not exist.
static func sprite(look: StringName) -> Texture2D:
	if not _checked.has(look):
		_checked[look] = true
		var path := ROOT + String(look) + ".png"
		if ResourceLoader.exists(path):
			_sprites[look] = load(path)
	return _sprites.get(look)


## Draws [param look] along [param direction]. A stone is centred on [param head].
static func draw(
	canvas: Node2D, look: StringName, head: Vector2, direction: Vector2, tint := Color.WHITE
) -> void:
	var along := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	var length: float = LENGTH.get(look, 12.0)
	var texture := sprite(look)
	if texture != null:
		var size := texture.get_size() * (length / texture.get_width())
		var anchor := Vector2(0.5 if look == &"stone" else 1.0, 0.5)
		canvas.draw_set_transform(head, along.angle())
		canvas.draw_texture_rect(texture, Rect2(-size * anchor, size), false, tint)
		canvas.draw_set_transform(Vector2.ZERO)
		return
	if look in GLOW:
		_orb(canvas, head, along, length, GLOW[look])
	elif look in [&"cannonball", &"shell", &"grenade"]:
		_ball(canvas, head, length, look != &"cannonball")
	elif look in [&"stone", &"boulder", &"sling_stone"]:
		_stone(canvas, head, length)
	elif look == &"tar_pot":
		_pot(canvas, head, length)
	else:
		_shaft(canvas, look, head, along, length)


static func _shaft(
	canvas: Node2D, look: StringName, head: Vector2, along: Vector2, length: float
) -> void:
	var tail := head - along * length
	var side := along.orthogonal()
	if look == &"bullet":
		canvas.draw_line(tail, head, Color(1.0, 0.92, 0.66, 0.55), 2.6, true)
		canvas.draw_circle(head, 1.6, Color("fff0c2"), true, -1, true)
		return
	var heavy := look in [&"bolt", &"ballista_bolt"]
	var width := 3.6 if look == &"ballista_bolt" else (2.2 if heavy else 1.6)
	canvas.draw_line(tail, head - along * 3.0, Color("6b4a2b"), width, true)
	var tip := PackedVector2Array(
		[head, head - along * 5.0 + side * 2.4, head - along * 5.0 - side * 2.4]
	)
	canvas.draw_colored_polygon(tip, Color("b9c0c6") if heavy else Color("8d9399"))
	var fletch := Color("e8e1d0") if look == &"arrow" else Color("7a5a3a")
	for sign: float in [1.0, -1.0]:
		canvas.draw_line(tail, tail + along * 3.5 + side * sign * 2.6, fletch, 1.4, true)


static func _orb(canvas: Node2D, head: Vector2, along: Vector2, length: float, glow: Color) -> void:
	for i in 4:
		var trail := head - along * length * (0.25 * i)
		canvas.draw_circle(trail, 4.4 - i, Color(glow, 0.5 - i * 0.11), true, -1, true)
	canvas.draw_circle(head, 3.4, glow.lightened(0.45), true, -1, true)


static func _ball(canvas: Node2D, head: Vector2, length: float, fuse: bool) -> void:
	var radius := length * 0.42
	canvas.draw_circle(head, radius, Color("2f2b28"), true, -1, true)
	canvas.draw_circle(head + Vector2(-radius, -radius) * 0.35, radius * 0.38, Color("8a8580"))
	if fuse:
		canvas.draw_circle(head + Vector2(radius * 0.7, -radius), 1.6, Color("ffc26b"))


static func _stone(canvas: Node2D, head: Vector2, length: float) -> void:
	var radius := length * 0.45
	var rock := PackedVector2Array()
	for i in 7:
		var bump := 0.78 + 0.22 * sin(i * 2.7)
		rock.append(head + Vector2.from_angle(TAU * i / 7.0) * radius * bump)
	canvas.draw_colored_polygon(rock, Color("6e6a62"))
	canvas.draw_circle(head + Vector2(-radius, -radius) * 0.3, radius * 0.3, Color("9c978c"))


static func _pot(canvas: Node2D, head: Vector2, length: float) -> void:
	var radius := length * 0.38
	canvas.draw_circle(head, radius, Color("4a3524"), true, -1, true)
	canvas.draw_circle(head + Vector2(0, -radius), radius * 0.6, Color("ff9b3d"), true, -1, true)
