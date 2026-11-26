class_name ArtAcceptance
extends Node2D
## Side-by-side proof sheets. F switches pages, Space advances the pose.

var _pose: int = 0
var _palette: int = 0
var _status := Label.new()
var _first_pack: bool = false
var _flyers := FlyerArt.new()
var _ram: SiegeMachine


func _ready() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_ram = SiegeMachine.new(0, db.siege.machines[&"ram"], 0, Vector2.ZERO)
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
		var count := SiegeEffects.FRAMES if _first_pack else SliceRig.Pose.size()
		_pose = (_pose + 1) % count
	elif key.keycode == KEY_F:
		_first_pack = not _first_pack
		_pose = 0
	_update()


func _update() -> void:
	if _first_pack:
		_status.text = (
			"Battle sprites  /  Frame %d of 8    ·    Space advances, F returns" % (_pose + 1)
		)
	else:
		var pose: String = SliceRig.Pose.keys()[_pose]
		_status.text = (
			"%s • %s   |   1–4 palettes, Space changes pose, F shows battle sprites"
			% [Heraldry.NAMES[_palette], pose]
		)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), Color("1f2528"))
	if _first_pack:
		_draw_sprite_pack()
		return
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


func _draw_sprite_pack() -> void:
	var textures: Array[Texture2D] = [FlyerArt.HARPY, FlyerArt.WYVERN, FlyerArt.DRAGON]
	var names: Array[StringName] = [&"harpy", &"wyvern", &"dragon"]
	var backgrounds: Array[Color] = [Color("2a343a"), Color("4d563d"), Color("a73c71")]
	for i in textures.size():
		var x := 32.0 + i * 624.0
		var texture := textures[i]
		var size := texture.get_size() * (336.0 / texture.get_height())
		draw_rect(Rect2(x, 90, 608, 434), backgrounds[i])
		draw_texture_rect(texture, Rect2(Vector2(x + 304.0 - size.x * 0.5, 120.0), size), false)
		_label(Vector2(x + 24.0, 496.0), str(names[i]).capitalize())
		draw_rect(Rect2(x, 540, 608, 213), Color("4f583d"))
		_flyers.paint(self, names[i], Vector2(x + 184, 720), 1.0, _pose * 3.0, i)
		_flyers.paint(self, names[i], Vector2(x + 438, 720), -1.0, _pose * 3.0, i)
	_label(Vector2(52, 808), "Arquebus flash and smoke")
	for i in SiegeEffects.FRAMES:
		var x := 56.0 + i * 124.0
		draw_rect(Rect2(x, 836, 112, 182), Color("3b463d"))
		draw_texture_rect_region(
			SiegeEffects.MUZZLE, Rect2(x, 866, 112, 112), SiegeEffects.frame_rect(i)
		)
	_label(Vector2(1114, 808), "Ram crew and burning roof")
	draw_rect(Rect2(1116, 836, 740, 182), Color("3b463d"))
	_ram.heat_until = 0
	FortressArt.ram(self, _ram, Vector2(1242, 958), _pose)
	_ram.heat_until = 99
	FortressArt.ram(self, _ram, Vector2(1510, 958), _pose)


func _label(at: Vector2, title: String) -> void:
	draw_string(
		ThemeDB.fallback_font, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 22, Color("f0e9d2")
	)
