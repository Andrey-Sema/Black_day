extends Node
## Reproducible screenshot of the actual title-menu -> strategic map entry point.
## Use a graphics-capable Godot process and a throwaway XDG_DATA_HOME / APPDATA.
## godot --path . --rendering-method gl_compatibility --resolution 1280x720 \
##   res://tools/strategic_map_shot.tscn -- --out=/tmp/map-1280.png


func _ready() -> void:
	var output := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			output = argument.trim_prefix("--out=")
	if DisplayServer.get_name() == "headless" or output.is_empty():
		print("STRATEGIC_MAP_SHOT refused: a real graphics display and --out are required")
		get_tree().quit(2)
		return
	TranslationServer.set_locale("ru")
	var menu := GameMenu.new()
	add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.open(GameMenu.Mode.MAIN, false)
	await get_tree().process_frame
	menu.choose(&"strategic")
	if menu.strategic_screen == null or menu.strategic_screen.campaign == null:
		print("STRATEGIC_MAP_SHOT refused: the experimental slot did not open")
		get_tree().quit(2)
		return
	menu.strategic_screen.select_place("river_post")
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		print("STRATEGIC_MAP_SHOT refused: no rendered image")
		get_tree().quit(2)
		return
	var error := image.save_png(output)
	print("STRATEGIC_MAP_SHOT %dx%d error=%d" % [image.get_width(), image.get_height(), error])
	get_tree().quit(0 if error == OK else 2)
