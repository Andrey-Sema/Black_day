extends SceneTree
## Render the gallery card with the same field shader, three idle soldiers and foreground
## as in the landscape. Use --rendering-driver opengl3 -s res://tools/art/arquebus_card.gd.


func _initialize() -> void:
	call_deferred(&"_bake")


func _bake() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(TowerArt.CELL)
	view.transparent_bg = true
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var body := Sprite2D.new()
	body.centered = false
	body.texture = ArquebusGallery.BODY
	view.add_child(body)
	var soldiers := SoldierArt.new()
	view.add_child(soldiers)
	var crew := ArquebusGallery.Post.new()
	view.add_child(crew)
	crew.position = TowerArt.FOOT
	crew.scale = Vector2.ONE / TowerArt.PIXEL_SCALE
	crew.dress(soldiers._batch(&"arquebusier").node)
	crew.animate(11)
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	if image == null or image.is_empty() or not image.get_used_rect().has_area():
		push_error("The card requires a rendered frame.")
		quit(1)
		return
	image = image.get_region(image.get_used_rect())
	var scale := 144.0 / maxi(image.get_width(), image.get_height())
	image.fix_alpha_edges()
	image.resize(
		roundi(image.get_width() * scale),
		roundi(image.get_height() * scale),
		Image.INTERPOLATE_LANCZOS
	)
	var path := ArquebusGallery.ROOT + "arquebus_icon.png"
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		path = args[0]
	var result := image.save_png(path)
	print("Gallery card ", image.get_size(), " : ", result)
	quit(int(result != OK))
