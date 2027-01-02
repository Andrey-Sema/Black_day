extends MarginContainer
## Responsive chart chrome. Owns geometry and navigation, never campaign state.
## On desktop the chart and calendar stay put while only the details scroll.
## On a narrow screen a sticky toolbar and action dock bracket the scrollable chart.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const ITINERARY = preload("res://src/ui/strategic_map_itinerary.gd")

var frame := VBoxContainer.new()
var scroll := ScrollContainer.new()
var body := VBoxContainer.new()
var columns := BoxContainer.new()
var details := VBoxContainer.new()
var wide_plan := VBoxContainer.new()
var dock := PanelContainer.new()
var compact_plan := BoxContainer.new()
var compact_action := VBoxContainer.new()
var back := Button.new()
var title := Label.new()
var gold := Label.new()
var clock := Label.new()
var summary := Label.new()
var notice := Label.new()
var pause := Button.new()
var speed := OptionButton.new()
var week := Button.new()
var journal := Button.new()
var arrival := Button.new()
var map_jump := Button.new()
var details_jump := Button.new()
var short_calendar := false
var _header := VBoxContainer.new()
var _top := HBoxContainer.new()
var _facts := HBoxContainer.new()
var _timeline := HBoxContainer.new()
var _nav := HBoxContainer.new()
var _details_scroll := ScrollContainer.new()
var _card := PanelContainer.new()
var _board: StrategicMapBoard
var _route: Label
var _confirm: Button
var _fight: Button
var _repair: Button
var _projection := 1.0
var _compact := false
var _itinerary: ITINERARY
var _approach_shelf := HBoxContainer.new()
var _shelf_key: Array = []
var _shelf_rejected: Array = []
var _shelf_generation := 0
var _shelf_queued := false


func _init() -> void:
	add_child(frame)
	_header.add_theme_constant_override("separation", 6)
	_header.size_flags_vertical = SIZE_SHRINK_BEGIN
	frame.add_child(_header)
	_build_header()
	frame.add_child(scroll)
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(body)
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(columns)
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 16)
	frame.add_child(dock)
	dock.add_theme_stylebox_override("panel", LOOK.panel(13.0))
	dock.add_child(compact_plan)
	compact_plan.add_child(compact_action)
	compact_plan.vertical = true
	dock.hide()
	scroll.resized.connect(_fit_chart_height)


func build(
	board: StrategicMapBoard, route: Label, confirm: Button, fight: Button, repair: Button
) -> void:
	_board = board
	_route = route
	_confirm = confirm
	_fight = fight
	_repair = repair
	columns.add_child(board)
	board.size_flags_stretch_ratio = 2.4
	_approach_shelf.name = "ApproachShelf"
	_approach_shelf.mouse_filter = MOUSE_FILTER_IGNORE
	board.add_child(_approach_shelf)
	_approach_shelf.hide()
	board.resized.connect(_queue_shelf_fit)
	_details_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_details_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_details_scroll.follow_focus = true
	columns.add_child(_details_scroll)
	_card.add_theme_stylebox_override("panel", LOOK.panel())
	_card.size_flags_horizontal = SIZE_EXPAND_FILL
	_details_scroll.add_child(_card)
	_card.add_child(details)
	details.add_theme_constant_override("separation", 11)
	details.add_child(wide_plan)
	LOOK.label("March plan", wide_plan, 21, LOOK.GOLD)
	LOOK.setup_label(route, wide_plan, 19, LOOK.INK)
	LOOK.setup_button(confirm, wide_plan, "Confirm march", true)
	LOOK.setup_button(fight, wide_plan, "Enter battle", true)
	LOOK.setup_button(repair, wide_plan, "", true)
	repair.hide()
	LOOK.setup_button(arrival, wide_plan, "Arrival report", true)
	arrival.hide()
	compact_action.size_flags_horizontal = SIZE_EXPAND_FILL
	compact_action.size_flags_vertical = SIZE_SHRINK_CENTER


func attach_itinerary(value: ITINERARY) -> void:
	_itinerary = value
	details.add_child(value)
	value.approaches_changed.connect(_queue_shelf_fit)
	value._north.minimum_size_changed.connect(_queue_shelf_fit)
	value._south.minimum_size_changed.connect(_queue_shelf_fit)
	_queue_shelf_fit()


func _build_header() -> void:
	_top.add_theme_constant_override("separation", 14)
	_header.add_child(_top)
	LOOK.setup_button(back, _top, "Back to main menu", false)
	back.autowrap_mode = TextServer.AUTOWRAP_OFF
	LOOK.setup_label(title, _top, 30, LOOK.GOLD)
	_facts.add_theme_constant_override("separation", 12)
	_header.add_child(_facts)
	LOOK.setup_label(gold, _facts, 20, LOOK.GOLD)
	LOOK.setup_label(clock, _facts, 21, LOOK.INK)
	LOOK.setup_label(summary, _facts, 18, LOOK.FRIENDLY)
	summary.hide()
	_timeline.add_theme_constant_override("separation", 8)
	_timeline.size_flags_vertical = SIZE_SHRINK_BEGIN
	_header.add_child(_timeline)
	_nav.add_theme_constant_override("separation", 8)
	_nav.size_flags_vertical = SIZE_SHRINK_BEGIN
	_header.add_child(_nav)
	_nav.hide()
	LOOK.setup_button(pause, _timeline, "Run calendar", false)
	pause.autowrap_mode = TextServer.AUTOWRAP_OFF
	speed.set_meta(&"chart_font", 19)
	speed.set_meta(&"chart_target", 44)
	speed.custom_minimum_size.y = 46.0
	_timeline.add_child(speed)
	LOOK.setup_button(week, _timeline, "End week", false)
	week.autowrap_mode = TextServer.AUTOWRAP_OFF
	for button: Button in [journal, map_jump, details_jump]:
		button.autowrap_mode = TextServer.AUTOWRAP_OFF
	LOOK.setup_button(journal, _timeline, "Decision journal", false)
	LOOK.setup_button(map_jump, _timeline, "Map", false)
	LOOK.setup_button(details_jump, _timeline, "Details", false)
	for button: Button in [journal, map_jump, details_jump]:
		button.autowrap_mode = TextServer.AUTOWRAP_OFF
	for button: Control in [back, pause, speed, week, journal, map_jump, details_jump]:
		button.size_flags_vertical = SIZE_SHRINK_CENTER
	map_jump.pressed.connect(show_map)
	details_jump.pressed.connect(show_details)
	map_jump.hide()
	details_jump.hide()
	LOOK.setup_label(notice, _header, 18, LOOK.GOLD)
	notice.hide()


func set_open(opened: bool) -> void:
	columns.visible = opened
	dock.visible = opened and _compact
	for button: Control in [pause, speed, week, journal]:
		button.visible = opened
	map_jump.visible = opened and _compact
	details_jump.visible = opened and _compact
	summary.visible = opened


## Return whether controls changed containers; the caller refreshes the route on that edge.
func fit(screen: Control, opened: bool) -> bool:
	var projection := LOOK.projected_scale(screen)
	var projected := (LOOK.window_transform(screen) * Rect2(Vector2.ZERO, screen.size)).size
	var compact := LOOK.compact(screen.size, projected)
	var inner_width := (
		projected.x
		- (get_theme_constant("margin_left") + get_theme_constant("margin_right")) * projection
	)
	short_calendar = compact and inner_width < 660.0
	var changed := compact != _compact
	_compact = compact
	columns.vertical = compact
	if changed:
		if compact:
			_hide_approach_shelf()
		_reparent(compact)
		show_map.call_deferred()
	_layout_nav(short_calendar)
	# Short horizontal display: put the primary button beside the route summary.
	# Portrait retains the familiar full-width button below.
	var horizontal_dock := compact and projected.x >= 580.0 and projected.y < 560.0
	compact_plan.vertical = not horizontal_dock
	compact_plan.add_theme_constant_override(
		"separation", int(LOOK.scaled_target(10.0, projection, 8))
	)
	compact_action.custom_minimum_size.x = (
		LOOK.scaled_target(214.0, projection, 118) if horizontal_dock else 0.0
	)
	compact_action.size_flags_stretch_ratio = 0.36
	_route.size_flags_stretch_ratio = 1.0
	_top.visible = not compact or projected.y >= 600.0 or not opened
	# On compact landscape the chapter name is in the back button tooltip; on
	# portrait and desktop it keeps its own full header line.
	back.text = tr("Back") if compact and opened else tr("Back to main menu")
	back.tooltip_text = tr("Back to main menu") + ("\n" + title.text if compact else "")
	_details_scroll.custom_minimum_size.x = (
		0.0 if compact else LOOK.scaled_target(330.0, projection, 300)
	)
	details.custom_minimum_size.x = 0.0 if compact else 300.0
	dock.visible = compact and opened
	wide_plan.visible = not compact
	map_jump.visible = compact and opened
	details_jump.visible = compact and opened
	summary.visible = opened
	scroll.vertical_scroll_mode = (
		ScrollContainer.SCROLL_MODE_AUTO if compact else ScrollContainer.SCROLL_MODE_DISABLED
	)
	if not is_equal_approx(_projection, projection) or changed:
		_projection = projection
		LOOK.resize_controls(self, projection, 44)
	_board.resize_projection(projection)
	_fit_chart_height()
	_queue_shelf_fit()
	return changed


func _reparent(compact: bool) -> void:
	if compact:
		back.reparent(_timeline, false)
		_timeline.move_child(back, 0)
		_header.move_child(_timeline, 1)
		_card.reparent(columns, false)
		_details_scroll.hide()
		_route.reparent(compact_plan, false)
		compact_plan.move_child(_route, 0)
		for button: Button in [_confirm, _fight, _repair, arrival]:
			button.reparent(compact_action, false)
	else:
		back.reparent(_top, false)
		_top.move_child(back, 0)
		_header.move_child(_timeline, 2)
		_card.reparent(_details_scroll, false)
		_details_scroll.show()
		_route.reparent(wide_plan, false)
		for button: Button in [_confirm, _fight, _repair, arrival]:
			button.reparent(wide_plan, false)


## FlowContainer's wrapped minimum height depends on its previous width. Two
## deliberate rows avoid a stale oversized first layout on narrow windows.
func _layout_nav(split: bool) -> void:
	for button: Button in [journal, map_jump, details_jump]:
		var parent: Container = _nav if split else _timeline
		if button.get_parent() != parent:
			button.reparent(parent, false)
	_nav.visible = split


func show_map() -> void:
	scroll.scroll_vertical = 0
	_details_scroll.scroll_vertical = 0


func show_details() -> void:
	if _compact:
		# The card can be taller than the viewport; align its top, not its bottom.
		scroll.scroll_vertical = roundi(columns.position.y + _card.position.y)


func _fit_chart_height() -> void:
	if not is_instance_valid(_board):
		return
	_board.size_flags_vertical = SIZE_EXPAND_FILL if not _compact else SIZE_SHRINK_BEGIN
	if not _compact:
		_board.custom_minimum_size.y = 380.0
		return
	var available := scroll.size.y
	var width := maxf(1.0, scroll.size.x - 26.0)
	var legend_font := LOOK.scaled_font(15, _projection, 12)
	var legend := float(legend_font * (2 if width * _projection < 600.0 else 1) + 35)
	var natural := width * StrategicMapBoard.BOARD.y / StrategicMapBoard.BOARD.x + legend
	# Preserve a usable overview even on extreme windows where the full chart
	# must be scrolled. On normal phones the board fits the viewport or natural
	# aspect; the resource panel no longer determines the map's scale.
	var minimum := LOOK.scaled_target(350.0, _projection, 176)
	_board.custom_minimum_size.y = clampf(available, minimum, maxf(minimum, natural))


## A horizontal shelf uses only the already empty chart tail. Measuring in
## physical pixels protects translated controls and the narrow layout from a
## forced width or height. The map's own registered rectangle never changes.
func _queue_shelf_fit() -> void:
	if _shelf_queued:
		return
	_shelf_queued = true
	_fit_approach_shelf.call_deferred()


func _fit_approach_shelf() -> void:
	_shelf_queued = false
	if _itinerary == null or _board == null:
		return
	var gap := LOOK.scaled_target(8.0, _projection, 6)
	var top := _board._legend.position.y + _board._legend.size.y + gap
	var room := Rect2(
		Vector2(_board._map_rect.position.x, top),
		Vector2(_board._map_rect.size.x, maxf(0.0, _board.size.y - top - gap))
	)
	var height := LOOK.scaled_target(64.0, _projection, 56)
	var key := [
		room,
		_projection,
		TranslationServer.get_locale(),
		_itinerary._north.text,
		_itinerary._south.text
	]
	if (
		_compact
		or not _itinerary.has_approaches()
		or room.size.x * _projection < 760.0
		or room.size.y < height
		or key == _shelf_rejected
	):
		_hide_approach_shelf()
		return
	if _shelf_key == key and _approach_shelf.visible:
		_check_approach_shelf(_shelf_generation, room, key)
		return
	_shelf_key = key
	_shelf_generation += 1
	_itinerary.arrange_approaches(_approach_shelf)
	_approach_shelf.add_theme_constant_override(
		"separation", int(LOOK.scaled_target(12.0, _projection, 8))
	)
	_approach_shelf.position = room.position
	_approach_shelf.size = Vector2(room.size.x, height)
	_approach_shelf.show()
	_check_approach_shelf(_shelf_generation, room, key)


## Text shaping may settle a frame later. Reject the actual geometry rather
## than clipping a route choice or bouncing between parents on every refresh.
func _check_approach_shelf(generation: int, room: Rect2, key: Array) -> void:
	await get_tree().process_frame
	if generation != _shelf_generation or not _approach_shelf.visible:
		return
	# A retained Button may initially keep its taller sidebar text minimum.
	# Let the wide text settle before choosing its final shelf height.
	var height := maxf(
		LOOK.scaled_target(64.0, _projection, 56), _approach_shelf.get_combined_minimum_size().y
	)
	if height > room.size.y:
		_shelf_rejected = key
		_hide_approach_shelf()
		return
	if not is_equal_approx(_approach_shelf.size.y, height):
		_approach_shelf.size = Vector2(room.size.x, height)
		await get_tree().process_frame
		if generation != _shelf_generation or not _approach_shelf.visible:
			return
	var fitted := room.grow(0.1 / maxf(_projection, LOOK.MIN_SCALE))
	var occupied: Array[Rect2] = []
	for button: Button in [_itinerary._north, _itinerary._south]:
		var rect := Rect2(_approach_shelf.position + button.position, button.size)
		if not fitted.encloses(rect) or minf(rect.size.x, rect.size.y) * _projection < 43.9:
			_shelf_rejected = key
			_hide_approach_shelf()
			return
		for previous: Rect2 in occupied:
			if previous.intersects(rect):
				_shelf_rejected = key
				_hide_approach_shelf()
				return
		occupied.append(rect)


func _hide_approach_shelf() -> void:
	if _itinerary == null or not _approach_shelf.visible:
		return
	_shelf_generation += 1
	_shelf_key = []
	_itinerary.arrange_approaches(null)
	_approach_shelf.hide()
