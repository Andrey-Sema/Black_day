extends Node2D
## Placeholder battle sandbox: soldiers as circles, no art yet. Used to feel the simulation.

const DEPTH_SQUASH: float = 0.5  ## fake camera tilt: depth is drawn at half height
const BATTLE_PROJECTION := Transform2D(Vector2.RIGHT, Vector2(0.0, DEPTH_SQUASH), Vector2.ZERO)
const HEIGHT_SCALE: float = 0.8  ## how much projectile height lifts it on screen
const TEAM_COLORS: Array[Color] = [Color("3d6fd1"), Color("c8402c")]
const PLAYER_TEAM: int = 0
const FLASH_TIME: float = 0.35
const SMOKE_TIME: float = 1.2
const PAN_SPEED: float = 900.0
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
const ARMY_BLUE: Dictionary = {&"pikeman": 6, &"swordsman": 4, &"arquebusier": 6, &"gendarme": 6}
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

var _camera: Camera2D
var _hud: Label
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
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		data_error = "DATA ERRORS — fix data/units.csv:\n" + "\n".join(db.load_errors)
		Log.error("data", data_error)
	_camera = Camera2D.new()
	_camera.position = Vector2(BattleSetup.FIELD.get_center().x, 160.0)
	_camera.zoom = Vector2(0.6, 0.6)
	add_child(_camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 20)
	layer.add_child(_hud)
	if data_error != "":
		_hud.text = data_error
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
	dragging = false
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
	_pan_camera(delta)
	ticks_to_run = ticker.advance(delta)
	if runner.last_tick_count > 0:
		last_tick_usec = runner.last_job_usec / runner.last_tick_count
	for effect in effects:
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
	var field := BattleSetup.FIELD
	draw_rect(Rect2(_to_screen(field.position), _to_screen(field.size)), Color("4d5a33"))
	_draw_corpses()
	_draw_units()
	_draw_projectiles()
	_draw_effects()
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
	if runner == null or event.is_echo():
		return
	# Input can arrive while the background job owns the world.
	if event.is_pressed() or event.is_action_released(&"select"):
		if not event is InputEventMouseMotion:
			_pending_input.append(BattleInput.new(event))


func _process_input() -> void:
	for input in _pending_input:
		var mouse := input.event as InputEventMouseButton
		if mouse != null:
			_handle_mouse(mouse, input.toggle_selection)
		else:
			_handle_shortcut(input)
	_pending_input.clear()


func _handle_shortcut(input: BattleInput) -> void:
	var event := input.event
	for i in SPEED_ACTIONS.size():
		if event.is_action_pressed(SPEED_ACTIONS[i], false, true):
			ticker.time_scale = float(i + 1)
			return
	for i in GROUP_ACTIONS.size():
		if event.is_action_pressed(GROUP_ACTIONS[i], false, not input.assign_group):
			if input.assign_group:
				selection.assign_group(i + 1)
			elif selection.recall_group(i + 1, input.received_at):
				_focus_selection()
			return
	if event.is_action_pressed(&"pause"):
		ticker.paused = not ticker.paused
	elif event.is_action_pressed(&"restart_battle"):
		_new_battle()
	elif event.is_action_pressed(&"toggle_debug"):
		show_debug = not show_debug
	elif event.is_action_pressed(&"bug_report"):
		_save_bug_report(PackedStringArray(["manual report"]))
	elif event.is_action_pressed(&"focus_selection"):
		_focus_selection()


func _handle_mouse(mouse: InputEventMouseButton, toggle: bool) -> void:
	if mouse.is_action_pressed(&"zoom_in"):
		_change_zoom(1.1)
	elif mouse.is_action_pressed(&"zoom_out"):
		_change_zoom(1.0 / 1.1)
	elif mouse.is_action(&"select"):
		_handle_selection(mouse, toggle)
	elif mouse.is_action_pressed(&"order"):
		var ids := selection.ids()
		if not ids.is_empty():
			var point := get_global_transform_with_canvas().affine_inverse() * mouse.position
			var cmd := MoveCommand.create(world.tick + 1, ids, _to_world(point))
			if runner.queue_command(cmd):
				replay.record(cmd)


func _handle_selection(mouse: InputEventMouseButton, toggle: bool) -> void:
	var viewport_to_battle := get_global_transform_with_canvas().affine_inverse()
	var point := viewport_to_battle * mouse.position
	if mouse.pressed:
		dragging = true
		drag_start = point
		_drag_start_viewport = mouse.position
		_double_click = mouse.double_click
	elif dragging:
		dragging = false
		var alpha := ticker.get_alpha()
		if _drag_start_viewport.distance_to(mouse.position) < CLICK_DISTANCE:
			var visible := viewport_to_battle * get_viewport_rect()
			selection.select_at(
				world.units, point, visible, BATTLE_PROJECTION, alpha, toggle, _double_click
			)
		else:
			var rect := Rect2(drag_start, point - drag_start).abs()
			selection.select_rect(world.units, rect, BATTLE_PROJECTION, alpha, toggle)


func _focus_selection() -> void:
	var ids := selection.ids()
	if ids.is_empty():
		return
	var center := Vector2.ZERO
	for id in ids:
		center += world.get_squad(id).anchor
	_camera.position = _to_screen(center / float(ids.size()))
	_camera.force_update_scroll()


func _change_zoom(factor: float) -> void:
	_camera.zoom = (_camera.zoom * factor).clampf(0.2, 3.0)
	_camera.force_update_scroll()


func _pan_camera(delta: float) -> void:
	var dir := Vector2(
		Input.get_axis(&"pan_left", &"pan_right"), Input.get_axis(&"pan_up", &"pan_down")
	)
	_camera.position += dir * PAN_SPEED * delta / _camera.zoom.x


func _update_hud() -> void:
	var text := (
		"BLACK DAY — sandbox   blue %d  vs  red %d" % [world.alive_count(0), world.alive_count(1)]
	)
	if ticker.paused:
		text += "   [PAUSE]"
	var winner := world.get_winner()
	if winner != SimWorld.NO_WINNER:
		text += (
			"   %s — press R" % ("DRAW" if winner == SimWorld.DRAW else "WINNER: team %d" % winner)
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
		text += "\nLMB: select | Shift: toggle | Double-click: same type | RMB: move"
		text += "\nCtrl+1–9: assign | 1–9: recall | Double press or F: focus"
		text += "\nSpace: pause | Alt+1–3: speed | R: new | F9: report"
	_hud.text = text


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
	return Vector2(screen_pos.x, screen_pos.y / DEPTH_SQUASH)
