class_name UiTheme
extends RefCounted
## The game's look for plain widgets: buttons, pickers, switches, sliders, scroll bars, tabs,
## pop-up lists, tooltips and window frames in dark iron and old gold. [method install] lays it
## over the engine's default theme once at start, so every control that was not styled by hand
## (the top bar, the campaign buttons, dialogs, key bindings...) shares one look. Hand-made
## styles (theme overrides) still win. The small pictures (switches, ticks, arrows) are drawn
## here in code with soft edges, so there are no image files to keep in step.

const INK := Color("e4dbcc")
const INK_BRIGHT := Color("f7f0e3")
const MUTED := Color("a9a59e")
const FAINT := Color("74716c")
const GOLD := Color("f0cf8e")
const GOLD_DEEP := Color("a8753f")
const BACK := Color("12161b")
const SURFACE := Color("191d23")
const RAISED := Color("252a31")
const HOVER := Color("30343b")
const PRESSED := Color("4a3826")
const TRIM := Color("4d4339")
const TRIM_BRIGHT := Color("8a6c48")
const ACCENT := Color("c39a5f")
const DANGER := Color("c4564a")
const GOOD := Color("8fc29b")
## Panels over the battle (UiTheme.panel_style): warm dark iron and a bronze frame.
const PANEL_FILL := Color("1b1a17")
const PANEL_EDGE := Color("5b4b37")

static var _installed := false
static var _cache: Theme


## Lays the game's theme over the engine default (once; later calls do nothing).
static func install() -> void:
	if _installed:
		return
	_installed = true
	ThemeDB.get_default_theme().merge_with(build())


## The theme by itself (built once).
static func build() -> Theme:
	if _cache != null:
		return _cache
	var theme := Theme.new()
	_buttons(theme)
	_toggles(theme)
	_ranges(theme)
	_scroll_bars(theme)
	_tabs(theme)
	_lists(theme)
	_windows(theme)
	_texts(theme)
	_cache = theme
	return theme


## A flat plate: [param fill] with a [param trim] line, rounded, with [param inset] padding.
static func plate(
	fill: Color, trim: Color, inset: float = 8.0, radius: int = 6, border: int = 1
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = trim
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(inset)
	style.anti_aliasing_size = 0.8
	return style


## The battle's panels and pop-ups (command bar, campaign and stats panels, side menu, the
## wall, tower and building pop-ups, the result): dark warm iron like the title menu's cards,
## an old-gold rule along the top edge, a thin bronze frame and a soft drop shadow, so the
## panels sit over the battlefield instead of being cut out of it in flat slate blue.
## [param gilded] frames all four sides in gold (pop-ups and the result window).
static func panel_style(
	inset: float = 8.0, alpha: float = 0.93, gilded: bool = false, border: int = 1
) -> StyleBoxFlat:
	var style := plate(Color(PANEL_FILL, alpha), GOLD_DEEP if gilded else PANEL_EDGE, inset, 5)
	style.set_border_width_all(border)
	style.border_width_top = maxi(border, 2)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	style.shadow_size = 7
	style.shadow_offset = Vector2(0.0, 2.0)
	return style


## A raised button plate: a darker lip at the bottom gives it a little depth.
static func key_plate(fill: Color, trim: Color, inset := Vector2(7.0, 4.0)) -> StyleBoxFlat:
	var style := plate(fill, trim, 0.0, 5)
	style.border_width_bottom = 2
	style.content_margin_left = inset.x
	style.content_margin_right = inset.x
	style.content_margin_top = inset.y
	style.content_margin_bottom = inset.y
	return style


## The gold plate of the main action of a window (Apply, Study...).
static func primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", key_plate(Color("5b4329"), Color("a8814f")))
	button.add_theme_stylebox_override("hover", key_plate(Color("765634"), GOLD))
	button.add_theme_stylebox_override("pressed", key_plate(Color("3f2e1c"), ACCENT))
	button.add_theme_stylebox_override("hover_pressed", key_plate(Color("3f2e1c"), GOLD))
	button.add_theme_stylebox_override("disabled", key_plate(Color("2a2621"), Color("3b352e")))
	button.add_theme_color_override("font_color", Color("fff1d6"))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_disabled_color", Color("807766"))


## A section heading: gold words over a thin rule that fades out to the right.
static func heading(text: String, size: int = 19) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", GOLD)
	label.add_theme_font_size_override("font_size", size)
	box.add_child(label)
	var rule := TextureRect.new()
	rule.texture = fade_line()
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.custom_minimum_size.y = 2.0
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)
	return box


## A gold line that fades to nothing: dividers and heading rules.
static func fade_line() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(ACCENT, 0.9))
	gradient.set_color(1, Color(ACCENT, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 256
	texture.height = 2
	return texture


static func _buttons(theme: Theme) -> void:
	var normal := key_plate(RAISED, TRIM)
	var hover := key_plate(HOVER, TRIM_BRIGHT)
	var pressed := key_plate(PRESSED, ACCENT)
	var disabled := key_plate(Color("1d2025"), Color("30323a"))
	var focus := plate(Color.TRANSPARENT, Color(GOLD, 0.75), 0.0, 6)
	focus.draw_center = false
	focus.set_expand_margin_all(2.0)
	for kind: StringName in [&"Button", &"OptionButton", &"MenuButton"]:
		theme.set_stylebox(&"normal", kind, normal)
		theme.set_stylebox(&"hover", kind, hover)
		theme.set_stylebox(&"pressed", kind, pressed)
		theme.set_stylebox(&"hover_pressed", kind, pressed)
		theme.set_stylebox(&"disabled", kind, disabled)
		theme.set_stylebox(&"focus", kind, focus)
		_button_colors(theme, kind)
	# A menu button opens a list: it reads as a flat word on a bar until hovered.
	var flat := plate(Color.TRANSPARENT, Color.TRANSPARENT, 0.0, 5, 0)
	flat.content_margin_left = 8.0
	flat.content_margin_right = 8.0
	flat.content_margin_top = 4.0
	flat.content_margin_bottom = 4.0
	theme.set_stylebox(&"normal", &"MenuButton", flat)
	theme.set_icon(&"arrow", &"OptionButton", _chevron(GOLD))
	theme.set_constant(&"arrow_margin", &"OptionButton", 8)
	theme.set_constant(&"h_separation", &"Button", 6)


static func _button_colors(theme: Theme, kind: StringName) -> void:
	theme.set_color(&"font_color", kind, INK)
	theme.set_color(&"font_hover_color", kind, INK_BRIGHT)
	theme.set_color(&"font_focus_color", kind, INK_BRIGHT)
	theme.set_color(&"font_pressed_color", kind, GOLD)
	theme.set_color(&"font_hover_pressed_color", kind, GOLD)
	theme.set_color(&"font_disabled_color", kind, FAINT)
	theme.set_color(&"icon_normal_color", kind, Color(1, 1, 1, 0.92))
	theme.set_color(&"icon_disabled_color", kind, Color(1, 1, 1, 0.35))


static func _toggles(theme: Theme) -> void:
	var hover := plate(Color(1, 1, 1, 0.045), Color.TRANSPARENT, 0.0, 5, 0)
	var still := plate(Color.TRANSPARENT, Color.TRANSPARENT, 0.0, 5, 0)
	var focus := plate(Color.TRANSPARENT, Color(GOLD, 0.55), 0.0, 5)
	focus.draw_center = false
	for style: StyleBoxFlat in [hover, still, focus]:
		style.content_margin_left = 6.0
		style.content_margin_right = 6.0
		style.content_margin_top = 3.0
		style.content_margin_bottom = 3.0
	for kind: StringName in [&"CheckButton", &"CheckBox"]:
		for state: StringName in [&"normal", &"pressed", &"disabled"]:
			theme.set_stylebox(state, kind, still)
		theme.set_stylebox(&"hover", kind, hover)
		theme.set_stylebox(&"hover_pressed", kind, hover)
		theme.set_stylebox(&"focus", kind, focus)
		_button_colors(theme, kind)
		theme.set_color(&"font_pressed_color", kind, INK_BRIGHT)
		theme.set_color(&"font_hover_pressed_color", kind, INK_BRIGHT)
		theme.set_constant(&"h_separation", kind, 10)
	theme.set_icon(&"checked", &"CheckButton", _switch(true, true))
	theme.set_icon(&"unchecked", &"CheckButton", _switch(false, true))
	theme.set_icon(&"checked_disabled", &"CheckButton", _switch(true, false))
	theme.set_icon(&"unchecked_disabled", &"CheckButton", _switch(false, false))
	theme.set_icon(&"checked", &"CheckBox", _tick_box(true, true))
	theme.set_icon(&"unchecked", &"CheckBox", _tick_box(false, true))
	theme.set_icon(&"checked_disabled", &"CheckBox", _tick_box(true, false))
	theme.set_icon(&"unchecked_disabled", &"CheckBox", _tick_box(false, false))
	theme.set_icon(&"radio_checked", &"CheckBox", _radio(true))
	theme.set_icon(&"radio_unchecked", &"CheckBox", _radio(false))


static func _ranges(theme: Theme) -> void:
	for kind: StringName in [&"HSlider", &"VSlider"]:
		var groove := plate(Color("0e1115"), Color("3a3530"), 3.0, 4)
		theme.set_stylebox(&"slider", kind, groove)
		var filled := plate(GOLD_DEEP, Color("c08a4c"), 3.0, 4)
		theme.set_stylebox(&"grabber_area", kind, filled)
		theme.set_stylebox(&"grabber_area_highlight", kind, plate(Color("c08a4c"), GOLD, 3.0, 4))
		theme.set_icon(&"grabber", kind, _knob(GOLD))
		theme.set_icon(&"grabber_highlight", kind, _knob(Color("fff1cc")))
		theme.set_icon(&"grabber_disabled", kind, _knob(FAINT))
	var back := plate(Color("101317"), Color("3a3530"), 0.0, 4)
	var fill := plate(GOLD_DEEP, Color("d2a066"), 0.0, 4)
	theme.set_stylebox(&"background", &"ProgressBar", back)
	theme.set_stylebox(&"fill", &"ProgressBar", fill)
	theme.set_color(&"font_color", &"ProgressBar", INK)


static func _scroll_bars(theme: Theme) -> void:
	for kind: StringName in [&"VScrollBar", &"HScrollBar"]:
		var vertical := kind == &"VScrollBar"
		var groove := plate(Color(0, 0, 0, 0.25), Color.TRANSPARENT, 0.0, 4, 0)
		var thumb := plate(Color("5a4c3d"), Color.TRANSPARENT, 0.0, 4, 0)
		var lit := plate(Color("86684a"), Color.TRANSPARENT, 0.0, 4, 0)
		var held := plate(ACCENT, Color.TRANSPARENT, 0.0, 4, 0)
		for style: StyleBoxFlat in [groove, thumb, lit, held]:
			if vertical:
				style.content_margin_left = 4.0
				style.content_margin_right = 4.0
			else:
				style.content_margin_top = 4.0
				style.content_margin_bottom = 4.0
		theme.set_stylebox(&"scroll", kind, groove)
		theme.set_stylebox(&"scroll_focus", kind, groove)
		theme.set_stylebox(&"grabber", kind, thumb)
		theme.set_stylebox(&"grabber_highlight", kind, lit)
		theme.set_stylebox(&"grabber_pressed", kind, held)


static func _tabs(theme: Theme) -> void:
	var selected := plate(Color("3a2d20"), ACCENT, 0.0, 6)
	selected.border_width_bottom = 0
	selected.corner_radius_bottom_left = 0
	selected.corner_radius_bottom_right = 0
	var resting := plate(Color("1e2329"), Color("3a3d44"), 0.0, 6)
	resting.border_width_bottom = 0
	resting.corner_radius_bottom_left = 0
	resting.corner_radius_bottom_right = 0
	var over := resting.duplicate() as StyleBoxFlat
	over.bg_color = Color("2b2e35")
	over.border_color = TRIM_BRIGHT
	for style: StyleBoxFlat in [selected, resting, over]:
		style.content_margin_left = 16.0
		style.content_margin_right = 16.0
		style.content_margin_top = 7.0
		style.content_margin_bottom = 7.0
	var panel := plate(SURFACE, Color("3a3530"), 6.0, 6)
	for kind: StringName in [&"TabContainer", &"TabBar"]:
		theme.set_stylebox(&"tab_selected", kind, selected)
		theme.set_stylebox(&"tab_unselected", kind, resting)
		theme.set_stylebox(&"tab_hovered", kind, over)
		theme.set_color(&"font_selected_color", kind, GOLD)
		theme.set_color(&"font_unselected_color", kind, MUTED)
		theme.set_color(&"font_hovered_color", kind, INK_BRIGHT)
		theme.set_constant(&"tab_separation", kind, 4)
	theme.set_stylebox(&"panel", &"TabContainer", panel)


static func _lists(theme: Theme) -> void:
	var panel := plate(Color("181c22"), Color("6b5539"), 5.0, 6)
	panel.shadow_color = Color(0, 0, 0, 0.45)
	panel.shadow_size = 8
	theme.set_stylebox(&"panel", &"PopupMenu", panel)
	theme.set_stylebox(&"hover", &"PopupMenu", plate(PRESSED, Color("7a5a36"), 4.0, 4))
	theme.set_color(&"font_color", &"PopupMenu", INK)
	theme.set_color(&"font_hover_color", &"PopupMenu", GOLD)
	theme.set_color(&"font_disabled_color", &"PopupMenu", FAINT)
	theme.set_color(&"font_separator_color", &"PopupMenu", MUTED)
	theme.set_constant(&"v_separation", &"PopupMenu", 8)
	theme.set_icon(&"radio_checked", &"PopupMenu", _radio(true))
	theme.set_icon(&"radio_unchecked", &"PopupMenu", _radio(false))
	theme.set_icon(&"checked", &"PopupMenu", _tick_box(true, true))
	theme.set_icon(&"unchecked", &"PopupMenu", _tick_box(false, true))
	var tip := plate(Color("14171cf2"), Color("7a5f40"), 8.0, 5)
	tip.content_margin_top = 6.0
	tip.content_margin_bottom = 6.0
	tip.shadow_color = Color(0, 0, 0, 0.4)
	tip.shadow_size = 6
	theme.set_stylebox(&"panel", &"TooltipPanel", tip)
	theme.set_color(&"font_color", &"TooltipLabel", INK)
	var field := plate(Color("0f1216"), Color("3d3832"), 7.0, 5)
	var field_focus := plate(Color("0f1216"), ACCENT, 7.0, 5)
	theme.set_stylebox(&"normal", &"LineEdit", field)
	theme.set_stylebox(&"focus", &"LineEdit", field_focus)
	theme.set_stylebox(&"read_only", &"LineEdit", field)
	theme.set_color(&"font_color", &"LineEdit", INK)
	theme.set_color(&"caret_color", &"LineEdit", GOLD)
	theme.set_color(&"selection_color", &"LineEdit", Color(GOLD_DEEP, 0.5))


static func _windows(theme: Theme) -> void:
	var frame := plate(SURFACE, Color("8a6c48"), 0.0, 8)
	frame.expand_margin_left = 6.0
	frame.expand_margin_right = 6.0
	frame.expand_margin_bottom = 6.0
	frame.expand_margin_top = 34.0
	frame.border_width_top = 2
	frame.shadow_color = Color(0, 0, 0, 0.5)
	frame.shadow_size = 14
	var idle := frame.duplicate() as StyleBoxFlat
	idle.border_color = Color("4d4339")
	theme.set_stylebox(&"embedded_border", &"Window", frame)
	theme.set_stylebox(&"embedded_unfocused_border", &"Window", idle)
	theme.set_constant(&"title_height", &"Window", 34)
	theme.set_color(&"title_color", &"Window", GOLD)
	theme.set_icon(&"close", &"Window", _cross(MUTED))
	theme.set_icon(&"close_pressed", &"Window", _cross(GOLD))
	theme.set_constant(&"close_h_offset", &"Window", 22)
	theme.set_constant(&"close_v_offset", &"Window", 18)
	var dialog := plate(SURFACE, Color.TRANSPARENT, 10.0, 0, 0)
	for kind: StringName in [&"AcceptDialog", &"ConfirmationDialog"]:
		theme.set_stylebox(&"panel", kind, dialog)
	var backing := plate(Color("161a20c4"), Color.TRANSPARENT, 0.0, 4, 0)
	theme.set_stylebox(&"panel", &"PanelContainer", backing)
	theme.set_stylebox(&"panel", &"Panel", backing)


static func _texts(theme: Theme) -> void:
	theme.set_color(&"font_color", &"Label", INK)
	theme.set_color(&"default_color", &"RichTextLabel", INK)
	theme.set_color(&"font_selected_color", &"RichTextLabel", INK_BRIGHT)
	theme.set_color(&"selection_color", &"RichTextLabel", Color(GOLD_DEEP, 0.45))


# --- small pictures, painted with soft edges -------------------------------------------------


## [param shade] is called for every pixel centre and returns its colour.
static func _paint(width: int, height: int, shade: Callable) -> ImageTexture:
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			image.set_pixel(x, y, shade.call(Vector2(x + 0.5, y + 0.5)) as Color)
	return ImageTexture.create_from_image(image)


## Coverage of a shape whose signed distance is [param distance] (soft one-pixel edge).
static func _cover(distance: float) -> float:
	return clampf(0.5 - distance, 0.0, 1.0)


static func _rounded(point: Vector2, center: Vector2, half: Vector2, radius: float) -> float:
	var q := (point - center).abs() - half + Vector2(radius, radius)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - radius


static func _segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((point - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return point.distance_to(a + ab * t)


## Paints [param top] over [param base].
static func _over(base: Color, top: Color, amount: float) -> Color:
	if amount <= 0.0:
		return base
	var alpha := top.a * amount
	var out_alpha := alpha + base.a * (1.0 - alpha)
	if out_alpha <= 0.0:
		return Color.TRANSPARENT
	var rgb := (
		(
			Vector3(top.r, top.g, top.b) * alpha
			+ Vector3(base.r, base.g, base.b) * base.a * (1.0 - alpha)
		)
		/ out_alpha
	)
	return Color(rgb.x, rgb.y, rgb.z, out_alpha)


static func _switch(on: bool, enabled: bool) -> ImageTexture:
	var size := Vector2(40, 22)
	var center := size * 0.5
	var half := Vector2(19, 10)
	var knob := Vector2(29.0 if on else 11.0, 11.0)
	var rim := Color("d9b77a") if on else Color("5c5349")
	var fill := Color("9a6a37") if on else Color("23262c")
	var dot := Color("fff4dc") if on else Color("bdb5a8")
	var fade := 1.0 if enabled else 0.4
	var shade := func(p: Vector2) -> Color:
		var outer := _rounded(p, center, half, 10.0)
		var color := _over(Color.TRANSPARENT, rim, _cover(outer))
		color = _over(color, fill, _cover(outer + 1.4))
		color = _over(
			color, Color(0, 0, 0, 0.35), _cover(p.distance_to(knob + Vector2(0, 1.2)) - 7.6)
		)
		color = _over(color, dot, _cover(p.distance_to(knob) - 7.0))
		return Color(color, color.a * fade)
	return _paint(int(size.x), int(size.y), shade)


static func _tick_box(on: bool, enabled: bool) -> ImageTexture:
	var center := Vector2(10, 10)
	var rim := Color("d9b77a") if on else Color("6a5e50")
	var fill := Color("9a6a37") if on else Color("15181d")
	var fade := 1.0 if enabled else 0.4
	var shade := func(p: Vector2) -> Color:
		var box := _rounded(p, center, Vector2(8.5, 8.5), 4.0)
		var color := _over(Color.TRANSPARENT, rim, _cover(box))
		color = _over(color, fill, _cover(box + 1.4))
		if on:
			var tick := minf(
				_segment(p, Vector2(5.5, 10.5), Vector2(8.6, 13.6)),
				_segment(p, Vector2(8.6, 13.6), Vector2(14.5, 6.5))
			)
			color = _over(color, Color("fff4dc"), _cover(tick - 1.2))
		return Color(color, color.a * fade)
	return _paint(20, 20, shade)


static func _radio(on: bool) -> ImageTexture:
	var center := Vector2(9, 9)
	var shade := func(p: Vector2) -> Color:
		var ring := p.distance_to(center) - 7.5
		var color := _over(
			Color.TRANSPARENT, Color("d9b77a") if on else Color("6a5e50"), _cover(ring)
		)
		color = _over(color, Color("15181d"), _cover(ring + 1.4))
		if on:
			color = _over(color, GOLD, _cover(p.distance_to(center) - 3.6))
		return color
	return _paint(18, 18, shade)


static func _knob(tint: Color) -> ImageTexture:
	var center := Vector2(10, 10)
	var shade := func(p: Vector2) -> Color:
		var distance := p.distance_to(center)
		var color := _over(Color.TRANSPARENT, Color(0, 0, 0, 0.4), _cover(distance - 9.3))
		color = _over(color, Color("3a2a18"), _cover(distance - 8.0))
		color = _over(color, tint, _cover(distance - 6.4))
		return color
	return _paint(20, 20, shade)


static func _chevron(tint: Color) -> ImageTexture:
	var shade := func(p: Vector2) -> Color:
		var line := minf(
			_segment(p, Vector2(2.5, 4.0), Vector2(6.5, 8.0)),
			_segment(p, Vector2(6.5, 8.0), Vector2(10.5, 4.0))
		)
		return Color(tint, _cover(line - 1.0))
	return _paint(13, 12, shade)


static func _cross(tint: Color) -> ImageTexture:
	var shade := func(p: Vector2) -> Color:
		var line := minf(
			_segment(p, Vector2(3.5, 3.5), Vector2(12.5, 12.5)),
			_segment(p, Vector2(12.5, 3.5), Vector2(3.5, 12.5))
		)
		return Color(tint, _cover(line - 1.0))
	return _paint(16, 16, shade)
