class_name RangeRings
extends RefCounted
## Hollow rings on the ground that show how far selected soldiers and towers reach
## (0.18.0, a playtest: the player could not tell where the army and the towers shoot to).
## Selected shooters show theirs; a tower shows its ring under the pointer, every tower while
## the player builds, and a tower about to be placed shows the ring it will have.

const SHOOTERS := Color("9fd3ff")
const MELEE := Color("d0e5fa")
const PREVIEW := Color("b3ddff")
const TOWERS := Color("f2c94c")
const SHADOW := Color(0, 0, 0, 0.35)
## A tower within this distance of the pointer (field px) shows its ring.
const HOVER_REACH: float = 56.0


## Draws the rings on [param canvas] (battle canvas, projected field); see rings().
static func draw(
	canvas: Node2D,
	world: SimWorld,
	selection: Selection,
	pointer: Vector2,
	building: bool,
	placing: StringName,
	selected: SiegeTower = null
) -> void:
	for entry in rings(world, selection, pointer, building, placing, selected):
		var point: Vector2 = entry[0]
		var radius: float = entry[1]
		var color: Color = entry[2]
		ring(canvas, point, radius, color)


## The rings to draw: [center on the field, radius, color]. [param pointer] is the pointer on
## the field; [param building] shows every tower; [param placing] (a tower profile, or &"") the
## ring of the tower to be placed at the pointer.
static func rings(
	world: SimWorld,
	selection: Selection,
	pointer: Vector2,
	building: bool,
	placing: StringName,
	selected: SiegeTower = null
) -> Array[Array]:
	var found: Array[Array] = []
	for id in selection.ids():
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive() and attack_reach(squad) > 0.0:
			var color := SHOOTERS if squad.def.is_ranged() else MELEE
			found.append([center(squad), attack_reach(squad), color])
	var siege := world.siege
	if siege == null:
		return found
	var towers: Array[SiegeTower] = []
	towers.assign(siege.towers.values())
	towers.append_array(siege.works.towers)
	for tower in towers:
		if tower.hp <= 0:
			continue
		var point := tower.point(siege.fortress)
		if (
			tower == selected
			or building
			or (selected == null and point.distance_to(pointer) <= HOVER_REACH)
		):
			found.append([point, TowerLines.reach(siege, tower), TOWERS])
	if placing != &"" and siege.catalog.towers.has(placing):
		var profile := siege.catalog.towers[placing]
		found.append([pointer, profile.reach * (100 + siege.tower_reach) / 100.0, TOWERS])
	return found


static func attack_reach(squad: SimSquad) -> float:
	return squad.def.attack_range + squad.def.radius if squad.def.attack_range > 0.0 else 0.0


static func preview(canvas: CanvasItem, squad: SimSquad, point: Vector2) -> void:
	var reach := attack_reach(squad)
	if reach > 0.0:
		ring(canvas, point, reach, PREVIEW)


## Ground posting preview uses the same offsets, clearance and edges as the campaign order.
static func draw_posts(
	canvas: CanvasItem, world: SimWorld, selection: Selection, point: Vector2
) -> void:
	if world.siege == null or world.supplies == null or not world.bounds.has_point(point):
		return
	var wall := world.siege.fortress
	if point.x >= wall.x - wall.half_width - CampaignDeployment.WALL_PICK:
		return
	var ids := selection.ids()
	if ids.is_empty():
		return
	var squads: Array[SimSquad] = []
	for id: int in world.supplies.deployment.values():
		if id in ids:
			var squad := world.get_squad(id)
			if squad != null and squad.is_alive():
				squads.append(squad)
	for index in squads.size():
		preview(
			canvas, squads[index], CampaignDeployment.field_post(wall, point, index, squads.size())
		)


## Middle of the squad's soldiers on the field (its anchor is the front rank).
static func center(squad: SimSquad) -> Vector2:
	var sum := Vector2.ZERO
	var count := 0
	for member in squad.members:
		if member.is_alive():
			sum += member.pos
			count += 1
	return sum / float(count) if count > 0 else squad.anchor


## A hollow ring of [param radius] field px around [param point] on the ground.
static func ring(canvas: CanvasItem, point: Vector2, radius: float, color: Color) -> void:
	canvas.draw_set_transform(BattleSpace.project(point), 0.0, Vector2(1.0, BattleSpace.DEPTH))
	canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, SHADOW, 4.0, true)
	canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, Color(color, 0.8), 2.0, true)
	canvas.draw_set_transform(Vector2.ZERO)
