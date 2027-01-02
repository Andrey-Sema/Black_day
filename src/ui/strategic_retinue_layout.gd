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
static var _sharp_source: FontFile
static var _sharp_font: FontFile
static var _spin_icons: Dictionary[StringName, Texture2D] = {}
static var _spin_plates: Dictionary[StringName, StyleBox] = {}

var frame := PanelContainer.new()
var frame_limit := Vector2(1120.0, 740.0)
var max_enlargement := MAX_ENLARGEMENT
var use_window_safe_area := false
var _last_extent := Vector2.ZERO
var _skin: StyleBoxTexture
var _normal_theme: Theme
var _scaled_theme: Theme


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UiTheme.panel_style(14.0, 0.99, true, 2))
	add_child(frame)
	resized.connect(_queue_fit)
	frame.minimum_size_changed.connect(_queue_fit)
	visibility_changed.connect(_queue_fit)


func _ready() -> void:
	_normal_theme = frame.theme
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
	var gain := clampf(1.0 / maxf(0.15, minf(pixel_scale.x, pixel_scale.y)), 1.0, max_enlargement)
	_update_scaled_font(gain > 1.01)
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


## Godot's automatic FontFile oversampling follows the viewport, not Control.scale.
## Our frame compensates a small viewport scale to make its text about one screen
## pixel per layout unit. A single private 1x raster font keeps those enlarged
## glyphs sharp, with the same vector outlines and without changing the game theme.
func _update_scaled_font(scaled: bool) -> void:
	if not scaled:
		if _scaled_theme != null and frame.theme == _scaled_theme:
			frame.theme = _normal_theme
		return
	if _scaled_theme == null:
		var source := frame.get_theme_default_font() as FontFile
		if (
			source == null
			or source.multichannel_signed_distance_field
			or source.oversampling >= 1.0
		):
			return
		if _sharp_source != source or _sharp_font == null:
			_sharp_source = source
			_sharp_font = source.duplicate() as FontFile
			_sharp_font.oversampling = 1.0
		_scaled_theme = _normal_theme.duplicate() as Theme if _normal_theme != null else Theme.new()
		_scaled_theme.default_font = _sharp_font
	if frame.theme != _scaled_theme:
		frame.theme = _scaled_theme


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
	for suffix: String in [".png", ".webp"]:
		var path := ART_ROOT + key + suffix
		if ResourceLoader.exists(path, "Texture2D"):
			var texture := load(path) as Texture2D
			if texture != null:
				_textures[key] = texture
				return texture
	return null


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


## Fixed art dimensions: decoration must not set the card's natural size.
static func adornment(key: String, dimensions: Vector2) -> TextureRect:
	var picture := picture_box(0.0)
	picture.custom_minimum_size = dimensions
	picture.texture = art(key)
	picture.hide()
	return picture


static func heading(
	parent: Container,
	caption: String,
	pixels: int,
	icon: String = "",
	picture: TextureRect = null,
	trailing: Control = null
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
	if trailing != null:
		row.add_child(trailing)
	var rule := TextureRect.new()
	rule.texture = UiTheme.fade_line()
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.custom_minimum_size.y = 2.0
	rule.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(rule)
	return title


static func squad_icon(row: Dictionary, db: GameDB = null, pixels: float = 44.0) -> TextureRect:
	var kind := StringName(str(row.get("kind", "")))
	var picture := picture_box(pixels)
	picture.texture = UiIcons.unit(db.get_unit(kind)) if db != null else UiIcons.model(kind)
	picture.visible = picture.texture != null
	return picture


## Keep a squad's identity alongside the controls when they fit. The action
## flow may wrap inside its own column; on narrow cells it stacks below identity.
static func compact_squad_row(
	row: BoxContainer, actions: HFlowContainer, width: float, identity: Label, compact: bool
) -> void:
	row.vertical = width < 470.0
	if not identity.has_meta("full_squad_text"):
		identity.set_meta("full_squad_text", identity.text)
	var full := str(identity.get_meta("full_squad_text"))
	var caption := StrategicRetinueText.keep_xp_together(full) if compact else full
	if identity.text != caption:
		identity.text = caption
	var natural_width := 0.0
	var longest := 0.0
	var count := 0
	for child: Node in actions.get_children():
		var control := child as Control
		if control != null and control.visible:
			var child_width := control.get_combined_minimum_size().x
			natural_width += child_width
			longest = maxf(longest, child_width)
			count += 1
	natural_width += maxf(0.0, count - 1.0) * actions.get_theme_constant("h_separation")
	actions.custom_minimum_size.x = (
		0.0 if row.vertical else minf(natural_width, maxf(longest, width * 0.62))
	)
	actions.size_flags_horizontal = SIZE_EXPAND_FILL if row.vertical else SIZE_SHRINK_END


## The original SpinBox is still the sole value/keyboard owner. On small
## projected screens each of its real arrows gets a 44px target with the
## existing gold chevron and key-plate palette; desktop theme is untouched.
static func compact_amount(input: SpinBox, compact: bool) -> void:
	if input.has_theme_constant_override("buttons_width") == compact:
		return
	input.custom_minimum_size.y = 2.0 * TOUCH_HEIGHT if compact else TOUCH_HEIGHT
	if compact:
		_prepare_spin_style()
		input.add_theme_constant_override("buttons_width", int(TOUCH_HEIGHT))
		input.add_theme_constant_override("buttons_vertical_separation", 0)
		for key: StringName in _spin_icons:
			input.add_theme_icon_override(key, _spin_icons[key])
		for key: StringName in _spin_plates:
			input.add_theme_stylebox_override(key, _spin_plates[key])
	else:
		input.remove_theme_constant_override("buttons_width")
		input.remove_theme_constant_override("buttons_vertical_separation")
		for key: StringName in _spin_icons:
			input.remove_theme_icon_override(key)
		for key: StringName in _spin_plates:
			input.remove_theme_stylebox_override(key)


static func _prepare_spin_style() -> void:
	if not _spin_icons.is_empty():
		return
	var colors: Array[Color] = [UiTheme.GOLD, UiTheme.INK_BRIGHT, UiTheme.GOLD, UiTheme.FAINT]
	var plates: Array[StyleBoxFlat] = [
		UiTheme.key_plate(UiTheme.RAISED, UiTheme.TRIM_BRIGHT, Vector2(2, 2)),
		UiTheme.key_plate(UiTheme.HOVER, UiTheme.GOLD, Vector2(2, 2)),
		UiTheme.key_plate(UiTheme.PRESSED, UiTheme.ACCENT, Vector2(2, 2)),
		UiTheme.key_plate(UiTheme.PANEL_FILL, UiTheme.TRIM, Vector2(2, 2)),
	]
	var icon_suffixes: Array[String] = ["", "_hover", "_pressed", "_disabled"]
	var plate_suffixes: Array[String] = ["", "_hovered", "_pressed", "_disabled"]
	for direction: String in ["up", "down"]:
		for i: int in colors.size():
			var icon := UiTheme._chevron(colors[i]).get_image()
			if direction == "up":
				icon.flip_y()
			icon.resize(26, 24, Image.INTERPOLATE_BILINEAR)
			_spin_icons[StringName(direction + icon_suffixes[i])] = ImageTexture.create_from_image(
				icon
			)
			_spin_plates[StringName(direction + "_background" + plate_suffixes[i])] = plates[i]
