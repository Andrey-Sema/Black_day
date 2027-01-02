extends Control
## The parent Button remains the only target, accessible label and focus owner.
## The fixed-size numbered face overlays its existing icon and number without
## asking the layout for more space. A tiny or missing icon uses ordinary text.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const FACE_INKS: Array[StringName] = [
	&"font_color",
	&"font_hover_color",
	&"font_pressed_color",
	&"font_hover_pressed_color",
	&"font_focus_color",
	&"font_disabled_color",
	&"font_outline_color",
]

var art: Texture2D
var number_text := ""
var icon_rect := Rect2()
var badge_rect := Rect2()
var _font: Font
var _font_size := 12
var _pixel := 1.0


func _init() -> void:
	name = "NumberedFace"
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	hide()


func configure(pin: Button, texture: Texture2D, projection: float, numbered: bool) -> void:
	var was_visible := visible
	if not numbered or texture == null:
		if was_visible:
			_restore_text(pin)
		hide()
		return
	art = texture
	number_text = pin.text
	_pixel = 1.0 / maxf(projection, LOOK.MIN_SCALE)
	_font = pin.get_theme_font("font")
	_font_size = LOOK.scaled_font(12, projection, 12)
	var inset := maxf(3.0 * _pixel, 3.0)
	var room := Rect2(Vector2.ONE * inset, pin.size - Vector2.ONE * inset * 2.0)
	var glyph := _font.get_string_size(number_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size)
	var badge_size := Vector2(
		maxf(15.0 * _pixel, glyph.x + 4.0 * _pixel),
		maxf(14.0 * _pixel, _font.get_height(_font_size) + 2.0 * _pixel)
	)
	var icon_edge := minf(room.size.x, room.size.y - badge_size.y * 0.48)
	icon_rect = Rect2(
		room.position + Vector2(maxf(0.0, (room.size.x - icon_edge) * 0.5 - 2.0 * _pixel), 0.0),
		Vector2.ONE * maxf(0.0, icon_edge)
	)
	badge_rect = Rect2(room.end - badge_size, badge_size)
	# Physical fitting tolerance is one hundredth of a pixel for float endpoints.
	var fitted := room.grow(0.01 * _pixel)
	visible = (
		numbered
		and art != null
		and icon_edge >= 22.0 * _pixel
		and fitted.encloses(icon_rect)
		and fitted.encloses(badge_rect)
	)
	if visible:
		# Keep Button.text for accessibility and numbered-location contracts;
		# paint the same number inside the corner badge instead of its center.
		for key: StringName in FACE_INKS:
			if pin.get_theme_color(key) != Color.TRANSPARENT:
				pin.add_theme_color_override(key, Color.TRANSPARENT)
		queue_redraw()
	elif was_visible:
		_restore_text(pin)


static func _restore_text(pin: Button) -> void:
	for key: StringName in FACE_INKS:
		pin.remove_theme_color_override(key)
	_text_inks(pin)


func _draw() -> void:
	if not visible or art == null or _font == null:
		return
	draw_texture_rect(art, icon_rect, false)
	draw_rect(badge_rect, Color("1c140e"))
	draw_rect(badge_rect, Color("c9a66c"), false, _pixel)
	var glyph := _font.get_string_size(number_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size)
	var baseline := Vector2(
		badge_rect.get_center().x - glyph.x * 0.5,
		(
			badge_rect.get_center().y
			+ (_font.get_ascent(_font_size) - _font.get_descent(_font_size)) * 0.5
		)
	)
	draw_string(_font, baseline, number_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size, LOOK.INK)


static func _text_inks(pin: Button) -> void:
	pin.add_theme_color_override("font_color", LOOK.INK)
	pin.add_theme_color_override("font_hover_color", Color.WHITE)
	pin.add_theme_color_override("font_pressed_color", LOOK.GOLD)


static func style(pin: Button, tint: Color, contested: bool) -> void:
	var trim := Color("c88957") if contested else Color(tint, 0.70)
	var idle := UiTheme.key_plate(Color("251a13", 0.91), trim, Vector2(8.0, 3.0))
	idle.border_width_left = 3
	idle.shadow_color = Color("120e0a", 0.64)
	idle.shadow_size = 4
	var hover := idle.duplicate() as StyleBoxFlat
	hover.bg_color = Color("483220")
	var pressed := idle.duplicate() as StyleBoxFlat
	pressed.border_color = LOOK.GOLD
	pressed.bg_color = Color("5d3c20")
	var focus := idle.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.border_color = LOOK.INK
	focus.set_expand_margin_all(2.0)
	pin.add_theme_stylebox_override("normal", idle)
	pin.add_theme_stylebox_override("hover", hover)
	pin.add_theme_stylebox_override("pressed", pressed)
	pin.add_theme_stylebox_override("hover_pressed", pressed)
	pin.add_theme_stylebox_override("focus", focus)
	_text_inks(pin)
