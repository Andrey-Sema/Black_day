class_name TowerCasterArt
extends RefCounted
## Two decorations per live elemental tower, not units. Their clock and aim come from
## the same snapshotted launch used by the sole, original siege projectile.

const DECKS := preload("res://assets/art/fortress/grounded/elemental_tower_decks.png")
const SHADOWS := preload("res://assets/art/fortress/grounded/elemental_tower_shadows.png")
const PRIESTS: Array[StringName] = [&"curse_mage", &"frost_mage", &"fire_mage"]
const KINDS: Array[StringName] = [&"arcane", &"frost", &"flame"]
const CAST_TICKS := 11
const SIZE := 0.34
## Source elevation pixels, shared by every elemental deck.
const DECK_FEET: Array[Vector2] = [Vector2(141, 127), Vector2(211, 132)]
## Staff tips in attack frame 2, relative to the painted foot pivot.
const STAFF: Array[Vector2] = [Vector2(58, -70), Vector2(57, -67), Vector2(58, -68)]
const RAIL_TOP := 141.0
const RAIL_HEIGHT := 14.0
static var _atlases: Dictionary[StringName, Texture2D] = {}


class Deck:
	var kind: int
	var body: Rect2
	var tone: Color
	var phase: int
	var fired_at: int = -1
	var side: float = 1.0
	## On a tower in its castle's stone (WallTowerArt): its foot and its castle's sheet.
	var foot: Vector2
	var castle: Texture2D

	func _init(p_kind: int, bounds: Rect2, light: Color, seed: int) -> void:
		kind = p_kind
		body = bounds
		tone = light
		phase = seed


## The moving layer over the cached tower hulls. It reads only the tick snapshot, so it also
## draws on a frame that has no world.
class Layer:
	extends Node2D
	var _decks: Array[Deck] = []
	var _time: float
	var _shown: Rect2

	func _init() -> void:
		name = "TowerCasters"
		z_as_relative = false
		z_index = -1  # above the tower hulls, below troops and weather

	func refresh(snapshot: BattleSnapshot, alpha: float, shown: Rect2) -> void:
		_decks = snapshot.caster_decks
		_time = float(snapshot.tick) + alpha
		_shown = shown
		visible = not _decks.is_empty()
		if visible:
			queue_redraw()

	func _draw() -> void:
		for deck in _decks:
			if deck.body.intersects(_shown):
				TowerCasterArt.paint(self, deck, _time)


static func index(profile: StringName) -> int:
	match profile:
		&"arcane":
			return 0
		&"frost":
			return 1
		&"flame":
			return 2
		_:
			return -1


static func source(kind: int, size: Vector2) -> Rect2:
	return Rect2(Vector2(kind * size.x, 0.0), size)


static func side_of(shot: SiegeShot) -> float:
	return -1.0 if shot.point.x < shot.origin.x else 1.0


static func caster_foot(deck: Deck, person: int, time: float) -> Vector2:
	var age := time - float(deck.fired_at)
	var phase := (time + deck.phase + person * 19.0) * 0.11
	if deck.castle != null:
		var at := deck.foot + WallTowerArt.CREW[person]
		if deck.fired_at >= 0 and age >= 0.0 and age < CAST_TICKS:
			return at + Vector2(deck.side * 2.0 * sin(PI * age / CAST_TICKS), 0.0)
		return at + WallTowerArt.CREW_SWAY * Vector2(sin(phase), cos(phase))
	var foot := DECK_FEET[person]
	if deck.fired_at >= 0 and age >= 0.0 and age < CAST_TICKS:
		# A short step into the cast; the deck positions themselves never cross.
		foot.x += deck.side * 3.0 * sin(PI * age / CAST_TICKS)
	else:
		foot.x += sin(phase) * 9.0
		foot.y += cos(phase) * 1.5
	return deck.body.position + foot / TowerArt.CELL * deck.body.size


static func pose(deck: Deck, person: int, time: float) -> Vector2i:
	var age := time - float(deck.fired_at)
	if deck.fired_at >= 0 and age >= 0.0 and age < CAST_TICKS:
		# The atlases stretch out the staff in the middle; show that pose on release.
		return Vector2i(clampi(2 + floori(age * 0.37), 2, 5), SliceRig.Pose.ATTACK)
	var phase := (time + deck.phase + person * 19.0) * 0.11
	var walking := absf(cos(phase)) > 0.48
	var frame := posmod(floori(time * (0.46 if walking else 0.23)) + deck.phase + person, 6)
	return Vector2i(frame, SliceRig.Pose.WALK if walking else SliceRig.Pose.IDLE)


static func hand(deck: Deck, shot: SiegeShot) -> Vector2:
	var facing := side_of(shot)
	var foot := caster_foot(deck, int(facing > 0.0), float(shot.start_tick))
	var scale := _scale(deck)
	var tip: Vector2 = STAFF[deck.kind]
	return foot + Vector2(tip.x * facing, tip.y) * scale


static func _scale(deck: Deck) -> Vector2:
	return SIZE * deck.body.size / (TowerArt.CELL * TowerArt.PIXEL_SCALE)


static func paint(canvas: Node2D, deck: Deck, time: float) -> void:
	var priest: StringName = PRIESTS[deck.kind]
	if not _atlases.has(priest):
		_atlases[priest] = ArmySpriteCatalog.texture(priest, false)
	var atlas: Texture2D = _atlases[priest]
	var scale := _scale(deck)
	for person in 2:
		var key := pose(deck, person, time)
		var walking := key.y == SliceRig.Pose.WALK
		var drift := cos((time + deck.phase + person * 19.0) * 0.11)
		var facing := -1.0 if person == 0 else 1.0
		if key.y == SliceRig.Pose.ATTACK:
			facing = deck.side
		elif walking:
			facing = -1.0 if drift < 0.0 else 1.0
		var foot := caster_foot(deck, person, time)
		canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.29))
		canvas.draw_circle(Vector2.ZERO, 5.0, Color(0.09, 0.08, 0.06, 0.30))
		var pivot := ArmySpriteCatalog.FOOT
		# Flip the geometry, not the texture region: the rear boot remains on its mark.
		canvas.draw_set_transform(foot, 0.0, Vector2(scale.x * facing, scale.y))
		canvas.draw_texture_rect_region(
			atlas,
			Rect2(-pivot, ArmySpriteCatalog.CELL),
			Rect2(Vector2(key) * ArmySpriteCatalog.CELL, ArmySpriteCatalog.CELL),
			deck.tone,
			false,
			true
		)
		canvas.draw_set_transform(Vector2.ZERO)

	if deck.castle != null:
		WallTowerArt.paint(canvas, deck.foot, KINDS[deck.kind], deck.castle, deck.tone, true)
		return
	# Restore the near parapet in front of the casters' feet.
	var rail := Rect2(0.0, RAIL_TOP, TowerArt.CELL.x, RAIL_HEIGHT)
	var scale_xy := deck.body.size / TowerArt.CELL
	var at := Rect2(deck.body.position + rail.position * scale_xy, rail.size * scale_xy)
	rail.position.x += deck.kind * TowerArt.CELL.x
	canvas.draw_texture_rect_region(DECKS, at, rail, deck.tone)
