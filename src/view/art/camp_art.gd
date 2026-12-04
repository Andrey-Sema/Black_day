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
		for faction: String in world.db.factions.factions:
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


## Keep the narrower Imperial pavilion on the same scale as the Barons' tent.
static func width_for(texture: Texture2D) -> float:
	return texture.get_width() * (WIDTH / CitadelBuildings.CAMP.get_width())
