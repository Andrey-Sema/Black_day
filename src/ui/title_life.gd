class_name TitleLife
extends Control
## What moves in the painted title view besides smoke and embers: candlelight in the keep's
## windows and the fires on the horizon breathing (drawn here, added onto the painting), crows
## crossing the sky and the pennant on the roof flying in the wind (TitleFlag). Spots are in
## the desktop painting's UV.

## Window panes of the keep: centre and size (UV of title_backdrop.png).
const WINDOWS: Array[Rect2] = [
	Rect2(0.599, 0.444, 0.009, 0.034),
	Rect2(0.709, 0.444, 0.009, 0.034),
	Rect2(0.810, 0.447, 0.009, 0.034),
	Rect2(0.625, 0.252, 0.0073, 0.028),
	Rect2(0.706, 0.252, 0.0073, 0.028),
	Rect2(0.517, 0.641, 0.0052, 0.028),
	Rect2(0.531, 0.641, 0.0052, 0.028),
]
## Fires burning on the horizon: centre and reach (UV).
const FIRES: Array[Rect2] = [
	Rect2(0.33, 0.585, 0.09, 0.035),
	Rect2(0.43, 0.565, 0.07, 0.03),
	Rect2(0.94, 0.46, 0.06, 0.04),
]
## The pennant on the roof: its rectangle in the painting (UV), pole on the left.
const PENNANT := Rect2(0.612, 0.062, 0.088, 0.054)
const CROWS: int = 6
const CANDLE := Color(1.0, 0.52, 0.16)

static var _glow: GradientTexture2D

## Where the painting is drawn (screen px) and the title's clock.
var painting := Rect2()
var clock: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var light := CanvasItemMaterial.new()
	light.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = light


func show_over(art: Rect2, at: float) -> void:
	painting = art
	clock = at
	queue_redraw()


func _draw() -> void:
	paint(self, painting, clock)


## Candlelit windows and fire glow over the painting drawn at [param art] (screen px).
static func paint(canvas: CanvasItem, art: Rect2, time: float) -> void:
	var glow := _radial()
	for i in FIRES.size():
		var fire := FIRES[i]
		var breath := 0.65 + 0.2 * sin(time * 0.9 + i * 2.1) + 0.15 * sin(time * 2.7 + i)
		var reach := fire.size * art.size * (1.0 + 0.08 * sin(time * 0.5 + i))
		var centre := art.position + fire.position * art.size
		canvas.draw_texture_rect(
			glow, Rect2(centre - reach, reach * 2.0), false, Color(1.0, 0.42, 0.12, 0.16 * breath)
		)
	for i in WINDOWS.size():
		var pane := WINDOWS[i]
		# Each window has its own candle: a slow sway and a quick flicker.
		var flame := (
			0.75 + 0.15 * sin(time * (1.3 + i * 0.37) + i) + 0.1 * sin(time * 9.7 + i * 3.1)
		)
		var half := pane.size * art.size * 0.5
		var centre := art.position + pane.position * art.size
		canvas.draw_rect(Rect2(centre - half, half * 2.0), Color(CANDLE, 0.8 * flame))
		var halo := half * Vector2(4.5, 2.6)
		canvas.draw_texture_rect(
			glow, Rect2(centre - halo, halo * 2.0), false, Color(CANDLE, 0.24 * flame)
		)


## Crows crossing the sky in a loose line, wings beating, now and then gliding.
static func crows(canvas: CanvasItem, area: Rect2, time: float) -> void:
	var lap := 46.0
	var phase := fposmod(time / lap, 1.0)
	var lead := Vector2(lerpf(-0.1, 1.1, phase) * area.size.x, area.size.y * 0.2)
	lead.y += sin(time * 0.21) * area.size.y * 0.04
	for i in CROWS:
		var offset := Vector2(-i * 34.0 - (i % 2) * 12.0, (i % 3) * 14.0 - i * 3.0)
		var at := area.position + lead + offset + Vector2(0, sin(time * 0.8 + i) * 5.0)
		var beat := sin(time * (7.5 + i * 0.6) + i * 1.9)
		var glide := smoothstep(0.6, 0.9, sin(time * 0.37 + i))
		var tip := -3.5 * beat * (1.0 - glide) - 1.0
		var span := 6.0 + (i % 2)
		canvas.draw_polyline(
			PackedVector2Array([at + Vector2(-span, tip), at, at + Vector2(span, tip)]),
			Color(0.04, 0.03, 0.04, 0.85),
			1.6
		)


static func _radial() -> GradientTexture2D:
	if _glow == null:
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
		fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
		_glow = GradientTexture2D.new()
		_glow.gradient = fade
		_glow.width = 64
		_glow.height = 64
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
	return _glow
