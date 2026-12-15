class_name FpsLabel
extends Label
## Frames per second in the corner of the screen (0.18.0: an option, to compare how the game
## runs on different computers). Updated twice a second, coloured by how smooth it is.

const PERIOD: float = 0.5
const SMOOTH := Color("99c27a")
const FAIR := Color("f2c94c")
const SLOW := Color("ff6a55")

var _since: float = PERIOD
var _tint := Color.TRANSPARENT


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_theme_font_size_override("font_size", 16)
	add_theme_color_override("font_outline_color", Color.BLACK)
	add_theme_constant_override("outline_size", 5)
	visible = false


func _process(delta: float) -> void:
	var probe_at := Time.get_ticks_usec()
	_probe_process(delta)
	DrawProbe.add(DrawProbe.Slot.OTHER_UI, probe_at)


func _probe_process(delta: float) -> void:
	if not visible:
		return
	_since += delta
	if _since >= PERIOD:
		_since = 0.0
		show_rate(roundi(Engine.get_frames_per_second()))


## Shows [param rate] frames per second.
func show_rate(rate: int) -> void:
	text = "FPS %d" % rate
	var tint := SMOOTH if rate >= 55 else (FAIR if rate >= 30 else SLOW)
	if tint != _tint:  # a theme override relayouts the label: only when the band changes
		_tint = tint
		add_theme_color_override("font_color", tint)
