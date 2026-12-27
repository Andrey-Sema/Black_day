class_name HoverHint
extends Node2D
## Highlights what the mouse points at on the battlefield (a squad, an enemy engine, a wall
## section) and says in a short label what a click there does, so the player sees what can
## be clicked before clicking. Soldiers win over the wall under them, as for a real click.

enum Kind { NONE, SQUAD, ENGINE, SECTION }

## The least time between two looks for what is under the mouse: a look goes through every
## soldier, and at 200 frames a second nobody sees it happen more often than this.
const LOOK_USEC: int = 50000

const OWN := Color("f6f0dc")
const FOE := Color("ff8f73")
const WALL := Color("f2c94c")

## What is under the mouse: its kind and the squad, engine or wall section id.
var kind: Kind = Kind.NONE
var target: int = -1
## The label shown next to the mouse (already translated).
var text: String = ""
var _label_box := Rect2()
var _label_lines := PackedStringArray()
var _world: SimWorld
var _alpha: float = 0.0
var _looked_usec: int = -LOOK_USEC
var _was_active: bool = false
var _point := Vector2.ZERO
var _drawn: Dictionary[int, Vector2] = {}
var _packed_check: PackedHover
var _packed_view: bool = false


func _ready() -> void:
	z_index = 7
	if OS.is_debug_build():
		var args := OS.get_cmdline_user_args()
		var shadow := args.has("--packed-hover-shadow")
		_packed_view = args.has("--packed-hover") and not shadow
		if shadow or _packed_view:
			_packed_check = PackedHover.new()


## The thing at [param point] (battlefield canvas coordinates): [kind, id].
## [param team] is the player's side; its soldiers are found first, then enemies, then
## engines, then the wall.
static func pick(world: SimWorld, point: Vector2, alpha: float, team: int) -> Array[int]:
	for unit in Selection.units_at(world.units, point, BattleSpace.PROJECTION, alpha, team):
		if unit != null:
			return [Kind.SQUAD, unit.squad_id]
	return _ground_pick(world, point)


## Same world-visible priority; an opt-in shadow compares this with pick().
static func pick_packed(
	world: SimWorld, pointer: Vector2, alpha: float, team: int, read: PackedHover
) -> Array[int]:
	var ids := read.units_at(pointer, alpha, team)
	if ids.size() != 2:
		return pick(world, pointer, alpha, team)
	for id in ids:
		if id > 0:
			var unit := world.get_unit(id)
			if unit == null:
				return pick(world, pointer, alpha, team)
			return [Kind.SQUAD, unit.squad_id]
	return _ground_pick(world, pointer)


static func _ground_pick(world: SimWorld, point: Vector2) -> Array[int]:
	if world.siege != null and not world.attacker_controlled:
		var engine := SiegeView.pick_machine(world.siege, point)
		if engine >= 0:
			return [Kind.ENGINE, engine]
		var section := WallPopup.section_at(world.siege, point)
		if section >= 0:
			return [Kind.SECTION, section]
	return [Kind.NONE, -1]


## Updates the hover target under the mouse. [param active] is false while the mouse is
## over a panel, a box is being dragged or a menu covers the field.
func update(
	world: SimWorld,
	alpha: float,
	drawn: Dictionary[int, Vector2],
	active: bool,
	has_selection: bool,
	read_display: SiegeDisplay = null
) -> void:
	var now := Time.get_ticks_usec()
	var due := world != _world or active != _was_active or now - _looked_usec >= LOOK_USEC
	_world = world
	_alpha = alpha
	_point = FramePointer.local(self)
	_drawn = drawn
	queue_redraw()
	if not due:
		return
	_looked_usec = now
	_was_active = active
	var team := 1 if world.attacker_controlled else 0
	var found: Array[int] = [Kind.NONE, -1]
	if active:
		found = _pick_visible(world, alpha, team, read_display)
	kind = found[0] as Kind
	target = found[1]
	var next := describe(world, kind, target, team, has_selection)
	if next != text:
		text = next
		_measure_label()
	var shape := Input.CURSOR_ARROW if kind == Kind.NONE else Input.CURSOR_POINTING_HAND
	if Input.get_current_cursor_shape() != shape and DisplayServer.get_name() != "headless":
		Input.set_default_cursor_shape(shape)


## Debug-only opt-in. Shadow keeps the existing visible result, while the
## experimental route falls back to it if this accepted read frame is unusable.
func _pick_visible(world: SimWorld, alpha: float, team: int, display: SiegeDisplay) -> Array[int]:
	if _packed_check == null:
		return pick(world, _point, alpha, team)
	if display == null or not _packed_check.prepare(world, display.latest()):
		_packed_check.clear()
		return pick(world, _point, alpha, team)
	var result := pick_packed(world, _point, alpha, team, _packed_check)
	if _packed_view:
		return result
	var expected := pick(world, _point, alpha, team)
	if result != expected:
		push_error("packed hover pick differs at tick %d" % world.tick)
	return expected


## The label for [param id] of [param what]: what it is, its state and what a click does.
static func describe(
	world: SimWorld, what: Kind, id: int, team: int, has_selection: bool
) -> String:
	match what:
		Kind.SQUAD:
			var squad := world.get_squad(id)
			if squad == null:
				return ""
			var title := UiText.unit(squad.def.id)
			var line := UiText.t("%s · %d soldiers") % [title, squad.members.size()]
			if squad.team == team:
				if squad.autonomous_guard:
					return line + "\n" + UiText.t("Castle guard: defends on its own")
				return line + "\n" + UiText.t("Click: select · double-click: all alike")
			var enemy := UiText.t("Enemy: %s") % line
			if has_selection:
				enemy += "\n" + UiText.t("Right-click: attack")
			return enemy
		Kind.ENGINE:
			for machine in world.siege.machines:
				if machine.id == id:
					var line := (
						UiText.t("%s · %d/%d HP")
						% [
							UiText.t(EnemyCampArt.machine_title(world.camp, machine)),
							machine.hp,
							machine.max_hp
						]
					)
					var help := (
						"Right-click: attack it"
						if has_selection
						else "Select squads, then right-click it"
					)
					return line + "\n" + UiText.t(help)
		Kind.SECTION:
			var section := world.siege.fortress.segments[id]
			var title := UiText.place(world.siege.fortress, id)
			var line := title + " · " + (UiText.t("%d/%d HP") % [section.hp, section.max_hp])
			line += "\n" + UiText.t("Click: wall condition and defenders")
			if has_selection:
				line += "\n" + UiText.t("Right-click: send selected up")
			return line
	return ""


func _draw() -> void:
	if _world == null or kind == Kind.NONE:
		return
	match kind:
		Kind.SQUAD:
			_squad()
		Kind.ENGINE:
			_engine()
		Kind.SECTION:
			_section()
	_label()


func _squad() -> void:
	var squad := _world.get_squad(target)
	if squad == null:
		return
	var color := OWN if squad.team == (1 if _world.attacker_controlled else 0) else FOE
	for unit in squad.members:
		var foot: Vector2 = _drawn.get(unit.id, BattleSpace.unit_position(unit, _alpha))
		draw_set_transform(foot, 0.0, Vector2(1.0, 0.40))
		draw_arc(Vector2.ZERO, unit.def.radius + 5.0, 0.0, TAU, 16, Color(0, 0, 0, 0.35), 3.5)
		draw_arc(Vector2.ZERO, unit.def.radius + 5.0, 0.0, TAU, 16, color, 1.6)
	draw_set_transform(Vector2.ZERO)


func _engine() -> void:
	for machine in _world.siege.machines:
		if machine.id == target:
			var point := BattleSpace.project(machine.pos) - Vector2(0, 10)
			draw_arc(point, 30.0, 0.0, TAU, 28, Color(0, 0, 0, 0.4), 5.0)
			draw_arc(point, 30.0, 0.0, TAU, 28, FOE, 2.5)


func _section() -> void:
	var wall := _world.siege.fortress
	var section := wall.segments[target]
	var top := Rect2(
		BattleSpace.project(Vector2(wall.x - wall.half_width, section.band.x), wall.height),
		Vector2(wall.half_width * 2.0, (section.band.y - section.band.x) * BattleSpace.DEPTH)
	)
	var drop := Vector2(0.0, wall.height * BattleSpace.HEIGHT)
	var tint := Color(WALL, 0.16)
	draw_rect(top, tint)
	draw_rect(Rect2(top.position + Vector2(0, top.size.y), Vector2(top.size.x, drop.y)), tint)
	draw_rect(top, Color(0, 0, 0, 0.4), false, 4.0)
	draw_rect(top, WALL, false, 2.0)
	for corner: Vector2 in [top.end, Vector2(top.position.x, top.end.y)]:
		draw_line(corner, corner + drop, WALL, 2.0)
	draw_line(top.end + drop, Vector2(top.position.x, top.end.y) + drop, WALL, 2.0)


## Viewport rectangle of the mouse hint so nearby speech can avoid it.
func label_area() -> Rect2:
	if text.is_empty() or not is_visible_in_tree():
		return Rect2()
	return Rect2(get_global_transform_with_canvas() * _point + _label_box.position, _label_box.size)


func _measure_label() -> void:
	_label_lines = text.split("\n")
	var font := ThemeDB.fallback_font
	var width := 0.0
	for line in _label_lines:
		width = maxf(width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x)
	_label_box = Rect2(Vector2(18, 14), Vector2(width + 14, _label_lines.size() * 18.0 + 8))


## The label next to the mouse, the same size on screen at every zoom.
func _label() -> void:
	if text.is_empty():
		return
	var factor := Vector2.ONE / get_viewport().get_canvas_transform().get_scale()
	var font := ThemeDB.fallback_font
	var box := _label_box
	draw_set_transform(_point, 0.0, factor)
	draw_rect(box, Color(0.06, 0.08, 0.1, 0.86))
	draw_rect(box, Color("c8a45a"), false, 1.0)
	for i in _label_lines.size():
		var color := Color("f6f0dc") if i == 0 else Color("c9d3da")
		draw_string(
			font,
			box.position + Vector2(7, 18 + i * 18),
			_label_lines[i],
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			15,
			color
		)
	draw_set_transform(Vector2.ZERO)
