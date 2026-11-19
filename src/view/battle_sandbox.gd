extends Node2D
## Placeholder battle sandbox: units as circles, no art yet. Used to feel the simulation.
## Controls: LMB drag = select blue units, RMB = move order, Space = pause, 1/2/3 = speed,
## R = new battle, WASD/arrows = pan, wheel = zoom, F3 = debug overlay.

const DEPTH_SQUASH: float = 0.5  ## fake camera tilt: depth is drawn at half height
const TEAM_COLORS: Array[Color] = [Color("3d6fd1"), Color("c8402c")]
const TRACER_TIME: float = 0.12
const PAN_SPEED: float = 900.0

var db: GameDB
var world: SimWorld
var ticker: FixedTicker = FixedTicker.new(SimWorld.TICK_RATE)
var selected: Dictionary[int, bool] = {}
var tracers: Array[Tracer] = []
var drag_start: Vector2 = Vector2.ZERO
var dragging: bool = false
var show_debug: bool = true
var last_tick_usec: int = 0
var battle_seed: int = 1
var _screenshot_path: String = ""
var _frames: int = 0

var _camera: Camera2D
var _hud: Label


class Tracer:
	extends RefCounted
	var from: Vector2
	var to: Vector2
	var ttl: float

	func _init(p_from: Vector2, p_to: Vector2, p_ttl: float) -> void:
		from = p_from
		to = p_to
		ttl = p_ttl


func _ready() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	_camera = Camera2D.new()
	_camera.position = Vector2(BattleSetup.FIELD.get_center().x, 200.0)
	_camera.zoom = Vector2(0.55, 0.55)
	add_child(_camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 20)
	layer.add_child(_hud)
	_new_battle()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.trim_prefix("--screenshot=")
			ticker.time_scale = 3.0


func _new_battle() -> void:
	battle_seed += 1
	var army_a := {&"pikeman": 40, &"arquebusier": 30, &"swordsman": 30, &"gendarme": 12}
	var army_b := {&"halberdier": 30, &"crossbowman": 30, &"militia": 50, &"scout_rider": 20}
	world = BattleSetup.open_field(db, battle_seed, army_a, army_b)
	world.set_team_advance(0, 0.0)  # player's army holds until ordered
	selected.clear()
	tracers.clear()


func _process(delta: float) -> void:
	_pan_camera(delta)
	var ticks := ticker.advance(delta)
	for i in ticks:
		var started := Time.get_ticks_usec()
		world.step()
		last_tick_usec = Time.get_ticks_usec() - started
		_collect_tracers()
	for tracer in tracers:
		tracer.ttl -= delta
	tracers = tracers.filter(func(t: Tracer) -> bool: return t.ttl > 0.0)
	_update_hud()
	queue_redraw()
	_maybe_screenshot()


## Dev helper: `godot -- --screenshot=/path.png` saves a frame mid-battle and quits.
func _maybe_screenshot() -> void:
	if _screenshot_path.is_empty():
		return
	_frames += 1
	if world.tick >= SimWorld.TICK_RATE * 40:
		get_viewport().get_texture().get_image().save_png(_screenshot_path)
		get_tree().quit()


func _collect_tracers() -> void:
	for event in world.events:
		if event.type == SimEvent.Type.ATTACK and event.ranged:
			tracers.append(Tracer.new(event.from, event.to, TRACER_TIME))


func _draw() -> void:
	var field := BattleSetup.FIELD
	draw_rect(Rect2(_to_screen(field.position), _to_screen(field.size)), Color("4d5a33"))
	var alpha := ticker.get_alpha()
	var order := world.units.duplicate()
	order.sort_custom(func(a: SimUnit, b: SimUnit) -> bool: return a.pos.y < b.pos.y)
	for unit: SimUnit in order:
		var pos := _to_screen(unit.prev_pos.lerp(unit.pos, alpha))
		var color := TEAM_COLORS[unit.team % TEAM_COLORS.size()]
		if unit.def.has_tag(&"cavalry"):
			color = color.lightened(0.25)
		draw_circle(pos, unit.def.radius, color)
		draw_arc(pos, unit.def.radius, 0.0, TAU, 16, Color(0, 0, 0, 0.6), 1.5)
		if unit.def.is_ranged():
			draw_circle(pos, unit.def.radius * 0.35, Color.WHITE)
		if selected.has(unit.id):
			draw_arc(pos, unit.def.radius + 4.0, 0.0, TAU, 20, Color.YELLOW, 2.0)
		if unit.hp < unit.def.max_hp:
			var ratio := float(unit.hp) / float(unit.def.max_hp)
			var bar := Vector2(unit.def.radius * 2.0, 3.0)
			var top_left := pos + Vector2(-unit.def.radius, -unit.def.radius - 7.0)
			draw_rect(Rect2(top_left, bar), Color(0, 0, 0, 0.7))
			draw_rect(Rect2(top_left, Vector2(bar.x * ratio, bar.y)), Color("6fd16a"))
	for tracer in tracers:
		draw_line(_to_screen(tracer.from), _to_screen(tracer.to), Color(1, 0.9, 0.6, 0.8), 1.5)
	if dragging:
		var now := get_global_mouse_position()
		draw_rect(Rect2(drag_start, now - drag_start).abs(), Color(1, 1, 0.3, 0.9), false, 2.0)


func _unhandled_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouseButton
	if mouse != null:
		_handle_mouse(mouse)
		return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		match key.keycode:
			KEY_SPACE:
				ticker.paused = not ticker.paused
			KEY_1:
				ticker.time_scale = 1.0
			KEY_2:
				ticker.time_scale = 2.0
			KEY_3:
				ticker.time_scale = 3.0
			KEY_R:
				_new_battle()
			KEY_F3:
				show_debug = not show_debug


func _handle_mouse(mouse: InputEventMouseButton) -> void:
	match mouse.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			_camera.zoom = (_camera.zoom * 1.1).clampf(0.2, 3.0)
		MOUSE_BUTTON_WHEEL_DOWN:
			_camera.zoom = (_camera.zoom / 1.1).clampf(0.2, 3.0)
		MOUSE_BUTTON_LEFT:
			if mouse.pressed:
				dragging = true
				drag_start = get_global_mouse_position()
			elif dragging:
				dragging = false
				_select_in(Rect2(drag_start, get_global_mouse_position() - drag_start).abs())
		MOUSE_BUTTON_RIGHT:
			if mouse.pressed and not selected.is_empty():
				var ids := PackedInt32Array(selected.keys())
				var target := _to_world(get_global_mouse_position())
				world.queue_command(MoveCommand.create(world.tick + 1, ids, target))


func _select_in(rect: Rect2) -> void:
	selected.clear()
	for unit in world.units:
		if unit.team == 0 and rect.grow(unit.def.radius).has_point(_to_screen(unit.pos)):
			selected[unit.id] = true


func _pan_camera(delta: float) -> void:
	var dir := Vector2(
		Input.get_axis(&"ui_left", &"ui_right"), Input.get_axis(&"ui_up", &"ui_down")
	)
	if Input.is_physical_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		dir.y += 1.0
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
			"\ntick %d  x%.0f  sim %.2f ms/tick  fps %d  seed %d"
			% [
				world.tick,
				ticker.time_scale,
				last_tick_usec / 1000.0,
				Engine.get_frames_per_second(),
				world.rng_seed
			]
		)
		text += "\nLMB drag: select blue | RMB: move | Space: pause | 1-3: speed | R: new battle"
	_hud.text = text


func _to_screen(world_pos: Vector2) -> Vector2:
	return Vector2(world_pos.x, world_pos.y * DEPTH_SQUASH)


func _to_world(screen_pos: Vector2) -> Vector2:
	return Vector2(screen_pos.x, screen_pos.y / DEPTH_SQUASH)
