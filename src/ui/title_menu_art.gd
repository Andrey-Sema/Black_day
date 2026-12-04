class_name TitleMenuArt
extends RefCounted
## Shared small textures and sliced panels for the title and pause menus.

static var _textures: Dictionary[String, Texture2D] = {}


static func texture(name: String) -> Texture2D:
	if not _textures.has(name):
		var path := TitleBackdrop.TITLE_ROOT + name + ".png"
		if ResourceLoader.exists(path):
			_textures[name] = ResourceLoader.load(path) as Texture2D
	return _textures.get(name)


static func card() -> StyleBoxTexture:
	var art := texture("card")
	if art == null:
		return null
	var style := StyleBoxTexture.new()
	style.texture = art
	style.set_texture_margin_all(16.0)
	style.texture_margin_left = 33.0
	style.set_content_margin_all(18.0)
	style.content_margin_left = 35.0
	return style


static func buttons(button: Button, lead: bool) -> bool:
	var idle := texture("button_primary" if lead else "button_idle")
	var hover := texture("button_primary_hover" if lead else "button_hover")
	var pressed := hover if lead else texture("button_pressed")
	if idle == null or hover == null or pressed == null:
		return false
	var resting := _button_style(idle, 22.0, Color(1, 1, 1, 1.0 if lead else 0.48))
	var over := _button_style(hover, 34.0, Color.WHITE)
	var hit := _button_style(pressed, 34.0, Color(0.86, 0.84, 0.8) if lead else Color.WHITE)
	var focus := over.duplicate() as StyleBoxTexture
	focus.draw_center = false
	for state: String in ["normal", "disabled"]:
		button.add_theme_stylebox_override(state, resting)
	button.add_theme_stylebox_override("hover", over)
	button.add_theme_stylebox_override("focus", focus)
	for state: String in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, hit)
	return true


static func _button_style(art: Texture2D, indent: float, tint: Color) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = art
	style.set_texture_margin_all(12.0)
	style.texture_margin_left = 33.0
	style.texture_margin_right = 32.0
	style.modulate_color = tint
	style.set_content_margin_all(10.0)
	style.content_margin_left = indent
	return style
