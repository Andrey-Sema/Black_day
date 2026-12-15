class_name DoctrineGlyph
extends Control
## Small drawings of the doctrine window, painted in code: a branch emblem on a round shield,
## a row of rank pips, a rank medallion with the path to its neighbours, and a mana crystal.

enum Kind { EMBLEM, PIPS, MEDAL, CRYSTAL }
enum Status { STUDIED, NEXT, LOCKED }

## Accent colour of each branch (DoctrineCatalog.BRANCHES).
const TINTS: Dictionary[String, Color] = {
	"ledger": Color("d9aa4f"),
	"war": Color("cf5f4f"),
	"castle": Color("86a5c2"),
	"lies": Color("a27ed0"),
	"house": Color("62b592"),
}
const DARK := Color("14171c")
const DIM := Color("4a4640")

var kind := Kind.EMBLEM
var branch: String = "ledger":
	set(value):
		branch = value
		queue_redraw()
## Pips filled, or the number on a medallion.
var value: int = 0:
	set(number):
		value = number
		queue_redraw()
var total: int = DoctrineCatalog.RANKS
var status := Status.LOCKED:
	set(next):
		status = next
		queue_redraw()
## Medallions draw the path up to the rank before and down to the rank after.
var link_up: bool = true
var link_down: bool = true


static func make(of_kind: Kind, minimum: Vector2) -> DoctrineGlyph:
	var glyph := DoctrineGlyph.new()
	glyph.kind = of_kind
	glyph.custom_minimum_size = minimum
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return glyph


static func tint(of_branch: String) -> Color:
	return TINTS.get(of_branch, UiTheme.GOLD)


func _draw() -> void:
	var probe_at := Time.get_ticks_usec()
	_probe_draw()
	DrawProbe.add(DrawProbe.Slot.GLYPH, probe_at)


func _probe_draw() -> void:
	match kind:
		Kind.EMBLEM:
			_draw_emblem()
		Kind.PIPS:
			_draw_pips()
		Kind.MEDAL:
			_draw_medal()
		Kind.CRYSTAL:
			draw_crystal(self, size * 0.5, minf(size.x, size.y) * 0.5)


func _draw_emblem() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 1.0
	var accent := tint(branch)
	draw_circle(center, radius, accent.darkened(0.55))
	draw_circle(center, radius * 0.86, DARK.lerp(accent, 0.12))
	draw_arc(center, radius - 0.5, 0.0, TAU, 48, accent, maxf(1.5, radius * 0.08), true)
	var unit := radius * 0.5
	var ink := accent.lightened(0.2)
	var line := maxf(1.5, radius * 0.1)
	match branch:
		"ledger":
			_scales(center, unit, ink, line)
		"war":
			_swords(center, unit, ink, line)
		"castle":
			_tower(center, unit, ink)
		"lies":
			_eye(center, unit, ink, line)
		_:
			_crown(center, unit, ink)


func _scales(c: Vector2, u: float, ink: Color, line: float) -> void:
	draw_line(c + Vector2(0, -u * 1.05), c + Vector2(0, u * 0.95), ink, line, true)
	draw_line(c + Vector2(-u * 1.1, -u * 0.6), c + Vector2(u * 1.1, -u * 0.6), ink, line, true)
	draw_line(c + Vector2(-u * 0.55, u * 0.95), c + Vector2(u * 0.55, u * 0.95), ink, line, true)
	for side: float in [-1.0, 1.0]:
		var hook := c + Vector2(side * u * 1.0, -u * 0.6)
		var pan := hook + Vector2(0, u * 0.85)
		draw_line(hook, pan + Vector2(-u * 0.38, 0), ink, line * 0.6, true)
		draw_line(hook, pan + Vector2(u * 0.38, 0), ink, line * 0.6, true)
		draw_arc(pan, u * 0.4, 0.0, PI, 12, ink, line, true)
	draw_circle(c + Vector2(0, -u * 1.08), line * 1.1, ink)


func _swords(c: Vector2, u: float, ink: Color, line: float) -> void:
	for side: float in [-1.0, 1.0]:
		var tip := c + Vector2(side * u * 1.05, -u * 1.05)
		var hilt := c + Vector2(-side * u * 0.7, u * 0.7)
		draw_line(tip, hilt, ink, line * 1.25, true)
		var across := Vector2(side, side).normalized() * u * 0.42
		draw_line(hilt - across, hilt + across, ink, line, true)
		draw_line(hilt, hilt + Vector2(-side * u * 0.32, u * 0.32), ink, line * 1.3, true)


func _tower(c: Vector2, u: float, ink: Color) -> void:
	var w := u * 0.8
	var top := -u * 0.75
	var bottom := u * 1.05
	var merlon := w * 2.0 / 5.0
	var shape := PackedVector2Array()
	shape.append(c + Vector2(-w, bottom))
	shape.append(c + Vector2(-w, top - u * 0.35))
	for i in 5:
		var x0 := -w + merlon * i
		var high := i % 2 == 0
		var y := top - u * 0.35 if high else top
		shape.append(c + Vector2(x0, y))
		shape.append(c + Vector2(x0 + merlon, y))
	shape.append(c + Vector2(w, bottom))
	draw_colored_polygon(shape, ink)
	var door := PackedVector2Array(
		[
			c + Vector2(-u * 0.3, bottom),
			c + Vector2(-u * 0.3, u * 0.45),
			c + Vector2(0, u * 0.18),
			c + Vector2(u * 0.3, u * 0.45),
			c + Vector2(u * 0.3, bottom),
		]
	)
	draw_colored_polygon(door, DARK)
	draw_rect(Rect2(c + Vector2(-u * 0.12, -u * 0.35), Vector2(u * 0.24, u * 0.4)), DARK)


func _eye(c: Vector2, u: float, ink: Color, line: float) -> void:
	var points := PackedVector2Array()
	for i in 25:
		var t := float(i) / 24.0
		var x := lerpf(-u * 1.15, u * 1.15, t)
		points.append(c + Vector2(x, -sin(t * PI) * u * 0.72))
	for i in range(23, 0, -1):
		var t := float(i) / 24.0
		var x := lerpf(-u * 1.15, u * 1.15, t)
		points.append(c + Vector2(x, sin(t * PI) * u * 0.72))
	draw_colored_polygon(points, ink)
	draw_circle(c, u * 0.5, DARK)
	draw_circle(c, u * 0.24, ink)
	draw_line(c + Vector2(-u * 1.0, u * 1.0), c + Vector2(u * 1.0, u * 1.0), ink, line * 0.7, true)


func _crown(c: Vector2, u: float, ink: Color) -> void:
	var base := u * 0.75
	var shape := PackedVector2Array(
		[
			c + Vector2(-u * 1.05, base),
			c + Vector2(-u * 1.1, -u * 0.55),
			c + Vector2(-u * 0.5, u * 0.05),
			c + Vector2(0, -u * 0.85),
			c + Vector2(u * 0.5, u * 0.05),
			c + Vector2(u * 1.1, -u * 0.55),
			c + Vector2(u * 1.05, base),
		]
	)
	draw_colored_polygon(shape, ink)
	draw_rect(Rect2(c + Vector2(-u * 1.05, base + u * 0.12), Vector2(u * 2.1, u * 0.3)), ink)
	for point: Vector2 in [Vector2(-1.1, -0.55), Vector2(0, -0.85), Vector2(1.1, -0.55)]:
		draw_circle(c + point * u + Vector2(0, -u * 0.16), u * 0.17, ink)
	draw_circle(c + Vector2(0, u * 0.32), u * 0.16, DARK)


func _draw_pips() -> void:
	var count := maxi(1, total)
	var gap := clampf(size.x * 0.012, 2.0, 5.0)
	var width := (size.x - gap * (count - 1)) / count
	var height := size.y
	var accent := tint(branch)
	for i in count:
		var rect := Rect2(Vector2(i * (width + gap), 0), Vector2(width, height))
		if i < value:
			draw_rect(rect, accent)
			draw_rect(
				Rect2(rect.position, Vector2(rect.size.x, height * 0.35)), Color(1, 1, 1, 0.18)
			)
		elif i == value:
			draw_rect(rect, accent.darkened(0.7))
			draw_rect(rect, accent, false, 1.0)
		else:
			draw_rect(rect, Color("101317"))
			draw_rect(rect, Color("37332e"), false, 1.0)


func _draw_medal() -> void:
	var center := Vector2(size.x * 0.5, minf(size.y * 0.5, 30.0))
	var radius := minf(size.x * 0.5 - 3.0, 17.0)
	var accent := tint(branch)
	var walked := accent.darkened(0.15)
	var path := maxf(2.0, radius * 0.16)
	var studied := status == Status.STUDIED
	if link_up:
		var up_color := walked if status != Status.LOCKED else DIM
		draw_line(Vector2(center.x, 0), center - Vector2(0, radius), up_color, path)
	if link_down:
		var down_color := walked if studied else DIM
		draw_line(center + Vector2(0, radius), Vector2(center.x, size.y), down_color, path)
	match status:
		Status.STUDIED:
			draw_circle(center, radius, accent)
			draw_circle(center, radius * 0.78, accent.darkened(0.25))
		Status.NEXT:
			draw_circle(center, radius + 4.0, Color(accent, 0.18))
			draw_circle(center, radius, DARK)
			draw_arc(center, radius - 1.0, 0.0, TAU, 40, accent, 2.5, true)
		Status.LOCKED:
			draw_circle(center, radius, Color("181b20"))
			draw_arc(center, radius - 0.5, 0.0, TAU, 40, DIM, 1.5, true)
	var font := get_theme_default_font()
	var text := str(value)
	var font_size := int(radius * 0.95)
	var ink := DARK if studied else (UiTheme.GOLD if status == Status.NEXT else UiTheme.FAINT)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var baseline := center.y + font.get_ascent(font_size) * 0.5 - font.get_descent(font_size) * 0.35
	draw_string(
		font,
		Vector2(center.x - width * 0.5, baseline),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size,
		ink
	)


## A mana crystal with [param radius] around [param center] on [param canvas].
static func draw_crystal(canvas: CanvasItem, center: Vector2, radius: float) -> void:
	var r := radius * 0.92
	var top := center + Vector2(0, -r)
	var bottom := center + Vector2(0, r)
	var left := center + Vector2(-r * 0.62, -r * 0.2)
	var right := center + Vector2(r * 0.62, -r * 0.2)
	var middle := center + Vector2(0, -r * 0.2)
	canvas.draw_colored_polygon(PackedVector2Array([top, left, middle]), Color("b9e6ff"))
	canvas.draw_colored_polygon(PackedVector2Array([top, middle, right]), Color("7cc4f2"))
	canvas.draw_colored_polygon(PackedVector2Array([left, bottom, middle]), Color("4f95d6"))
	canvas.draw_colored_polygon(PackedVector2Array([middle, bottom, right]), Color("2f6aa8"))
	var outline := PackedVector2Array([top, right, bottom, left, top])
	canvas.draw_polyline(outline, Color("d9f2ff"), maxf(1.0, radius * 0.08), true)
