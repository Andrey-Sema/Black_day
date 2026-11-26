class_name BattleHud
extends CanvasLayer
## Mounts the sandbox HUD and routes requests from its controls.

signal action_requested(action: StringName)
signal map_centered(point: Vector2)

var status: Label
var panel: SelectionPanel
var minimap: Minimap
var siege_panel: SiegePanel
var commander_menu := CommanderMenu.new()
var bindings: InputBindingsWindow


func build(input_config: InputConfig) -> void:
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status = Label.new()
	status.position = Vector2(16, 12)
	status.add_theme_font_size_override("font_size", 20)
	overlay.add_child(status)
	overlay.add_child(commander_menu)
	commander_menu.position = Vector2(16, 96)
	panel = SelectionPanel.new()
	panel.action_requested.connect(action_requested.emit)
	overlay.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 12
	panel.offset_right = -300
	panel.offset_top = -174
	panel.offset_bottom = -12
	minimap = Minimap.new()
	minimap.centered.connect(map_centered.emit)
	overlay.add_child(minimap)
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -288
	minimap.offset_right = -12
	minimap.offset_top = -174
	minimap.offset_bottom = -12
	siege_panel = SiegePanel.new()
	overlay.add_child(siege_panel)
	siege_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	siege_panel.offset_left = -514
	siege_panel.offset_right = -12
	siege_panel.offset_top = 52
	siege_panel.visible = false
	var settings := Button.new()
	settings.text = "Key bindings"
	settings.focus_mode = Control.FOCUS_NONE
	settings.pressed.connect(action_requested.emit.bind(&"open_bindings"))
	overlay.add_child(settings)
	settings.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	settings.offset_left = -150
	settings.offset_right = -12
	settings.offset_top = 12
	settings.offset_bottom = 44
	bindings = InputBindingsWindow.new()
	bindings.visible = false
	bindings.config = input_config
	bindings.visibility_changed.connect(panel.refresh_shortcuts)
	add_child(bindings)
