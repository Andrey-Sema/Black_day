class_name CampWindow
extends Window
## The frame of the camp's own windows (the equipment market and forge, the heroes and
## captains): dark iron, a gold title, the player's gold, a close button that Esc presses, and
## a size that follows the screen. Children fill [member body].

const EDGE := 24

var body := VBoxContainer.new()
var _design := Vector2i(1040, 700)
var _heading := Label.new()
var _purse := Label.new()


func _init() -> void:
	size = _design
	unresizable = true
	transient = true
	borderless = true
	close_requested.connect(hide)
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var plate := UiTheme.plate(Color("15181d"), Color("8a6c48"), 14.0, 10)
	plate.border_width_top = 2
	frame.add_theme_stylebox_override("panel", plate)
	add_child(frame)
	body.add_theme_constant_override("separation", 10)
	frame.add_child(body)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	body.add_child(header)
	_heading.add_theme_font_size_override("font_size", 25)
	_heading.add_theme_color_override("font_color", UiTheme.GOLD)
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_heading)
	_purse.add_theme_font_size_override("font_size", 19)
	_purse.add_theme_color_override("font_color", Color("f2c94c"))
	header.add_child(_purse)
	var close := Button.new()
	close.text = "×"
	close.tooltip_text = "Close (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(44.0, 38.0)
	close.add_theme_font_size_override("font_size", 22)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	close.shortcut = Shortcut.new()
	close.shortcut.events = [escape]
	close.pressed.connect(hide)
	header.add_child(close)
	hide()


func _ready() -> void:
	get_parent().get_viewport().size_changed.connect(_fit_if_visible)


## Shows the window in the middle of the screen, never larger than it.
func present() -> void:
	_fit()
	show()


func compact() -> bool:
	return size.x < 760


func _fit() -> void:
	var space := Vector2i(get_parent().get_viewport().get_visible_rect().size)
	size = Vector2i(clampi(space.x - EDGE, 1, _design.x), clampi(space.y - EDGE, 1, _design.y))
	position = (space - size) / 2


func _fit_if_visible() -> void:
	if visible:
		_fit()


static func words(host: Container, text: String, tint := UiTheme.INK, font_size: int = 15) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", tint)
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(label)
	return label


static func picture(host: Container, texture: Texture2D, side: Vector2) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture
	image.custom_minimum_size = side
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(image)
	return image


static func press(
	host: Container, text: String, action: Callable, locked: bool = false, main: bool = false
) -> Button:
	var button := Button.new()
	button.text = text
	button.disabled = locked
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 34.0
	button.pressed.connect(action)
	if main:
		UiTheme.primary(button)
	host.add_child(button)
	return button


## A plate with a column in it: one card of a list.
static func card(host: Container, edge := UiTheme.TRIM, fill := UiTheme.SURFACE) -> VBoxContainer:
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiTheme.plate(fill, edge, 9.0, 6))
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.add_child(frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	frame.add_child(column)
	return column


static func empty(host: Node) -> void:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
