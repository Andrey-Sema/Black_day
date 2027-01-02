class_name StrategicMapLook
extends RefCounted
## Palette, asset lookup and projected layout metrics for the strategic chart.
## These helpers have no campaign state and do not schedule or persist actions.

const ART := "res://assets/art/strategy/"
const CHART := ART + "map_reinhard.webp"
const EXPANDED_CHART := ART + "map_reinhard_p6.webp"
const MISSION_ICONS := {
	"road_bandits": "mission_bandits",
	"road_escort": "mission_escort",
	"ridge_assault": "mission_assault",
	"last_stand": "mission_dangerous_defense",
}
const MISSION_SCENES := {
	"road_bandits": "bandits",
	"road_escort": "escort",
	"ridge_assault": "assault",
	"last_stand": "last_stand",
}
const GOLD := Color("edc990")
const INK := Color("efe1ca")
const SUBTLE := Color("c5b297")
const BACK := Color("1a1510")
const TRACK := Color("2b1d14")
const ROAD := Color("b48c58")
const FRIENDLY := Color("a9cba0")
const HOSTILE := Color("e9a089")
const UNKNOWN := Color("d7c19c")
const COMPACT_WIDTH := 920.0  # Rendered px, not canvas units.
const COMPACT_HEIGHT := 465.0
const MIN_SCALE := 0.125  # Avoid sub-40px buttons even in a portrait phone window.

const PLACE_ICONS: Dictionary[String, String] = {
	"west_fork": "place_fork",
	"river_post": "place_river_post",
	"river_mill": "place_mills",
	"quarry_post": "place_quarry",
	"reinhard_lands": "place_reinhard",
	"north_track": "place_north_track",
	"north_ridge": "place_north_ridge",
	"south_track": "place_south_track",
	"south_bank": "place_south_bank",
	"west_road": "place_west_road",
}

static var _textures: Dictionary[String, Texture2D] = {}


static func texture(path: String) -> Texture2D:
	if not _textures.has(path) and ResourceLoader.exists(path, "Texture2D"):
		_textures[path] = ResourceLoader.load(path, "Texture2D") as Texture2D
	return _textures.get(path)


static func icon(name: String) -> Texture2D:
	return texture(ART + "ui_" + name + ".png") if not name.is_empty() else null


static func chart(chapter: StrategicChapter) -> Texture2D:
	if chapter.id != "road_to_reinhard":
		return null
	if chapter.places().size() > 5:
		var expanded := texture(EXPANDED_CHART)
		if expanded != null:
			return expanded
	return texture(CHART)


static func mission_icon(mission: String) -> Texture2D:
	return icon(str(MISSION_ICONS.get(mission, "")))


static func mission_scene(mission: String) -> Texture2D:
	var scene := str(MISSION_SCENES.get(mission, ""))
	return texture(ART + "ui_mission_scene_" + scene + ".webp") if not scene.is_empty() else null


static func panel(inset: float = 16.0, alpha: float = 0.97) -> StyleBox:
	var art := icon("panel")
	if art != null:
		var painted := StyleBoxTexture.new()
		painted.texture = art
		painted.set_texture_margin_all(20.0)
		painted.set_content_margin_all(inset)
		painted.modulate_color = Color(1, 1, 1, alpha)
		return painted
	var style := UiTheme.panel_style(inset, alpha, true)
	style.bg_color = Color("211912", alpha)
	style.border_color = Color("775838")
	return style


static func label(text_value: String, parent: Container, pixels: int, tint: Color) -> Label:
	var value := Label.new()
	value.text = text_value
	setup_label(value, parent, pixels, tint)
	return value


static func setup_label(value: Label, parent: Container, pixels: int, tint: Color) -> void:
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.add_theme_color_override("font_color", tint)
	value.add_theme_font_size_override("font_size", pixels)
	value.set_meta(&"chart_font", pixels)
	parent.add_child(value)


static func setup_button(value: Button, parent: Container, caption: String, lead: bool) -> void:
	value.text = caption
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value.custom_minimum_size.y = 46.0
	value.add_theme_font_size_override("font_size", 19)
	value.set_meta(&"chart_font", 19)
	value.set_meta(&"chart_target", 42)
	if lead:
		UiTheme.primary(value)
	parent.add_child(value)


## The viewport final transform applies the project's canvas_items stretch.
## CanvasItem.get_screen_transform also includes desktop placement, but the
## headless display driver can omit stretch there. Layout needs window pixels.
static func window_transform(control: Control) -> Transform2D:
	var viewport := control.get_viewport()
	var final := viewport.get_final_transform()
	if DisplayServer.get_name() == "headless" and viewport is Window:
		# A bare test runner has a stub 64×64 output, not a configured window.
		# Explicit headless resize tests still exercise the real stretch transform.
		var extent := (viewport as Window).size
		if extent.x <= 64 or extent.y <= 64:
			final = Transform2D.IDENTITY
	return final * control.get_global_transform_with_canvas()


static func projected_scale(control: Control) -> float:
	return window_transform(control).basis_xform(Vector2.DOWN).length()


static func compact(local: Vector2, projected: Vector2) -> bool:
	return local.x < 940.0 or projected.x < COMPACT_WIDTH or projected.y < COMPACT_HEIGHT


static func scaled_font(logical: int, projection: float, minimum_px: int = 14) -> int:
	return maxi(logical, ceili(float(minimum_px) / maxf(projection, MIN_SCALE)))


static func scaled_target(logical: float, projection: float, minimum_px: int = 40) -> float:
	return maxf(logical, float(minimum_px) / maxf(projection, MIN_SCALE))


## Scale only chart-owned controls. The retinue and encounter panels own their own sizing.
static func resize_controls(root: Node, projection: float, touch_floor: int = 0) -> void:
	if root is Control and root.has_meta(&"chart_font"):
		var control := root as Control
		var font_pixels := DataConvert.to_int(control.get_meta(&"chart_font"))
		control.add_theme_font_size_override("font_size", scaled_font(font_pixels, projection))
		if control.has_meta(&"chart_target"):
			var target := maxi(touch_floor, DataConvert.to_int(control.get_meta(&"chart_target")))
			control.custom_minimum_size.y = scaled_target(46.0, projection, target)
			if touch_floor > 0 and control is BaseButton:
				control.custom_minimum_size.x = scaled_target(0.0, projection, target)
	for child: Node in root.get_children():
		resize_controls(child, projection, touch_floor)
