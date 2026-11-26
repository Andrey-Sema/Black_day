class_name ArtAcceptance
extends Node2D
## Side-by-side proof sheet. Keys 1–4 change palette, Space advances the pose.

var _pose: int = 0
var _palette: int = 0
var _status := Label.new()


func _ready() -> void:
	add_child(_status)
	_status.position = Vector2(32, 24)
	_status.add_theme_font_size_override("font_size", 27)
	_update()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode >= KEY_1 and key.keycode <= KEY_4:
		_palette = key.keycode - KEY_1
	elif key.keycode == KEY_SPACE:
		_pose = (_pose + 1) % SliceRig.Pose.size()
	_update()


func _update() -> void:
	var pose: String = SliceRig.Pose.keys()[_pose]
	_status.text = (
		"%s • %s   |   1–4 palettes, Space changes pose" % [Heraldry.NAMES[_palette], pose]
	)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), Color("1f2528"))
	draw_rect(Rect2(950, 85, 750, 450), Color("b92b71"))
	for i in FortressArt.WALL.size():
		draw_texture_rect(FortressArt.WALL[i], Rect2(35 + i * 177, 100, 160, 375), false)
		draw_texture_rect(FortressArt.RAM[i], Rect2(35 + i * 177, 584, 160, 110), false)
	for i in FortressArt.GATE.size():
		draw_texture_rect(FortressArt.GATE[i], Rect2(35 + i * 156, 725, 145, 250), false)
	for i in SliceRig.KINDS.size():
		var path := SliceRig.ROOT + SliceRig.KINDS[i]
		var atlas := load(path + "_atlas.png") as Texture2D
		var height := atlas.get_height() / SliceRig.Pose.size()
		var width := atlas.get_width() / SliceRig.FRAMES
		var clip := Rect2(0, _pose * height, width, height)
		var at := Vector2(864 + i * 326, 125)
		draw_texture_rect_region(atlas, Rect2(at, Vector2(width, height)), clip)
		var mask := load(path + "_atlas_mask.png") as Texture2D
		draw_texture_rect_region(
			mask,
			Rect2(at + Vector2(0, 460), Vector2(width, height)),
			clip,
			Heraldry.CLOTH[_palette].lightened(0.35)
		)
	for i in FortressArt.TOWER.size():
		draw_texture_rect(FortressArt.TOWER[i], Rect2(1430 + i * 92, 94, 87, 440), false)
