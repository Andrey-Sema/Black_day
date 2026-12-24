class_name RangeRings
extends RefCounted
## Hollow rings on the ground that show how far selected soldiers and towers reach
## (0.18.0, a playtest: the player could not tell where the army and the towers shoot to).
## Selected shooters show theirs (a swordsman's ring round every squad was only noise); a tower
## shows its ring under the pointer, every tower while the player builds, and a tower about to
## be placed shows the ring it will have.

const SHOOTERS := Color("9fd3ff")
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
		if squad != null and squad.is_alive() and squad.def.is_ranged():
			found.append([center(squad), attack_reach(squad), SHOOTERS])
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
	if squad.def.is_ranged():
		ring(canvas, point, reach, PREVIEW)


## Where the selected squads will stand: the men's places and the block's outline, on the very
## posts the order gives them (PostBlocks); [param from]: the other end of a line being drawn
## (INF: a plain click).
static func draw_posts(
	canvas: Node2D,
	world: SimWorld,
	state: CampaignState,
	selection: Selection,
	point: Vector2,
	from: Vector2
) -> void:
	if world.siege == null or world.supplies == null or not world.bounds.has_point(point):
		return
	var wall := world.siege.fortress
	var drawn := from.is_finite() and not world.attacker_controlled
	if (
		not drawn
		and (
			absf(point.x - wall.x) <= wall.half_width + CampaignDeployment.WALL_PICK
			or (wall.west_field and _over_masonry(wall.ring, point))
		)
	):
		return
	var rows := _selected_rows(world, state, selection.ids())
	if rows.is_empty():
		return
	var posts := (
		PostBlocks.plan_line(state, world.db, world.siege, rows, from, point)
		if drawn
		else PostBlocks.plan(state, world.db, world.siege, rows, point)
	)
	if drawn:
		canvas.draw_line(BattleSpace.project(from), BattleSpace.project(point), PREVIEW, 2.0)
	for index in rows.size():
		_block(canvas, world.db, wall, rows[index], posts[index])


static func _over_masonry(walls: SiegeRing, point: Vector2) -> bool:
	for piece in walls.pieces:
		if walls.rect(piece).has_point(point):
			return true
	return false


static func _selected_rows(
	world: SimWorld, state: CampaignState, ids: PackedInt32Array
) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for row in state.roster:
		var squad: int = world.supplies.deployment.get(DataConvert.to_int(row["id"]), -1)
		if squad in ids:
			rows.append(row)
	return rows


static func _block(
	canvas: Node2D, db: GameDB, wall: SiegeFortress, row: Dictionary, post: Vector2
) -> void:
	var def := db.get_unit(StringName(str(row["kind"])))
	var fit := maxi(1, DataConvert.to_int(row.get("fit")))
	var facing := CampaignDeployment.facing_at(wall, post)
	var area := PostBlocks.box(db, def, fit, facing)
	var corner := BattleSpace.project(area.position + post)
	var tile := Rect2(corner, BattleSpace.project(area.end + post) - corner)
	canvas.draw_rect(tile, Color(PREVIEW, 0.22))
	canvas.draw_rect(tile, PREVIEW, false, 2.0)
	var shape := PostBlocks.shape_of(db, def, fit, facing)
	for index in shape.members.size():
		var foot := BattleSpace.project(post + shape.slot_position(index))
		canvas.draw_circle(foot, 3.0, PREVIEW)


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
