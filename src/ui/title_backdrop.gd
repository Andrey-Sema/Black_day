class_name TitleBackdrop
extends Control
## The picture behind the title menu: the keep against a sky red with fires, smoke rising
## from behind it and embers drifting up. Behind the pause menu it only darkens the battle
## and the side the menu stands on. Drawn by hand each frame, nothing to load but the keep.

const KEEP := preload("res://assets/art/fortress/stonewatch/keep.png")
const SKY_TOP := Color("07080d")
const SKY_MID := Color("2a1418")
const HORIZON := Color("b4461c")
const HILLS := Color("120d12")
const GROUND := Color("0a0809")
## Firelight on the keep's stones.
const KEEP_TINT := Color(0.46, 0.33, 0.3)
const SMOKE_TINT := Color(0.2, 0.13, 0.12)
const EMBERS: int = 70
const SMOKE: int = 9

## True behind the title menu; false behind the pause menu (the battle shows through).
var scenery: bool = true
var _time: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	if scenery:
		queue_redraw()


func _draw() -> void:
	var area := Rect2(Vector2.ZERO, size)
	if area.size.x < 1.0 or area.size.y < 1.0:
		return
	if scenery:
		_sky(area)
		_hills(area)
		_smoke(area)
		_keep(area)
		_ground(area)
		_embers(area)
	else:
		draw_rect(area, Color(0.02, 0.03, 0.05, 0.62))
	_menu_side(area)


func _sky(area: Rect2) -> void:
	var w := area.size.x
	var h := area.size.y
	var mid := h * 0.45
	var low := h * 0.78
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, mid), Vector2(0, mid)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_MID, SKY_MID])
	)
	# The glow of fires beyond the hills breathes slowly.
	var glow := HORIZON.lerp(SKY_MID, 0.15 + 0.1 * sin(_time * 0.7))
	draw_polygon(
		PackedVector2Array([Vector2(0, mid), Vector2(w, mid), Vector2(w, low), Vector2(0, low)]),
		PackedColorArray([SKY_MID, SKY_MID, glow, glow])
	)


func _hills(area: Rect2) -> void:
	var w := area.size.x
	var h := area.size.y
	var points := PackedVector2Array([Vector2(0, h)])
	var steps := 24
	for i in steps + 1:
		var x := w * i / steps
		var y := h * (0.7 - 0.035 * sin(i * 0.9) - 0.02 * sin(i * 2.3 + 1.0))
		points.append(Vector2(x, y))
	points.append(Vector2(w, h))
	draw_colored_polygon(points, HILLS)
	# Far towers on the hills: the other keeps of the march, already burning.
	for spot: float in [0.16, 0.38, 0.95]:
		var x := w * spot
		var foot := h * (0.7 - 0.035 * sin(spot * steps * 0.9))
		var width := h * 0.022
		var top := foot - h * 0.075
		draw_rect(Rect2(x - width, top, width * 2.0, foot - top + 4.0), HILLS)
		for merlon in 3:
			var left := x - width + merlon * width * 0.8
			draw_rect(Rect2(left, top - width * 0.5, width * 0.4, width * 0.5), HILLS)
		draw_circle(Vector2(x + width * 0.3, top - width * 1.2), width * 0.5, Color(HORIZON, 0.25))


## Columns of smoke from behind the keep: soft discs that rise, swell and fade.
func _smoke(area: Rect2) -> void:
	var base := _keep_rect(area)
	for i in SMOKE:
		var phase := fposmod(_time * 0.035 + i / float(SMOKE), 1.0)
		var source_x := base.position.x + base.size.x * (0.2 + 0.6 * _hash(i, 1))
		var x := source_x + phase * area.size.x * 0.12 + sin(_time * 0.3 + i) * 12.0
		var y := base.position.y + base.size.y * 0.2 - phase * area.size.y * 0.55
		var radius := area.size.y * (0.04 + 0.11 * phase)
		var alpha := 0.5 * sin(phase * PI)
		# A soft edge: a wide faint disc around a denser core.
		draw_circle(Vector2(x, y), radius, Color(SMOKE_TINT, alpha * 0.3))
		draw_circle(Vector2(x, y), radius * 0.7, Color(SMOKE_TINT, alpha * 0.35))


func _keep(area: Rect2) -> void:
	var place := _keep_rect(area)
	# The hill the keep stands on.
	var mound := PackedVector2Array()
	for i in 13:
		var t := i / 12.0
		var x := lerpf(place.position.x - place.size.x * 0.35, place.end.x + place.size.x * 0.35, t)
		var y := place.end.y - place.size.y * 0.06 * sin(t * PI)
		mound.append(Vector2(x, y))
	mound.append(Vector2(mound[mound.size() - 1].x, area.size.y))
	mound.append(Vector2(mound[0].x, area.size.y))
	draw_colored_polygon(mound, GROUND)
	var flicker := 1.0 + 0.04 * sin(_time * 5.3) + 0.03 * sin(_time * 8.1)
	draw_texture_rect(KEEP, place, false, KEEP_TINT * flicker)


func _ground(area: Rect2) -> void:
	var w := area.size.x
	var h := area.size.y
	var top := h * 0.9
	draw_polygon(
		PackedVector2Array([Vector2(0, top), Vector2(w, top), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([Color(GROUND, 0.0), Color(GROUND, 0.0), GROUND, GROUND])
	)


## Sparks carried up by the heat, each on its own path (no random generator: a hash).
func _embers(area: Rect2) -> void:
	for i in EMBERS:
		var speed := 0.04 + 0.06 * _hash(i, 2)
		var phase := fposmod(_time * speed + _hash(i, 3), 1.0)
		var x := area.size.x * (0.3 + 0.7 * _hash(i, 4)) + sin(_time * 1.3 + i) * 18.0
		var y := area.size.y * (1.0 - phase * 1.1)
		var bright := sin(phase * PI) * (0.6 + 0.4 * sin(_time * 9.0 + i * 1.7))
		var spark := Color(1.0, 0.55 + 0.3 * _hash(i, 5), 0.2, clampf(bright, 0.0, 1.0))
		draw_circle(Vector2(x, y), 1.2 + 1.6 * _hash(i, 6), spark)


## The menu's side of the screen is darker so its words read over any picture.
func _menu_side(area: Rect2) -> void:
	var edge := minf(area.size.x * 0.55, 760.0)
	var dark := Color(0.02, 0.025, 0.035, 0.92)
	var clear := Color(dark, 0.0)
	draw_polygon(
		PackedVector2Array(
			[Vector2(0, 0), Vector2(edge, 0), Vector2(edge, area.size.y), Vector2(0, area.size.y)]
		),
		PackedColorArray([dark, clear, clear, dark])
	)


## The keep stands on the right, its foot on the hills.
func _keep_rect(area: Rect2) -> Rect2:
	var height := area.size.y * 0.62
	var width := height * KEEP.get_width() / float(KEEP.get_height())
	var x := area.size.x * 0.72 - width * 0.5
	return Rect2(x, area.size.y * 0.84 - height, width, height)


static func _hash(index: int, salt: int) -> float:
	return float(absi(hash(index * 7919 + salt * 104729)) % 10000) / 10000.0
