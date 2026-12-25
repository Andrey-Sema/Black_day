class_name OptionRows
extends RefCounted
## Building blocks of the options window: the banner, section headings and setting rows
## (the name and a line on what it does on the left, the control on the right).

## The numbers are the rules' own (tests/unit/test_challenge_levels.gd compares them).
const CHALLENGE_HINT: String = (
	"Easy: 8000 gold for the first battle and room for mistakes. Medium: 6500 gold, the enemy"
	+ " has 20% more, traitors and saboteurs strike more often. Hard: 6000 gold, the enemy has"
	+ " 56% more, two fronts and dread. A scene keeps the level it started with."
)
const COVER := "res://assets/art/ui/title/title_backdrop_mobile.png"
const GOLD := UiTheme.GOLD
const MUTED := UiTheme.MUTED
const ROW_FILL := Color("1d2228")
const ROW_TRIM := Color("2c3138")
const CONTROL_WIDTH: float = 250.0


## The banner over the pages: castle art, the title, a note and a close button.
static func add_cover(layout: VBoxContainer, on_close: Callable) -> void:
	var header := Control.new()
	header.custom_minimum_size.y = 96
	header.clip_contents = true
	layout.add_child(header)
	var art := TextureRect.new()
	# Ten megabytes for a banner: in memory only while somebody looks at it.
	var hang := func() -> void:
		art.texture = load(COVER) as Texture2D if header.is_visible_in_tree() else null
	header.visibility_changed.connect(hang)
	header.tree_entered.connect(hang)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := TextureRect.new()
	shade.texture = _shade_texture()
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(words)
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	words.offset_left = 26.0
	words.offset_right = -80.0
	var label := Label.new()
	label.text = "Game options"
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_color", GOLD)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_y", 2)
	words.add_child(label)
	var note := Label.new()
	note.text = "Changes take effect when you press Apply."
	note.add_theme_color_override("font_color", Color("cfc6b8"))
	note.add_theme_font_size_override("font_size", 14)
	words.add_child(note)
	var close := Button.new()
	close.text = "×"
	close.tooltip_text = "Close (Esc)"
	close.custom_minimum_size = Vector2(44.0, 40.0)
	close.add_theme_font_size_override("font_size", 22)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	close.shortcut = Shortcut.new()
	close.shortcut.events = [escape]
	close.pressed.connect(on_close)
	header.add_child(close)
	close.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	close.position = Vector2(-58.0, 14.0)
	var rule := TextureRect.new()
	rule.texture = UiTheme.fade_line()
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(rule)
	rule.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	rule.offset_top = -2.0


## Dark on the left (under the words), clearer to the right where the art shows.
static func _shade_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color("0b1016f0"))
	gradient.set_color(1, Color("0b101670"))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 64
	texture.height = 4
	return texture


static func add_heading(body: VBoxContainer, key: String) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = 4.0 if body.get_child_count() == 0 else 10.0
	body.add_child(gap)
	body.add_child(UiTheme.heading(key, 19))


## A setting row: [param title_text] and [param hint] on the left, [param control] on the right.
static func add_row(
	body: VBoxContainer, title_text: String, hint: String, control: Control
) -> PanelContainer:
	var row := PanelContainer.new()
	var plate := UiTheme.plate(ROW_FILL, ROW_TRIM, 0.0, 6)
	plate.content_margin_left = 14.0
	plate.content_margin_right = 12.0
	plate.content_margin_top = 8.0
	plate.content_margin_bottom = 8.0
	row.add_theme_stylebox_override("panel", plate)
	body.add_child(row)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 14)
	row.add_child(line)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 1)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(words)
	var label := Label.new()
	label.text = title_text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", UiTheme.INK_BRIGHT)
	words.add_child(label)
	if not hint.is_empty():
		var detail := Label.new()
		detail.text = hint
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.add_theme_color_override("font_color", MUTED)
		detail.add_theme_font_size_override("font_size", 13)
		words.add_child(detail)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not hint.is_empty():
		control.tooltip_text = hint
	line.add_child(control)
	return row


static func add_picker(
	body: VBoxContainer,
	title_text: String,
	hint: String,
	picker: OptionButton,
	items: Array,
	index: int
) -> PanelContainer:
	for item: String in items:
		picker.add_item(item)
	picker.select(index)
	picker.custom_minimum_size = Vector2(CONTROL_WIDTH, 38.0)
	picker.fit_to_longest_item = false
	return add_row(body, title_text, hint, picker)


## The decorative destruction setting is a discrete slider, not a percentage slider.
static func add_debris_slider(body: VBoxContainer, slider: HSlider, value: int) -> void:
	var box := HBoxContainer.new()
	box.custom_minimum_size.x = CONTROL_WIDTH
	box.add_theme_constant_override("separation", 10)
	slider.min_value = 0
	slider.max_value = 2
	slider.step = 1
	slider.tick_count = 3
	slider.ticks_on_borders = true
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size.y = 38.0
	box.add_child(slider)
	var shown := Label.new()
	shown.custom_minimum_size.x = 56.0
	shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shown.add_theme_color_override("font_color", GOLD)
	box.add_child(shown)
	var show_value := func(v: float) -> void:
		shown.text = "Off" if roundi(v) == 0 else str(roundi(v))
	slider.value_changed.connect(show_value)
	slider.value = value
	show_value.call(float(value))
	add_row(
		body,
		"Destruction particles",
		"Off hides decorative debris. Level 1 is normal; level 2 adds debris and dust.",
		box
	)


## A volume row: the slider with its value (or Off) beside it.
static func add_slider(body: VBoxContainer, title_text: String, value: int) -> HSlider:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.custom_minimum_size.x = CONTROL_WIDTH + 60.0
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 5
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size.y = 24.0
	box.add_child(slider)
	var shown := Label.new()
	shown.custom_minimum_size.x = 56.0
	shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shown.add_theme_color_override("font_color", GOLD)
	var chip := UiTheme.plate(Color("101317"), Color("3d3730"), 0.0, 4)
	chip.content_margin_top = 3.0
	chip.content_margin_bottom = 3.0
	shown.add_theme_stylebox_override("normal", chip)
	box.add_child(shown)
	var show_value := func(v: float) -> void:
		shown.text = TranslationServer.translate("Off") if roundi(v) <= 0 else "%d%%" % roundi(v)
	show_value.call(float(value))
	slider.value_changed.connect(show_value)
	add_row(body, title_text, "", box)
	return slider


static func add_toggle(
	body: VBoxContainer, button: CheckButton, text: String, hint: String, value: bool
) -> PanelContainer:
	button.text = ""
	button.tooltip_text = text
	button.button_pressed = value
	button.focus_mode = Control.FOCUS_ALL
	var line := add_row(body, text, hint, button)
	line.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	line.gui_input.connect(_click_row.bind(button))
	return line


## A click on the words of a switch row flips the switch.
static func _click_row(event: InputEvent, button: CheckButton) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if not button.disabled:
		button.button_pressed = not button.button_pressed


static func enemy_tactics(body: VBoxContainer, picker: OptionButton, index: int) -> PanelContainer:
	var row := add_picker(
		body,
		"Enemy tactics",
		"Applies to new story defenses on the C++ core. Changes decisions without stat bonuses.",
		picker,
		["Classic tactics", "Adaptive tactics", "Relentless tactics"],
		index
	)
	picker.set_item_tooltip(0, "Original siege orders. Nearby defenders can lure attackers away.")
	picker.set_item_tooltip(1, "Attackers counter cavalry and push past distant decoys.")
	picker.set_item_tooltip(
		2, "Watch the flanks after heavy losses at the gate. Breaches can bring reserves early."
	)
	return row
