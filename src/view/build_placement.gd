class_name BuildPlacement
extends RefCounted
## Building on the open field: a wall, tower or trap chosen in the siege panel waits for a
## click on the field. It stays armed for the next piece until a right-click, and shows its
## outline under the pointer (green: it fits, red: it does not).

const FITS := Color(0.45, 0.95, 0.45, 0.85)
const BLOCKED := Color(1.0, 0.35, 0.3, 0.85)

var active: bool = false
var operation: SiegeCommand.Action = SiegeCommand.Action.BUILD_TOWER
var profile: StringName = &""
## Why the armed work cannot be ordered now, whatever the spot (WorkPermit; set by the battle
## each frame): the outline turns red and says so.
var refusal: String = ""
var quoted_cost: int = -1


func arm(action: SiegeCommand.Action, kind: StringName) -> void:
	active = true
	operation = action
	profile = kind


func cancel() -> void:
	active = false


## The field point under [param canvas_point] (battlefield canvas, ground level).
static func field_point(canvas_point: Vector2) -> Vector2:
	return BattleSpace.PROJECTION.affine_inverse() * canvas_point


## The order to build the armed work at [param canvas_point].
func command(world: SimWorld, canvas_point: Vector2) -> SiegeCommand:
	var at := field_point(canvas_point)
	var rampart := tower_wall(world.siege, canvas_point)
	if rampart != null:
		return SiegeCommand.create(
			0, SiegeCommand.Action.BUILD_WALL_TOWER, rampart.index, [], profile
		)
	var section := world.siege.fortress.section_at(at.y).index if world.siege != null else -1
	var order := SiegeCommand.create(0, operation, section, PackedInt32Array(), profile)
	order.point = at
	var tower := (
		MarchFortress.pick_tower(world.siege, canvas_point)
		if operation == SiegeCommand.Action.DEMOLISH and world.siege != null
		else null
	)
	if tower != null:
		if tower.on_field():
			order.point = tower.ground
		else:  # A wall tower is demolished by its site.
			order.target = tower.section
			order.spot = tower.site
			order.point = Vector2.INF
	elif operation == SiegeCommand.Action.DEMOLISH and world.siege != null:
		var wall := FieldWorksArt.pick_wall(world.siege, canvas_point)
		if wall != null:
			order.profile = SiegeCommand.DEMOLISH_FIELD_WALL
			order.point = wall.center
		else:
			var section_at_pointer := WallPopup.rampart_at(world.siege, canvas_point)
			if section_at_pointer != null:
				order.profile = SiegeCommand.DEMOLISH_RAMPART
				order.target = section_at_pointer.index
				order.point = Vector2.INF
	return order


## The action quoted in the current preview; the placement click uses the same pick. Nothing
## armed: the armed operation as it is (picking the wall walks every field wall, each frame).
func preview_operation(siege: SiegeBattle, canvas_point: Vector2) -> SiegeCommand.Action:
	if not active:
		return operation
	return (
		SiegeCommand.Action.BUILD_WALL_TOWER
		if tower_wall(siege, canvas_point) != null
		else operation
	)


func tower_wall(siege: SiegeBattle, canvas_point: Vector2) -> SiegeSegment:
	if siege == null or operation != SiegeCommand.Action.BUILD_TOWER:
		return null
	var wall := siege.fortress
	var addition := FieldWorksArt.pick_wall(siege, canvas_point)
	if addition != null:
		return siege.works.attached_section(addition.center, addition.across)
	var elevated := canvas_point + Vector2(0.0, wall.height * BattleSpace.HEIGHT)
	var block := SiegeView.curtain_at(wall, field_point(elevated))
	if block == null:
		block = SiegeView.curtain_at(wall, field_point(canvas_point))
	if block == null or (wall.outward(block).x < 0.0 and not wall.west_field):
		return null
	return block


## Outline of the armed work at [param canvas_point] on [param canvas].
func draw(canvas: Node2D, world: SimWorld, canvas_point: Vector2) -> void:
	if not active or world.siege == null:
		return
	var rampart := tower_wall(world.siege, canvas_point)
	if rampart != null:
		_draw_wall_tower(canvas, world, rampart, canvas_point)
		return
	var works := world.siege.works
	var at := field_point(canvas_point)
	if operation == SiegeCommand.Action.DEMOLISH:
		_draw_demolish(canvas, world.siege, at, canvas_point)
		return
	var kind := FieldWorks.TOWER
	var across := profile == SiegeCommand.WALL_ACROSS
	if operation == SiegeCommand.Action.BUILD_WALL:
		kind = FieldWorks.WALL
		at = works.snap(at, across)
	elif operation == SiegeCommand.Action.BUILD_TRAP:
		kind = FieldWorks.TRAP
	elif operation == SiegeCommand.Action.BUILD_BUILDING:
		kind = FieldWorks.BUILDING
	var area := works.footprint(kind, at, across)
	var blocker := (
		CampaignBuildings.blocker(world.siege, at, String(profile))
		if kind == FieldWorks.BUILDING
		else works.blocker(kind, at, across)
	)
	if blocker.is_empty():
		blocker = refusal
	var color := FITS if blocker.is_empty() else BLOCKED
	var corners := PackedVector2Array(
		[
			BattleSpace.project(area.position),
			BattleSpace.project(Vector2(area.end.x, area.position.y)),
			BattleSpace.project(area.end),
			BattleSpace.project(Vector2(area.position.x, area.end.y)),
		]
	)
	canvas.draw_colored_polygon(corners, Color(color, 0.25))
	corners.append(corners[0])
	canvas.draw_polyline(corners, color, 2.0, true)
	_caption(
		canvas,
		canvas_point,
		"Click the field to build · right-click to stop" if blocker.is_empty() else blocker
	)


func _draw_wall_tower(
	canvas: Node2D, world: SimWorld, section: SiegeSegment, pointer: Vector2
) -> void:
	var wall := world.siege.fortress
	var problem := WallTowerWorks.blocker(world.siege, section.index, profile, world)
	if problem.is_empty():
		problem = refusal
	var color := FITS if problem.is_empty() else BLOCKED
	var x := wall.center(section).x
	var left := x - wall.half_width
	var right := x + wall.half_width
	var corners := PackedVector2Array(
		[
			BattleSpace.project(Vector2(left, section.band.x), wall.height),
			BattleSpace.project(Vector2(right, section.band.x), wall.height),
			BattleSpace.project(Vector2(right, section.band.y), wall.height),
			BattleSpace.project(Vector2(left, section.band.y), wall.height),
		]
	)
	canvas.draw_colored_polygon(corners, Color(color, 0.25))
	corners.append(corners[0])
	canvas.draw_polyline(corners, color, 2.0, true)
	var prompt := "Click to replace the section with a tower"
	if quoted_cost >= 0:
		prompt = UiText.t("Replace this section with a tower · %d gold") % quoted_cost
	_caption(canvas, pointer, prompt if problem.is_empty() else problem)


## The work under the pointer that a click would demolish, outlined in red.
static func _draw_demolish(
	canvas: Node2D, siege: SiegeBattle, at: Vector2, canvas_point: Vector2
) -> void:
	var area := Rect2()
	var tower := MarchFortress.pick_tower(siege, canvas_point)
	if tower != null and tower.on_field():
		area = siege.works.tower_rect(tower)
	elif tower == null:
		var wall := FieldWorksArt.pick_wall(siege, canvas_point)
		if wall != null:
			area = siege.works.wall_rect(wall)
		else:
			var fortress := siege.fortress
			var section := WallPopup.rampart_at(siege, canvas_point)
			if section != null and CampaignDemolition.rampart_blocker(siege, section).is_empty():
				if fortress.ring != null and section.index >= fortress.segments.size():
					area = fortress.ring.rect(section)
				else:
					area = Rect2(
						fortress.x - fortress.half_width,
						section.band.x,
						fortress.half_width * 2.0,
						section.band.y - section.band.x
					)
	for building in siege.works.buildings:
		if area.has_area():
			break
		if SiegeBuilding.footprint(building.point).has_point(at):
			if building.kind not in CampaignDemolition.KEPT:
				area = SiegeBuilding.footprint(building.point)
	if area.has_area():
		var corners := PackedVector2Array(
			[
				BattleSpace.project(area.position),
				BattleSpace.project(Vector2(area.end.x, area.position.y)),
				BattleSpace.project(area.end),
				BattleSpace.project(Vector2(area.position.x, area.end.y)),
			]
		)
		canvas.draw_colored_polygon(corners, Color(BLOCKED, 0.3))
		corners.append(corners[0])
		canvas.draw_polyline(corners, BLOCKED, 3.0, true)
	_caption(
		canvas, canvas_point, "Click a wall, tower or building to remove · right-click to stop"
	)


static func _caption(canvas: Node2D, canvas_point: Vector2, text: String) -> void:
	var hint := UiText.t(text)
	var font := ThemeDB.fallback_font
	canvas.draw_string_outline(
		font, canvas_point + Vector2(18, -18), hint, 0, -1, 15, 4, Color.BLACK
	)
	canvas.draw_string(font, canvas_point + Vector2(18, -18), hint, 0, -1, 15, Color.WHITE)
