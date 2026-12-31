class_name StrategicMapScreen
extends Control
## Experimental chapter UI. Nothing here mutates a snapshot or writes a save directly:
## StrategicCampaign is the sole transaction boundary. The marker interpolates thirty
## minutes at a time; selecting a route, pausing, or closing flushes elapsed whole minutes.

signal back_requested
signal battle_requested(campaign: StrategicCampaign)
signal campaign_changed(campaign: StrategicCampaign)

const RUN := "strategic_chapter"
const SLOT := "manual"
const DAY_SECONDS := 150.0
const COMMIT_MINUTES := 30
const SPEEDS: Array[float] = [1.0, 2.0, 4.0]
const GOLD := Color("e9c47c")
const PALE := Color("e8dcc4")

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
	background.color = Color("171815")
	background.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_margin)
	_margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_margin.add_child(_scroll)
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
	add_child(_dialogue)
	_dialogue.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_dialogue.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_retinue)
	_retinue.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_retinue.battle_ready.connect(battle_requested.emit)
	_retinue.updated.connect(_refresh)
	_retinue.modal_changed.connect(_retinue_opened)
	resized.connect(_fit)
	_scroll.resized.connect(_layout_columns)
	visibility_changed.connect(_visibility_changed)


func _ready() -> void:
	_fit()


## Do not overwrite a slot that exists but cannot be decoded. No ordinary campaign is opened.
func open_default() -> bool:
	var data := GameDB.load_default(SimWorld.TICK_RATE)
	var chapter := StrategicChapter.load_default(data)
	if not chapter.valid():
		_open_failed("The strategic chapter data could not be opened.")
		return false
	var from_disk := FileAccess.file_exists(StoryCampaignCheckpoint.slot_path(RUN, SLOT))
	var loaded := (
		StrategicCampaign.load_slot(chapter, RUN, SLOT)
		if from_disk
		else StrategicCampaign.begin(chapter, RUN, SLOT)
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
	_notice.text = ""
	show()
	_refresh()
	if not _dialogue_blocked:
		_back.grab_focus.call_deferred()


func _open_failed(message: String) -> void:
	campaign = null
	_elapsed = 0
	_paused = true
	show()
	_title.text = tr("Strategic chapter (experimental)")
	_notice.text = tr(message)
	_columns.hide()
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
	_margin.visible = not blocked and not _retinue.blocked()
	_dialogue.mouse_filter = MOUSE_FILTER_STOP if blocked else MOUSE_FILTER_IGNORE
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
	_notice.text = tr("March ordered. The calendar is running.")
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
	# Advance through authored dawn boundaries, stopping on a battle or dialogue.
	# At most seven durable advances, not one write per rendered frame.
	while _can_advance() and campaign.snapshot.turn.minute() < finish:
		var before := campaign.snapshot.turn.minute()
		var to_dawn := StrategicTurn.DAY_MINUTES - before % StrategicTurn.DAY_MINUTES
		_commit_clock(mini(finish - before, to_dawn))
		if campaign.snapshot.turn.minute() <= before:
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
	var advanced := campaign.advance(minutes)
	if advanced <= 0:
		_paused = true
		_elapsed = 0
		_show_problem()
		_refresh_actions()
		return
	clock_commits += 1
	_elapsed = maxf(0, _elapsed - advanced)
	if advanced < minutes or campaign.snapshot.turn.week() != before or not _can_advance():
		_paused = true
		_elapsed = 0.0
	_refresh()


func _can_advance() -> bool:
	return (
		campaign != null
		and not _dialogue_blocked
		and not _retinue.blocked()
		and (not campaign.at_goal() or _retinue.can_wait())
		and campaign.snapshot.pending_request() == null
	)


func _can_march() -> bool:
	return (
		_can_advance()
		and not campaign.at_goal()
		and not _preview.is_empty()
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
		_notice.text = tr("The battle scene is not connected in this build.")
	elif not _retinue.offer_battle(campaign):
		battle_requested.emit(campaign)


func _retinue_opened(opened: bool) -> void:
	if opened:
		_pause_clock()
	_margin.visible = not opened and not _dialogue_blocked


func say_problem(message: String) -> void:
	_notice.text = tr(message)


func say_battle_unavailable() -> void:
	_notice.text = tr("The battle scene is not connected in this build.")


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
	_title.text = tr(campaign.chapter.title) + "  /  " + tr("Experimental mode")
	_gold.text = (
		tr("Treasury: %d gold · next dawn +%d")
		% [campaign.gold(), StrategicMapPreview.nearest_income(campaign)]
	)
	if campaign.snapshot.evacuation != null:
		_gold.text += "\n" + tr("Carried powder: %d") % campaign.carried_powder()
	_show_army()
	_update_clock(0.0)
	_update_route()
	if campaign.at_goal():
		_summary.text = tr("The column has reached the lands of Reinhard.")
	_paused = _paused or not _can_advance()
	_refresh_actions()
	campaign_changed.emit(campaign)


func _update_clock(minutes: float) -> void:
	if campaign == null:
		return
	var now := campaign.snapshot.turn.minute() + floori(minutes)
	var time_of_day := now % StrategicTurn.DAY_MINUTES
	_clock.text = (
		tr("Week %d · Day %d · %02d:%02d")
		% [
			now / StrategicTurn.WEEK_MINUTES + 1,
			now / StrategicTurn.DAY_MINUTES + 1,
			time_of_day / 60,
			time_of_day % 60
		]
	)
	if campaign.snapshot.evacuation != null:
		_clock.text += (
			" · "
			+ (
				tr("Campaign day %d")
				% (campaign.snapshot.evacuation.source_day + now / StrategicTurn.DAY_MINUTES + 1)
			)
		)


func _show_army() -> void:
	var fit := 0
	var wounded := 0
	var lines := PackedStringArray()
	for row: Dictionary in _retinue.roster(campaign):
		fit += DataConvert.to_int(row["fit"])
		wounded += (row["wounded"] as Array).size()
		lines.append(StrategicRetinueText.squad(row, campaign.chapter.db))
	_summary.text = (
		tr("%s · %d fit / %d wounded")
		% [tr(campaign.chapter.army_name(campaign.chapter.army)), fit, wounded]
	)
	_army.text = "\n".join(lines) if not lines.is_empty() else tr("No soldiers in the column.")


func _update_route() -> void:
	_preview = {}
	var pending := campaign.snapshot.pending_request()
	if pending != null:
		var name_value := _mission_name(pending.mission_id)
		_route.text = tr("Battle waiting: %s") % name_value
	elif StrategicMapPreview.moving(campaign):
		_route.text = tr("The column is on the road. Let the calendar run.")
	elif campaign.at_goal():
		_route.text = tr("Chapter destination reached.")
	elif _destination.is_empty():
		_route.text = tr("Choose a place on the map to plan a march.")
	else:
		_preview = StrategicMapPreview.route(campaign, _destination)
		_describe_preview()
	var path: PackedStringArray = _preview.get("route", PackedStringArray())
	board.highlight(_destination, path)
	_refresh_actions()


func _describe_preview() -> void:
	var target := tr(campaign.chapter.place(_destination))
	if _preview.is_empty():
		_route.text = "%s\n%s" % [target, tr("The column cannot march there now.")]
		return
	var names := PackedStringArray()
	for node: String in _preview["route"] as PackedStringArray:
		names.append(tr(campaign.chapter.place(node)))
	var cost := DataConvert.to_int(_preview["minutes"])
	_route.text = (
		"%s\n%s\n%s"
		% [
			target,
			" → ".join(names),
			(
				tr("March: %d d %02d h %02d m · arrival day %d")
				% [cost / StrategicTurn.DAY_MINUTES, (cost / 60) % 24, cost % 60, _preview["day"]]
			)
		]
	)
	var mission := str(_preview["mission"])
	if not mission.is_empty():
		_route.text += "\n" + tr("Stops for battle: %s") % _mission_name(mission)


func _mission_name(id: String) -> String:
	var mission: Dictionary = campaign.chapter.db.story.nodes.get(id, {})
	return tr(str(mission.get("name", "")))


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
	# A save error can append a platform-specific diagnostic. Always show a localized,
	# actionable refusal rather than putting the internal problem identifier in the UI.
	var message := campaign.problem.get_slice(" (", 0)
	var advice := _retinue.march_advice() if message == "the army cannot march now" else ""
	if not advice.is_empty():
		_notice.text = advice
		return
	if (
		message
		in [
			"no way there",
			"the army cannot march now",
			"the calendar stands still",
			"the battle was not admitted",
			"no battle is waiting"
		]
	):
		_notice.text = tr(message)
	else:
		_notice.text = tr("The action was refused. Your strategic save was not changed.")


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
	_dialogue.offset_left = float(margins[0])
	_dialogue.offset_top = float(margins[1])
	_dialogue.offset_right = -float(margins[2])
	_dialogue.offset_bottom = -float(margins[3])
	_retinue.offset_left = _dialogue.offset_left
	_retinue.offset_top = _dialogue.offset_top
	_retinue.offset_right = _dialogue.offset_right
	_retinue.offset_bottom = _dialogue.offset_bottom
	_layout_columns()


func _layout_columns() -> void:
	_columns.vertical = _scroll.size.x < 940.0
	_details.custom_minimum_size.x = 0.0 if _columns.vertical else 365.0
	board.custom_minimum_size.y = 420.0 if _columns.vertical else 370.0


func _build_header() -> void:
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 10)
	top.add_theme_constant_override("v_separation", 6)
	_body.add_child(top)
	_setup_button(_back, top, "Back to main menu", close)
	_setup_label(_title, _body, 30, GOLD)
	_setup_label(_gold, _body, 20, GOLD)
	var timeline := HFlowContainer.new()
	timeline.add_theme_constant_override("h_separation", 10)
	_body.add_child(timeline)
	_setup_label(_clock, timeline, 21, PALE)
	_setup_button(_pause, timeline, "Run calendar", _toggle_clock)
	_speed_button.custom_minimum_size.y = 50
	_speed_button.add_theme_font_size_override("font_size", 19)
	for speed: float in SPEEDS:
		_speed_button.add_item("×%d" % int(speed))
	_speed_button.item_selected.connect(func(index: int) -> void: _speed = SPEEDS[index])
	timeline.add_child(_speed_button)
	_setup_button(_week, timeline, "End week", end_week)
	_setup_label(_notice, _body, 18, GOLD)


func _build_details() -> void:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("25251e")
	style.border_color = Color("8c7754")
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(16)
	card.add_theme_stylebox_override("panel", style)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_child(card)
	_details.add_theme_constant_override("separation", 12)
	card.add_child(_details)
	var heading := Label.new()
	_setup_label(heading, _details, 21, GOLD)
	heading.text = "March plan"
	_setup_label(_route, _details, 19, PALE)
	_setup_button(_confirm, _details, "Confirm march", confirm_march)
	_setup_button(_fight, _details, "Enter battle", _request_battle)
	var roster_heading := Label.new()
	_setup_label(roster_heading, _details, 21, GOLD)
	roster_heading.text = "Army roster"
	_setup_label(_summary, _details, 18, GOLD)
	_setup_label(_army, _details, 17, PALE)
	_details.add_child(_retinue.base_button)


static func _setup_label(label: Label, parent: Container, pixels: int, tint: Color) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", tint)
	label.add_theme_font_size_override("font_size", pixels)
	parent.add_child(label)


func _setup_button(button: Button, parent: Container, caption: String, callback: Callable) -> void:
	button.text = caption
	button.custom_minimum_size.y = 50.0
	button.add_theme_font_size_override("font_size", 19)
	TitleMenuArt.buttons(button, button == _confirm or button == _fight)
	button.pressed.connect(callback)
	parent.add_child(button)
