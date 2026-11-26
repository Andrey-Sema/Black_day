extends Node2D
## Placeholder battle sandbox: soldiers as circles, no art yet. Used to feel the simulation.

const DEPTH_SQUASH: float = 0.5  ## fake camera tilt: depth is drawn at half height
const BATTLE_PROJECTION := Transform2D(Vector2.RIGHT, Vector2(0.0, DEPTH_SQUASH), Vector2.ZERO)
const HEIGHT_SCALE: float = 0.8  ## how much projectile height lifts it on screen
const TEAM_COLORS: Array[Color] = [Color("3d6fd1"), Color("c8402c")]
const PLAYER_TEAM: int = 0
const FLASH_TIME: float = 0.35
const SMOKE_TIME: float = 1.2
const DRAW_LINE_DISTANCE: float = 20.0  ## viewport pixels
const CLICK_DISTANCE: float = 4.0  ## viewport pixels
const MAX_DRAWN_CORPSES: int = 400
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
## Debug builds check world invariants this often and save a bug report on the first failure.
const VALIDATE_PERIOD_TICKS: int = SimWorld.TICK_RATE
const ARMY_BLUE: Dictionary = {
	&"pikeman": 6, &"swordsman": 4, &"rondashier": 2, &"arquebusier": 6, &"gendarme": 6
}
const ARMY_RED: Dictionary = {
	&"halberdier": 5, &"militia": 8, &"crossbowman": 5, &"archer": 4, &"scout_rider": 6
}

var db: GameDB
var world: SimWorld
var runner: SimRunner
var ticks_to_run: int = 0
var last_validated_tick: int = 0
var ticker: FixedTicker = FixedTicker.new(SimWorld.TICK_RATE)
var selection := Selection.new(PLAYER_TEAM)
var effects: Array[Effect] = []
var drag_start: Vector2 = Vector2.ZERO
var dragging: bool = false
var show_debug: bool = true
var last_tick_usec: int = 0
var battle_seed: int = 1
var replay: Replay
var battle_logged: bool = false
var invariant_report_saved: bool = false
var data_error: String = ""

var _camera: BattleCamera
var _orders := BattleOrders.new()
var _hud := BattleHud.new()
var _order_dragging: bool = false
var _order_start_viewport: Vector2
var _order_start: Vector2
var _scheduled_count: int = 0
var _scheduled_tick: int = 0
var _screenshot_path: String = ""
var _pending_input: Array[BattleInput] = []
var _drag_start_viewport: Vector2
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


class Effect:
	extends RefCounted
	enum Kind { SMOKE, CHARGE, BRACED }
	var kind: Kind
	var pos: Vector2
	var ttl: float
	var life: float

	func _init(p_kind: Kind, p_pos: Vector2, p_life: float) -> void:
		kind = p_kind
		pos = p_pos
		ttl = p_life
		life = p_life


func _ready() -> void:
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
	add_child(_hud)
	_hud.action_requested.connect(_request_action)
	_hud.map_centered.connect(_center_map)
	_hud.build(input_config)
	if data_error != "":
		_hud.status.text = data_error
		set_process(false)
		return
	RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
	_new_battle()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.trim_prefix("--screenshot=")
			ticker.time_scale = 3.0


func _new_battle() -> void:
	if runner != null:
		runner.collect()
	battle_seed += 1
	replay = Replay.new()
	replay.setup_id = "sandbox_open_field"
	replay.rng_seed = battle_seed
	replay.setup = {
		"left": BattleSetup.army_to_json(ARMY_BLUE),
		"right": BattleSetup.army_to_json(ARMY_RED),
		"left_holds": true,
	}
	world = BattleSetup.from_replay(db, replay)
	runner = SimRunner.new(world)
	last_validated_tick = 0
	selection.clear()
	_orders.reset(world.bounds)
	dragging = false
	_order_dragging = false
	_scheduled_count = 0
	_scheduled_tick = 0
	effects.clear()
	battle_logged = false
	invariant_report_saved = false
	Log.info(
		"battle",
		(
			"new battle seed %d, %d vs %d soldiers"
			% [battle_seed, world.alive_count(0), world.alive_count(1)]
		)
	)


func _process(delta: float) -> void:
	# The previous background job has had a whole frame to run; join it, then read the world.
	_collect_effects(runner.collect())
	_check_world()
	selection.prune(world)
	_process_input()
	var over_interface := get_viewport().gui_get_hovered_control() != null
	if not _hud.bindings.visible:
		_camera.pan(delta, not over_interface)
	var ids := selection.ids()
	_orders.sync_selection(ids)
	_hud.panel.update_selection(FormationPlan.collect(world, ids), _orders)
	_hud.minimap.update_map(
		world.bounds, world.squads, BATTLE_PROJECTION.affine_inverse() * _camera.visible_area(), ids
	)
	ticks_to_run = ticker.advance(delta)
	if runner.last_tick_count > 0:
		last_tick_usec = runner.last_job_usec / runner.last_tick_count
	for effect in effects:
		if not ticker.paused:
			effect.ttl -= delta * ticker.time_scale
	effects = effects.filter(func(e: Effect) -> bool: return e.ttl > 0.0)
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


## Forwards sim diagnostics to the log, checks invariants (debug builds), logs the result.
func _check_world() -> void:
	for message in runner.drain_diagnostics():
		Log.warn("sim", message)
	if OS.is_debug_build() and world.tick - last_validated_tick >= VALIDATE_PERIOD_TICKS:
		last_validated_tick = world.tick
		var problems := world.validate()
		if not problems.is_empty() and not invariant_report_saved:
			invariant_report_saved = true
			Log.error("sim", "invariants broken: %s" % "; ".join(problems.slice(0, 5)))
			_save_bug_report(problems)
	var winner := world.get_winner()
	if winner != SimWorld.NO_WINNER and not battle_logged:
		battle_logged = true
		Log.info(
			"battle",
			(
				"seed %d finished at tick %d: winner %d, survivors %d/%d"
				% [world.rng_seed, world.tick, winner, world.alive_count(0), world.alive_count(1)]
			)
		)


func _save_bug_report(problems: PackedStringArray) -> void:
	var path := BugReport.save(replay, world.tick, problems, Log.log_path)
	if path != "":
		Log.info("report", "bug report saved: %s" % ProjectSettings.globalize_path(path))


func _collect_effects(events: Array[SimEvent]) -> void:
	for event in events:
		match event.type:
			SimEvent.Type.FIRE:
				if world.get_unit(event.source_id) != null:
					var shooter := world.get_unit(event.source_id)
					if shooter.def.projectile == UnitDef.Projectile.BULLET:
						effects.append(Effect.new(Effect.Kind.SMOKE, event.from, SMOKE_TIME))
			SimEvent.Type.CHARGE:
				effects.append(Effect.new(Effect.Kind.CHARGE, event.to, FLASH_TIME))
			SimEvent.Type.BRACED:
				effects.append(Effect.new(Effect.Kind.BRACED, event.to, FLASH_TIME))


func _draw() -> void:
	if world == null:
		return
	var field := world.bounds
	draw_rect(Rect2(_to_screen(field.position), _to_screen(field.size)), Color("4d5a33"))
	_draw_corpses()
	_draw_units()
	_draw_projectiles()
	_draw_effects()
	_draw_order_preview()
	if dragging:
		var now := get_local_mouse_position()
		draw_rect(Rect2(drag_start, now - drag_start).abs(), Color(1, 1, 0.3, 0.9), false, 2.0)


func _draw_corpses() -> void:
	var start := maxi(0, world.corpses.size() - MAX_DRAWN_CORPSES)
	for i in range(start, world.corpses.size()):
		var corpse := world.corpses[i]
		var color := TEAM_COLORS[corpse.team % TEAM_COLORS.size()].darkened(0.6)
		var p := _to_screen(corpse.pos)
		draw_line(p - Vector2(5, 3), p + Vector2(5, 3), color, 2.0)
		draw_line(p - Vector2(5, -3), p + Vector2(5, -3), color, 2.0)


func _draw_units() -> void:
	var alpha := ticker.get_alpha()
	var order := world.units.duplicate()
	order.sort_custom(func(a: SimUnit, b: SimUnit) -> bool: return a.pos.y < b.pos.y)
	for unit: SimUnit in order:
		var pos := _to_screen(unit.prev_pos.lerp(unit.pos, alpha))
		var color := TEAM_COLORS[unit.team % TEAM_COLORS.size()]
		if unit.def.has_tag(&"cavalry"):
			color = color.lightened(0.25)
		draw_circle(pos, unit.def.radius, color)
		var outline := Color(0, 0, 0, 0.6)
		if unit.state == SimUnit.State.BRACING:
			outline = Color.WHITE
		draw_arc(pos, unit.def.radius, 0.0, TAU, 16, outline, 1.5)
		if unit.def.is_ranged():
			var reload := 1.0 - float(unit.cooldown_ticks) / float(unit.def.attack_interval_ticks)
			draw_circle(pos, unit.def.radius * 0.35, Color.WHITE.lerp(Color.BLACK, 1.0 - reload))
		if unit.def.has_tag(&"polearm"):
			var squad := world.get_squad(unit.squad_id)
			var tip := _to_screen(unit.pos + squad.facing * (unit.def.radius + 16.0))
			draw_line(pos, tip, Color("d9c9a3"), 2.0)
		if selection.has(unit.squad_id):
			draw_arc(pos, unit.def.radius + 4.0, 0.0, TAU, 20, Color.YELLOW, 2.0)
		if unit.hp < unit.def.max_hp:
			var ratio := float(unit.hp) / float(unit.def.max_hp)
			var bar := Vector2(unit.def.radius * 2.0, 3.0)
			var top_left := pos + Vector2(-unit.def.radius, -unit.def.radius - 7.0)
			draw_rect(Rect2(top_left, bar), Color(0, 0, 0, 0.7))
			draw_rect(Rect2(top_left, Vector2(bar.x * ratio, bar.y)), Color("6fd16a"))


func _draw_projectiles() -> void:
	var t := float(world.tick) + ticker.get_alpha()
	for projectile in world.projectiles.active:
		var ground := projectile.position_at(t)
		var lift := Vector2(0, -projectile.height_at(t) * HEIGHT_SCALE)
		var head := _to_screen(ground) + lift
		var prev_ground := projectile.position_at(t - 0.6)
		var prev_lift := Vector2(0, -projectile.height_at(t - 0.6) * HEIGHT_SCALE)
		var tail := _to_screen(prev_ground) + prev_lift
		match projectile.kind:
			UnitDef.Projectile.BULLET:
				draw_line(tail, head, Color(1, 0.95, 0.7, 0.9), 1.5)
			_:
				var dir := (head - tail).normalized() * 12.0
				draw_line(head - dir, head, Color("3a2a1a"), 2.0)


func _draw_effects() -> void:
	for effect in effects:
		var k := 1.0 - effect.ttl / effect.life
		var p := _to_screen(effect.pos)
		match effect.kind:
			Effect.Kind.SMOKE:
				draw_circle(
					p + Vector2(10, -12 - 10 * k),
					6.0 + 14.0 * k,
					Color(0.9, 0.9, 0.9, 0.5 * (1 - k))
				)
			Effect.Kind.CHARGE:
				draw_arc(p, 10.0 + 25.0 * k, 0.0, TAU, 24, Color(1, 0.8, 0.2, 1 - k), 3.0)
			Effect.Kind.BRACED:
				draw_arc(p, 10.0 + 25.0 * k, 0.0, TAU, 24, Color(1, 1, 1, 1 - k), 3.0)


func _unhandled_input(event: InputEvent) -> void:
	if runner == null or event.is_echo() or _hud.bindings.visible:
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


func _process_input() -> void:
	for input in _pending_input:
		var action := _input_action(input.event)
		if action in [&"select", &"order", &"zoom_in", &"zoom_out"]:
			_handle_pointer(action, input)
		elif action != &"":
			_handle_shortcut(action, input)
	_pending_input.clear()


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
		&"toggle_debug":
			show_debug = not show_debug
		&"bug_report":
			_save_bug_report(PackedStringArray(["manual report"]))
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
		_drag_start_viewport = viewport_point
		_double_click = double_click
	elif dragging:
		dragging = false
		var alpha := ticker.get_alpha()
		if _drag_start_viewport.distance_to(viewport_point) < CLICK_DISTANCE:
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
	var enemy := Selection.unit_at(world.units, projected, BATTLE_PROJECTION, ticker.get_alpha(), 1)
	var target_id := enemy.squad_id if enemy != null else -1
	_submit(_orders.click(world, ids, point, target_id, queued))


func _submit(command: SimCommand) -> void:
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
	var text := (
		"BLACK DAY — sandbox   blue %d  vs  red %d" % [world.alive_count(0), world.alive_count(1)]
	)
	if ticker.paused:
		text += (
			"   [PAUSE]"
			if _scheduled_tick <= world.tick
			else "   [PAUSE · %d orders ready]" % _scheduled_count
		)
	var winner := world.get_winner()
	if winner != SimWorld.NO_WINNER:
		text += (
			"   %s · restart [%s]"
			% [
				"DRAW" if winner == SimWorld.DRAW else "WINNER: team %d" % winner,
				InputConfig.shortcut(&"restart_battle")
			]
		)
	if show_debug:
		text += (
			"\ntick %d  x%.0f  sim %.2f ms/tick  fps %d  seed %d  squads %d  arrows %d"
			% [
				world.tick,
				ticker.time_scale,
				last_tick_usec / 1000.0,
				Engine.get_frames_per_second(),
				world.rng_seed,
				world.squads.size(),
				world.projectiles.active.size()
			]
		)
	if _orders.armed_action != &"":
		text += (
			"\n%s · choose a point with %s"
			% [InputConfig.ACTIONS[_orders.armed_action], InputConfig.shortcut(&"order")]
		)
	else:
		text += (
			"\n%s: select · %s: move / attack · drag: line · %s: queue"
			% [
				InputConfig.shortcut(&"select"),
				InputConfig.shortcut(&"order"),
				InputConfig.shortcut(&"add_to_selection")
			]
		)
	_hud.status.text = text


## Dev helper: `godot -- --screenshot=/path.png` saves a frame mid-battle and quits.
func _maybe_screenshot() -> void:
	if _screenshot_path.is_empty():
		return
	if world.tick >= SimWorld.TICK_RATE * 26:
		get_viewport().get_texture().get_image().save_png(_screenshot_path)
		get_tree().quit()


func _to_screen(world_pos: Vector2) -> Vector2:
	return BATTLE_PROJECTION * world_pos


func _to_world(screen_pos: Vector2) -> Vector2:
	return BATTLE_PROJECTION.affine_inverse() * screen_pos
