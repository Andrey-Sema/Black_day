class_name StrategicMapScreen
extends Control
## Experimental map: StrategicCampaign alone commits signed snapshots.
## Thirty-minute marker interpolation; route selection, pause and close flush whole minutes.

signal back_requested
signal battle_requested(campaign: StrategicCampaign)
signal campaign_changed(campaign: StrategicCampaign)
signal story_journal_requested
signal dialogue_back_requested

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
const LAYOUT = preload("res://src/ui/strategic_map_layout.gd")

var campaign: StrategicCampaign
var board := StrategicMapBoard.new()
var clock_commits: int = 0  # counts actual facade advances, never redraws
var _paused: bool = true
var _skip := preload("res://src/ui/strategic_map_week_skip.gd").new()
var _dialogue_blocked: bool = false
var _speed: float = 1.0
var _elapsed: float = 0.0
var _destination: String
var _preview: Dictionary = {}
var _margin := LAYOUT.new()
var _landscape := TextureRect.new()
var _dock := _margin.dock
var _roster_toggle := Button.new()
var _readout := READOUT.new()
var _readiness := preload("res://src/ui/strategic_map_readiness.gd").new()
var _evacuation_report := preload("res://src/ui/strategic_evacuation_report.gd").new()
var _road := ROAD.new()
var _contact := CONTACT.new()
var _itinerary := preload("res://src/ui/strategic_map_itinerary.gd").new()
var _scroll := _margin.scroll
var _columns := _margin.columns
var _details := _margin.details
var _travel: Dictionary = {}
var _travel_text_minute := -1
var _dialogue := Control.new()
var _retinue := StrategicMapRetinue.new()
var _title := _margin.title
var _clock := _margin.clock
var _gold := _margin.gold
var _summary := Label.new()
var _army := Label.new()
var _route := Label.new()
var _notice := _margin.notice
var _pause := _margin.pause
var _speed_button := _margin.speed
var _week := _margin.week
var _journal := _margin.journal
var _confirm := Button.new()
var _fight := Button.new()
var _back := _margin.back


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
	_margin.build(board, _route, _confirm, _fight, _readiness.button)
	_build_header()
	board.selected.connect(select_place)
	_build_details()
	add_child(_contact)
	_contact.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_contact.committed.connect(_refresh)
	_contact.back_requested.connect(close)
	_road.committed.connect(_refresh)
	_road.refused.connect(_show_problem)
	_road.before_action = _pause_clock.bind(true)
	_retinue.before_open = _pause_clock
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
	_skip.changed.connect(_skip_changed)


func _ready() -> void:
	get_window().size_changed.connect(_fit)
	_fit()


## Do not overwrite a slot that exists but cannot be decoded. No ordinary campaign is opened.
func open_default(expanded: bool = false) -> bool:
	_skip.cancel()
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
	_skip.cancel()
	_retinue.reset()
	_evacuation_report.reset()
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
	_margin.show_map()


func _open_failed(message: String) -> void:
	campaign = null
	_elapsed = 0
	_paused = true
	show()
	_title.text = tr("Strategic chapter (experimental)")
	_set_notice(tr(message))
	_margin.set_open(false)
	_clock.text = ""
	_gold.text = ""
	_layout_columns()


func dialogue_host() -> Control:
	return _dialogue


func set_dialogue_blocked(blocked: bool) -> void:
	var was_blocked := _dialogue_blocked
	_dialogue_blocked = blocked
	if blocked:
		_skip.cancel()
		_paused = true
		_elapsed = 0.0  # Called after a committed action, never a second hidden transaction.
	_margin.mouse_filter = MOUSE_FILTER_IGNORE if blocked else MOUSE_FILTER_PASS
	_margin.visible = not _retinue.blocked()
	_dialogue.mouse_filter = MOUSE_FILTER_STOP if blocked else MOUSE_FILTER_IGNORE
	_contact.covered(blocked or _retinue.blocked() or _skip.active)
	_refresh_actions()
	if was_blocked and not blocked and is_visible_in_tree():
		_back.grab_focus()


func close() -> void:
	if _retinue.blocked():
		_retinue._dismiss()
		return
	if _dialogue_blocked:
		dialogue_back_requested.emit()
		return
	_pause_clock()
	hide()
	back_requested.emit()


func _visibility_changed() -> void:
	if not is_visible_in_tree():
		_skip.cancel()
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
		_clock.text = _readout.clock(campaign, _elapsed)
		_update_travel(_elapsed)


func select_place(node: String) -> void:
	if campaign == null or _dialogue_blocked or _skip.active or not _pause_clock():
		return
	_destination = node
	_update_route()


func confirm_march() -> void:
	if not _can_march():
		return
	var shown := _preview
	if not (_pause_clock() and _can_march() and StrategicMapPreview.same_order(shown, _preview)):
		return
	if not campaign.march(_destination):
		_show_problem()
		return
	_destination = ""
	_preview.clear()
	_paused = false
	_set_notice(tr("March ordered. The calendar is running."))
	_refresh()


func end_week(target_minute: int = -1) -> void:
	if campaign != null:
		_skip.begin(
			self,
			campaign,
			_can_skip,
			_pause_clock,
			_commit_clock,
			_road.scouting,
			Vector2i(floori(_elapsed), target_minute)
		)


func _can_skip(owner: StrategicCampaign) -> bool:
	return campaign == owner and is_visible_in_tree() and _can_advance()


func _skip_changed(busy: bool) -> void:
	_paused = true
	board.set_busy(busy)
	_road.set_busy(busy)
	_retinue.set_busy(busy)
	_contact.covered(busy or _dialogue_blocked or _retinue.blocked())
	if campaign != null:
		_update_route()


func _toggle_clock() -> void:
	if not _skip.active and not _can_advance():
		return
	if _paused and not _skip.active:
		_paused = false
		_refresh_actions()
	else:
		_pause_clock()


func _pause_clock(resume: bool = false) -> bool:
	var wanted := campaign.snapshot.turn.minute() + floori(_elapsed) if campaign != null else 0
	var running := resume and not _paused
	var waiting := campaign != null and campaign.snapshot.pending_request() != null
	_skip.cancel()
	_paused = true
	if _can_advance() and _elapsed >= 1.0:
		_commit_clock(floori(_elapsed))
	_elapsed = 0.0
	# Do not issue a later action through a contact, dialogue, or failed/partial commit.
	var ready := _can_journal() and campaign.snapshot.turn.minute() == wanted
	ready = ready and (waiting or campaign.snapshot.pending_request() == null)
	_paused = not (ready and running and _can_advance())
	if campaign != null:
		board.animate(0)
		_clock.text = _readout.clock(campaign, 0)
		_update_travel(0, true)
		_refresh_actions()
	return ready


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
		and not _skip.active
		and not campaign.at_goal()
		and DataConvert.to_bool(_preview.get("admitted"))
		and not _road.scouting()
		and not StrategicMapPreview.moving(campaign)
	)


func _request_battle() -> void:
	if not (
		_can_journal()
		and _readiness.fight_ready
		and campaign.snapshot.pending_request() != null
		and _pause_clock()
	):
		return
	if battle_requested.get_connections().is_empty():
		_set_notice(tr("The battle scene is not connected in this build."))
	elif not _retinue.offer_battle(campaign):
		battle_requested.emit(campaign)


func _retinue_opened(opened: bool) -> void:
	_margin.visible = not opened
	_contact.covered(opened or _dialogue_blocked or _skip.active)
	_refresh_actions()


func say_problem(message: String) -> void:
	_set_notice(tr(message))


func say_battle_unavailable() -> void:
	_set_notice(tr("The battle scene is not connected in this build."))


func refresh_from_campaign() -> void:
	_refresh()


func _refresh() -> void:
	if campaign == null:
		return
	_margin.set_open(true)
	board.bind(campaign)
	_retinue.bind(campaign)
	_evacuation_report.bind(campaign)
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
	_travel = _readout.travel(campaign)
	_clock.text = _readout.clock(campaign, 0.0)
	_update_route()
	if campaign.at_goal():
		_summary.text = tr("The column has reached the lands of Reinhard.")
		_margin.summary.text = _summary.text
	_paused = _paused or not _can_advance()
	_refresh_actions()
	campaign_changed.emit(campaign)


func _show_army() -> void:
	var words := _readout.roster(campaign, _retinue.roster(campaign))
	_summary.text = words[0]
	_margin.summary.text = words[0]
	_army.text = words[1]


func _update_route() -> void:
	_preview = {}
	if (
		not _destination.is_empty()
		and campaign.snapshot.pending_request() == null
		and not StrategicMapPreview.moving(campaign)
		and not campaign.at_goal()
	):
		_preview = StrategicMapPreview.route(campaign, _destination)
	_route.text = _readout.route(campaign, _destination, _preview, _columns.vertical)
	_readiness.bind(campaign, _preview, _columns.vertical)
	_route.text += "\n" + _readiness.message if not _readiness.message.is_empty() else ""
	_update_travel(_elapsed, true)
	var path: PackedStringArray = _preview.get("route", PackedStringArray())
	_itinerary.bind(campaign, _destination, _preview, _skip.active or not _can_advance())
	board.highlight(_destination, path, _itinerary.forecast(_destination, _preview))
	_refresh_actions()


func _refresh_actions() -> void:
	_confirm.disabled = not _can_march()
	_confirm.visible = campaign != null and campaign.snapshot.pending_request() == null
	_fight.visible = campaign != null and campaign.snapshot.pending_request() != null
	_fight.disabled = _dialogue_blocked or _skip.active or not _readiness.fight_ready
	_readiness.button.visible = not _readiness.kind.is_empty()
	_readiness.button.disabled = not _can_journal()
	_margin.arrival.disabled = not _paused or _elapsed >= 1.0 or not _can_journal()
	if _readiness.button.visible or _margin.arrival.visible:
		_confirm.visible = false
		_fight.visible = false
	_retinue.base_button.disabled = not _can_journal()
	_journal.disabled = not _can_journal()
	_fight.text = (
		tr("Continue battle")
		if (campaign != null and campaign.snapshot.active_request != null)
		else tr("Enter battle")
	)
	_pause.disabled = not _skip.active and not _can_advance()
	_speed_button.disabled = _skip.active or not _can_advance()
	_week.disabled = _speed_button.disabled
	_week.text = tr("End week") + ("…" if _skip.active else "")
	var running := _skip.active or not _paused
	_pause.tooltip_text = tr("Pause calendar") if running else tr("Run calendar")
	_pause.text = (
		(tr("Pause") if running else tr("Play")) if _margin.short_calendar else _pause.tooltip_text
	)


func _can_journal() -> bool:
	return (
		campaign != null
		and not _dialogue_blocked
		and not _skip.active
		and not _retinue.blocked()
		and not _contact.active()
	)


func _request_readiness() -> void:
	if not _can_journal():
		return
	if _readiness.kind == "muster":
		if _pause_clock() and _readiness.kind == "muster":
			_retinue.base_button.pressed.emit()
	elif _readiness.kind == "wait" and _can_advance() and not StrategicMapPreview.moving(campaign):
		end_week(_readiness.wait_minute)


func _request_story_journal() -> void:
	if _can_journal() and _pause_clock():
		story_journal_requested.emit()


func _update_travel(elapsed: float, force: bool = false) -> void:
	if _travel.is_empty() or campaign == null or campaign.snapshot.pending_request() != null:
		return
	var minute := floori(elapsed)
	if not force and minute == _travel_text_minute:
		return
	_travel_text_minute = minute
	var text := _readout.travel_text(_travel, minute, _columns.vertical)
	var selected := _readout.place_summary(campaign, _destination)
	_route.text = text if selected.is_empty() else selected + "\n" + text


func _show_problem() -> void:
	_set_notice(_readout.refusal(campaign.problem, _retinue))


func _fit() -> void:
	layout_safe(TouchBar.mobile_safe_area(self))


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
	var changed := _margin.fit(self, campaign != null)
	_itinerary.resize_projection(LOOK.projected_scale(self), _columns.vertical)
	_retinue.resize_projection(LOOK.projected_scale(self), _columns.vertical)
	if campaign != null and changed:
		_update_route()
	elif campaign != null:
		_refresh_actions()


func _build_header() -> void:
	_back.pressed.connect(close)
	_pause.pressed.connect(_toggle_clock)
	_week.pressed.connect(end_week)
	_journal.pressed.connect(_request_story_journal)
	for speed: float in SPEEDS:
		_speed_button.add_item("×%d" % int(speed))
	_speed_button.item_selected.connect(func(index: int) -> void: _speed = SPEEDS[index])
	_confirm.pressed.connect(confirm_march)
	_fight.pressed.connect(_request_battle)
	_readiness.button.pressed.connect(_request_readiness)


func _build_details() -> void:
	_margin.attach_itinerary(_itinerary)
	_itinerary.selected.connect(select_place)
	_details.add_child(_road)
	_roster_toggle.toggle_mode = true
	LOOK.setup_button(_roster_toggle, _details, "Army roster", false)
	LOOK.setup_label(_summary, _details, 18, LOOK.GOLD)
	_roster_toggle.toggled.connect(func(expanded: bool) -> void: _army.visible = expanded)
	LOOK.setup_label(_army, _details, 17, LOOK.INK)
	_army.hide()
	_details.add_child(_retinue.base_button)
	_details.add_child(_evacuation_report)


func _set_notice(message: String) -> void:
	_notice.text = message
	_notice.visible = not message.is_empty()
