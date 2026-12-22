class_name SquadPreset
extends RefCounted
## UI layout planning. Emits existing MoveCommands, never makes a simulated unit move itself.
## Engines are purpose-built objects, not squads; their row is a placement cue, not a move.

enum Role { FOOT, BOW, HORSE, ENGINE, SUPPORT }

const LABELS: Array[String] = [
	"Shielded line",
	"Siege column",
	"Missile screen",
	"Cavalry front",
	"Two wings",
	"Infantry column",
	"Covered battery",
	"Reserve line",
]
const ROLES: Array[String] = ["Infantry", "Shooters", "Cavalry", "Engines", "Support"]
## Each row gives (depth, lane) for foot, bow, horse, engines, support. Horse at a wing
## splits into opposite wings; centered roles make more files within their row.
const LAYOUTS: Array[Array] = [
	[Vector2(0, 0), Vector2(1, 0), Vector2(0, -1), Vector2(2, 0), Vector2(2, 0)],
	[Vector2(2, 0), Vector2(1, 0), Vector2(3, 0), Vector2(0, 0), Vector2(3, 0)],
	[Vector2(1, 0), Vector2(0, 0), Vector2(1, -1), Vector2(2, 0), Vector2(2, 0)],
	[Vector2(1, 0), Vector2(2, 0), Vector2(0, 0), Vector2(3, 0), Vector2(3, 0)],
	[Vector2(0, -1), Vector2(1, 0), Vector2(1, -1), Vector2(2, 0), Vector2(2, 0)],
	[Vector2(0, 0), Vector2(2, 0), Vector2(3, 0), Vector2(4, 0), Vector2(4, 0)],
	[Vector2(0, 0), Vector2(0, -1), Vector2(2, -1), Vector2(1, 0), Vector2(2, 0)],
	[Vector2(0, 0), Vector2(2, 0), Vector2(2, -1), Vector2(3, 0), Vector2(1, 0)],
]
const GAP: float = 12.0
## A selection of more squads than this folds each row into ranks no wider than ROW_SPAN
## (a big garrison: 40 squads in one row ran off the courtyard and the whole layout refused).
const MAX_ROW: int = 8
const ROW_SPAN: float = 900.0


static func role(def: UnitDef) -> Role:
	if def.has_tag(&"cavalry"):
		return Role.HORSE
	if def.has_tag(&"medic") or def.has_tag(&"standard") or def.has_tag(&"sapper"):
		return Role.SUPPORT
	return Role.BOW if def.has_tag(&"ranged") or def.has_tag(&"mage") else Role.FOOT


static func preview(index: int) -> String:
	if index < 0 or index >= LAYOUTS.size():
		return ""
	var lane: Array = LAYOUTS[index]
	var lines := PackedStringArray()
	for depth in 5:
		var roles := PackedStringArray()
		for kind in ROLES.size():
			var slot: Vector2 = lane[kind]
			if int(slot.x) == depth:
				var label := UiText.t(ROLES[kind])
				if slot.y != 0.0:
					label = UiText.t("%s on wings") % label
				roles.append(label)
		if not roles.is_empty():
			lines.append(" · ".join(roles))
	return "  /  ".join(lines)


static func commands(
	world: SimWorld, ids: PackedInt32Array, index: int, point: Vector2, queued: bool
) -> Array[MoveCommand]:
	var out: Array[MoveCommand] = []
	if index < 0 or index >= LAYOUTS.size() or not point.is_finite():
		return out
	var squads := FormationPlan.collect(world, ids)
	if squads.is_empty():
		return out
	var origin := FormationPlan.center_of(squads, queued)
	var facing := (point - origin).normalized()
	if point.distance_squared_to(origin) <= 1.0:
		facing = squads[0].facing
	if facing.is_zero_approx():
		facing = Vector2.RIGHT
	var plan := _plan(squads, index, point, facing)
	for placement in plan:
		if not _fits(world, placement):
			return []  # do not claim that an illegal layout moved a subset
	for placement in plan:
		out.append(
			MoveCommand.create(
				world.tick + 1,
				PackedInt32Array([placement.squad.id]),
				placement.point,
				FormationPlan.Arrangement.LINE,
				queued
			)
		)
	return out


static func _plan(
	squads: Array[SimSquad], index: int, center: Vector2, facing: Vector2
) -> Array[FormationPlan.Placement]:
	var slots: Array = LAYOUTS[index]
	var rows: Array[Array] = [[], [], [], [], []]
	var wings: Array[Array] = [[], [], [], [], []]
	var depth_step := GAP
	var width_step := GAP
	for squad in squads:
		var slot: Vector2 = slots[role(squad.def)]
		var row: Array = wings[int(slot.x)] if slot.y < 0.0 else rows[int(slot.x)]
		row.append(squad)
		depth_step = maxf(depth_step, squad.back_extent() + squad.def.radius + GAP)
		width_step = maxf(width_step, squad.width() + GAP)
	var out: Array[FormationPlan.Placement] = []
	var right := Vector2(-facing.y, facing.x)
	var per_rank := 1 << 30
	if squads.size() > MAX_ROW:
		per_rank = clampi(int(ROW_SPAN / width_step), 1, MAX_ROW)
	var compact_depth := 0
	for depth in rows.size():
		if rows[depth].is_empty() and wings[depth].is_empty():
			continue  # missing roles collapse their empty row
		var middle: Array = rows[depth]
		var wing: Array = wings[depth]
		var flank := maxi(2, per_rank)
		var ranks := maxi(ceili(middle.size() / float(per_rank)), ceili(wing.size() / float(flank)))
		if per_rank == 1 << 30:
			ranks = 1
		for rank in ranks:
			var front := center - facing * depth_step * compact_depth
			var part := (
				middle if ranks == 1 else middle.slice(rank * per_rank, (rank + 1) * per_rank)
			)
			var sides := wing if ranks == 1 else wing.slice(rank * flank, (rank + 1) * flank)
			_place_row(out, part, sides, front, facing, right * width_step)
			compact_depth += 1
	return out


static func _place_row(
	out: Array[FormationPlan.Placement],
	middle: Array,
	wings: Array,
	front: Vector2,
	facing: Vector2,
	stride: Vector2
) -> void:
	for index in middle.size():
		var squad: SimSquad = middle[index]
		var span := float(index) - (float(middle.size()) - 1.0) * 0.5
		out.append(FormationPlan.Placement.new(squad, front + stride * span, facing))
	for index in wings.size():
		var squad: SimSquad = wings[index]
		var flank := -1.0 if index % 2 == 0 else 1.0
		var span := float(middle.size() + 1) * 0.5 + floorf(float(index) * 0.5)
		out.append(FormationPlan.Placement.new(squad, front + stride * span * flank, facing))


static func _fits(world: SimWorld, place: FormationPlan.Placement) -> bool:
	var squad := place.squad
	if squad.routed or squad.wall_section >= 0 or squad.climb_machine >= 0:
		return false
	var radius: float = squad.def.radius
	for index in squad.members.size():
		var spot := place.slot(index)
		if not _clear_point(world, squad.anchor, spot, radius):
			return false
	return true


static func _clear_point(world: SimWorld, origin: Vector2, spot: Vector2, radius: float) -> bool:
	if not world.bounds.grow(-radius).has_point(spot):
		return false
	if world.water != null and world.water.wet(spot, radius):
		return false
	if world.siege == null:
		return true
	var fort := world.siege.fortress
	if not fort.ground_order_point(origin, spot, radius).is_equal_approx(spot):
		return false
	if fort.ring != null and fort.ring.nearby_wall(spot, radius) != null:
		return false
	for solid: Rect2 in world.siege.works.solids():
		if solid.grow(radius).has_point(spot):
			return false
	return true
