extends VBoxContainer
## The final campaign screen (Act I ends the game; the demo says so too) keeps the map header
## available for choosing a new profile.

signal back_requested


func _ready() -> void:
	var demo := OS.has_feature("demo")
	add_theme_constant_override("separation", 14)
	hide()
	var title := Label.new()
	title.text = "End of demo" if demo else "Campaign completed"
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color("e9c47c"))
	add_child(title)
	var message := Label.new()
	message.text = (
		"You reached the end of Act I. Thank you for playing the demo."
		if demo
		else "You held the realm through Act I. Thank you for playing."
	)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(message)
	var back := Button.new()
	back.text = "Back to main menu"
	back.custom_minimum_size.y = 49
	back.pressed.connect(back_requested.emit)
	add_child(back)
