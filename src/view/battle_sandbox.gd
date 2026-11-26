extends Node2D
## Runs the campaign and sandbox battles through the fixed-tick simulation.

const BATTLE_PROJECTION := BattleSpace.PROJECTION
const PLAYER_TEAM: int = 0
const DRAW_LINE_DISTANCE: float = 20.0  ## viewport pixels
const CLICK_DISTANCE: float = 4.0  ## viewport pixels
const GROUP_ACTIONS: Array[StringName] = [
	&"group_1",
	&"group_2",
	&"group_3",
	&"group_4",
	&"group_5",
	&"group_6",
	&"group_7",
	&"group_8",
	&"group_9",
]
const SPEED_ACTIONS: Array[StringName] = [&"speed_1", &"speed_2", &"speed_3"]

var db: GameDB
var scenario: int = 0
var world: SimWorld
var runner: SimRunner
var ticks_to_run: int = 0
var ticker: FixedTicker = FixedTicker.new(SimWorld.TICK_RATE)
var selection := Selection.new(PLAYER_TEAM)
var drag_start: Vector2 = Vector2.ZERO
var dragging: bool = false
var show_debug: bool = OS.is_debug_build()
var last_tick_usec: int = 0
var battle_seed: int = 1
var replay: Replay
var data_error: String = ""

var _camera: BattleCamera
var _orders := BattleOrders.new()
var _hud := BattleHud.new()
var _campaign := CampaignFlow.new()
var _story := StoryFlow.new()
var _review := BattleReview.new()
var _touch := TouchGesture.new()
var _pending_endless: bool = false
var _soldiers := SoldierArt.new()
var _ground := StonewatchGround.new()
var _feedback := BattleFeedback.new()
var _order_dragging: bool = false
var _order_start_viewport: Vector2
var _order_start: Vector2
var _scheduled_count: int = 0
var _scheduled_tick: int = 0
var _screenshot_path: String = ""
var _pending_input: Array[BattleInput] = []
var _pending_hero: bool = false
var _pending_siege: Array[SiegeCommand] = []
var _double_click: bool = false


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
	_camera.field = BATTLE_PROJECTION * BattleSetup.FIELD
	_camera.position = _camera.field.get_center()
	_camera.zoom = Vector2(0.6, 0.6)
	add_child(_camera)
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	add_child(_ground)
	add_child(_soldiers)
	add_child(_feedback)
	add_child(_hud)
	_hud.action_requested.connect(_request_action)
	_hud.map_centered.connect(_center_map)
	_hud.build(input_config)
	_hud.siege_panel.order_requested.connect(_request_siege)
	_hud.campaign_panel.requested.connect(_campaign.receive)
	_hud.story.requested.connect(_story.request)
	_hud.story.endless_requested.connect(func() -> void: _pending_endless = true)
	_hud.options_popup.changed.connect(_apply_preferences)
	_story.options = _hud.options
	_hud.panel.hero_requested.connect(func() -> void: _pending_hero = true)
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
	_story.bind(db)
	_story.open = _screenshot_path.is_empty()
	_new_battle()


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
	world = BattleSetup.from_replay(db, replay)
	selection = Selection.new(1 if world.attacker_controlled else PLAYER_TEAM)
	_hud.siege_panel.bind_scenario(null if world.attacker_controlled else world.siege)
	_pending_siege.clear()
	runner = SimRunner.new(world)
	_orders.reset(world.bounds)
	if world.siege != null:
		var wall := world.siege.fortress
		_orders.rally = wall.face(wall.segments[wall.gate_index], 0, 165.0)
		_camera.zoom = Vector2(0.84, 0.84)
		_camera.center_on(BattleSpace.project(Vector2(wall.x + 180.0, world.bounds.get_center().y)))
	else:
		_camera.zoom = Vector2(0.6, 0.6)
		_camera.center_on(_camera.field.get_center())
	dragging = false
	_order_dragging = false
	_scheduled_count = 0
	_scheduled_tick = 0
	_review.reset()
	_feedback.reset()
	_soldiers.reset()
	_apply_preferences()
	if _battle_active():
		Log.info("battle", "new battle seed %d" % world.rng_seed)


func _process(delta: float) -> void:
	# The previous background job has had a whole frame to run; join it, then read the world.
	var messages := runner.collect()
	_soldiers.events(messages, world.tick)
	_feedback.events(messages, _camera.position)
	_review.update(runner, replay, _hud.options, _battle_active())
	selection.prune(world)
	_process_input()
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
	_hud.panel.update_selection(squads, _orders, world.tick)
	if _pending_hero:
		_pending_hero = false
		if squads.size() == 1:
			_submit(HeroCommand.create(world.tick + 1, squads[0].id))
	var management := scenario == 0 and _campaign.state.can_manage()
	if not world.attacker_controlled:
		_hud.siege_panel.update_scenario(world, squads, management)
	_hud.tutorial.update_lesson(_campaign.state if scenario == 0 else null)
	if scenario == 0:
		_hud.campaign_panel.update_state(_campaign.state, world, _campaign.notice)
	_hud.minimap.update_map(
		world.bounds,
		world.squads,
		BATTLE_PROJECTION.affine_inverse() * _camera.visible_area(),
		ids,
		world.siege
	)
	ticks_to_run = ticker.advance(delta) if _battle_active() else 0
	if runner.last_tick_count > 0:
		last_tick_usec = runner.last_job_usec / runner.last_tick_count
	_ground.render(_camera.visible_area(), world.bounds, world.siege)
	_soldiers.render(world, ticker.get_alpha(), _camera.visible_area())
	_feedback.update(world, selection, ticker, _camera, delta)
	_hud.captions.text = tr(_feedback.subtitle) if _hud.options.captions and not _story.open else ""
	_update_hud()
	queue_redraw()
	_maybe_screenshot()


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
	_story.dirty = true


func _draw() -> void:
	if world == null:
		return
	BattleLandscape.paint_scene(self, _camera.visible_area(), world, _soldiers.palette_pair)
	if world.commander != null and world.tick < world.commander.smoke_until:
		var point := _to_screen(world.commander.smoke)
		draw_set_transform(point, 0.0, BattleSpace.PROJECTION.get_scale())
		draw_circle(Vector2.ZERO, AssaultDirector.SMOKE_RADIUS, Color(0.66, 0.67, 0.65, 0.36))
		draw_set_transform(Vector2.ZERO)
	_draw_order_preview()
	if dragging:
		var now := get_local_mouse_position()
		draw_rect(Rect2(drag_start, now - drag_start).abs(), Color(1, 1, 0.3, 0.9), false, 2.0)


func _unhandled_input(event: InputEvent) -> void:
	if runner == null or event.is_echo() or _hud.bindings.visible or _story.open:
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


func _request_siege(operation: SiegeCommand.Action, target: int, profile: StringName) -> void:
	_pending_siege.append(SiegeCommand.create(0, operation, target, selection.ids(), profile))


func _process_siege_requests() -> void:
	for command in _pending_siege:
		command.tick = world.tick + 1
		if scenario == 0 and _campaign.state.can_manage():
			_campaign.notice = CampaignFort.change(
				_campaign.state, db, command.operation, command.target, command.profile
			)
		else:
			_submit(command)
	var update_fort := (
		scenario == 0 and _campaign.state.can_manage() and not _pending_siege.is_empty()
	)
	_pending_siege.clear()
	if update_fort:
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
			world.units, point, BATTLE_PROJECTION, ticker.get_alpha(), team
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
	if _order_dragging and event.is_action_released(&"order"):
		return &"order"
	return &""


func _handle_shortcut(action: StringName, input: BattleInput) -> void:
	var speed := SPEED_ACTIONS.find(action)
	if speed >= 0:
		ticker.time_scale = float(speed + 1)
		return
	var group := GROUP_ACTIONS.find(action) + 1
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
	if pressed:
		dragging = true
		drag_start = point
		_touch.selection_start = viewport_point
		_double_click = double_click
	elif dragging:
		dragging = false
		var alpha := ticker.get_alpha()
		if _touch.selection_start.distance_to(viewport_point) < CLICK_DISTANCE:
			var visible := viewport_to_battle * get_viewport_rect()
			selection.select_at(
				world.units, point, visible, BATTLE_PROJECTION, alpha, toggle, _double_click
			)
		else:
			var rect := Rect2(drag_start, point - drag_start).abs()
			selection.select_rect(world.units, rect, BATTLE_PROJECTION, alpha, toggle)


func _handle_order(viewport_point: Vector2, pressed: bool, queued: bool) -> void:
	var projected := get_global_transform_with_canvas().affine_inverse() * viewport_point
	var point := _to_world(projected)
	if pressed:
		_order_dragging = true
		_order_start = point
		_order_start_viewport = viewport_point
		return
	if not _order_dragging:
		return
	_order_dragging = false
	var ids := selection.ids()
	if (
		_orders.armed_action == &""
		and not ids.is_empty()
		and _order_start_viewport.distance_to(viewport_point) >= DRAW_LINE_DISTANCE
	):
		_submit(FormLineCommand.create(world.tick + 1, ids, _order_start, point, queued))
		return
	if (
		world.siege != null
		and not world.attacker_controlled
		and _orders.armed_action == &""
		and not ids.is_empty()
	):
		var siege_order := _siege_pointer_order(projected, ids)
		if siege_order != null:
			_submit(siege_order)
			return
	var enemy := Selection.unit_at(
		world.units,
		projected,
		BATTLE_PROJECTION,
		ticker.get_alpha(),
		0 if world.attacker_controlled else 1
	)
	var target_id := enemy.squad_id if enemy != null else -1
	_submit(_orders.click(world, ids, point, target_id, queued))


func _siege_pointer_order(point: Vector2, ids: PackedInt32Array) -> SiegeCommand:
	var device := SiegeView.pick_machine(world.siege, point)
	if device >= 0:
		return SiegeCommand.create(world.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, device, ids)
	var section := SiegeView.pick_wall(world.siege, point)
	if section >= 0:
		return SiegeCommand.create(world.tick + 1, SiegeCommand.Action.MOUNT, section, ids)
	return null


func _submit(command: SimCommand) -> void:
	if not _battle_active():
		return
	if command != null and runner.queue_command(command):
		replay.record(command)
		if _scheduled_tick != command.tick:
			_scheduled_count = 0
			_scheduled_tick = command.tick
		_scheduled_count += 1


func _draw_order_preview() -> void:
	var rally := _to_screen(_orders.rally)
	var rally_color := Color("90b8e4")
	draw_line(rally, rally + Vector2(0, -24), rally_color, 2.0)
	draw_colored_polygon(
		PackedVector2Array(
			[rally + Vector2(0, -24), rally + Vector2(12, -21), rally + Vector2(0, -17)]
		),
		rally_color
	)
	if not _order_dragging or _orders.armed_action != &"":
		return
	if _order_start_viewport.distance_to(get_viewport().get_mouse_position()) < DRAW_LINE_DISTANCE:
		return
	var endpoint := _to_world(get_local_mouse_position())
	var ids := selection.ids()
	if ids.is_empty():
		return
	var plan := FormationPlan.drawn_line(
		world, ids, _order_start, endpoint, Input.is_action_pressed(&"add_to_selection")
	)
	var tint := Color(0.95, 0.86, 0.46, 0.9)
	draw_line(_to_screen(_order_start), _to_screen(endpoint), tint, 2.0)
	for placement in plan:
		var lateral := (
			Vector2(-placement.facing.y, placement.facing.x) * placement.squad.width() * 0.5
		)
		var pos := _to_screen(placement.point)
		draw_line(
			_to_screen(placement.point - lateral), _to_screen(placement.point + lateral), tint, 4.0
		)
		draw_line(pos, _to_screen(placement.point + placement.facing * 28.0), tint, 3.0)


func _focus_selection() -> void:
	var squads := FormationPlan.collect(world, selection.ids())
	if not squads.is_empty():
		_center_map(FormationPlan.center_of(squads))


func _center_map(point: Vector2) -> void:
	_camera.center_on(_to_screen(point))


func _update_hud() -> void:
	var title: String = [
		"siege campaign",
		"adaptive siege",
		"scripted siege",
		"open field",
		"endless siege",
		"assault practice"
	][scenario]
	var queued := _scheduled_count if _scheduled_tick > world.tick else 0
	_hud.status.text = BattleHud.heading(title, world, ticker, queued, last_tick_usec, show_debug)
	if not _review.notice.is_empty():
		_hud.status.text += "\n" + tr(_review.notice)


## Dev helper: `godot -- --screenshot=/path.png` saves a frame mid-battle and quits.
func _maybe_screenshot() -> void:
	if not _screenshot_path.is_empty() and world.tick >= SimWorld.TICK_RATE * 26:
		get_viewport().get_texture().get_image().save_png(_screenshot_path)
		get_tree().quit()


func _battle_active() -> bool:
	return (
		not _story.open
		and (
			scenario != 0
			or _campaign.state.phase in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
		)
	)


func _to_screen(world_pos: Vector2) -> Vector2:
	return BATTLE_PROJECTION * world_pos


func _to_world(screen_pos: Vector2) -> Vector2:
	return BATTLE_PROJECTION.affine_inverse() * screen_pos
