class_name BattleSandboxInput
extends RefCounted
## Queues battlefield input while the runner owns the world and handles it after collection.

const BATTLE_PROJECTION := BattleSpace.PROJECTION
const PLAYER_TEAM: int = 0
const CLICK_DISTANCE: float = 4.0  ## viewport pixels
const SPEED_ACTIONS: Array[StringName] = [&"speed_1", &"speed_2", &"speed_3"]

var show_debug: bool = OS.is_debug_build()

var _battle: BattleSession
var _orders: BattleOrders
var _siege_requests: SiegeRequests
var _drag_start: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _touch := TouchGesture.new()
var _gesture := OrderGesture.new()
var _pending_input: Array[BattleInput] = []
var _double_click: bool = false


## Captures modifiers and time when the event arrives, before it waits in the queue.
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


func _init(battle: BattleSession, orders: BattleOrders, siege_requests: SiegeRequests) -> void:
	_battle = battle
	_orders = orders
	_siege_requests = siege_requests


func reset_gestures() -> void:
	_dragging = false
	_gesture.cancel()


func is_dragging() -> bool:
	return _dragging or _gesture.active


func draw_preview() -> void:
	_gesture.draw_preview(
		_battle,
		_battle.world,
		_battle.selection,
		_orders,
		_battle.get_local_mouse_position(),
		_battle.get_viewport().get_mouse_position(),
		Input.is_action_pressed(&"add_to_selection")
	)
	if _dragging:
		var now := _battle.get_local_mouse_position()
		_battle.draw_rect(
			Rect2(_drag_start, now - _drag_start).abs(), Color(1, 1, 0.3, 0.9), false, 2.0
		)


func receive(event: InputEvent) -> void:
	var hud := _battle._hud
	if _battle.runner == null or event.is_echo() or hud.bindings.visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		reset_gestures()
		if hud.engines.aiming or hud.engines.camp_armed():
			hud.engines.cancel_aim()
			hud.engines.cancel_camp()
			_battle.get_viewport().set_input_as_handled()
			return
		# Menus handle cancel immediately without accessing the simulation.
		hud.cancel(not _battle._story.open, _battle._can_continue())
		_battle.get_viewport().set_input_as_handled()
		return
	if _battle._story.open or hud.menu.visible:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_pending_input.append(BattleInput.new(event))
		return
	if hud.touch.visible and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	# Input can arrive while the background job owns the world.
	if (
		event.is_pressed()
		or event.is_action_released(&"select")
		or event.is_action_released(&"order")
	):
		if not event is InputEventMouseMotion:
			_pending_input.append(BattleInput.new(event))


func request_action(action: StringName) -> void:
	if _battle.runner == null:
		return
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_pending_input.append(BattleInput.new(event))


## Run after the battle collects its background ticks.
func flush() -> void:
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
	_finish_lost_drag()


func _handle_touch(event: InputEvent) -> void:
	var kind := _touch.feed(event)
	if kind == TouchGesture.Kind.CAMERA:
		var camera := _battle._camera
		camera.zoom_at(_touch.end, _touch.zoom)
		camera.center_on(camera.position - _touch.pan / camera.zoom)
	elif kind == TouchGesture.Kind.DRAG and _battle._hud.touch.formation_orders:
		_handle_order(_touch.start, true, false)
		_handle_order(_touch.end, false, false)
	elif kind in [TouchGesture.Kind.TAP, TouchGesture.Kind.DRAG]:
		var point := _battle.get_global_transform_with_canvas().affine_inverse() * _touch.end
		if kind == TouchGesture.Kind.TAP and _handle_engine_click(point):
			return
		var team := 1 if _battle.world.attacker_controlled else PLAYER_TEAM
		var own := Selection.unit_at(
			_battle.world.units, point, BATTLE_PROJECTION, _battle.ticker.drawn_alpha, team, true
		)
		if (
			kind == TouchGesture.Kind.TAP
			and not _siege_requests.placing.active
			and _open_tower(point)
		):
			return
		if kind == TouchGesture.Kind.TAP and own == null and not _battle.selection.ids().is_empty():
			_handle_order(_touch.end, true, false)
			_handle_order(_touch.end, false, false)
		else:
			_handle_selection(_touch.start, true, false, false)
			_handle_selection(_touch.end, false, false, false)


func _input_action(event: InputEvent) -> StringName:
	if event.is_pressed():
		return InputConfig.action_pressed(event)
	if _dragging and event.is_action_released(&"select"):
		return &"select"
	if _gesture.active and event.is_action_released(&"order"):
		return &"order"
	return &""


func _handle_shortcut(action: StringName, input: BattleInput) -> void:
	var speed := SPEED_ACTIONS.find(action)
	if speed >= 0:
		_battle.ticker.time_scale = float(speed + 1)
		return
	var label := String(action)
	if label.begins_with("formation_"):
		_battle._hud.formations += 1  # the tutorial's formation step
	var group := label.trim_prefix("group_").to_int() if label.begins_with("group_") else 0
	if group > 0:
		if input.assign_group:
			_battle.selection.assign_group(group)
		elif (
			input.event.is_action_pressed(action, false, true)
			and _battle.selection.recall_group(group, input.received_at)
		):
			_focus_selection()
		return
	match action:
		&"pause":
			_battle.ticker.paused = not _battle.ticker.paused
		&"restart_battle":
			var campaign := _battle._campaign
			var retry := _battle.scenario == 0 and not campaign.retry.is_empty()
			if retry and campaign.state.phase != CampaignState.Phase.VICTORY:
				campaign.receive("retry", "")  # a story day restarts from its morning
			else:
				_battle._new_battle()
		&"switch_battlefield":
			_battle.scenario = (_battle.scenario + 1) % 6
			_battle._new_battle()
		&"toggle_debug":
			show_debug = not show_debug
		&"bug_report":
			_battle._review.report(
				_battle.world,
				_battle.replay,
				_battle._hud.options,
				PackedStringArray(["manual report"])
			)
		&"focus_selection":
			_focus_selection()
		&"open_bindings":
			_battle._hud.bindings.open()
		&"open_guide":
			_battle._hud.field_guide.toggle()
		&"tab_next":
			_battle._hud.bar.cycle(1)
		&"tab_previous":
			_battle._hud.bar.cycle(-1)
		_:
			var command := _orders.action(
				_battle.world, _battle.selection.ids(), action, input.toggle_selection
			)
			_battle._submit(command)


func _handle_pointer(action: StringName, input: BattleInput) -> void:
	var event := input.event
	var mouse := event as InputEventMouseButton
	var point := mouse.position if mouse != null else _battle.get_viewport().get_mouse_position()
	match action:
		&"zoom_in":
			_battle._camera.zoom_at(point, 1.1)
		&"zoom_out":
			_battle._camera.zoom_at(point, 1.0 / 1.1)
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
	var viewport_to_battle := _battle.get_global_transform_with_canvas().affine_inverse()
	var point := viewport_to_battle * viewport_point
	if pressed and _siege_requests.place(_battle.world, point):
		_battle._hud.tower_popup.hide()
		_battle._hud.sounds.build()
		return
	if pressed:
		_dragging = true
		_drag_start = point
		_touch.selection_start = viewport_point
		_double_click = double_click
	elif _dragging:
		_dragging = false
		var alpha := _battle.ticker.drawn_alpha
		var units := _battle.world.units
		if _touch.selection_start.distance_to(viewport_point) < CLICK_DISTANCE:
			if _handle_engine_click(point):
				return
			var size := _battle.get_viewport_rect().size
			var popup := _battle._hud.wall_popup
			if _open_tower(point):
				return
			_battle._hud.tower_popup.hide()
			var building_popup := _battle._hud.building_popup
			if (
				not _battle._story.open
				and _battle.scenario == 0
				and building_popup.try_open(
					_battle.world, point, viewport_point, size, _battle._courtyard_plots()
				)
			):
				popup.hide()
				if building_popup.kind == "barracks" and _battle._campaign.state.can_manage():
					_battle._hud.show_recruitment()
				return
			building_popup.hide()
			if (
				not _battle._story.open
				and popup.try_open(_battle.world, point, viewport_point, size)
			):
				return
			popup.hide()
			_startle(point)
			var visible := viewport_to_battle * _battle.get_viewport_rect()
			_battle.selection.select_at(
				units, point, visible, BATTLE_PROJECTION, alpha, toggle, _double_click
			)
		else:
			_battle._hud.tower_popup.hide()
			_battle._hud.building_popup.hide()
			var rect := Rect2(_drag_start, point - _drag_start).abs()
			_battle.selection.select_rect(units, rect, BATTLE_PROJECTION, alpha, toggle)


## A click past the edge of the field scares the herds and birds of the countryside there.
func _startle(point: Vector2) -> void:
	var field := BATTLE_PROJECTION * _battle.world.bounds
	if not field.has_point(point) and _battle._poke_countryside(point):
		_battle._hud.sounds.flutter()


func _handle_engine_click(point: Vector2) -> bool:
	var panel := _battle._hud.engines
	if not panel.visible or _battle.world.assault_player == null:
		return false
	var siege := _battle.world.siege
	if panel.place_camp(_battle.world, point):
		return true
	if panel.target_at(siege, point):
		return true
	if not panel._combat.visible:
		return false
	var engine := SiegeView.pick_machine(siege, point)
	return engine >= 0 and panel.select_engine(engine)


func _open_tower(point: Vector2) -> bool:
	var hud := _battle._hud
	if not hud.tower_popup.try_open(_battle.world, point, _battle.ticker.drawn_alpha):
		return false
	hud.wall_popup.hide()
	hud.building_popup.hide()
	return true


## A box whose release never reached the field (over a panel or the window edge) ends here.
func _finish_lost_drag() -> void:
	if _gesture.active and not Input.is_action_pressed(&"order"):
		_gesture.cancel()
	if _dragging and not _touch.active() and not Input.is_action_pressed(&"select"):
		_handle_selection(_battle.get_viewport().get_mouse_position(), false, false, false)


func _handle_order(viewport_point: Vector2, pressed: bool, queued: bool) -> void:
	if pressed:
		_battle._hud.tower_popup.hide()
	if _siege_requests.placing.active:
		_siege_requests.placing.cancel()  # a right click stops building
		return
	var projected := _battle.get_global_transform_with_canvas().affine_inverse() * viewport_point
	var engines := _battle._hud.engines
	if engines.visible and engines.camp_armed():
		if pressed:
			engines.cancel_camp()
		return
	if engines.visible and engines.aiming and _battle.world.assault_player != null:
		if pressed:
			engines.target_at(_battle.world.siege, projected)
		return
	if _battle.scenario == 0 and _battle._campaign.state.can_manage():
		if pressed:  # preparations: the right click posts the selected squads
			var point := BATTLE_PROJECTION.affine_inverse() * projected
			var siege := _battle.world.siege
			var index := SiegeView.pick_wall(siege, projected)
			if index >= 0:
				point = siege.fortress.center(siege.fortress.segment(index))
			_battle._campaign.post(_battle.world, _battle.selection.ids(), point)
		return
	if pressed:
		_gesture.press(BATTLE_PROJECTION.affine_inverse() * projected, viewport_point)
		return
	var alpha := _battle.ticker.drawn_alpha
	var command := _gesture.release(
		_battle.world, _battle.selection, _orders, projected, viewport_point, queued, alpha
	)
	if command != null:
		_battle._submit(command)


func _focus_selection() -> void:
	var squads := FormationPlan.collect(_battle.world, _battle.selection.ids())
	if not squads.is_empty():
		_battle._camera.center_on(BattleSpace.project(FormationPlan.center_of(squads)))
