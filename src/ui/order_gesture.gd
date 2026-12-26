class_name OrderGesture
extends RefCounted
## The order button as a gesture: a click gives a move, attack or siege order to the
## selection, a drag draws the line the selected squads form along. Turns pointer input into
## SimCommands and draws the line preview; it never touches the simulation itself.

const DRAW_LINE_DISTANCE: float = 20.0  ## viewport pixels a drag needs to become a drawn line
const PROJECTION := BattleSpace.PROJECTION
const LINE_TINT := Color(0.95, 0.86, 0.46, 0.9)
const INVALID_TINT := Color(0.95, 0.34, 0.29, 0.9)
const RALLY_TINT := Color("90b8e4")

var active: bool = false
## Preparations: the drag posts squads, RangeRings.draw_posts shows where.
var posting: bool = false
var start: Vector2  ## world point where the button went down
var start_viewport: Vector2


func press(world_point: Vector2, viewport_point: Vector2) -> void:
	active = true
	posting = false
	start = world_point
	start_viewport = viewport_point


func cancel() -> void:
	active = false


## Whether the button has been dragged to [param viewport_point] far enough for a line.
func dragged(viewport_point: Vector2) -> bool:
	return active and start_viewport.distance_to(viewport_point) >= DRAW_LINE_DISTANCE


## Finishes the gesture at [param projected] (battle canvas) / [param viewport_point].
## Returns the command to submit, or null when the gesture was not active.
func release(
	world: SimWorld,
	selection: Selection,
	orders: BattleOrders,
	projected: Vector2,
	viewport_point: Vector2,
	queued: bool,
	alpha: float
) -> SimCommand:
	if not active:
		return null
	active = false
	var point := PROJECTION.affine_inverse() * projected
	var ids := selection.ids()
	var free_hand := orders.armed_action == &"" and not ids.is_empty()
	if free_hand and start_viewport.distance_to(viewport_point) >= DRAW_LINE_DISTANCE:
		if FormationPlan.drawn_line(world, ids, start, point, queued, true).is_empty():
			return null
		return FormLineCommand.create(world.tick + 1, ids, start, point, queued, true)
	if free_hand and world.siege != null and not world.attacker_controlled:
		var siege_order := siege_order_at(world, projected, ids)
		# A General on the ground can overlap a wall's projected hit box. A
		# medic click should approach his feet, not post the squad on that wall.
		if siege_order == null or siege_order.operation == SiegeCommand.Action.MOUNT:
			var general := _ground_general_for_medics(world, ids, projected, alpha)
			if general != null:
				return orders.click(world, ids, general.pos, -1, queued)
		if siege_order != null:
			return siege_order
	var enemy_team := 0 if world.attacker_controlled else 1
	var enemy := Selection.unit_at(world.units, projected, PROJECTION, alpha, enemy_team)
	var target_id := enemy.squad_id if enemy != null else -1
	# A click on top of the elevated curtain projects above its ground section.
	# Snap the destination, but never steal clicks from a soldier, rally point or drag.
	if (
		world.assault_player != null
		and world.assault_player.director != null
		and enemy == null
		and (free_hand or orders.armed_action == &"attack_move")
	):
		var index := SiegeView.pick_wall(world.siege, projected)
		if index >= 0:
			var wall := world.siege.fortress
			point = wall.center(wall.segment(index))
	return orders.click(world, ids, point, target_id, queued)


## Only an unambiguous all-medic click on the living, friendly General. This remains an
## ordinary Move to a point, never a follow or a forced healing target.
static func _ground_general_for_medics(
	world: SimWorld, ids: PackedInt32Array, point: Vector2, alpha: float
) -> SimUnit:
	for id in ids:
		var squad := world.get_squad(id)
		if squad == null or squad.team != 0 or not squad.def.has_tag(&"healer"):
			return null
	var picked := Selection.units_at(world.units, point, PROJECTION, alpha, 0)
	var general := picked[0]
	if picked[1] != null or general == null or not general.is_alive():
		return null
	if not is_zero_approx(general.z) or not general.def.has_tag(&"hero"):
		return null
	return general


## A siege order for clicking an enemy engine or a wall section, or null.
static func siege_order_at(world: SimWorld, point: Vector2, ids: PackedInt32Array) -> SiegeCommand:
	var device := SiegeView.pick_machine(world.siege, point)
	if device >= 0:
		return SiegeCommand.create(world.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, device, ids)
	var section := SiegePicking.pick_garrison_wall(world.siege, point)
	if section >= 0:
		return SiegeCommand.create(world.tick + 1, SiegeCommand.Action.MOUNT, section, ids)
	return null


## Draws the rally flag and, while dragging, the line and facing of every selected squad.
func draw_preview(
	canvas: CanvasItem,
	world: SimWorld,
	selection: Selection,
	orders: BattleOrders,
	mouse_projected: Vector2,
	mouse_viewport: Vector2,
	queued: bool
) -> void:
	var rally := PROJECTION * orders.rally
	canvas.draw_line(rally, rally + Vector2(0, -24), RALLY_TINT, 2.0)
	canvas.draw_colored_polygon(
		PackedVector2Array(
			[rally + Vector2(0, -24), rally + Vector2(12, -21), rally + Vector2(0, -17)]
		),
		RALLY_TINT
	)
	if not active or posting or orders.armed_action != &"":
		return
	if start_viewport.distance_to(mouse_viewport) < DRAW_LINE_DISTANCE:
		return
	var ids := selection.ids()
	if ids.is_empty():
		return
	var endpoint := PROJECTION.affine_inverse() * mouse_projected
	var plan := FormationPlan.drawn_line(world, ids, start, endpoint, queued, true)
	var tint := INVALID_TINT if plan.is_empty() else LINE_TINT
	canvas.draw_line(PROJECTION * start, PROJECTION * endpoint, tint, 2.0)
	for placement in plan:
		RangeRings.preview(canvas, placement.squad, placement.point)
		var lateral := Vector2(-placement.facing.y, placement.facing.x) * placement.width() * 0.5
		for i in placement.squad.members.size():
			canvas.draw_circle(PROJECTION * placement.slot(i), 4.0, LINE_TINT)
		var pos := PROJECTION * placement.point
		canvas.draw_line(
			PROJECTION * (placement.point - lateral),
			PROJECTION * (placement.point + lateral),
			LINE_TINT,
			4.0
		)
		canvas.draw_line(
			pos, PROJECTION * (placement.point + placement.facing * 28.0), LINE_TINT, 3.0
		)
