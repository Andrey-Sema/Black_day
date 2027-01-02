extends Control
## Visible selection only; the battle session admits or creates the exact requested run.

signal requested(expanded: bool, run: String, create: bool)
signal closed

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const Layout = preload("res://src/ui/strategic_retinue_layout.gd")

var read_page: Callable
var _layout := Layout.new()
var _new_actions := BoxContainer.new()
var _notice := Label.new()
var _list := VBoxContainer.new()
var _new_base := Button.new()
var _new_more := Button.new()
var _prev := Button.new()
var _next := Button.new()
var _page_label := Label.new()
var _close := Button.new()
var _page: int
var _projection: float = 1.0


func _init() -> void:
	name = "StrategicExpeditionPicker"
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_layout)
	_layout.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_layout.frame_limit = Vector2(780.0, 700.0)
	_layout.use_window_safe_area = true
	_layout.dim_background()
	_layout.use_art()
	_layout.fitted.connect(_reflow)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_layout.frame.add_child(body)
	LOOK.label(tr("Expeditions (experimental)"), body, 27, LOOK.GOLD)
	LOOK.label(
		tr("Start a separate run or continue a verified save. Existing progress stays."),
		body,
		16,
		LOOK.SUBTLE
	)
	_new_actions.vertical = true
	_new_actions.add_theme_constant_override("separation", 6)
	body.add_child(_new_actions)
	LOOK.setup_button(_new_base, _new_actions, tr("New strategic expedition"), true)
	LOOK.setup_button(_new_more, _new_actions, tr("New expanded expedition"), false)
	for button: Button in [_new_base, _new_more]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_base.pressed.connect(_choose.bind(false, "", true))
	_new_more.pressed.connect(_choose.bind(true, "", true))
	LOOK.label(tr("Saved expeditions"), body, 19, LOOK.GOLD)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 50
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 5)
	scroll.add_child(_list)
	LOOK.setup_label(_notice, body, 17, LOOK.SUBTLE)
	_notice.hide()
	var paging := HBoxContainer.new()
	body.add_child(paging)
	LOOK.setup_button(_prev, paging, "‹", false)
	LOOK.setup_label(_page_label, paging, 16, LOOK.SUBTLE)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	LOOK.setup_button(_next, paging, "›", false)
	_prev.tooltip_text = tr("Previous page")
	_next.tooltip_text = tr("Next page")
	for button: Button in [_prev, _next]:
		button.custom_minimum_size.x = 46
	_prev.pressed.connect(func() -> void: _refresh(_page - 1))
	_next.pressed.connect(func() -> void: _refresh(_page + 1))
	LOOK.setup_button(_close, paging, tr("Back"), false)
	_close.custom_minimum_size.x = 90
	_close.pressed.connect(close)


func _reflow(extent: Vector2) -> void:
	# The shared frame deliberately caps global enlargement. Portrait or very
	# narrow windows need additional target/font sizing inside that cap.
	var pixels := LOOK.window_transform(self).get_scale().abs()
	var gain := clampf(1.0 / maxf(0.2, minf(pixels.x, pixels.y)), 1.0, Layout.MAX_ENLARGEMENT)
	_projection = minf(1.0, pixels.y * gain)
	_new_actions.vertical = extent.x * _projection < 550.0
	LOOK.resize_controls(self, _projection, 44)
	_close.custom_minimum_size.x = LOOK.scaled_target(90.0, _projection, 44)
	for button: Button in [_prev, _next]:
		button.custom_minimum_size.x = LOOK.scaled_target(46.0, _projection, 44)


func open() -> void:
	say("")
	_refresh(0)
	show()
	if is_inside_tree():
		_new_base.grab_focus()


func close() -> void:
	hide()
	closed.emit()


func say(message: String) -> void:
	_notice.text = tr(message)
	_notice.visible = not message.is_empty()


func _refresh(index: int) -> void:
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var data: Dictionary = read_page.call(index) if read_page.is_valid() else {}
	_page = DataConvert.to_int(data.get("page", 0))
	var total := DataConvert.to_int(data.get("pages", 1))
	_page_label.text = "%d / %d" % [_page + 1, total]
	_prev.disabled = _page == 0
	_next.disabled = _page + 1 >= total
	_prev.visible = total > 1
	_next.visible = total > 1
	_page_label.visible = total > 1
	if total == 1:
		_close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		_close.size_flags_horizontal = Control.SIZE_SHRINK_END
	var rows: Array = data.get("rows", [])
	if rows.is_empty():
		LOOK.label(tr("No saved expeditions."), _list, 17, LOOK.SUBTLE)
	for row: Dictionary in rows:
		_add_row(row)


func _add_row(row: Dictionary) -> void:
	var expanded := DataConvert.to_bool(row["expanded"])
	var run := str(row["run"])
	var valid := DataConvert.to_bool(row["valid"])
	var title := tr("Expanded expedition") if expanded else tr("Strategic expedition")
	var label := (
		tr("Original slot")
		if run in [StrategicExpeditionCatalog.BASE, StrategicExpeditionCatalog.EXPANDED]
		else "#" + run.right(12)
	)
	var stage := tr(str(row["stage"]))
	if row.has("day"):
		stage += " · " + tr("Day %d") % DataConvert.to_int(row["day"])
	var button := Button.new()
	LOOK.setup_button(button, _list, "%s · %s\n%s" % [title, label, stage], false)
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	LOOK.resize_controls(button, _projection, 44)
	button.custom_minimum_size.y = LOOK.scaled_target(55.0, _projection, 44)
	button.disabled = not valid
	button.pressed.connect(_choose.bind(expanded, run, false))


func _choose(expanded: bool, run: String, create: bool) -> void:
	if is_visible_in_tree():
		requested.emit(expanded, run, create)
