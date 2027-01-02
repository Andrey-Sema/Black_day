extends Node
## Retry only the missing controlled recovery screenshot on the exact immutable source.
## The preceding 49 source frames and authenticated chapter are separate verified evidence.
const RecoveryHarness = preload("res://tools/qa/strategic_visual_recovery_20270102.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380), Vector2i(390, 740)]

var _wanted := Vector2i(1280, 720)
var _out := ""
var _logic_only := false
var _window: Window
var _shot: Dictionary


func _ready() -> void:
	_window = get_window()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--size="):
			var parts := arg.trim_prefix("--size=").split("x")
			if parts.size() == 2:
				_wanted = Vector2i(int(parts[0]), int(parts[1]))
		elif arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		_logic_only = _logic_only or arg == "--logic-only"
	_capture_recovery.call_deferred()


func _capture_recovery() -> void:
	if _wanted not in SIZES:
		_fail("unsupported viewport")
		return
	if not _logic_only:
		if DisplayServer.get_name() == "headless" or _out.is_empty():
			_fail("real renderer and output required")
			return
		if DirAccess.make_dir_recursive_absolute(_out) != OK:
			_fail("cannot make output directory")
			return
		_window.mode = Window.MODE_WINDOWED
		_window.borderless = true
		_window.position = Vector2i.ZERO
		_window.size = _wanted
	TranslationServer.set_locale("ru")
	var recovery := RecoveryHarness.new()
	add_child(recovery)
	if not await recovery.capture_recovery(_window, _wanted, _capture):
		_fail("controlled native recovery/cancellation")
		return
	if not _logic_only:
		var file := FileAccess.open(_out.path_join("capture.json"), FileAccess.WRITE)
		if file == null:
			_fail("cannot write capture report")
			return
		(
			file
			. store_string(
				(
					JSON
					. stringify(
						{
							"display": DisplayServer.get_name(),
							"method": RenderingServer.get_current_rendering_method(),
							"driver": RenderingServer.get_current_rendering_driver_name(),
							"gpu": RenderingServer.get_video_adapter_name(),
							"vendor": RenderingServer.get_video_adapter_vendor(),
							"engine": Engine.get_version_info(),
							"size": [_wanted.x, _wanted.y],
							"shot": _shot,
						},
						"\t"
					)
				)
			)
		)
		file.close()
	print("QA_RECOVERY_OK size=", _wanted, " logic_only=", _logic_only)
	get_tree().quit(0)


func _capture(label: String, source: String) -> bool:
	if label != "recovery-modal" or source != "controlled_corrupt_native_qa_checkpoint":
		return false
	for i in 8:
		await get_tree().process_frame
	_shot = {"label": label, "source": source}
	if not _logic_only:
		await RenderingServer.frame_post_draw
		var image := _window.get_texture().get_image()
		if image == null or image.is_empty() or image.get_size() != _wanted:
			return false
		var palette: Dictionary[Color, bool] = {}
		for y in range(0, _wanted.y, maxi(1, floori(float(_wanted.y) / 40.0))):
			for x in range(0, _wanted.x, maxi(1, floori(float(_wanted.x) / 40.0))):
				palette[image.get_pixel(x, y)] = true
		if palette.size() < 32 or image.save_png(_out.path_join(label + ".png")) != OK:
			return false
		_shot["size"] = [_wanted.x, _wanted.y]
		_shot["sample_colors"] = palette.size()
	print("VISUAL_STAGE ", JSON.stringify(_shot))
	return true


func _fail(reason: String) -> void:
	print("QA_RECOVERY_FAIL ", reason)
	get_tree().quit(2)
