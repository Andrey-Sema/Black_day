class_name ModeMenuCard
extends Button
## Native Button stays the input/accessibility surface. Decorative children ignore pointer input.

const TINTS: Dictionary[StringName, Color] = {
	&"story": Color("e3bc77"),
	&"endless": Color("ebad92"),
	&"commander": Color("bad1cd"),
	&"assault": Color("d7b1c5"),
}
const LABELS: Dictionary[StringName, String] = {
	&"story": "Chronicle",
	&"endless": "Survival",
	&"commander": "Custom defense",
	&"assault": "Play as attacker",
}

const SUMMARIES: Dictionary[StringName, String] = {
	&"story": "Unlock chapters and upgrade your keep.",
	&"endless": "Hold off waves and beat your record.",
	&"commander": "Defend once with your chosen oaths.",
	&"assault": "Lead the attackers and seize the keep.",
}


func _init(action: StringName, title: String, description: String) -> void:
	var tint: Color = TINTS[action]
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 255.0
	accessibility_name = title
	accessibility_description = description
	tooltip_text = description
	_add_styles(tint, action == &"story")
	var inset := MarginContainer.new()
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "top", "right", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 16)
	inset.add_theme_constant_override("margin_bottom", 30)
	add_child(inset)
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 7)
	inset.add_child(content)
	var badge := _label(tr(LABELS[action]).to_upper(), 15, tint)
	content.add_child(badge)
	var icon_art := TextureRect.new()
	icon_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_art.texture = TitleMenuArt.texture("icon_" + String(action))
	icon_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_art.custom_minimum_size.y = 58
	content.add_child(icon_art)
	var name_label := _label(title, 25, Color("f8ead5"))
	content.add_child(name_label)
	var description_label := _label(tr(SUMMARIES[action]), 18, Color("d7cec1"))
	description_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(description_label)
	var arrow := _label("›", 24, tint)
	add_child(arrow)
	arrow.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	arrow.position += Vector2(-16, -9)


static func _label(text_value: String, pixels: int, tint: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = text_value
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _add_styles(tint: Color, featured: bool) -> void:
	var base := Color("1e1d22").lerp(tint, 0.10 if featured else 0.055)
	var normal := _surface(base, Color(tint, 0.68 if featured else 0.5), 1)
	normal.border_width_top = 4
	normal.shadow_color = Color(0.02, 0.015, 0.012, 0.65)
	normal.shadow_size = 9
	normal.shadow_offset = Vector2(0, 5)
	var hover := _surface(base.lerp(tint, 0.14), tint, 2)
	hover.border_width_top = 4
	var pressed := _surface(base.lerp(tint, 0.23), tint, 2)
	var focus := _surface(Color.TRANSPARENT, Color("fff0c9"), 3)
	focus.draw_center = false
	add_theme_stylebox_override("normal", normal)
	add_theme_stylebox_override("hover", hover)
	add_theme_stylebox_override("pressed", pressed)
	add_theme_stylebox_override("hover_pressed", pressed)
	add_theme_stylebox_override("focus", focus)


static func _surface(fill: Color, edge: Color, thickness: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(thickness)
	box.set_corner_radius_all(7)
	return box
