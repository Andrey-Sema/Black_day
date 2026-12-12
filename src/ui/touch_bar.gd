class_name TouchBar
extends VBoxContainer
## Landscape thumb controls. World taps never issue orders until the player arms a mode.

signal action(action_name: StringName)
signal panel_requested(page: StringName)

enum Mode { CAMERA, ORDER, SELECT, FORMATION }

const CLEARANCE: float = 192.0

var mode: Mode = Mode.CAMERA
var special_order: bool = false
var placement_active: bool = false
var _row := HBoxContainer.new()
var _hint := Label.new()
var _move: Button
var _select: Button
var _formation: Button
var _army: Button
var _build: Button
var _pause: Button
var _back: Button
var _notice_timer := Timer.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 5)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 23)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override("outline_size", 8)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)
	_row.add_theme_constant_override("separation", 8)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_row)
	_move = _button("Give order", _toggle_mode.bind(Mode.ORDER))
	_select = _button("Multi-select", _toggle_mode.bind(Mode.SELECT))
	_formation = _button("Formation", _toggle_mode.bind(Mode.FORMATION))
	for button: Button in [_move, _select, _formation]:
		button.toggle_mode = true
	_button("Tactics", panel_requested.emit.bind(CommandBar.ORDERS))
	_army = _button("Army", panel_requested.emit.bind(&"army"))
	_build = _button("Building", panel_requested.emit.bind(&"build"))
	_pause = _button("Pause", action.emit.bind(&"pause"))
	_back = _button("Back / Menu", action.emit.bind(&"touch_back"))
	_notice_timer.one_shot = true
	_notice_timer.wait_time = 2.4
	_notice_timer.timeout.connect(_update_hint)
	add_child(_notice_timer)
	reset_mode()


func show_notice(message: String) -> void:
	_hint.text = message
	_notice_timer.start()


func sync(
	has_selection: bool, campaign: bool, building: bool, fighting: bool, rally_armed: bool
) -> void:
	_move.disabled = not has_selection and not rally_armed
	_formation.disabled = not has_selection or not fighting
	_army.visible = campaign
	_build.visible = building
	_pause.visible = fighting
	if (mode == Mode.ORDER and _move.disabled) or (mode == Mode.FORMATION and _formation.disabled):
		reset_mode()


func show_pause(paused: bool) -> void:
	_pause.text = "Resume" if paused else "Pause"


func arm_order() -> void:
	_set_mode(Mode.ORDER)
	special_order = true


func reset_mode() -> void:
	_set_mode(Mode.CAMERA)


func _toggle_mode(next: Mode) -> void:
	_set_mode(Mode.CAMERA if next == mode else next)


func show_placement(active: bool) -> void:
	if placement_active == active:
		return
	placement_active = active
	_update_hint()


func _set_mode(next: Mode) -> void:
	mode = next
	special_order = false
	_move.set_pressed_no_signal(mode == Mode.ORDER)
	_select.set_pressed_no_signal(mode == Mode.SELECT)
	_formation.set_pressed_no_signal(mode == Mode.FORMATION)
	_notice_timer.stop()
	_update_hint()


func _update_hint() -> void:
	_back.text = "Back / Menu" if mode == Mode.CAMERA and not placement_active else "Cancel"
	if placement_active:
		_hint.text = "Tap the field to place. Swipe to move the camera."
		return
	match mode:
		Mode.ORDER:
			_hint.text = "Tap the destination or target."
		Mode.SELECT:
			_hint.text = "Drag a box or tap squads to add them."
		Mode.FORMATION:
			_hint.text = "Drag on the field to set the formation."
		_:
			_hint.text = ""


func toggle_panel(page: StringName, bar: CommandBar) -> void:
	var same := bar.section_of(bar.current) == page
	if bar.visible and same:
		bar.hide()
		return
	reset_mode()
	if page == &"build":
		bar.show_section(page)
	else:
		bar.show_page(page)
	bar.show()


func layout(overlay: Control, bar: CommandBar, minimap: Minimap) -> void:
	var safe := Rect2()
	if OS.has_feature("mobile"):
		var area := DisplayServer.get_display_safe_area()
		if area.has_area():
			safe = overlay.get_screen_transform().affine_inverse() * Rect2(area)
	layout_safe(overlay.size, bar, minimap, safe)


func layout_safe(extent: Vector2, bar: CommandBar, minimap: Minimap, safe: Rect2) -> void:
	var bottom := 14.0
	var left := 12.0
	var right := 12.0
	var shift := 0.0
	if safe.has_area():
		var usable := safe.intersection(Rect2(Vector2.ZERO, extent))
		if usable.has_area():
			bottom = maxf(bottom, extent.y - usable.end.y + 8.0)
			left = maxf(left, usable.position.x + 8.0)
			right = maxf(right, extent.x - usable.end.x + 8.0)
			shift = usable.get_center().x - extent.x * 0.5
	var half_width := get_combined_minimum_size().x * 0.5
	offset_left = shift - half_width
	offset_right = shift + half_width
	offset_bottom = -bottom
	offset_top = -bottom
	bar.offset_left = left
	bar.offset_right = -right - 288.0
	minimap.offset_left = -right - 276.0
	minimap.offset_right = -right
	minimap.offset_bottom = -bottom - CLEARANCE
	minimap.offset_top = minimap.offset_bottom - 152.0
	bar.offset_bottom = -bottom - CLEARANCE
	bar.offset_top = bar.offset_bottom - 328.0


func _button(title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(128, 144)
	button.add_theme_font_size_override("font_size", 32)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("1b242c")
	style.border_color = Color("b49658")
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(9.0)
	var pressed := style.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("58462d")
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.pressed.connect(callback)
	_row.add_child(button)
	return button
