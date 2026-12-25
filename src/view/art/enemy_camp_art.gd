class_name EnemyCampArt
extends RefCounted
## Pictures of the attackers' holdings at the simulation's existing machine and stake positions.

const CAMP_ROOT := "res://assets/art/fortress/camp/"
const WORKSHOP := preload(CAMP_ROOT + "camp_works.png")
const WORKS_RUINS := preload(CAMP_ROOT + "workshop_ruins.png")
## What is left of each kind of works; the smithy and unknown kinds keep WORKS_RUINS.
const RUINS_BY_KIND: Dictionary[String, Texture2D] = {
	"barracks": preload(CAMP_ROOT + "works_barracks_ruin.png"),
	"infirmary": preload(CAMP_ROOT + "works_infirmary_ruin.png"),
	"market": preload(CAMP_ROOT + "works_market_ruin.png"),
	"guild": preload(CAMP_ROOT + "works_guild_ruin.png"),
	"warehouse": preload(CAMP_ROOT + "works_warehouse_ruin.png"),
}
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
## The pennants an upgraded tent flies (one per level from level 2: 0.26.0), in its army's
## colours.
const PENNANTS: Dictionary[String, Color] = {
	"barons": Color("8e2a22"),
	"empire": Color("c9a03c"),
	"horde": Color("a8341c"),
	"undead": Color("8f9a86"),
	"beasts": Color("7a5a2e"),
}
const PENNANT_POLE: float = 18.0
const PENNANT_LENGTH: float = 13.0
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
	light: Color,
	kit: CampFactionArt.Kit = CampFactionArt.Kit.LEGACY,
	tick: int = 0
) -> float:
	var enemy_kind := _building_kind(camp, machine) if kit == CampFactionArt.Kit.SARVEN else ""
	var dressed := CampFactionArt.kind_for(kit, machine, enemy_kind)
	var texture := CampFactionArt.texture(kit, dressed)
	if texture == null:
		texture = machine_texture(camp, machine, faction)
	var replacement := _expedition_damage(machine, kit)
	if replacement != null:
		texture = replacement
	if (
		replacement == null
		and machine.profile.id == &"camp_works"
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
	if machine.profile.id == &"tent" and machine.active():
		var height := width * 0.96 * texture.get_height() / texture.get_width()
		pennants(canvas, foot, width, height, tent_level(camp, machine), faction, light)
	var body_top: float = ExpeditionCampArt.BODY_TOP.get(machine.expedition_work, 0.0)
	if dressed != &"":
		if replacement == null or machine.hp * 2 > machine.max_hp:
			_dress_machine(canvas, kit, dressed, foot, light, tick, machine.id, camp)
		body_top = CampFactionArt.top(kit, dressed)
	return 4.0 + width * (0.96 * texture.get_height() - body_top) / texture.get_width()


static func _dress_machine(
	canvas: Node2D,
	kit: CampFactionArt.Kit,
	dressed: StringName,
	foot: Vector2,
	light: Color,
	tick: int,
	id: int,
	camp: EnemyCamp
) -> void:
	CampFactionArt.dress(canvas, kit, dressed, foot, light, tick, id, camp != null and camp.asleep)


static func _expedition_damage(machine: SiegeMachine, kit: CampFactionArt.Kit) -> Texture2D:
	var kind := machine.expedition_work
	if not ExpeditionCampArt.BUILDINGS.has(kind):
		return null
	var damage := StructureDamageArt.stage(machine.hp, machine.max_hp)
	if damage == StructureDamageArt.Stage.INTACT:
		return null
	var source := ExpeditionCampArt.texture(kind)
	var prefix := "buildings/expedition_"
	if kit == CampFactionArt.Kit.ERENWALD:
		var dressed := &"smithy" if kind == &"workshop" else kind
		source = CampFactionArt.texture(kit, dressed)
		prefix += "erenwald_"
	return StructureDamageArt.texture(prefix + String(kind), damage, source.get_size())


## Level of the tent [param machine] (1 when the camp does not know it).
static func tent_level(camp: EnemyCamp, machine: SiegeMachine) -> int:
	if camp == null:
		return 1
	var index := camp.tent_ids.find(machine.id)
	if index < 0 or index >= camp.tents.size():
		return 1
	return maxi(1, DataConvert.to_int(camp.tents[index]["level"]))


## The standards of a tent of [param level] drawn [param width] wide and [param height] tall
## from [param foot]: none at level 1, then planted on both sides of it, one more pair per level.
static func pennants(
	canvas: Node2D,
	foot: Vector2,
	width: float,
	height: float,
	level: int,
	faction: String,
	light: Color
) -> void:
	var cloth: Color = PENNANTS.get(faction, PENNANTS["barons"]) * Color(light, 1.0)
	var pole := Color("4a3826") * Color(light, 1.0)
	# All the standards in one triangle array: one draw call, not three per standard.
	var batch := MeshBatch.new()
	for rank in range(1, level):
		for side: float in [-1.0, 1.0]:
			var out := width * 0.5 + 2.0 + float(rank - 1) * 9.0
			var base := foot + Vector2(side * out, 2.0 - float(rank - 1) * 4.0)
			var top := base - Vector2(0.0, maxf(height * 0.7, 24.0) + PENNANT_POLE * 0.5)
			top.y += float(rank - 1) * 6.0
			batch.stroke(base, top, 1.6, pole)
			var tail := top + Vector2(side * PENNANT_LENGTH, 3.0)
			batch.triangle(top, tail, top + Vector2(0.0, 6.5), cloth)
			batch.stroke(top, tail, 1.0, cloth.lightened(0.25))
	batch.flush(canvas.get_canvas_item())


static func machine_texture(camp: EnemyCamp, machine: SiegeMachine, faction: String) -> Texture2D:
	var expedition := ExpeditionCampArt.texture(machine.expedition_work, machine.active())
	if expedition != null:
		return expedition
	if machine.profile.id == &"camp_works":
		if not machine.active():
			return RUINS_BY_KIND.get(_building_kind(camp, machine), WORKS_RUINS)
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
