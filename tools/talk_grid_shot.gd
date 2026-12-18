extends SceneTree
## Compare an identical TalkView scene in two checkouts. Copy this script to the older tree.
## godot --resolution 960x540 --audio-driver Dummy -s res://tools/talk_grid_shot.gd
## Compare the TALK_FRAME lines (RGBA hashes). No profile or game save required.

var _talk := TalkView.new()
var _camera := Camera2D.new()
var _feet: Dictionary[int, Vector2] = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(960, 540)
	root.add_child(_camera)
	_camera.position = Vector2(480, 270)
	root.add_child(_talk)
	_talk.intensity = 3
	_talk.babble.enabled = false
	_talk.reserve_hud([Rect2(0, 0, 420, 100), Rect2(720, 300, 240, 240)])
	for i in 1200:
		_feet[i] = Vector2(12 + (i % 48) * 20, 18 + floori(i / 48.0) * 21)
	await _capture("empty")
	for i in 7:
		var id := 640 + i * 3
		_talk._add(i, id, "Order %d" % i, i, 3, _feet[id])
	for zoom: float in [0.72, 1.0, 1.5]:
		_camera.zoom = Vector2.ONE * zoom
		for x: float in [480.0, 480.01, 760.0, 2200.0]:
			_camera.position.x = x
			_camera.force_update_scroll()
			_talk.update(0.08, null, _feet, _camera, true)
			await _capture("zoom=%.2f x=%.2f" % [zoom, x])
	_camera.position.x = 480
	_camera.force_update_scroll()
	_talk.update(1.3, null, _feet, _camera, false)
	await _capture("fade")
	_talk.update(1.0, null, _feet, _camera, false)
	await _capture("expired")
	quit()


func _capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(image.get_data())
	print("TALK_FRAME %s %s" % [label, hash_context.finish().hex_encode()])
