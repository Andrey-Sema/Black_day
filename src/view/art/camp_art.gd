class_name CampArt
extends RefCounted
## Shared anchor for the two camp art sets and the original art for other camp works.

enum Condition { INTACT, DAMAGED, RUINED }

const ROOT := "res://assets/art/fortress/camp/"
const WIDTH: float = 112.0
const SPRITES: Dictionary[String, Array] = {
	"barons":
	[
		CitadelBuildings.CAMP,
		preload(ROOT + "barons_damaged.png"),
		preload(ROOT + "barons_ruined.png"),
	],
	"empire":
	[
		preload(ROOT + "empire_intact.png"),
		preload(ROOT + "empire_damaged.png"),
		preload(ROOT + "empire_ruined.png"),
	],
}


static func faction_for(world: SimWorld) -> String:
	if world.front != null:
		# Endless waves replace the faction row while keeping the original front ID.
		for faction: String in SPRITES:
			if is_same(world.front.faction, world.db.factions.factions[faction]):
				return faction
	return ""


static func texture_for(machine: SiegeMachine, faction: String) -> Texture2D:
	var kind := machine.profile.id
	if SPRITES.has(faction) and (kind == &"tent" or kind == &"field_camp"):
		var sprites: Array = SPRITES[faction]
		var state := Condition.INTACT
		if not machine.active():
			state = Condition.RUINED
		# Losing a third of the pavilion's HP makes structural damage visible.
		elif machine.hp * 3 <= machine.max_hp * 2:
			state = Condition.DAMAGED
		return sprites[state] as Texture2D
	return CitadelBuildings.CAMP if machine.active() else null


static func paint(canvas: Node2D, machine: SiegeMachine, point: Vector2, faction: String) -> void:
	var texture := texture_for(machine, faction)
	if texture == null:
		canvas.draw_circle(point, 7, Color("4f4739"))
		return
	var foot := point + Vector2(0, 12)
	# The narrower Imperial pavilion uses the same art scale and a matching contact shadow.
	var scale := WIDTH / CitadelBuildings.CAMP.get_width()
	if machine.active():
		CitadelBuildings.paint(canvas, texture, foot, texture.get_width() * scale)
	else:
		# The wreck is low to the ground, with its contact shading in the sprite.
		var size := texture.get_size() * scale
		canvas.draw_texture_rect(texture, Rect2(foot - size * Vector2(0.5, 0.96), size), false)
