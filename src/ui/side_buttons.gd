class_name SideButtons
extends HBoxContainer
## Four quick buttons over the minimap, one for each side of the castle: a press selects the
## squads that guard it and moves the camera there. The buttons only ask (the same actions as
## the keys); BattleSandboxInput carries them out once the runner has handed the world back.

signal action(action_name: StringName)

const ACTIONS: Array[StringName] = [&"side_north", &"side_east", &"side_south", &"side_west"]
## A squad on the ground this near the line of a wall (px) guards that side; those deeper in
## the yard are the reserve.
const GUARD_DEPTH: float = 420.0
## From an unguarded side the button calls so many of the nearest squads of the yard.
const RESERVE: int = 3
## The enemy is always somewhere in the east: he is at its wall when this near (px).
const EAST_ALARM: float = 700.0
const SIZE := Vector2(66, 44)
const TOUCH_SIZE := Vector2(66, 96)
const GAP: int = 4
const FONT_SIZE: int = 15
const CALM: StringName = &"neutral"
const EXPECTED: StringName = &"repair"
const ALARM: StringName = &"danger"

var _buttons: Array[Button] = []
var _moods: Array[StringName] = []
var _seen: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", GAP)
	for side in CastleSides.COUNT:
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.clip_text = true
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(action.emit.bind(ACTIONS[side]))
		add_child(button)
		_buttons.append(button)
		_moods.append(&"")
	set_touch(false)
	visible = false


## Sits right above the minimap wherever the layout puts it.
func attach(overlay: Control, minimap: Minimap, touch: bool) -> void:
	overlay.add_child(self)
	overlay.move_child(self, minimap.get_index() + 1)  # under the menus and the map
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	set_touch(touch)
	minimap.item_rect_changed.connect(_dock.bind(minimap))
	_dock(minimap)


func _dock(minimap: Minimap) -> void:
	offset_left = minimap.offset_left
	offset_right = minimap.offset_right
	offset_bottom = minimap.offset_top - GAP
	offset_top = offset_bottom - get_combined_minimum_size().y


func set_touch(touch: bool) -> void:
	for side in CastleSides.COUNT:
		_buttons[side].custom_minimum_size = TOUCH_SIZE if touch else SIZE
		_moods[side] = &""
	_seen.clear()


## Shows how many squads guard each side, where the enemy is and where he is expected.
func sync(world: SimWorld, shown: bool) -> void:
	visible = shown and CastleSides.known(world) and not world.attacker_controlled
	if not visible:
		return
	# The preparations move squads between ticks: look again twice a second in any case.
	var beat := Time.get_ticks_msec() / 500
	var key := [world.get_instance_id(), world.tick, beat, TranslationServer.get_locale()]
	if key == _seen:
		return
	_seen = key
	var guards := PackedInt32Array([0, 0, 0, 0])
	for squad in world.squads:
		if squad.team == 0 and Selection.can_pick(squad):
			var side := guarded(world.siege.fortress, squad)
			if side >= 0:
				guards[side] += 1
	var men := PackedInt32Array([0, _at_the_east(world), 0, 0])
	for column in SideForecast.columns(world):
		men[column.side] = column.men
	var expected := SideForecast.expected(world)
	for side in CastleSides.COUNT:
		var mood := ALARM if men[side] > 0 else (EXPECTED if side in expected else CALM)
		_show(side, guards[side], men[side], mood)


func _show(side: int, guards: int, men: int, mood: StringName) -> void:
	var button := _buttons[side]
	button.text = "%s\n%s" % [tr(CastleSides.NAMES[side]), tr("%d sq.") % guards]
	var tip := tr(InputConfig.ACTIONS[ACTIONS[side]])
	var shortcut := InputConfig.shortcut(ACTIONS[side])
	if not shortcut.is_empty():
		tip += " [%s]" % shortcut
	tip += "\n" + tr("Squads on guard: %d") % guards
	if men > 0:
		tip += "\n" + tr("Enemy soldiers there: %d") % men
	elif mood == EXPECTED:
		tip += "\n" + tr("A second column may come to this wall.")
	button.tooltip_text = tip
	if _moods[side] != mood:
		_moods[side] = mood
		UiTiles.paint(button, mood)
		button.add_theme_font_size_override("font_size", FONT_SIZE)


static func _at_the_east(world: SimWorld) -> int:
	var wall := world.siege.fortress
	var men := 0
	for squad in world.squads:
		if squad.team != 0 and not squad.routed:
			if CastleSides.of_field(wall, squad.anchor) == CastleSides.EAST:
				if squad.anchor.x < wall.x + EAST_ALARM:
					men += squad.members.size()
	return men


## The side a squad guards: the wall it stands on, the field it stands on, or the nearest wall
## of the yard within GUARD_DEPTH. NONE: the reserve in the middle.
static func guarded(wall: SiegeFortress, squad: SimSquad) -> int:
	var side := CastleSides.of_section(wall, squad.wall_section)
	if side == CastleSides.NONE:
		side = CastleSides.of_field(wall, squad.anchor)
	if side != CastleSides.NONE:
		return side
	var nearest := GUARD_DEPTH
	for each in CastleSides.COUNT:
		var depth := CastleSides.depth(wall, each, squad.anchor)
		if depth <= nearest:
			nearest = depth
			side = each
	return side


## The squads the button of [param side] picks: its guards, or for want of any the nearest
## squads of the reserve.
static func squads_of(world: SimWorld, side: int) -> PackedInt32Array:
	var wall := world.siege.fortress
	var guards := PackedInt32Array()
	var reserve: Array[SimSquad] = []
	for squad in world.squads:
		if squad.team != 0 or not Selection.can_pick(squad):
			continue
		var own := guarded(wall, squad)
		if own == side:
			guards.append(squad.id)
		elif own == CastleSides.NONE:
			reserve.append(squad)
	if not guards.is_empty():
		return guards
	reserve.sort_custom(
		func(a: SimSquad, b: SimSquad) -> bool:
			var near := CastleSides.depth(wall, side, a.anchor)
			var far := CastleSides.depth(wall, side, b.anchor)
			return near < far if near != far else a.id < b.id
	)
	for squad: SimSquad in reserve.slice(0, RESERVE):
		guards.append(squad.id)
	return guards


## Where the camera looks: the module the enemy goes for, else the middle of the wall.
static func focus_of(world: SimWorld, side: int) -> Vector2:
	for column in SideForecast.columns(world):
		if column.side == side:
			return world.siege.fortress.center(column.section)
	return CastleSides.middle(world.siege.fortress, side)
