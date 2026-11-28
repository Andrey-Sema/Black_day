extends BattleSession
## Runs the campaign and sandbox battles through the fixed-tick simulation.

const BATTLE_PROJECTION := BattleSpace.PROJECTION
const PLAYER_TEAM: int = 0
const CLICK_DISTANCE: float = 4.0  ## viewport pixels
const SPEED_ACTIONS: Array[StringName] = [&"speed_1", &"speed_2", &"speed_3"]

var ticks_to_run: int = 0
var ticker: FixedTicker = FixedTicker.new(SimWorld.TICK_RATE)
var selection := Selection.new(PLAYER_TEAM)
var drag_start: Vector2 = Vector2.ZERO
var dragging: bool = false
var show_debug: bool = OS.is_debug_build()
var last_tick_usec: int = 0
var battle_seed: int = 1
var data_error: String = ""

var _camera: BattleCamera
var _orders := BattleOrders.new()
var _review := BattleReview.new()
var _records := RecordBook.load_local()
var _touch := TouchGesture.new()
var _pending_endless: bool = false
var _soldiers := SoldierArt.new()
var _hover := HoverHint.new()
var _ground := StonewatchGround.new()
var _landscape := LandscapeLayer.new()
var _feedback := BattleFeedback.new()
var _voice := OrderVoice.new()
var _gesture := OrderGesture.new()
var _scheduled_count: int = 0
var _scheduled_tick: int = 0
var _screenshot_path: String = ""
## Dev: --screenshot-view=dx,dy,zoom moves the screenshot camera from the gate view (projected
## px) and zooms it; --screenshot-clean hides the interface for art checks.
var _screenshot_view := Vector3.ZERO
var _pending_input: Array[BattleInput] = []
var _pending_hero: bool = false
var _siege_requests := SiegeRequests.new()
var _double_click: bool = false
var _orders_given: int = 0


class BattleInput:
	extends RefCounted
	var event: InputEvent
	var toggle_selection: bool
	var assign_group: bool
	var received_at: int

	func _init(p_event: InputEvent) -> void:
		event = p_event
		toggle_selection = Input.is_action_pressed(&"add_to_selection")
		assign_group = Input.is_action_pressed(&"group_assign")
		received_at = Time.get_ticks_msec()


func _ready() -> void:
	if OS.has_feature("mobile"):
		Engine.max_fps = 30
	var input_config := InputConfig.new()
	var input_problem := input_config.load_bindings()
	if not input_problem.is_empty():
		Log.warn("input", input_problem + " · using default bindings")
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		data_error = "DATA ERRORS:\n" + "\n".join(db.load_errors)
		Log.error("data", data_error)
	_camera = BattleCamera.new()
	add_child(_camera)
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	add_child(_ground)
	add_child(_landscape)
	add_child(_soldiers)
	add_child(_feedback)
	add_child(_voice)
	add_child(_hover)
	_feedback.soldiers = _soldiers
	add_child(_hud)
	_hud.action_requested.connect(_request_action)
	_hud.map_centered.connect(_center_map)
	_hud.menu_requested.connect(_menu_action)
	_hud.build(input_config)
	_hud.siege_panel.order_requested.connect(_request_siege)
	_hud.siege_panel.place_requested.connect(_siege_requests.placing.arm)
	_hud.campaign_panel.requested.connect(_campaign.receive)
	_hud.story.requested.connect(_story.request)
	_hud.story.endless_requested.connect(func() -> void: _pending_endless = true)
	_hud.options_popup.changed.connect(_apply_preferences)
	_story.options = _hud.options
	_hud.story.keep_rules = db.rules.keep
	_hud.panel.hero_requested.connect(func() -> void: _pending_hero = true)
	_hud.wall_popup.squads_selected.connect(
		func(ids: PackedInt32Array) -> void: selection.select_ids(ids)
	)
	_hud.result.restart_requested.connect(_request_action.bind(&"restart_battle"))
	_hud.result.retry_requested.connect(_campaign.receive.bind("retry", ""))
	_hud.result.map_requested.connect(_story.request.bind("open", ""))
	_hud.endless.requested.connect(_on_endless_request)
	_hud.endless.bind(db)
	if data_error != "":
		_hud.status.text = data_error
		set_process(false)
		return
	RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.trim_prefix("--screenshot=")
			ticker.time_scale = 3.0
			scenario = 1
		elif arg.begins_with("--screenshot-view="):
			var parts := arg.trim_prefix("--screenshot-view=").split_floats(",")
			if parts.size() == 3:
				_screenshot_view = Vector3(parts[0], parts[1], parts[2])
		elif arg == "--screenshot-clean":
			_hud.visible = false
	_story.bind(db)
	_hud.field_guide.bind(db)
	_story.open = _screenshot_path.is_empty()
	_new_battle()
	if _screenshot_view.z > 0.0:
		_camera.zoom = Vector2.ONE * _screenshot_view.z
		_camera.center_on(_camera.position + Vector2(_screenshot_view.x, _screenshot_view.y))
	if _story.open:
		_hud.menu.open(GameMenu.Mode.MAIN, _can_continue())


func _new_battle() -> void:
	battle_seed += 1
	if scenario == 0:
		_campaign.reset(db, battle_seed, _hud.commander_menu)
	_open_scenario()


func _open_scenario() -> void:
	if runner != null:
		runner.collect()
	var menu := _hud.commander_menu
	menu.visible = (
		scenario == 1
		or (
			scenario == 0
			and _campaign.state.story_id.is_empty()
			and _campaign.state.day == 1
			and _campaign.state.phase == CampaignState.Phase.MORNING
		)
	)
	menu.night.visible = scenario == 1
	menu.challenges.visible = scenario == 0
	_hud.campaign_panel.visible = scenario == 0
	match scenario:
		0:
			replay = CampaignBattle.scenario(_campaign.state, db)
			_hud.campaign_panel.bind(db, _campaign.state)
		1:
			replay = BattleSetup.commander_replay(
				battle_seed, menu.difficulty, menu.oaths, menu.raid
			)
		5:
			replay = AssaultPractice.replay(battle_seed)
		4:
			replay = BattleSetup.endless_replay(
				battle_seed, menu.difficulty, menu.oaths | _hud.options.oaths
			)
		_:
			replay = BattleSetup.sandbox_replay(battle_seed, scenario == 2)
	if _resume != null:
		replay = _resume.replay
	world = BattleSetup.from_replay(db, replay)
	if _resume != null and not _resume.fast_forward(world):
		Log.warn("save", "the restored battle differs from the saved one")
	_resume = null
	_camera.field = BATTLE_PROJECTION * world.bounds
	selection = Selection.new(1 if world.attacker_controlled else PLAYER_TEAM)
	if scenario == 0:
		selection.select_ids(_campaign.take_focus(world))
	_hud.siege_panel.bind_scenario(null if world.attacker_controlled else world.siege)
	var defending := world.siege != null and not world.attacker_controlled
	_hud.update_tabs(defending, scenario == 0)
	var preparing := scenario == 0 and _campaign.state.can_manage()
	var tab := _hud.bar.current
	if preparing and tab in [CommandBar.ORDERS, &"engines"]:
		_hud.bar.show_page(&"army")
	elif not preparing and tab in [&"army", &"keep"]:
		_hud.bar.show_page(CommandBar.ORDERS)
	_siege_requests.pending.clear()
	runner = SimRunner.new(world)
	_orders.reset(world.bounds)
	if world.siege != null:
		var wall := world.siege.fortress
		_orders.rally = wall.face(wall.segments[wall.gate_index], 0, 165.0)
		_camera.frame_gate(wall, defending)
	else:
		_camera.zoom = Vector2(0.6, 0.6)
		_camera.center_on(_camera.field.get_center())
	dragging = false
	_gesture.cancel()
	_scheduled_count = 0
	_scheduled_tick = 0
	_review.reset()
	_hud.result.reset()
	if _battle_active():
		_hud.stats_panel.stats.reset()  # a lost campaign day keeps its numbers for the banner
	_hud.wall_popup.hide()
	_feedback.reset()
	_voice.reset()
	_soldiers.reset()
	_apply_preferences()
	if _battle_active():
		Log.info("battle", "new battle seed %d" % world.rng_seed)


func _process(delta: float) -> void:
	# The previous background job has had a whole frame to run; join it, then read the world.
	var messages := runner.collect()
	_soldiers.events(messages, world.tick)
	_feedback.events(messages, _camera.position)
	_hud.stats_panel.stats.feed(world, messages, 1 if world.attacker_controlled else PLAYER_TEAM)
	_hud.stats_panel.refresh()
	var trusted := scenario != 0 or _campaign.state.verified
	_review.update(runner, replay, _hud.options, _battle_active(), trusted, _records)
	_hud.siege_panel.endless_record = _records.endless_waves
	selection.prune(world)
	_process_input()
	_finish_lost_drag()
	if _pending_endless:
		_pending_endless = false
		_story.open = false
		scenario = 4
		_new_battle()
	_process_siege_requests()
	if _story.process(_campaign):
		scenario = 0
		_open_scenario()
	if _story.assault_requested:
		_story.assault_requested = false
		_story.open = false
		scenario = 5
		_new_battle()
	if scenario == 0 and not _story.open:
		var changed := _campaign.process(world, _hud.commander_menu)
		if changed:
			_story.sync(_campaign.state, changed)
			_open_scenario()
	_hud.story.visible = _story.open
	if _story.open and _story.dirty:
		_hud.story.bind(db.story, _story.profile, _story.notice)
		_story.dirty = false
	var over_interface := get_viewport().gui_get_hovered_control() != null
	if not _hud.bindings.visible:
		_camera.pan(delta, not over_interface)
	var ids := selection.ids()
	_orders.sync_selection(ids)
	var squads := FormationPlan.collect(world, ids)
	var rules := world.db.rules
	_hud.panel.update_selection(squads, _orders, world.tick, rules.heroes, rules.progress)
	if _pending_hero:
		_pending_hero = false
		if squads.size() == 1:
			_submit(HeroCommand.create(world.tick + 1, squads[0].id))
	var management := scenario == 0 and _campaign.state.can_manage()
	_hud.endless.refresh(world, ids.size())
	if not world.attacker_controlled:
		var treasury := _campaign.state.gold if management else -1
		_hud.siege_panel.update_scenario(world, squads, management, treasury)
		_hud.wall_popup.refresh(world)
	_hud.tutorial.update_lesson(_campaign.state if scenario == 0 and _hud.guide.done else null)
	_hud.update_guide(
		world,
		not ids.is_empty(),
		_orders_given,
		_battle_active(),
		_soldiers.drawn,
		get_viewport().get_canvas_transform(),
		delta
	)
	if scenario == 0:
		_hud.campaign_panel.update_state(_campaign.state, world, _campaign.notice)
	_hud.minimap.update_map(world, BATTLE_PROJECTION.affine_inverse() * _camera.visible_area(), ids)
	ticks_to_run = ticker.advance(delta) if _battle_active() else 0
	if runner.last_tick_count > 0:
		last_tick_usec = runner.last_job_usec / runner.last_tick_count
	_ground.render_battle(_camera.visible_area(), world, ticker.drawn_alpha)
	_landscape.render(
		world,
		_camera.visible_area(),
		_soldiers.palette_pair,
		_campaign.state.buildings if scenario == 0 else {},
		KeepWorks.rank(_campaign.state.keep, "masonry") if scenario == 0 else 0
	)
	_soldiers.render(world, ticker.drawn_alpha, _camera.visible_area(), delta)
	_feedback.update(world, selection, ticker, _camera, delta)
	_voice.update(delta)
	var free_view := not (over_interface or dragging or _gesture.active or _story.open)
	_hover.update(world, ticker.drawn_alpha, _soldiers.drawn, free_view, not ids.is_empty())
	_voice.paint(world, _soldiers.drawn)
	_hud.captions.text = tr(_feedback.subtitle) if _hud.options.captions and not _story.open else ""
	_update_hud()
	queue_redraw()
	_hud.maybe_screenshot(_screenshot_path, world.tick)


## Drawing for this frame is done: simulate the next ticks in the background.
func _on_frame_pre_draw() -> void:
	if runner != null and not runner.is_running():
		runner.start(ticks_to_run)
		ticks_to_run = 0


func _exit_tree() -> void:
	if runner != null:
		runner.collect()


func _apply_preferences() -> void:
	if replay == null:
		return
	var configuration: Dictionary = replay.setup.get("campaign", {})
	var blue := _campaign.state.heraldry if scenario == 0 else 0
	var red := clampi(DataConvert.to_int(configuration.get("palette"), 1), 0, 3)
	_soldiers.palettes(blue, red, _hud.options.color_safe)
	_hud.options.apply_frame_limit()
	_hud.sync_tutorial()
	_story.dirty = true


func _draw() -> void:
	if world == null:
		return
	_gesture.draw_preview(
		self,
		world,
		selection,
		_orders,
		get_local_mouse_position(),
		get_viewport().get_mouse_position(),
		Input.is_action_pressed(&"add_to_selection")
	)
	if dragging:
		var now := get_local_mouse_position()
		draw_rect(Rect2(drag_start, now - drag_start).abs(), Color(1, 1, 0.3, 0.9), false, 2.0)
	_siege_requests.placing.draw(self, world, get_local_mouse_position())


func _unhandled_input(event: InputEvent) -> void:
	if runner == null or event.is_echo() or _hud.bindings.visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		_hud.cancel(not _story.open, _can_continue())
		get_viewport().set_input_as_handled()
		return
	if _story.open or _hud.menu.visible:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_pending_input.append(BattleInput.new(event))
		return
	if _hud.touch.visible and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	# Input can arrive while the background job owns the world.
	if (
		event.is_pressed()
		or event.is_action_released(&"select")
		or event.is_action_released(&"order")
	):
		if not event is InputEventMouseMotion:
			_pending_input.append(BattleInput.new(event))


func _request_action(action: StringName) -> void:
	if runner == null:
		return
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_pending_input.append(BattleInput.new(event))


func _request_siege(
	operation: SiegeCommand.Action, target: int, profile: StringName, site: int
) -> void:
	if _siege_requests.request(operation, target, profile, site, selection.ids()):
		_hud.sounds.build()


func _process_siege_requests() -> void:
	if _siege_requests.flush(world, _campaign, scenario == 0, _submit):
		_open_scenario()


func _process_input() -> void:
	for input in _pending_input:
		if input.event is InputEventScreenTouch or input.event is InputEventScreenDrag:
			_handle_touch(input.event)
			continue
		var action := _input_action(input.event)
		if action in [&"select", &"order", &"zoom_in", &"zoom_out"]:
			_handle_pointer(action, input)
		elif action != &"":
			_handle_shortcut(action, input)
	_pending_input.clear()


func _handle_touch(event: InputEvent) -> void:
	var kind := _touch.feed(event)
	if kind == TouchGesture.Kind.CAMERA:
		_camera.zoom_at(_touch.end, _touch.zoom)
		_camera.center_on(_camera.position - _touch.pan / _camera.zoom)
	elif kind == TouchGesture.Kind.DRAG and _hud.touch.formation_orders:
		_handle_order(_touch.start, true, false)
		_handle_order(_touch.end, false, false)
	elif kind in [TouchGesture.Kind.TAP, TouchGesture.Kind.DRAG]:
		var point := get_global_transform_with_canvas().affine_inverse() * _touch.end
		var team := 1 if world.attacker_controlled else PLAYER_TEAM
		var own := Selection.unit_at(
			world.units, point, BATTLE_PROJECTION, ticker.drawn_alpha, team
		)
		if kind == TouchGesture.Kind.TAP and own == null and not selection.ids().is_empty():
			_handle_order(_touch.end, true, false)
			_handle_order(_touch.end, false, false)
		else:
			_handle_selection(_touch.start, true, false, false)
			_handle_selection(_touch.end, false, false, false)


func _input_action(event: InputEvent) -> StringName:
	if event.is_pressed():
		return InputConfig.action_pressed(event)
	if dragging and event.is_action_released(&"select"):
		return &"select"
	if _gesture.active and event.is_action_released(&"order"):
		return &"order"
	return &""


func _handle_shortcut(action: StringName, input: BattleInput) -> void:
	var speed := SPEED_ACTIONS.find(action)
	if speed >= 0:
		ticker.time_scale = float(speed + 1)
		return
	var label := String(action)
	var group := label.trim_prefix("group_").to_int() if label.begins_with("group_") else 0
	if group > 0:
		if input.assign_group:
			selection.assign_group(group)
		elif (
			input.event.is_action_pressed(action, false, true)
			and selection.recall_group(group, input.received_at)
		):
			_focus_selection()
		return
	match action:
		&"pause":
			ticker.paused = not ticker.paused
		&"restart_battle":
			var retry := scenario == 0 and not _campaign.retry.is_empty()
			if retry and _campaign.state.phase != CampaignState.Phase.VICTORY:  # a won one anew
				_campaign.receive("retry", "")  # a story day restarts from its morning
			else:
				_new_battle()
		&"switch_battlefield":
			scenario = (scenario + 1) % 6
			_new_battle()
		&"toggle_debug":
			show_debug = not show_debug
		&"bug_report":
			_review.report(world, replay, _hud.options, PackedStringArray(["manual report"]))
		&"focus_selection":
			_focus_selection()
		&"open_bindings":
			_hud.bindings.open()
		&"open_guide":
			_hud.field_guide.toggle()
		&"tab_next":
			_hud.bar.cycle(1)
		&"tab_previous":
			_hud.bar.cycle(-1)
		_:
			_submit(_orders.action(world, selection.ids(), action, input.toggle_selection))


func _handle_pointer(action: StringName, input: BattleInput) -> void:
	var event := input.event
	var mouse := event as InputEventMouseButton
	var point := mouse.position if mouse != null else get_viewport().get_mouse_position()
	match action:
		&"zoom_in":
			_camera.zoom_at(point, 1.1)
		&"zoom_out":
			_camera.zoom_at(point, 1.0 / 1.1)
		&"select":
			_handle_selection(
				point,
				event.is_pressed(),
				mouse != null and mouse.double_click,
				input.toggle_selection
			)
		&"order":
			_handle_order(point, event.is_pressed(), input.toggle_selection)


func _handle_selection(
	viewport_point: Vector2, pressed: bool, double_click: bool, toggle: bool
) -> void:
	var viewport_to_battle := get_global_transform_with_canvas().affine_inverse()
	var point := viewport_to_battle * viewport_point
	if pressed and _siege_requests.place(world, point):
		_hud.sounds.build()
		return
	if pressed:
		dragging = true
		drag_start = point
		_touch.selection_start = viewport_point
		_double_click = double_click
	elif dragging:
		dragging = false
		var alpha := ticker.drawn_alpha
		if _touch.selection_start.distance_to(viewport_point) < CLICK_DISTANCE:
			var size := get_viewport_rect().size
			if not _story.open and _hud.wall_popup.try_open(world, point, viewport_point, size):
				return
			_hud.wall_popup.hide()
			var visible := viewport_to_battle * get_viewport_rect()
			selection.select_at(
				world.units, point, visible, BATTLE_PROJECTION, alpha, toggle, _double_click
			)
		else:
			var rect := Rect2(drag_start, point - drag_start).abs()
			selection.select_rect(world.units, rect, BATTLE_PROJECTION, alpha, toggle)


## A box whose release never reached the field (over a panel or the window edge) ends here.
func _finish_lost_drag() -> void:
	if dragging and not _touch.active() and not Input.is_action_pressed(&"select"):
		_handle_selection(get_viewport().get_mouse_position(), false, false, false)


func _handle_order(viewport_point: Vector2, pressed: bool, queued: bool) -> void:
	if _siege_requests.placing.active:
		_siege_requests.placing.cancel()  # a right click stops building
		return
	var projected := get_global_transform_with_canvas().affine_inverse() * viewport_point
	if scenario == 0 and _campaign.state.can_manage():
		if pressed:  # preparations: the right click posts the selected squads
			var point := BATTLE_PROJECTION.affine_inverse() * projected
			_campaign.post(world, selection.ids(), point)
		return
	if pressed:
		_gesture.press(BATTLE_PROJECTION.affine_inverse() * projected, viewport_point)
		return
	var alpha := ticker.drawn_alpha
	var command := _gesture.release(
		world, selection, _orders, projected, viewport_point, queued, alpha
	)
	if command != null:
		_submit(command)


## A truce order of the endless siege (EndlessPanel): dismiss goes to the selected squads.
func _on_endless_request(operation: EndlessCommand.Action, kind: StringName) -> void:
	var ids := selection.ids() if operation == EndlessCommand.Action.DISMISS else PackedInt32Array()
	_submit(EndlessCommand.create(world.tick + 1, operation, kind, ids))


func _submit(command: SimCommand) -> void:
	if not _battle_active():
		return
	if command != null and runner.queue_command(command):
		replay.record(command)
		_voice.acknowledge(command)
		_orders_given += 1
		if _scheduled_tick != command.tick:
			_scheduled_count = 0
			_scheduled_tick = command.tick
		_scheduled_count += 1


func _focus_selection() -> void:
	var squads := FormationPlan.collect(world, selection.ids())
	if not squads.is_empty():
		_center_map(FormationPlan.center_of(squads))


func _center_map(point: Vector2) -> void:
	_camera.center_on(BattleSpace.project(point))


func _update_hud() -> void:
	_hud.show_speed(ticker.time_scale)
	var queued := _scheduled_count if _scheduled_tick > world.tick else 0
	_hud.status.text = BattleHud.heading(
		BattleHud.TITLES[scenario], world, ticker, queued, last_tick_usec, show_debug
	)
	if not _review.notice.is_empty():
		_hud.status.text += "\n" + UiText.t(_review.notice)
	var defeat := scenario == 0 and _campaign.state.phase == CampaignState.Phase.DEFEAT
	var won := scenario == 0 and _campaign.state.phase == CampaignState.Phase.VICTORY
	var can_retry := scenario != 0 or not _campaign.state.has_trial(CampaignState.Trial.IRONMAN)
	var hidden := _story.open or _hud.menu.visible
	_hud.show_outcome(world, scenario == 0, defeat, hidden, can_retry, won)
