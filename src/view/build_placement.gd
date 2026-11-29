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
	var section := world.siege.fortress.section_at(at.y).index if world.siege != null else -1
	var order := SiegeCommand.create(0, operation, section, PackedInt32Array(), profile)
	order.point = at
	return order


## Outline of the armed work at [param canvas_point] on [param canvas].
func draw(canvas: Node2D, world: SimWorld, canvas_point: Vector2) -> void:
	if not active or world.siege == null:
		return
	var works := world.siege.works
	var at := field_point(canvas_point)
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
		CampaignBuildings.blocker(world.siege, at)
		if kind == FieldWorks.BUILDING
		else works.blocker(kind, at, across)
	)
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
	var hint := TranslationServer.translate("Click the field to build · right-click to stop")
	var font := ThemeDB.fallback_font
	canvas.draw_string_outline(
		font, canvas_point + Vector2(18, -18), hint, 0, -1, 15, 4, Color.BLACK
	)
	canvas.draw_string(font, canvas_point + Vector2(18, -18), hint, 0, -1, 15, Color.WHITE)
