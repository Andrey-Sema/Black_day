# gdlint: disable=max-returns
extends SceneTree
## Opt-in, full-resolution terrain A/B, no production shader or settings are edited.
## godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
##   --resolution 1920x1200 -s res://tools/bench_full_ground_court.gd -- --out=/tmp/full-ground
## --plan-only is a geometry/guard proof, not a render or timing result (works headless).
## --bind-only also compares the actual full-detail material uniforms in headless Godot.
## --castle=2 --zoom=0.65 --frames=36 --png narrows a real GL run and saves all proof PNGs.
## The A/B uses the real StonewatchGround material and geometry, but hides separate décor
## layers so it measures the shader, not the game's FPS.

const SIZE := Vector2i(1920, 1200)
const ZOOMS: Array[float] = [0.65, 1.05]
const SCENES: Array[String] = [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry"
]
const SAFE_UNIFORM := "trial_court_core"
## The extra .25 accounts for coordinate rounding; the original smoothstep is saturated at 4.
const GUARD := 4.25
const ORIGINAL_DECL := "uniform vec4 court_rect = vec4(0.0);"
const ORIGINAL_BLOCK := """	float woods = 0.0;
	vec3 castle = ground;
	ground = paint_outskirts(ground, field_position, deep.y, woods);
	if (way_count > 0) {
		// The rooms of the side walls lie past the field's painted band.
		float within = within_court(field_position);
		ground = mix(ground, castle, within);
		woods *= 1.0 - within;
	}"""
const CANDIDATE_BLOCK := """	float woods = 0.0;
	vec2 quad_guard = vec2(4.25) + 2.0 * (abs(dFdx(field_position)) + abs(dFdy(field_position)));
	vec2 core_depth = min(field_position - trial_court_core.xy, trial_court_core.zw - field_position);
	bool skip_outskirts = way_count > 0 && all(greaterThanEqual(core_depth, quad_guard));
	// Skipped fragments and every fragment within one derivative quad have within == 1.
	// Divergent derivatives at the guard's inner boundary cannot contribute to the final color.
	if (!skip_outskirts) {
		vec3 castle = ground;
		ground = paint_outskirts(ground, field_position, deep.y, woods);
		if (way_count > 0) {
			float within = within_court(field_position);
			ground = mix(ground, castle, within);
			woods *= 1.0 - within;
		}
	}"""
const VIEWS: Array[String] = [
	"still",
	"still-again",
	"active",
	"pan-north",
	"pan-east",
	"pan-south",
	"pan-west",
	"pan-corner",
	"pan-subpixel",
	"pan-outside"
]

var _plan_only: bool = false
var _bind_only: bool = false
var _png: bool = false
var _out: String = "user://full-ground-court"
var _frames: int = 36
var _only_castle: int = 0
var _only_zoom: float = 0.0
var _db: GameDB
var _candidate: Shader
var _viewport: SubViewport
var _ground: StonewatchGround
var _world: SimWorld
var _court := Rect2()
var _core := Rect2()
var _lines := PackedVector2Array()
var _scene: String
var _zoom: float
var _proof_pairs: int = 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--plan-only":
			_plan_only = true
		elif arg == "--bind-only":
			_plan_only = true
			_bind_only = true
		elif arg == "--png":
			_png = true
		elif arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--frames="):
			_frames = maxi(10, arg.trim_prefix("--frames=").to_int())
		elif arg.begins_with("--castle="):
			_only_castle = arg.trim_prefix("--castle=").to_int()
		elif arg.begins_with("--zoom="):
			_only_zoom = arg.trim_prefix("--zoom=").to_float()
	_run.call_deferred()


static func _candidate_source(original: String) -> String:
	if original.count(ORIGINAL_DECL) != 1 or original.count(ORIGINAL_BLOCK) != 1:
		return ""
	var decl := ORIGINAL_DECL + "\nuniform vec4 trial_court_core = vec4(0.0);"
	return original.replace(ORIGINAL_DECL, decl).replace(ORIGINAL_BLOCK, CANDIDATE_BLOCK)


func _run() -> void:
	var old_code := StonewatchGround.SURFACE.code
	var new_code := _candidate_source(old_code)
	if new_code.is_empty():
		_stop("The production shader changed; review the guarded block before measuring.")
		return
	if not _plan_only and DisplayServer.get_name() == "headless":
		_stop("Need actual GL, not headless. Use --plan-only for geometry verification.")
		return
	if not _plan_only and RenderingServer.get_current_rendering_method() != "gl_compatibility":
		_stop("This harness compares the Compatibility renderer only.")
		return
	if _only_castle < 0 or _only_castle > SCENES.size():
		_stop("--castle must select 1–7, or 0 for all.")
		return
	var wanted: Array[float] = []
	for zoom in ZOOMS:
		if _only_zoom == 0.0 or is_equal_approx(zoom, _only_zoom):
			wanted.append(zoom)
	if wanted.is_empty():
		_stop("--zoom must be 0.65 or 1.05.")
		return
	print("source sha256 ", old_code.sha256_text())
	print("candidate sha256 ", new_code.sha256_text())
	print("Godot ", Engine.get_version_info().get("string"), " display ", DisplayServer.get_name())
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	if not _plan_only or _bind_only:
		_candidate = Shader.new()
		_candidate.code = new_code
	if not _plan_only:
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		print("renderer ", RenderingServer.get_video_adapter_name(), " at ", SIZE)
		if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out)) != OK:
			_stop("Cannot make output directory: " + _out)
			return
	for id in range(1, SCENES.size() + 1):
		if _only_castle != 0 and id != _only_castle:
			continue
		if not _prepare_world(id):
			_stop("Invalid castle/strip geometry: %d" % id)
			return
		for zoom in wanted:
			_zoom = zoom
			if not _plan_views(id):
				_stop("Guard proof failed for castle %d zoom %.2f." % [id, zoom])
				return
			if _bind_only:
				if not await _verify_bindings(id):
					_stop("Baseline and candidate bindings do not match.")
					return
			elif not _plan_only:
				if not await _proof(id):
					_stop("At least one RGBA comparison failed; inspect the PNGs.")
					return
				for mode: String in ["still", "pan+clock", "outside+clock"]:
					for guarded: bool in [false, true, true, false]:
						await _timed(mode, guarded)
	if _plan_only:
		print("Plan only: analytical covered pixels and guarded geometry, NO render/hash/FPS.")
	else:
		print(
			(
				"%d/%d RGBA SHA-256 pairs matched; measurements are isolated terrain."
				% [_proof_pairs, _proof_pairs]
			)
		)
	quit()


func _stop(message: String) -> void:
	printerr(message)
	quit(2)


func _prepare_world(id: int) -> bool:
	_scene = SCENES[id - 1]
	_world = SimWorld.new(_db, 13, _db.siege.march_field(true, true))
	var siege := SiegeBattle.new(_db.siege, _world.bounds)
	_world.siege = siege
	siege.fortress.reshape(_db.siege, id)
	if siege.fortress.ring == null or siege.fortress.ring.shape_id != id:
		return false
	_court = BattleSpace.PROJECTION * siege.fortress.ring.courtyard
	_lines = StonewatchGround.court_lines(siege.fortress.ring)
	_core = _common_core(_court, _lines)
	return _core.has_area()


## All strips contain this same rectangle. No derivative check crosses a side-wall step.
static func _common_core(court: Rect2, lines: PackedVector2Array) -> Rect2:
	if not court.has_area():
		return Rect2()
	var top := court.position.y
	var bottom := court.end.y
	for line in lines:
		if not line.is_finite() or line.x >= line.y:
			return Rect2()
		top = maxf(top, line.x)
		bottom = minf(bottom, line.y)
	if bottom <= top:
		return Rect2()
	return Rect2(court.position.x, top, court.size.x, bottom - top)


func _camera(center: Vector2) -> Rect2:
	var size := Vector2(SIZE) / _zoom
	return Rect2(center - size * 0.5, size)


func _view_center(label: String) -> Vector2:
	var center := _court.get_center()
	match label:
		"pan-north":
			center.y = _core.position.y
		"pan-east":
			center.x = _court.end.x
		"pan-south":
			center.y = _core.end.y
		"pan-west":
			center.x = _court.position.x
		"pan-corner":
			center = _court.end
		"pan-subpixel":
			center = Vector2(center.x + 0.37 / _zoom, _core.position.y + 0.51 / _zoom)
		"pan-outside":
			center.x = _court.end.x + float(SIZE.x) / (2.0 * _zoom) + 64.0
	return center


## Shader evaluates dFdx/dFdy on the affine field coordinates before the branch.
## At a screen-aligned zoom each axis has neighbor span 1/zoom. The measured
## guard is at least twice that span, plus the full-coverage threshold.
func _safe_core() -> Rect2:
	var inset := GUARD + 2.0 / _zoom
	return _core.grow(-inset)


## Reproduce within_court's saturated part, using its piecewise wall lines.
func _within_full(point: Vector2) -> bool:
	var depth := (point - _court.position).min(_court.end - point)
	if not _lines.is_empty():
		var strip := (point.x - _court.position.x) / _court.size.x * float(_lines.size())
		var line := _lines[clampi(int(strip), 0, _lines.size() - 1)]
		depth.y = minf(point.y - line.x, line.y - point.y)
	return minf(depth.x, depth.y) >= 4.0


func _plan_views(id: int) -> bool:
	var safe := _safe_core()
	if not safe.has_area():
		return false
	# For every corner of the safe rectangle and of every strip intersection, check the
	# whole 3x3 pixel neighborhood. The common core is an analytical bound on all lines,
	# not a sampled estimate of the true shader mask.
	var step := _court.size.x / maxf(1.0, float(_lines.size()))
	for strip in range(maxi(1, _lines.size())):
		var x0 := maxf(safe.position.x, _court.position.x + float(strip) * step)
		var x1 := minf(safe.end.x, _court.position.x + float(strip + 1) * step)
		if x0 > x1:
			continue
		for x: float in [x0, x1]:
			for y: float in [safe.position.y, safe.end.y]:
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						var p := Vector2(x, y) + Vector2(dx, dy) / _zoom
						if not _within_full(p):
							return false
	for label in VIEWS:
		var box := _camera(_view_center(label))
		var hit := safe.intersection(box)
		# Count raster centers analytically; not a GPU invocation or time estimate.
		var covered := 0
		if hit.has_area():
			var lo := (hit.position - box.position) * _zoom - Vector2(0.5, 0.5)
			var hi := (hit.end - box.position) * _zoom - Vector2(0.5, 0.5)
			covered = maxi(0, floori(hi.x) - ceili(lo.x) + 1)
			covered *= maxi(0, floori(hi.y) - ceili(lo.y) + 1)
		if label == "pan-outside" and covered != 0:
			return false
		print(
			(
				"plan %d %s %.2f %s: %d/%d guarded centers (%.2f%%), strips=%d"
				% [
					id,
					_scene,
					_zoom,
					label,
					covered,
					SIZE.x * SIZE.y,
					100.0 * float(covered) / float(SIZE.x * SIZE.y),
					_lines.size()
				]
			)
		)
	return true


func _setup(guarded: bool) -> void:
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	_ground = StonewatchGround.new()
	_viewport.add_child(_ground)
	_ground._country.hide()
	_ground._dressing.hide()
	RenderingServer.viewport_set_measure_render_time(_viewport.get_viewport_rid(), true)
	if not guarded:
		return
	# _ready installed the original material. Copy every explicitly set initial
	# uniform before swapping shader; the first render binds the rest through the
	# normal StonewatchGround path. No project or resource is written.
	var material := _ground._surface
	var initial := {}
	for uniform: Dictionary in material.shader.get_shader_uniform_list():
		var name := str(uniform.get("name", ""))
		var value: Variant = material.get_shader_parameter(name)
		if value != null:
			initial[name] = value
	material.shader = _candidate
	for name: String in initial:
		material.set_shader_parameter(name, initial[name])
	material.set_shader_parameter(
		SAFE_UNIFORM, Vector4(_core.position.x, _core.position.y, _core.end.x, _core.end.y)
	)


## Compare every existing shader uniform, including opaque sampler resources and
## padded arrays. The new guard is the only candidate-specific uniform.
func _uniforms() -> Dictionary:
	var out := {}
	var material := _ground._surface
	for info: Dictionary in material.shader.get_shader_uniform_list():
		var name := str(info.get("name", ""))
		if name != SAFE_UNIFORM:
			out[name] = material.get_shader_parameter(name)
	return out


func _verify_bindings(id: int) -> bool:
	var baseline := {}
	for guarded: bool in [false, true]:
		_setup(guarded)
		_paint(_view_center("still"), 0, 0.0)
		if not _bound_matches(guarded):
			return false
		var uniforms := _uniforms()
		if uniforms.is_empty():
			return false
		if guarded:
			if uniforms != baseline:
				printerr("Uniform mismatch: " + str(uniforms.keys()))
				return false
			print(
				(
					"binding %d %.2f: %d/%d existing uniforms equal"
					% [id, _zoom, uniforms.size(), baseline.size()]
				)
			)
		else:
			baseline = uniforms
		_viewport.queue_free()
		await process_frame
	return true


## Reject a proof if the viewport or actual uploaded parameters do not use the
## expected full-resolution input. The candidate may never silently fall back
## to a blank shader or be timed with different geometry.
func _bound_matches(guarded: bool) -> bool:
	var material := _ground._surface
	if _ground._port != null or _ground.material != material or _ground.detail_scale() != 1.0:
		return false
	if material.shader != (_candidate if guarded else StonewatchGround.SURFACE):
		return false
	var rect := Vector4(_court.position.x, _court.position.y, _court.end.x, _court.end.y)
	if material.get_shader_parameter("court_rect") != rect:
		return false
	if DataConvert.to_int(material.get_shader_parameter("way_count")) <= 0:
		return false
	if DataConvert.to_int(material.get_shader_parameter("court_strips")) != _lines.size():
		return false
	var uploaded: Variant = material.get_shader_parameter("court_lines")
	if not uploaded is PackedVector2Array:
		return false
	var lines: PackedVector2Array = uploaded
	if lines != _lines:
		return false
	if guarded:
		var core := Vector4(_core.position.x, _core.position.y, _core.end.x, _core.end.y)
		if material.get_shader_parameter(SAFE_UNIFORM) != core:
			return false
	return true


func _paint(center: Vector2, tick: int, alpha: float) -> void:
	var view := _camera(center)
	_viewport.canvas_transform = Transform2D(0.0, Vector2.ONE * _zoom, 0.0, -view.position * _zoom)
	_world.tick = tick
	_ground.render_battle(view, _world, alpha, _scene)


func _capture() -> Image:
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	if image != null and not image.is_empty() and image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image


static func _hash(image: Image) -> String:
	if image == null or image.is_empty():
		return ""
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK:
		return ""
	hash.update(image.get_data())
	return hash.finish().hex_encode()


func _proof_path(id: int, label: String, arm: String) -> String:
	return _out.path_join("%d-%.2f-%s-%s.png" % [id, _zoom, label, arm])


func _proof(id: int) -> bool:
	var before: Array[Image] = []
	var fresh: Array[String] = []
	var baseline_uniforms := {}
	for guarded: bool in [false, true]:
		_setup(guarded)
		# Warm up exactly the material used for the render; no screenshot of a
		# first-frame shader compile or stale viewport.
		for _warm in 3:
			await process_frame
			_paint(_view_center("still"), 0, 0.0)
			await RenderingServer.frame_post_draw
		if not _bound_matches(guarded):
			printerr("Unexpected full-detail material or court uniforms.")
			return false
		if guarded:
			if _uniforms() != baseline_uniforms:
				printerr("A/B uses different existing uniforms.")
				return false
		else:
			baseline_uniforms = _uniforms()
		for index in VIEWS.size():
			var label := VIEWS[index]
			await process_frame
			var tick := 0 if index < 2 else 349 + index
			_paint(_view_center(label), tick, 0.25 if index >= 2 else 0.0)
			var image := await _capture()
			var digest := _hash(image)
			if digest.is_empty() or image.get_size() != SIZE:
				return false
			if _png:
				if image.save_png(_proof_path(id, label, "B" if guarded else "A")) != OK:
					return false
			if not guarded:
				before.append(image)
				fresh.append(digest)
				continue
			var same := digest == fresh[index]
			print(
				(
					"proof %d %.2f %s %s A=%s B=%s"
					% [id, _zoom, label, "equal" if same else "DIFF", fresh[index], digest]
				)
			)
			if not same:
				before[index].save_png(_proof_path(id, label, "A"))
				image.save_png(_proof_path(id, label, "B"))
				return false
			_proof_pairs += 1
		_viewport.queue_free()
		await process_frame
	# A proof of blank or frozen captures must not pass.
	return fresh[0] == fresh[1] and fresh[0] != fresh[2] and fresh[4] != fresh[6]


func _timed(mode: String, guarded: bool) -> void:
	_setup(guarded)
	var wall := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var cpu := PackedFloat64Array()
	var draws := 0
	var rid := _viewport.get_viewport_rid()
	# ABBA for each mode; timings never include image readback or PNG encoding.
	for i in range(-20, _frames):
		await process_frame
		var center := _view_center("still")
		var t := float(i + 20) * 0.053
		if mode == "pan+clock":
			center += Vector2(sin(t) * _court.size.x * 0.57, cos(t) * _court.size.y * 0.57)
		elif mode == "outside+clock":
			center = _view_center("pan-outside") + Vector2(sin(t) * 20.0, cos(t) * 15.0)
		var start := Time.get_ticks_usec()
		var active := mode != "still"
		_paint(center, (i + 20) / 3 if active else 0, float(posmod(i, 3)) / 3.0 if active else 0.0)
		await RenderingServer.frame_post_draw
		if i < 0:
			continue
		wall.append(float(Time.get_ticks_usec() - start) / 1000.0)
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(rid)
		if gpu_ms > 0.0 and is_finite(gpu_ms):
			gpu.append(gpu_ms)
		var cpu_ms := RenderingServer.viewport_get_measured_render_time_cpu(rid)
		if cpu_ms > 0.0 and is_finite(cpu_ms):
			cpu.append(cpu_ms)
		draws += roundi(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print(
		(
			(
				"timed %s %.2f %s/%s %d frames: wall p50/p95=%s/%s ms, "
				+ "GPU %s/%s (%d samples), CPU %s/%s (%d samples), draw calls %d"
			)
			% [
				_scene,
				_zoom,
				mode,
				"B" if guarded else "A",
				_frames,
				_stat(wall, 0.5),
				_stat(wall, 0.95),
				_stat(gpu, 0.5),
				_stat(gpu, 0.95),
				gpu.size(),
				_stat(cpu, 0.5),
				_stat(cpu, 0.95),
				cpu.size(),
				draws
			]
		)
	)
	_viewport.queue_free()
	await process_frame


static func _stat(values: PackedFloat64Array, quantile: float) -> String:
	if values.is_empty():
		return "n/a"
	values.sort()
	return "%.3f" % values[roundi((values.size() - 1) * quantile)]
