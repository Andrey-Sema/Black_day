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
	selected: SiegeTower = null,
	rampart: SiegeSegment = null
) -> void:
	for entry in rings(world, selection, pointer, building, placing, selected, rampart):
		var point: Vector2 = entry[0]
		var radius: float = entry[1]
		var color: Color = entry[2]
		if entry.size() > 4:
			sector(canvas, point, radius, color, entry[3] as float, entry[4] as float)
		else:
			ring(canvas, point, radius, color)


## The rings to draw: [center on the field, radius, color], and for a sector tower also the
## angle it points at and half its arc (radians). [param pointer] is the pointer on the field;
## [param building] shows every tower; [param placing] (a tower profile, or &"") the ring of the
## tower to be placed at the pointer.
static func rings(
	world: SimWorld,
	selection: Selection,
	pointer: Vector2,
	building: bool,
	placing: StringName,
	selected: SiegeTower = null,
	rampart: SiegeSegment = null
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
			var reach := TowerLines.reach(siege, tower)
			if siege.west_support_v2:
				reach *= 1.0 + TowerSupport.spotting(siege, tower).y
			var entry: Array = [point, reach, TOWERS]
			if tower.sector():
				entry.append_array([tower.facing().angle(), deg_to_rad(tower.profile.arc * 0.5)])
			found.append(entry)
	if placing != &"" and siege.catalog.towers.has(placing):
		var profile := siege.catalog.towers[placing]
		var wall := siege.fortress
		var point := wall.center(rampart) if rampart != null else pointer
		var entry: Array = [point, profile.reach * (100 + siege.tower_reach) / 100.0, TOWERS]
		if profile.arc > 0.0:
			var direction := wall.outward(rampart) if rampart != null else Vector2.RIGHT
			if rampart == null and wall.west_field and pointer.x < wall.ring.rear_x:
				direction = Vector2.LEFT
			entry.append_array([direction.angle(), deg_to_rad(profile.arc * 0.5)])
		found.append(entry)
	return found


static func attack_reach(squad: SimSquad) -> float:
	var reach := squad.attack_range()
	return reach + squad.def.radius if reach > 0.0 else 0.0


static func preview(canvas: CanvasItem, squad: SimSquad, point: Vector2) -> void:
	var reach := attack_reach(squad)
	if reach > 0.0:
		ring(canvas, point, reach, PREVIEW)


## Ground posting preview uses the same offsets, clearance and edges as the campaign order;
## [param from]: the other end of a line being drawn (INF: a plain click).
static func draw_posts(
	canvas: CanvasItem, world: SimWorld, selection: Selection, point: Vector2, from: Vector2
) -> void:
	if world.siege == null or world.supplies == null or not world.bounds.has_point(point):
		return
	var wall := world.siege.fortress
	var drawn := from.is_finite() and not world.attacker_controlled
	if (
		not drawn
		and (
			absf(point.x - wall.x) <= wall.half_width + CampaignDeployment.WALL_PICK
			or (wall.west_field and wall.ring.rear_piece_at(point) != null)
		)
	):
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
	var posts := PackedVector2Array()
	if drawn:
		posts = GroundPosts.line(wall, from, point, squads.size())
		canvas.draw_line(BattleSpace.project(from), BattleSpace.project(point), PREVIEW, 2.0)
	else:
		var walls := GroundPosts.walls_of(world.siege.works)
		for index in squads.size():
			posts.append(CampaignDeployment.field_post(wall, point, index, squads.size(), walls))
	for index in squads.size():
		preview(canvas, squads[index], posts[index])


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


## The field of fire of a sector tower: a wedge of [param radius] around [param point] pointing
## at [param angle], [param half] either side (radians); the rest of the circle is its blind zone.
static func sector(
	canvas: CanvasItem, point: Vector2, radius: float, color: Color, angle: float, half: float
) -> void:
	canvas.draw_set_transform(BattleSpace.project(point), 0.0, Vector2(1.0, BattleSpace.DEPTH))
	var steps := maxi(8, ceili(half * 2.0 / TAU * 96.0))
	var outline := PackedVector2Array([Vector2.ZERO])
	for i in steps + 1:
		outline.append(Vector2.from_angle(angle - half + half * 2.0 * i / steps) * radius)
	outline.append(Vector2.ZERO)
	canvas.draw_colored_polygon(outline.slice(0, outline.size() - 1), Color(color, 0.09))
	canvas.draw_polyline(outline, SHADOW, 4.0, true)
	canvas.draw_polyline(outline, Color(color, 0.8), 2.0, true)
	canvas.draw_set_transform(Vector2.ZERO)
