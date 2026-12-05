class_name EnemyCampArt
extends RefCounted
## Pictures of the attackers' holdings at the simulation's existing machine and stake positions.

const CAMP_ROOT := "res://assets/art/fortress/camp/"
const WORKSHOP := preload(CAMP_ROOT + "camp_works.png")
const WORKS_RUINS := preload(CAMP_ROOT + "workshop_ruins.png")
const STAKES: Dictionary[String, Texture2D] = {
	"barons": preload(CAMP_ROOT + "stakes_barons.png"),
	"empire": preload(CAMP_ROOT + "stakes_empire.png"),
	"horde": preload(CAMP_ROOT + "stakes_horde.png"),
	"undead": preload(CAMP_ROOT + "stakes_undead.png"),
	"beasts": preload(CAMP_ROOT + "stakes_beasts.png"),
}
const BUILDINGS: Dictionary[String, Texture2D] = {
	"barracks": preload(CAMP_ROOT + "works_barracks.png"),
	"smithy": WORKSHOP,
	"infirmary": preload(CAMP_ROOT + "works_infirmary.png"),
	"market": preload(CAMP_ROOT + "works_market.png"),
	"guild": preload(CAMP_ROOT + "works_guild.png"),
	"warehouse": preload(CAMP_ROOT + "works_warehouse.png"),
}
const CAMPS: Dictionary[String, Array] = {
	"horde":
	[
		preload(CAMP_ROOT + "horde.png"),
		preload(CAMP_ROOT + "horde_damaged.png"),
		preload(CAMP_ROOT + "horde_ruins.png"),
	],
	"undead":
	[
		preload(CAMP_ROOT + "undead.png"),
		preload(CAMP_ROOT + "undead_damaged.png"),
		preload(CAMP_ROOT + "undead_ruins.png"),
	],
	"beasts":
	[
		preload(CAMP_ROOT + "beasts.png"),
		preload(CAMP_ROOT + "beasts_damaged.png"),
		preload(CAMP_ROOT + "beasts_ruins.png"),
	],
}


static func stake_texture(faction: String) -> Texture2D:
	return STAKES.get(faction, STAKES["barons"])


static func paint_stakes(canvas: Node2D, camp: EnemyCamp, faction: String, light: Color) -> void:
	if camp == null or camp.stake_points.is_empty():
		return
	var texture := stake_texture(faction)
	for at in camp.stake_points:
		CitadelBuildings.paint(canvas, texture, BattleSpace.project(at), 60.0, Color(light, 1.0))


static func paint_machine(
	canvas: Node2D,
	machine: SiegeMachine,
	foot: Vector2,
	camp: EnemyCamp,
	faction: String,
	light: Color
) -> float:
	var texture := machine_texture(camp, machine, faction)
	if (
		machine.profile.id == &"camp_works"
		and machine.active()
		and machine.hp * 2 <= machine.max_hp
	):
		light *= Color("c2a898")
	var width := CampArt.WIDTH
	if ExpeditionCampArt.BUILDINGS.has(machine.expedition_work):
		width = ExpeditionCampArt.WIDTH
		ExpeditionCampArt.paint_body(canvas, texture, foot, light)
	else:
		if CampArt.SPRITES.has(faction) and machine.profile.id != &"camp_works":
			width = CampArt.width_for(texture)
		CitadelBuildings.paint(canvas, texture, foot, width, Color(light, 1.0))
	var body_top: float = ExpeditionCampArt.BODY_TOP.get(machine.expedition_work, 0.0)
	return 4.0 + width * (0.96 * texture.get_height() - body_top) / texture.get_width()


static func machine_texture(camp: EnemyCamp, machine: SiegeMachine, faction: String) -> Texture2D:
	var expedition := ExpeditionCampArt.texture(machine.expedition_work, machine.active())
	if expedition != null:
		return expedition
	if machine.profile.id == &"camp_works":
		if not machine.active():
			return WORKS_RUINS
		return BUILDINGS.get(_building_kind(camp, machine), WORKSHOP)
	if not CAMPS.has(faction):
		var pavilion := faction if CampArt.SPRITES.has(faction) else "barons"
		return CampArt.texture_for(machine, pavilion)
	var states: Array = CAMPS[faction]
	var index := 2 if not machine.active() else (1 if machine.hp * 2 <= machine.max_hp else 0)
	return states[index] as Texture2D


static func machine_title(camp: EnemyCamp, machine: SiegeMachine) -> String:
	if machine.expedition_work != &"":
		return StoryFieldCamp.title(machine.expedition_work)
	if machine.profile.id == &"camp_works":
		var kind := _building_kind(camp, machine)
		if not kind.is_empty():
			return kind.capitalize()
	return machine.profile.title


static func _building_kind(camp: EnemyCamp, machine: SiegeMachine) -> String:
	if machine.expedition_work != &"":
		return (
			"smithy" if machine.expedition_work == &"workshop" else String(machine.expedition_work)
		)
	if camp == null:
		return ""
	var index := camp.building_ids.find(machine.id)
	return camp.buildings[index] if index in range(camp.buildings.size()) else ""
