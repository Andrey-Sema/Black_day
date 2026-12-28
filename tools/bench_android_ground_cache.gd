extends SceneTree
## Compatibility-renderer A/B of the same StonewatchGround. Linux is not an Android device:
## this switches only the Android reuse path on, not the display/driver or any other settings.
## run: godot --rendering-method gl_compatibility --audio-driver Dummy --path . \
##   -s res://tools/bench_android_ground_cache.gd -- --frames=80
## Compare rendered terrain on the first frame after each input changes, then time static and
## animated terrain separately. No simulation, UI or decorative animation is timed.

const SIZE := Vector2i(1280, 720)
const CASES: Array[String] = [
	"first",
	"same",
	"clock",
	"pan",
	"held-pan",
	"zoom",
	"resize",
	"scene",
	"moat",
	"village",
	"profile",
	"resume",
	"no-siege",
	"back",
	"full",
	"reduced-again",
]

var _frames: int = 80
var _viewport: SubViewport
var _ground: StonewatchGround
var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			_frames = maxi(10, arg.trim_prefix("--frames=").to_int())
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Use an actual Compatibility renderer, not headless.")
		quit(2)
		return
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	print(
		(
			"ground A/B: %s, %s, source view %s"
			% [
				Engine.get_version_info().get("string"),
				RenderingServer.get_video_adapter_name(),
				SIZE
			]
		)
	)
	var baseline := await _proof(false)
	var reuse := await _proof(true)
	for i in CASES.size():
		var equal := baseline[i] == reuse[i] and not baseline[i].is_empty()
		print("proof %s %s %s" % [CASES[i], "equal" if equal else "DIFF", baseline[i]])
		if not equal:
			quit(1)
			return
	if baseline[0] == baseline[2] or baseline[0] == baseline[CASES.find("no-siege")]:
		printerr("The proof did not capture changing, nonblank terrain.")
		quit(1)
		return
	# ABBA blocks, so warm-up/host drift does not always go in favour of one path.
	for anim: bool in [false, true]:
		for cached: bool in [false, true, true, false]:
			await _timed(cached, anim)
	quit()


func _setup(cached: bool) -> void:
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	_ground = StonewatchGround.new()
	_ground._reuse_ground_pass = cached
	_viewport.add_child(_ground)
	# Daylight decorations run their own frame pacing; neither arm changes their code.
	_ground._country.hide()
	_ground._dressing.hide()
	_ground.set_detail_scale(0.75)
	_world = SimWorld.new(_db, 13, _db.siege.march_field())
	_siege = SiegeBattle.new(_db.siege, _world.bounds)
	_world.siege = _siege
	_world.front = Battlefront.new(
		_db, {"faction": "barons", "terrain": "ford", "weather": "day", "objective": "hold"}, false
	)
	_viewport.canvas_transform = Transform2D.IDENTITY.translated(Vector2(-850, 100))


func _paint(scene: String, alpha: float = 0.0) -> void:
	var field := _viewport.canvas_transform.affine_inverse() * Rect2(Vector2.ZERO, _viewport.size)
	_ground.render_battle(field, _world, alpha, scene)


func _proof(cached: bool) -> Array[String]:
	_setup(cached)
	var result: Array[String] = []
	var scene := "raven_keep"
	for mode in CASES:
		await process_frame
		match mode:
			"clock":
				_world.tick = 349
			"pan", "held-pan":
				_viewport.canvas_transform = _viewport.canvas_transform.translated(
					Vector2(-190, -68)
				)
			"zoom":
				_viewport.canvas_transform = _viewport.canvas_transform.scaled(Vector2.ONE * 0.65)
			"resize":
				_viewport.size = Vector2i(960, 540)
			"scene":
				scene = "salt_road"
				_world.front.terrain = "plain"
			"moat":
				_world.front.layout = "river"
			"village":
				_ground.set_village(2, 0, true)
			"profile":
				_ground.set_detail_scale(0.5)
			"resume":
				_ground.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
			"no-siege":
				_world.siege = null
			"back":
				_world.siege = _siege
			"full":
				_ground.set_detail_scale(1.0)
			"reduced-again":
				_ground.set_detail_scale(0.75)
		if mode != "held-pan":
			_paint(scene)
		await RenderingServer.frame_post_draw
		var image := _viewport.get_texture().get_image()
		var hash := HashingContext.new()
		if image != null and hash.start(HashingContext.HASH_SHA256) == OK:
			hash.update(image.get_data())
			result.append(hash.finish().hex_encode())
		else:
			result.append("")
	_viewport.queue_free()
	await process_frame
	return result


func _timed(cached: bool, animate: bool) -> void:
	_setup(cached)
	var samples := PackedFloat64Array()
	var passes := 0
	var calls := 0
	for i in range(-16, _frames):
		await process_frame
		if animate:
			_world.tick = 100 + (i + 16) / 3
		var start := Time.get_ticks_usec()
		_paint("raven_keep", float(posmod(i, 3)) / 3.0 if animate else 0.0)
		await RenderingServer.frame_post_draw
		if i < 0:
			continue
		samples.append(float(Time.get_ticks_usec() - start) / 1000.0)
		var pushed := not cached or _ground._ground_frame == Engine.get_process_frames()
		passes += int(pushed)
		calls += roundi(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var image_size := _ground._port.size
	samples.sort()
	var mid := samples[roundi((_frames - 1) * 0.5)]
	var p95 := samples[roundi((_frames - 1) * 0.95)]
	print(
		(
			"timed %s/%s: %d/%d passes, %d px/pass, %d total draw calls; %.3f/%.3f ms p50/p95"
			% [
				"active" if animate else "still",
				"reuse" if cached else "always",
				passes,
				_frames,
				image_size.x * image_size.y,
				calls,
				mid,
				p95
			]
		)
	)
	_viewport.queue_free()
	await process_frame
