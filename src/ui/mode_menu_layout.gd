class_name ModeMenuLayout
extends ScrollContainer
## Responsive title-only layout. The pause menu keeps its compact battle overlay.

var body := VBoxContainer.new()
var saves := HFlowContainer.new()
var modes := GridContainer.new()
var utilities := HFlowContainer.new()
var settings := VBoxContainer.new()
var title := Label.new()
var footer := Label.new()


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	follow_focus = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	var centering := CenterContainer.new()
	centering.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centering.size_flags_vertical = Control.SIZE_EXPAND_FILL
	centering.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centering)
	body.add_theme_constant_override("separation", 20)
	centering.add_child(body)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color("dbc397"))
	body.add_child(title)
	for row: HFlowContainer in [saves, utilities]:
		row.alignment = FlowContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("h_separation", 14)
		row.add_theme_constant_override("v_separation", 8)
	body.add_child(saves)
	modes.columns = 4
	modes.add_theme_constant_override("h_separation", 14)
	modes.add_theme_constant_override("v_separation", 14)
	body.add_child(modes)
	body.add_child(utilities)
	settings.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	settings.add_theme_constant_override("separation", 10)
	body.add_child(settings)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_font_size_override("font_size", 15)
	footer.add_theme_color_override("font_color", Color("c4b59d"))
	body.add_child(footer)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	var width := clampf(size.x - 36.0, 1.0, 1260.0)
	body.custom_minimum_size.x = width
	settings.custom_minimum_size.x = minf(width, 420.0)
	modes.columns = 4 if width >= 1150.0 else (2 if width >= 610.0 else 1)


func set_page(is_settings: bool, version: String) -> void:
	saves.visible = not is_settings
	modes.visible = not is_settings
	utilities.visible = not is_settings
	settings.visible = is_settings
	title.text = (
		"%s  /  %s" % [tr("Main menu"), tr("Settings")] if is_settings else tr("Choose a mode")
	)
	footer.text = version
	set_deferred("scroll_vertical", 0)
