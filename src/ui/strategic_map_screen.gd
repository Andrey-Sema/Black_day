class_name StrategicMapScreen
extends Control
## Experimental chapter UI. Nothing here mutates a snapshot or writes a save directly:
## StrategicCampaign is the sole transaction boundary. The marker interpolates thirty
## minutes at a time; selecting a route, pausing, or closing flushes elapsed whole minutes.

signal back_requested
signal battle_requested(campaign: StrategicCampaign)
signal campaign_changed(campaign: StrategicCampaign)

const RUN := "strategic_chapter"
const RUN_EXPANDED := "strategic_chapter_expanded"
const SLOT := "manual"
const DAY_SECONDS := 150.0
const COMMIT_MINUTES := 30
const SPEEDS: Array[float] = [1.0, 2.0, 4.0]
const LOOK = preload("res://src/ui/strategic_map_look.gd")
const READOUT = preload("res://src/ui/strategic_map_readout.gd")
const ROAD = preload("res://src/ui/strategic_map_road.gd")
const CONTACT = preload("res://src/ui/strategic_map_contact.gd")

var campaign: StrategicCampaign
var board := StrategicMapBoard.new()
var clock_commits: int = 0  # counts actual facade advances, never redraws
var _paused: bool = true
var _dialogue_blocked: bool = false
var _speed: float = 1.0
var _elapsed: float = 0.0
var _destination: String
var _preview: Dictionary = {}
var _margin := MarginContainer.new()
var _landscape := TextureRect.new()
var _frame := VBoxContainer.new()
var _dock := PanelContainer.new()
var _compact_plan := VBoxContainer.new()
var _wide_plan := VBoxContainer.new()
var _roster_toggle := Button.new()
var _readout := READOUT.new()
var _road := ROAD.new()
var _contact := CONTACT.new()
var _itinerary := preload("res://src/ui/strategic_map_itinerary.gd").new()
var _last_projection := 0.0
var _scroll := ScrollContainer.new()
var _body := VBoxContainer.new()
var _columns := BoxContainer.new()
var _details := VBoxContainer.new()
var _dialogue := Control.new()
var _retinue := StrategicMapRetinue.new()
var _title := Label.new()
var _clock := Label.new()
var _gold := Label.new()
var _summary := Label.new()
var _army := Label.new()
var _route := Label.new()
var _notice := Label.new()
var _pause := Button.new()
var _speed_button := OptionButton.new()
var _week := Button.new()
var _confirm := Button.new()
var _fight := Button.new()
var _back := Button.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	var background := ColorRect.new()
	background.color = LOOK.BACK
	background.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_landscape.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_landscape.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_landscape.modulate = Color("8a7a65", 0.16)
	_landscape.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_landscape)
	_landscape.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_margin)
	_margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_margin.add_child(_frame)
	_frame.add_child(_scroll)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame.add_child(_dock)
	_dock.add_theme_stylebox_override("panel", LOOK.panel(13.0))
	_dock.add_child(_compact_plan)
	_dock.hide()
	_scroll.follow_focus = true
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(_body)
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.size_flags_vertical = SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	_build_header()
	_body.add_child(_columns)
	_columns.size_flags_vertical = SIZE_EXPAND_FILL
	_columns.add_theme_constant_override("separation", 16)
	_columns.add_child(board)
	board.size_flags_stretch_ratio = 3.0
	board.selected.connect(select_place)
	_build_details()
	add_child(_contact)
	_contact.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_contact.committed.connect(_refresh)
	_contact.back_requested.connect(close)
	_road.committed.connect(_refresh)
	_road.refused.connect(_show_problem)
	add_child(_dialogue)
	_dialogue.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_dialogue.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_retinue)
	_retinue.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_retinue.battle_ready.connect(battle_requested.emit)
	_retinue.updated.connect(_refresh)
	_retinue.modal_changed.connect(_retinue_opened)
	resized.connect(_fit)
	visibility_changed.connect(_visibility_changed)


func _ready() -> void:
	get_window().size_changed.connect(_fit)
	_fit()


## Do not overwrite a slot that exists but cannot be decoded. No ordinary campaign is opened.
func open_default(expanded: bool = false) -> bool:
	var data := GameDB.load_default(SimWorld.TICK_RATE)
	var chapter := StrategicChapter.load_default(data, expanded)
	var run := RUN_EXPANDED if expanded else RUN
	if not chapter.valid():
		_open_failed("The strategic chapter data could not be opened.")
		return false
	var from_disk := FileAccess.file_exists(StoryCampaignCheckpoint.slot_path(run, SLOT))
	var loaded := (
		StrategicCampaign.load_slot(chapter, run, SLOT)
		if from_disk
		else StrategicCampaign.begin(chapter, run, SLOT)
	)
	if loaded == null:
		_open_failed("The strategic save could not be opened. It was not replaced.")
		return false
	open(loaded)
	return true


func open(value: StrategicCampaign) -> void:
	_retinue.reset()
	campaign = value
	_elapsed = 0.0
	_paused = true
	_destination = ""
	_preview.clear()
	_dialogue_blocked = false
	_margin.show()
	_dialogue.mouse_filter = MOUSE_FILTER_IGNORE
	_landscape.texture = LOOK.chart(value.chapter)
	_roster_toggle.set_pressed_no_signal(false)
	_army.hide()
	_set_notice("")
	show()
	_refresh()
	_layout_columns()
	if not _dialogue_blocked:
		_back.grab_focus.call_deferred()


func _open_failed(message: String) -> void:
	campaign = null
	_elapsed = 0
	_paused = true
	show()
	_title.text = tr("Strategic chapter (experimental)")
	_set_notice(tr(message))
	_columns.hide()
	_dock.hide()
	for button: Control in [_pause, _speed_button, _week]:
		button.hide()
	_clock.text = ""
	_gold.text = ""


func dialogue_host() -> Control:
	return _dialogue


func set_dialogue_blocked(blocked: bool) -> void:
	var was_blocked := _dialogue_blocked
	_dialogue_blocked = blocked
	if blocked:
		_paused = true
		_elapsed = 0.0  # Called after a committed action, never a second hidden transaction.
	_margin.mouse_filter = MOUSE_FILTER_IGNORE if blocked else MOUSE_FILTER_PASS
	_margin.visible = not _retinue.blocked()
	_dialogue.mouse_filter = MOUSE_FILTER_STOP if blocked else MOUSE_FILTER_IGNORE
	_contact.covered(blocked or _retinue.blocked())
	_refresh_actions()
	if was_blocked and not blocked and is_visible_in_tree():
		_back.grab_focus()


func close() -> void:
	if _retinue.blocked():
		_retinue._dismiss()
		return
	if _dialogue_blocked:
		return
	_pause_clock()
	hide()
	back_requested.emit()


func _visibility_changed() -> void:
	if not is_visible_in_tree():
		_paused = true
		_elapsed = 0.0


func _notification(what: int) -> void:
	if (
		what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]
		and is_visible_in_tree()
	):
		_pause_clock()


func _process(delta: float) -> void:
	if (
		not is_visible_in_tree()
		or campaign == null
		or _paused
		or _dialogue_blocked
		or _retinue.blocked()
	):
		return
	var to_boundary := (
		StrategicTurn.WEEK_MINUTES - campaign.snapshot.turn.minute() % StrategicTurn.WEEK_MINUTES
	)
	var to_dawn := (
		StrategicTurn.DAY_MINUTES - campaign.snapshot.turn.minute() % StrategicTurn.DAY_MINUTES
	)
	var step := minf(float(COMMIT_MINUTES), float(mini(to_boundary, to_dawn)))
	_elapsed = minf(_elapsed + delta * _speed * StrategicTurn.DAY_MINUTES / DAY_SECONDS, step)
	if _elapsed >= step:
		_commit_clock(floori(_elapsed))
	if not _paused:
		board.animate(_elapsed)
		_update_clock(_elapsed)


func select_place(node: String) -> void:
	if campaign == null or _dialogue_blocked:
		return
	_pause_clock()
	_destination = node
	_update_route()


func confirm_march() -> void:
	if not _can_march():
		return
	if not campaign.march(_destination):
		_show_problem()
		return
	_destination = ""
	_preview.clear()
	_paused = false
	_elapsed = 0.0
	_set_notice(tr("March ordered. The calendar is running."))
	_refresh()


func end_week() -> void:
	if not _can_advance():
		return
	_pause_clock()
	if not _can_advance():
		return
	var finish := (
		campaign.snapshot.turn.minute()
		+ StrategicTurn.WEEK_MINUTES
		- campaign.snapshot.turn.minute() % StrategicTurn.WEEK_MINUTES
	)
	# Advance at dawn boundaries, at most seven durable writes; stop for battles or dialogue.
	while _can_advance() and campaign.snapshot.turn.minute() < finish:
		var before := campaign.snapshot.turn.minute()
		var to_dawn := StrategicTurn.DAY_MINUTES - before % StrategicTurn.DAY_MINUTES
		var requested := mini(finish - before, to_dawn)
		var scouting := _road.scouting()
		var was_at_goal := campaign.at_goal()
		_commit_clock(requested)
		if (
			campaign.snapshot.turn.minute() < before + requested
			or (scouting and not _road.scouting())
			or (not was_at_goal and campaign.at_goal())
		):
			break
	_paused = true
	_refresh_actions()


func _toggle_clock() -> void:
	if not _can_advance():
		return
	if _paused:
		_paused = false
		_refresh_actions()
	else:
		_pause_clock()


func _pause_clock() -> void:
	_paused = true
	if _can_advance() and _elapsed >= 1.0:
		_commit_clock(floori(_elapsed))
	_elapsed = 0.0
	if campaign != null:
		board.animate(0)
		_update_clock(0)
		_refresh_actions()


func _commit_clock(minutes: int) -> void:
	if minutes <= 0 or not _can_advance():
		return
	var before := campaign.snapshot.turn.week()
	var was_at_goal := campaign.at_goal()
	var scouting := _road.scouting()
	var advanced := campaign.advance(minutes)
	if advanced <= 0:
		_paused = true
		_elapsed = 0
		if campaign.road_encounter().is_empty():
			_show_problem()
		_refresh()
		return
	clock_commits += 1
	_elapsed = maxf(0, _elapsed - advanced)
	var report_arrived := (
		scouting and DataConvert.to_int(campaign.road_scout().get("due_minute", -1)) < 0
	)
	if (
		advanced < minutes
		or campaign.snapshot.turn.week() != before
		or report_arrived
		or (not was_at_goal and campaign.at_goal())
		or not _can_advance()
	):
		_paused = true
		_elapsed = 0.0
	_refresh()


func _can_advance() -> bool:
	return (
		campaign != null
		and not _dialogue_blocked
		and not _retinue.blocked()
		and not _contact.active()
		and (not campaign.at_goal() or _retinue.can_wait())
		and campaign.snapshot.pending_request() == null
	)


func _can_march() -> bool:
	return (
		_can_advance()
		and not campaign.at_goal()
		and not _preview.is_empty()
		and not _road.scouting()
		and not StrategicMapPreview.moving(campaign)
	)


func _request_battle() -> void:
	if (
		campaign == null
		or _dialogue_blocked
		or _retinue.blocked()
		or campaign.snapshot.pending_request() == null
	):
		return
	_pause_clock()
	if battle_requested.get_connections().is_empty():
		_set_notice(tr("The battle scene is not connected in this build."))
	elif not _retinue.offer_battle(campaign):
		battle_requested.emit(campaign)


func _retinue_opened(opened: bool) -> void:
	if opened:
		_pause_clock()
	_margin.visible = not opened
	_contact.covered(opened or _dialogue_blocked)


func say_problem(message: String) -> void:
	_set_notice(tr(message))


func say_battle_unavailable() -> void:
	_set_notice(tr("The battle scene is not connected in this build."))


func refresh_from_campaign() -> void:
	_refresh()


func _refresh() -> void:
	if campaign == null:
		return
	_columns.show()
	for action: Control in [_pause, _speed_button, _week]:
		action.show()
	board.bind(campaign)
	_retinue.bind(campaign)
	_road.bind(campaign)
	_contact.bind(campaign)
	_title.text = tr(campaign.chapter.title) + "  /  " + tr("Experimental mode")
	_gold.text = (
		tr("Treasury: %d gold · next dawn +%d")
		% [campaign.gold(), StrategicMapPreview.nearest_income(campaign)]
	)
	if campaign.snapshot.evacuation != null:
		_gold.text += " · " + tr("Carried powder: %d") % campaign.carried_powder()
	_show_army()
	_update_clock(0.0)
	_update_route()
	if campaign.at_goal():
		_summary.text = tr("The column has reached the lands of Reinhard.")
	_paused = _paused or not _can_advance()
	_refresh_actions()
	campaign_changed.emit(campaign)


func _update_clock(minutes: float) -> void:
	if campaign != null:
		_clock.text = _readout.clock(campaign, minutes)


func _show_army() -> void:
	var words := _readout.roster(campaign, _retinue.roster(campaign))
	_summary.text = words[0]
	_army.text = words[1]


func _update_route() -> void:
	_preview = {}
	var pending := campaign.snapshot.pending_request()
	if pending != null:
		var name_value := _readout.mission_name(campaign, pending.mission_id)
		_route.text = tr("Battle waiting: %s") % name_value
	elif StrategicMapPreview.moving(campaign):
		_route.text = tr("The column is on the road. Let the calendar run.")
	elif campaign.at_goal():
		_route.text = tr("Chapter destination reached.")
	elif _destination.is_empty():
		_route.text = tr("Choose a place on the map to plan a march.")
	else:
		_preview = StrategicMapPreview.route(campaign, _destination)
		_route.text = _readout.march(campaign, _destination, _preview, _columns.vertical)
	var path: PackedStringArray = _preview.get("route", PackedStringArray())
	_itinerary.bind(campaign, _destination, _preview, not _can_advance())
	board.highlight(_destination, path, _itinerary.forecast(_destination, _preview))
	_refresh_actions()


func _refresh_actions() -> void:
	_confirm.disabled = not _can_march()
	_confirm.visible = campaign != null and campaign.snapshot.pending_request() == null
	_fight.visible = campaign != null and campaign.snapshot.pending_request() != null
	_fight.disabled = _dialogue_blocked
	_retinue.base_button.disabled = _dialogue_blocked
	_fight.text = (
		tr("Continue battle")
		if (campaign != null and campaign.snapshot.active_request != null)
		else tr("Enter battle")
	)
	_pause.disabled = not _can_advance()
	_speed_button.disabled = not _can_advance()
	_week.disabled = not _can_advance()
	_pause.text = tr("Run calendar") if _paused else tr("Pause calendar")


func _show_problem() -> void:
	_set_notice(_readout.refusal(campaign.problem, _retinue))


func _fit() -> void:
	layout_safe(TouchBar.mobile_safe_area(self))


## Safe area is in the map's local coordinates. Kept injectable for touch-layout tests.
func layout_safe(area: Rect2) -> void:
	var safe := area.intersection(Rect2(Vector2.ZERO, size))
	var margins: Array[int] = [16, 16, 16, 16]
	if safe.has_area():
		margins = [
			ceili(safe.position.x) + 12,
			ceili(safe.position.y) + 12,
			ceili(size.x - safe.end.x) + 12,
			ceili(size.y - safe.end.y) + 12
		]
	for i in 4:
		_margin.add_theme_constant_override(
			StringName("margin_" + str(["left", "top", "right", "bottom"][i])), margins[i]
		)
	for overlay: Control in [_dialogue, _retinue, _contact]:
		overlay.offset_left = float(margins[0])
		overlay.offset_top = float(margins[1])
		overlay.offset_right = -float(margins[2])
		overlay.offset_bottom = -float(margins[3])
	_layout_columns()


func _layout_columns() -> void:
	if not is_inside_tree():
		return
	var projection := LOOK.projected_scale(self)
	var projected := (LOOK.window_transform(self) * Rect2(Vector2.ZERO, size)).size
	var compact := LOOK.compact(size, projected)
	var was_compact := _columns.vertical
	_columns.vertical = compact
	_details.custom_minimum_size.x = 0.0 if compact else 330.0
	board.custom_minimum_size.y = (
		clampf(size.x * 0.49, 420.0, maxf(420.0, size.y * 0.57)) if compact else 380.0
	)
	_dock.visible = compact and campaign != null
	_wide_plan.visible = not compact
	if was_compact != compact:
		var destination := _compact_plan if compact else _wide_plan
		for control: Control in [_route, _confirm, _fight]:
			control.reparent(destination, false)
		if campaign != null:
			_update_route()
	if not is_equal_approx(_last_projection, projection):
		_last_projection = projection
		LOOK.resize_controls(_margin, projection)
		board.resize_projection(projection)
	_itinerary.resize_projection(projection, compact)


func _build_header() -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	_body.add_child(top)
	_setup_button(_back, top, "Back to main menu", close)
	_back.autowrap_mode = TextServer.AUTOWRAP_OFF
	LOOK.setup_label(_title, top, 30, LOOK.GOLD)
	var facts := HBoxContainer.new()
	facts.add_theme_constant_override("separation", 12)
	_body.add_child(facts)
	LOOK.setup_label(_gold, facts, 20, LOOK.GOLD)
	LOOK.setup_label(_clock, facts, 21, LOOK.INK)
	var timeline := HFlowContainer.new()
	timeline.add_theme_constant_override("h_separation", 10)
	_body.add_child(timeline)
	_setup_button(_pause, timeline, "Run calendar", _toggle_clock)
	_pause.autowrap_mode = TextServer.AUTOWRAP_OFF
	_speed_button.set_meta(&"chart_font", 19)
	_speed_button.set_meta(&"chart_target", 42)
	for speed: float in SPEEDS:
		_speed_button.add_item("×%d" % int(speed))
	_speed_button.item_selected.connect(func(index: int) -> void: _speed = SPEEDS[index])
	timeline.add_child(_speed_button)
	_setup_button(_week, timeline, "End week", end_week)
	_week.autowrap_mode = TextServer.AUTOWRAP_OFF
	LOOK.setup_label(_notice, _body, 18, LOOK.GOLD)
	_notice.hide()


func _build_details() -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", LOOK.panel())
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_child(card)
	_details.add_theme_constant_override("separation", 11)
	card.add_child(_details)
	_details.add_child(_wide_plan)
	LOOK.label("March plan", _wide_plan, 21, LOOK.GOLD)
	LOOK.setup_label(_route, _wide_plan, 19, LOOK.INK)
	_setup_button(_confirm, _wide_plan, "Confirm march", confirm_march)
	_setup_button(_fight, _wide_plan, "Enter battle", _request_battle)
	_details.add_child(_itinerary)
	_itinerary.selected.connect(select_place)
	_details.add_child(_road)
	_roster_toggle.toggle_mode = true
	LOOK.setup_button(_roster_toggle, _details, "Army roster", false)
	LOOK.setup_label(_summary, _details, 18, LOOK.GOLD)
	_roster_toggle.toggled.connect(func(expanded: bool) -> void: _army.visible = expanded)
	LOOK.setup_label(_army, _details, 17, LOOK.INK)
	_army.hide()
	_details.add_child(_retinue.base_button)


func _setup_button(value: Button, parent: Container, caption: String, callback: Callable) -> void:
	LOOK.setup_button(value, parent, caption, value == _confirm or value == _fight)
	value.pressed.connect(callback)


func _set_notice(message: String) -> void:
	_notice.text = message
	_notice.visible = not message.is_empty()
