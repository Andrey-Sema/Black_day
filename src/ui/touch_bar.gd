class_name TouchBar
extends HBoxContainer

signal action(action_name: StringName)

var formation_orders: bool = false


func _ready() -> void:
	var mode := Button.new()
	mode.text = "Drag to select"
	mode.toggle_mode = true
	mode.toggled.connect(
		func(enabled: bool) -> void:
			formation_orders = enabled
			mode.text = "Drag a formation" if enabled else "Drag to select"
	)
	add_child(mode)
	for binding: StringName in [&"pause", &"speed_1", &"speed_3", &"restart_battle"]:
		var button := Button.new()
		button.custom_minimum_size = Vector2(98, 47)
		button.text = InputConfig.ACTIONS[binding]
		button.pressed.connect(action.emit.bind(binding))
		add_child(button)
