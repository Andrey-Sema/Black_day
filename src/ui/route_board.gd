class_name RouteBoard
extends Control
## The painted map of one act with its scenes as plaques and the roads between them. Fixed
## map coordinates keep the painted landmarks aligned with their plaques. It lives a little:
## cloud shadows drift over the land, ink runs along the roads that lie open and the plaque
## of the chosen scene glows.

signal selected(id: String)

const MAP_SIZE := Vector2(1045, 550)
const GOLD := Color("c9a061")
const INK := Color("29251e")
const ROAD := Color("d0bb92")
const OPEN_ROAD := Color("f2c66d")
const CLOUDS: int = 5

var _points: Dictionary[String, Vector2] = {}
## Roads that lead to a scene the player can fight now: their ink runs.
var _open: Dictionary[String, bool] = {}
var _current: String = ""
var _catalog: StoryCatalog
var _map_act: int = 0
var _map_texture: Texture2D
var _time: float = 0.0
var _shade := _soft_disc()


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_time += delta
		queue_redraw()


func bind(
	catalog: StoryCatalog, profile: StoryProfile, act: int, current: String, active: String
) -> void:
	_catalog = catalog
	_current = current
	if act != _map_act:
		_map_act = act
		var path := "res://assets/art/ui/map/act_%d.png" % act
		_map_texture = (
			load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null
		)
	_points.clear()
	_open.clear()
	for child in get_children():
		child.free()
	var unlocked := profile.unlocked(catalog)
	for id in catalog.order:
		var entry := catalog.nodes[id]
		if DataConvert.to_int(entry["act"]) != act:
			continue
		var at: Array = entry["at"]
		var point := Vector2(
			81.0 + DataConvert.to_float(at[0]) * 147.0, 91.0 + DataConvert.to_float(at[1]) * 163.0
		)
		_points[id] = point
		var open := id == active or id in unlocked
		_open[id] = open
		var pin := Button.new()
		pin.text = UiText.mission(id, str(entry["name"]))
		pin.custom_minimum_size = Vector2(140, 45)
		pin.size = pin.custom_minimum_size
		pin.position = point - pin.size * 0.5
		pin.focus_mode = Control.FOCUS_NONE
		var state := "open" if open else ("won" if id in profile.completed else "closed")
		_plaque(pin, state, id == current)
		pin.pressed.connect(selected.emit.bind(id))
		add_child(pin)
	queue_redraw()


func _draw() -> void:
	var map := Rect2(Vector2.ZERO, MAP_SIZE)
	draw_rect(Rect2(Vector2.ZERO, size), Color("24303a"))
	var painted := _map_texture != null
	if painted:
		draw_texture_rect(_map_texture, map, false)
		_clouds(map)
	for id in _points:
		for exit: String in _catalog.next_after(id):
			if _points.has(exit):
				_road(_points[id], _points[exit], painted, _open.get(exit, false) as bool)
	if _points.has(_current):
		var pulse := 0.5 + 0.5 * sin(_time * 2.6)
		var halo := Vector2(96.0, 40.0) * (1.0 + 0.08 * pulse)
		var spot := Rect2(_points[_current] - halo, halo * 2.0)
		draw_texture_rect(_shade, spot, false, Color(1.0, 0.78, 0.4, 0.28 + 0.2 * pulse))
	_frame(map)


## A road from scene to scene, bowed a little like a track across country. A road to a scene
## open now runs with moving dashes of bright ink.
func _road(start: Vector2, end: Vector2, painted: bool, open: bool) -> void:
	var direction := (end - start).normalized()
	var padding := minf(
		71.0 / maxf(absf(direction.x), 0.001), 23.0 / maxf(absf(direction.y), 0.001)
	)
	var from := start + direction * padding
	var to := end - direction * padding
	var bow := Vector2(-direction.y, direction.x) * from.distance_to(to) * 0.08
	var points := PackedVector2Array()
	for i in 17:
		var t := i / 16.0
		points.append(from.lerp(to, t) + bow * sin(t * PI))
	if not painted:
		draw_polyline(points, Color("798c8b"), 3.0, true)
		return
	draw_polyline(points, INK, 5.5, true)
	draw_polyline(points, ROAD, 2.5, true)
	if open:
		_dashes(points, fposmod(_time * 26.0, 18.0))


func _dashes(points: PackedVector2Array, shift: float) -> void:
	var walked := -shift
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var length := a.distance_to(b)
		var along := 0.0
		while along < length:
			var phase := fposmod(walked + along, 18.0)
			var step := minf(length - along, (9.0 - phase) if phase < 9.0 else (18.0 - phase))
			if phase < 9.0:
				draw_line(
					a.lerp(b, along / length), a.lerp(b, (along + step) / length), OPEN_ROAD, 2.6
				)
			along += maxf(step, 0.5)
		walked += length


## Shadows of clouds crossing the painted land, slowly, from the west.
func _clouds(map: Rect2) -> void:
	for i in CLOUDS:
		var speed := 9.0 + 4.0 * (i % 3)
		var span := map.size.x + 520.0
		var x := fposmod(i * 263.0 + _time * speed, span) - 260.0
		var y := map.size.y * (0.12 + 0.19 * i) + sin(_time * 0.05 + i) * 20.0
		var reach := Vector2(190.0 + 50.0 * (i % 2), 90.0 + 20.0 * (i % 3))
		var cloud := Rect2(Vector2(x, y) - reach, reach * 2.0).intersection(map)
		if cloud.has_area():
			var whole := Rect2(Vector2(x, y) - reach, reach * 2.0)
			var uv := Rect2((cloud.position - whole.position) / whole.size, cloud.size / whole.size)
			var region := Rect2(uv.position * 64.0, uv.size * 64.0)
			draw_texture_rect_region(_shade, cloud, region, Color(0.05, 0.06, 0.1, 0.16))


## A gilt frame round the map with corner studs.
func _frame(map: Rect2) -> void:
	draw_rect(map.grow(5.0), INK, false, 6.0)
	draw_rect(map.grow(2.0), GOLD, false, 2.5)
	draw_rect(map.grow(-3.0), Color(GOLD, 0.45), false, 1.0)
	for corner: Vector2 in [
		map.position,
		Vector2(map.end.x, map.position.y),
		map.end,
		Vector2(map.position.x, map.end.y)
	]:
		draw_circle(corner, 7.0, INK)
		draw_circle(corner, 5.0, GOLD)
		draw_circle(corner + Vector2(-1.2, -1.2), 1.8, Color("f6dfa6"))


## A scene's plaque: dark wood with a gilt edge, brighter for the scene to fight next.
static func _plaque(pin: Button, state: String, current: bool) -> void:
	var face := (
		{
			"open": Color(0.12, 0.09, 0.06, 0.86),
			"won": Color(0.08, 0.1, 0.07, 0.8),
			"closed": Color(0.07, 0.07, 0.08, 0.66),
		}[state]
		as Color
	)
	var edge := (
		{"open": GOLD, "won": Color("7d9a6b"), "closed": Color(0.45, 0.45, 0.45, 0.5)}[state]
		as Color
	)
	var text := (
		{"open": Color("ffdfab"), "won": Color("b8d6a8"), "closed": Color("a1a9ae")}[state] as Color
	)
	if current:
		edge = Color("ffd27a")
		face = Color(0.2, 0.13, 0.06, 0.92)
	for name: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = face.lightened(0.12) if name.begins_with("hover") else face
		style.border_color = edge
		style.set_border_width_all(2 if current else 1)
		style.set_corner_radius_all(4)
		style.shadow_color = Color(0, 0, 0, 0.45)
		style.shadow_size = 4
		style.shadow_offset = Vector2(1, 2)
		style.set_content_margin_all(6.0)
		pin.add_theme_stylebox_override(name, style)
	for name: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		pin.add_theme_color_override(name, text)


static func _soft_disc() -> GradientTexture2D:
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
	var disc := GradientTexture2D.new()
	disc.gradient = fade
	disc.width = 64
	disc.height = 64
	disc.fill = GradientTexture2D.FILL_RADIAL
	disc.fill_from = Vector2(0.5, 0.5)
	disc.fill_to = Vector2(1.0, 0.5)
	return disc
