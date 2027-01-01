extends Control
## Safe-area host for the strategic preparation, base and outcome cards.
## Scale is based on projected screen pixels, not the 1920×1080 design canvas.

signal fitted(extent: Vector2)

const INNER_GAP := Vector2(10.0, 10.0)
const MAX_ENLARGEMENT := 3.25
const TOUCH_HEIGHT := 44.0
const ART_ROOT := "res://assets/art/strategy/ui_"
const FRAME_INSET := 20.0

static var _textures: Dictionary[String, Texture2D] = {}

var frame := PanelContainer.new()
var frame_limit := Vector2(1120.0, 740.0)
var use_window_safe_area := false
var _last_extent := Vector2.ZERO
var _skin: StyleBoxTexture


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UiTheme.panel_style(14.0, 0.99, true, 2))
	add_child(frame)
	resized.connect(_queue_fit)
	frame.minimum_size_changed.connect(_queue_fit)
	visibility_changed.connect(_queue_fit)


func _ready() -> void:
	get_viewport().size_changed.connect(_queue_fit)
	_queue_fit()


func _queue_fit() -> void:
	if is_inside_tree():
		set_process(true)


func _process(_delta: float) -> void:
	# A wrapping footer can change minimum height after a container sorts. Refit
	# at most once per frame; a deferred call here can loop inside one queue flush.
	set_process(false)
	_fit()


func _fit() -> void:
	if not is_visible_in_tree() or size.x <= 0.0 or size.y <= 0.0:
		return
	# Use the window's final transform, which contains canvas_items stretch even
	# with the headless display driver. Screen transform alone can omit it.
	var projection := get_viewport().get_final_transform() * get_global_transform_with_canvas()
	var pixel_scale := projection.get_scale().abs()
	var gain := clampf(1.0 / maxf(0.2, minf(pixel_scale.x, pixel_scale.y)), 1.0, MAX_ENLARGEMENT)
	var safe := Rect2(Vector2.ZERO, size)
	if use_window_safe_area:
		var device_safe := TouchBar.mobile_safe_area(self).intersection(safe)
		if device_safe.has_area():
			safe = device_safe
	var available := _available(safe.size, gain)
	var extent := available.min(frame_limit)
	if extent != _last_extent:
		_last_extent = extent
		fitted.emit(extent)
	# A very short viewport still keeps all actions inside the safe area. The normal
	# responsive layout below the header is scrollable; only chrome sets this floor.
	var floor_size := frame.get_combined_minimum_size().ceil().max(Vector2.ONE)
	var final_size := extent.max(floor_size)
	var fit_gain := minf(gain, minf(safe.size.x / final_size.x, safe.size.y / final_size.y))
	var final_scale := Vector2.ONE * fit_gain
	if not frame.scale.is_equal_approx(final_scale):
		frame.scale = final_scale
	if not frame.size.is_equal_approx(final_size):
		frame.size = final_size
	frame.position = safe.position + (safe.size - frame.size * fit_gain) * 0.5


static func _available(bounds: Vector2, gain: float) -> Vector2:
	return (bounds / gain - INNER_GAP * 2.0).floor().max(Vector2.ONE)


func dim_background() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.025, 0.023, 0.018, 0.68)
	dim.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(dim)
	move_child(dim, 0)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func use_art() -> void:
	if _skin != null:
		return
	var texture := art("panel")
	if texture == null:
		return
	_skin = StyleBoxTexture.new()
	_skin.texture = texture
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_skin.set_texture_margin(side, FRAME_INSET)
		_skin.set_content_margin(side, 14.0)
	frame.add_theme_stylebox_override("panel", _skin)


static func art(key: String) -> Texture2D:
	if _textures.has(key):
		return _textures[key]
	var path := ART_ROOT + key + ".png"
	if not ResourceLoader.exists(path, "Texture2D"):
		return null
	var texture := load(path) as Texture2D
	if texture != null:
		_textures[key] = texture
	return texture


static func emblem(key: String, pixels: float) -> TextureRect:
	var picture := picture_box(pixels)
	picture.texture = art(key)
	# Optional adornment never takes room or focus when the art is not imported.
	picture.visible = picture.texture != null
	return picture


static func picture_box(pixels: float) -> TextureRect:
	var picture := TextureRect.new()
	picture.custom_minimum_size = Vector2(pixels, pixels)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	picture.size_flags_vertical = SIZE_SHRINK_CENTER
	return picture


static func heading(
	parent: Container, caption: String, pixels: int, icon: String = "", picture: TextureRect = null
) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	if picture != null:
		row.add_child(picture)
	elif not icon.is_empty():
		row.add_child(emblem(icon, 30.0))
	var title := Label.new()
	title.text = caption
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", UiTheme.GOLD)
	title.add_theme_font_size_override("font_size", pixels)
	row.add_child(title)
	var rule := TextureRect.new()
	rule.texture = UiTheme.fade_line()
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.custom_minimum_size.y = 2.0
	rule.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(rule)
	return title


static func squad_icon(row: Dictionary, db: GameDB = null) -> TextureRect:
	var kind := StringName(str(row.get("kind", "")))
	var picture := picture_box(44.0)
	picture.texture = UiIcons.unit(db.get_unit(kind)) if db != null else UiIcons.model(kind)
	picture.visible = picture.texture != null
	return picture
