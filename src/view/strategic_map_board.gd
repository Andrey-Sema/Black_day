class_name StrategicMapBoard
extends Control
## The painted chart is registered to the authored coordinate space, not to the
## bounding box of its pins. Its terrain and links are retained; time only moves markers.

signal selected(node: String)

const BOARD := Vector2(1045, 550)
const LOOK = preload("res://src/ui/strategic_map_look.gd")
const PIN_LAYOUT = preload("res://src/view/strategic_map_pin_layout.gd")

var _chapter: StrategicChapter
var _pins: Dictionary[String, Button] = {}
var _marches: Dictionary = {}
var _observed: Dictionary = {}
var _encounter: Dictionary = {}
var _fogged := false
var _cargo_visible := false
var _pin_tint: Dictionary[String, Color] = {}
var _pin_names: Dictionary[String, String] = {}
var _pin_icons: Dictionary[String, Texture2D] = {}
var _numbered := false
var _caption_check_queued := false
var _caption_rejected_at := Rect2()
var _caption_rejected_scale := 0.0
var _caption_rejected_locale := ""
var _links: Array = []
var _selected: String
var _route: PackedStringArray = []
var _forecast: PackedStringArray = []
var _active_route: PackedStringArray = []
var _elapsed: float = 0.0
var _projection: float = 1.0
var _map_rect := Rect2(Vector2.ZERO, BOARD)
var _chart: Texture2D
var _terrain := Control.new()
var _trails := Control.new()
var _markers := Control.new()
var _legend := Label.new()


func _init() -> void:
	custom_minimum_size = Vector2(260, 360)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	for layer: Control in [_terrain, _trails, _markers]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(layer)
		layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_terrain.draw.connect(_paint_terrain)
	_trails.draw.connect(_paint_route)
	_markers.draw.connect(_paint_armies)
	resized.connect(_layout_pins)
	_legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.add_theme_color_override("font_color", LOOK.INK)
	add_child(_legend)


func bind(campaign: StrategicCampaign) -> void:
	if campaign.chapter != _chapter:
		_chapter = campaign.chapter
		_chart = LOOK.chart(_chapter)
		_links = _chapter.links()
		_rebuild_pins()
	# The turn exposes the queued suffix even at elapsed == 0, when position() is a node.
	_fogged = campaign.road_enabled()
	var positions: Dictionary = campaign.snapshot.turn.write()["armies"]
	_marches = {_chapter.army: positions.get(_chapter.army, {})} if _fogged else positions
	_observed = campaign.road_intel() if _fogged else {}
	_encounter = campaign.road_encounter()
	var convoy := campaign.road_convoy()
	var cargo: Dictionary = convoy.get("carried", {})
	_cargo_visible = (
		DataConvert.to_int(cargo.get("powder", 0)) > 0
		or DataConvert.to_int(cargo.get("supplies", 0)) > 0
	)
	_active_route.clear()
	var own: Dictionary = _marches.get(_chapter.army, {})
	if not own.is_empty():
		_active_route.append(str(own["node"]))
		_active_route.append_array(PackedStringArray(own["route"] as Array))
	_elapsed = 0.0
	var holdings := campaign.snapshot.estate.holdings
	for node: String in _pins:
		var pin := _pins[node]
		var site := holdings.site_at(node)
		var controller := holdings.controller_of(site)
		var mission := campaign.mission_at(node)
		_pin_names[node] = tr(_chapter.place(node))
		var mission_art := LOOK.mission_icon(mission)
		_pin_icons[node] = (
			mission_art if mission_art != null else LOOK.icon(str(LOOK.PLACE_ICONS.get(node, "")))
		)
		pin.tooltip_text = "%s\n%s" % [_pin_names[node], _ownership(controller)]
		if not mission.is_empty():
			pin.tooltip_text += "\n" + tr("Battle ahead")
		if not site.is_empty() and holdings.title_of(site) != controller:
			pin.tooltip_text += "\n" + tr("Legal owner: %s") % _ownership(holdings.title_of(site))
		pin.accessibility_name = pin.tooltip_text
		_pin_tint[node] = _tint(controller)
		_style_pin(pin, _pin_tint[node], not mission.is_empty())
		pin.set_pressed_no_signal(node == _selected)
	_legend.text = (
		"%s   •   %s" % [tr("Green: our column / holdings"), tr("Red: Union army / occupation")]
	)
	_layout_pins()


func resize_projection(projection: float) -> void:
	if is_equal_approx(_projection, projection):
		return
	_projection = projection
	_layout_pins()


func highlight(
	node: String,
	path: PackedStringArray = PackedStringArray(),
	forecast: PackedStringArray = PackedStringArray()
) -> void:
	_selected = node
	_route = path.duplicate()
	_forecast = forecast.duplicate()
	for id: String in _pins:
		_pins[id].set_pressed_no_signal(id == node)
	_trails.queue_redraw()


func set_busy(busy: bool) -> void:
	for button: Button in _pins.values():
		button.disabled = busy


func animate(minutes: float) -> void:
	_elapsed = maxf(0.0, minutes)
	_markers.queue_redraw()


func place_button(node: String) -> Button:
	return _pins.get(node)


## Projection of a physical location from the same rectangular chart as the artwork.
func chart_point(point: Vector2) -> Vector2:
	return _map_rect.position + _map_rect.size * (point / BOARD)


func marker(army: String) -> Vector2:
	var march: Dictionary = _marches.get(army, {})
	if _chapter == null or march.is_empty():
		return Vector2.ZERO
	var current := str(march["node"])
	var minutes := DataConvert.to_float(march["elapsed"]) + _elapsed
	for next: Variant in march["route"] as Array:
		var node := str(next)
		var road := float(_chapter.roads.road_minutes(current, node))
		if road > 0.0 and minutes < road:
			return _point(current).lerp(_point(node), minutes / road)
		current = node
		minutes -= road
	return _point(current)


func _rebuild_pins() -> void:
	for old: Button in _pins.values():
		remove_child(old)
		old.queue_free()
	_pins.clear()
	_pin_names.clear()
	_pin_icons.clear()
	_pin_tint.clear()
	_caption_rejected_at = Rect2()
	for node: String in _chapter.places():
		var pin := Button.new()
		pin.toggle_mode = true
		pin.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pin.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		pin.icon = LOOK.icon(str(LOOK.PLACE_ICONS.get(node, "")))
		pin.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		pin.pressed.connect(selected.emit.bind(node))
		pin.minimum_size_changed.connect(_queue_caption_check)
		_pins[node] = pin
		add_child(pin)


func _pin_extent() -> Vector2:
	var scale := LOOK.scaled_target(36.0, _projection, 28) / 36.0
	var width := clampf(_map_rect.size.x * 0.17, 126.0 * scale, 194.0 * scale)
	return Vector2(minf(width, _map_rect.size.x * 0.28), LOOK.scaled_target(60.0, _projection, 43))


## The number is the authored list index, reused by the location selector.
func number(node: String) -> int:
	return _chapter.places().find(node) + 1 if _chapter != null else 0


func _point(node: String) -> Vector2:
	return chart_point(_chapter.point(node))


func _layout_pins() -> void:
	var legend_font := LOOK.scaled_font(15, _projection, 12)
	var legend_height := float(legend_font + 15)
	var room := (size - Vector2(20, legend_height + 20)).max(Vector2.ONE)
	var fit := minf(room.x / BOARD.x, room.y / BOARD.y)
	var chart_size := BOARD * fit
	_map_rect = Rect2(Vector2((size.x - chart_size.x) * 0.5, 10.0), chart_size)
	var expanded := _pins.size() > 5
	if expanded:
		_layout_expanded()
	else:
		_layout_classic()
	_update_legend()
	_legend.add_theme_font_size_override("font_size", legend_font)
	_legend.position = Vector2(14, _map_rect.end.y + 8.0)
	_legend.size = Vector2(maxf(1.0, size.x - 28), legend_height)
	_terrain.queue_redraw()
	_trails.queue_redraw()
	_markers.queue_redraw()


func _layout_classic() -> void:
	_numbered = false
	for node: String in _pins:
		var button := _pins[node]
		button.show()
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.text = _pin_names.get(node, tr(_chapter.place(node)))
		button.add_theme_font_size_override("font_size", LOOK.scaled_font(17, _projection))
		var max_icon := LOOK.scaled_font(27, _projection, 22)
		button.add_theme_constant_override("icon_max_width", max_icon)
		button.size = _pin_extent()
		var pointer_gap := LOOK.scaled_target(13.0, _projection, 8)
		var anchored := _point(node) + Vector2(-button.size.x * 0.5, pointer_gap)
		var lo := _map_rect.position + Vector2(5, 5)
		var hi := (_map_rect.end - button.size - Vector2(5, 5)).max(lo)
		button.position = anchored.clamp(lo, hi)


## Longer translated captions may expand beyond an allocated grid cell even
## after setting size. Dense charts always use physical numbered targets; roomy
## charts only retain their captions when actual settled Control rects fit.
func _layout_expanded() -> void:
	var caption_extent := _pin_extent().max(
		Vector2(LOOK.scaled_target(110, _projection, 100), LOOK.scaled_target(60, _projection, 44))
	)
	var rejected := (
		_caption_rejected_at.is_equal_approx(_map_rect)
		and is_equal_approx(_caption_rejected_scale, _projection)
		and _caption_rejected_locale == TranslationServer.get_locale()
	)
	_numbered = _map_rect.size.x * _projection < 1000.0 or rejected
	if not _numbered:
		var placement := _pin_grid(caption_extent)
		var anchors := _pin_anchors()
		_numbered = not PIN_LAYOUT.near_anchors(placement, anchors, caption_extent)
		if not _numbered:
			_set_expanded_pins(placement, caption_extent)
			if _captions_fit():
				_queue_caption_check()
				return
			_reject_captions()
			return
	_place_numbered_pins()


func _pin_anchors() -> Dictionary:
	var anchors := {}
	for node: String in _pins:
		anchors[node] = _point(node)
	return anchors


func _pin_grid(extent: Vector2) -> Dictionary:
	var bounds := _map_rect.grow(-LOOK.scaled_target(5.0, _projection, 2))
	var gap := LOOK.scaled_target(8.0, _projection, 4)
	return PIN_LAYOUT.positions(bounds, _pin_anchors(), extent, gap)


func _place_numbered_pins() -> void:
	_numbered = true
	var extent := Vector2.ONE * LOOK.scaled_target(44.0, _projection, 44)
	_set_expanded_pins(_pin_grid(extent), extent)


func _set_expanded_pins(placement: Dictionary, extent: Vector2) -> void:
	for node: String in _pins:
		var button := _pins[node]
		button.visible = placement.has(node)
		button.text = (
			str(number(node)) if _numbered else _pin_names.get(node, tr(_chapter.place(node)))
		)
		button.icon = null if _numbered else _pin_icons.get(node)
		button.autowrap_mode = (
			TextServer.AUTOWRAP_OFF if _numbered else TextServer.AUTOWRAP_WORD_SMART
		)
		button.add_theme_font_size_override(
			"font_size", LOOK.scaled_font(18 if _numbered else 17, _projection, 15)
		)
		button.add_theme_constant_override("icon_max_width", LOOK.scaled_font(27, _projection, 20))
		button.size = extent
		if button.visible:
			button.position = placement[node]


func _captions_fit() -> bool:
	var occupied: Array[Rect2] = []
	for button: Button in _pins.values():
		if not button.visible:
			return false
		var rect := Rect2(button.position, button.size.max(button.get_combined_minimum_size()))
		if not _map_rect.encloses(rect):
			return false
		for previous: Rect2 in occupied:
			if previous.intersects(rect):
				return false
		occupied.append(rect)
	return true


## Coalesced minimum-size notifications catch delayed font shaping and icon
## sizing. Falling back only changes child geometry, never re-enters the board
## layout or campaign flow; remember the failed chart size to avoid flicker.
func _queue_caption_check() -> void:
	if _caption_check_queued or _numbered or _pins.size() <= 5:
		return
	_caption_check_queued = true
	_check_captions.call_deferred()


func _check_captions() -> void:
	_caption_check_queued = false
	if _pins.size() > 5 and not _numbered and not _captions_fit():
		_reject_captions()


func _reject_captions() -> void:
	_caption_rejected_at = _map_rect
	_caption_rejected_scale = _projection
	_caption_rejected_locale = TranslationServer.get_locale()
	_place_numbered_pins()
	_update_legend()
	_terrain.queue_redraw()


func _update_legend() -> void:
	_legend.text = (
		tr("Choose a numbered location on the map or in the location list.")
		if _pins.size() > 5 and _numbered
		else (
			"%s   •   %s" % [tr("Green: our column / holdings"), tr("Red: Union army / occupation")]
		)
	)


func _ownership(actor: String) -> String:
	if actor == _chapter.player:
		return tr("Our holdings")
	if actor == "union":
		return tr("Union")
	return tr("No recorded owner") if actor.is_empty() else tr(actor)


func _tint(actor: String) -> Color:
	if actor == _chapter.player:
		return LOOK.FRIENDLY
	return LOOK.HOSTILE if actor == "union" else LOOK.UNKNOWN


static func _style_pin(pin: Button, tint: Color, contested: bool) -> void:
	var trim := Color("c88957") if contested else Color(tint, 0.70)
	var idle := UiTheme.key_plate(Color("251a13", 0.91), trim, Vector2(8.0, 3.0))
	idle.border_width_left = 3
	idle.shadow_color = Color("120e0a", 0.64)
	idle.shadow_size = 4
	var hover := idle.duplicate() as StyleBoxFlat
	hover.bg_color = Color("483220")
	var pressed := idle.duplicate() as StyleBoxFlat
	pressed.border_color = LOOK.GOLD
	pressed.bg_color = Color("5d3c20")
	var focus := idle.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.border_color = LOOK.INK
	focus.set_expand_margin_all(2.0)
	pin.add_theme_stylebox_override("normal", idle)
	pin.add_theme_stylebox_override("hover", hover)
	pin.add_theme_stylebox_override("pressed", pressed)
	pin.add_theme_stylebox_override("hover_pressed", pressed)
	pin.add_theme_stylebox_override("focus", focus)
	pin.add_theme_color_override("font_color", LOOK.INK)
	pin.add_theme_color_override("font_hover_color", Color.WHITE)
	pin.add_theme_color_override("font_pressed_color", LOOK.GOLD)


func _paint_terrain() -> void:
	_terrain.draw_rect(Rect2(Vector2.ZERO, size), Color("231911"))
	var mat := _map_rect.grow(5.0)
	_terrain.draw_rect(mat, Color("3e2a1a"))
	_terrain.draw_rect(mat, Color("a27a44"), false, 2.0)
	if _chart != null:
		_terrain.draw_texture_rect(_chart, _map_rect, false)
		_terrain.draw_rect(_map_rect, Color("23180b", 0.14))
	else:
		_terrain.draw_rect(_map_rect, Color("4c4d35"))
	_terrain.draw_rect(_map_rect, Color("d5ac70", 0.64), false, 1.0)
	if _chapter == null:
		return
	_paint_compass()
	_paint_windrose()
	for link: Dictionary in _links:
		_paint_link(link)
	for node: String in _pins:
		var at := _point(node)
		var dot := LOOK.scaled_target(6.0, _projection, 4)
		_terrain.draw_circle(at, dot + 2.0, LOOK.TRACK, true, -1.0, true)
		var tint: Color = _pin_tint.get(node, LOOK.UNKNOWN)
		_terrain.draw_circle(at, dot, tint, true, -1.0, true)
		var pin := _pins[node]
		if _pins.size() > 5 and pin.visible:
			var nearest := at.clamp(pin.position, pin.position + pin.size)
			_terrain.draw_line(at, nearest, LOOK.TRACK, 3.5, true)
			_terrain.draw_line(at, nearest, tint, 1.5, true)


func _paint_compass() -> void:
	var font := get_theme_default_font()
	var pixels := LOOK.scaled_font(15, _projection, 12)
	for left: bool in [true, false]:
		var caption := tr("West") if left else tr("East")
		var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		var x := _map_rect.position.x + 11 if left else _map_rect.end.x - width - 11
		var y := _map_rect.position.y + pixels + 8.0
		_paint_text(_terrain, font, Vector2(x, y), caption, pixels, LOOK.INK)


func _paint_windrose() -> void:
	var art := LOOK.texture(LOOK.ART + "map_windrose.png")
	if art == null:
		return
	var edge := LOOK.scaled_target(52.0, _projection, 34)
	var anchor := _map_rect.position + _map_rect.size * Vector2(0.09, 0.21)
	var shape := Rect2(anchor - Vector2.ONE * edge * 0.5, Vector2.ONE * edge)
	_terrain.draw_texture_rect(art, shape, false, Color(1, 1, 1, 0.88))


func _paint_link(link: Dictionary) -> void:
	var a := _point(str(link["a"]))
	var b := _point(str(link["b"]))
	var width := LOOK.scaled_target(4.0, _projection, 3)
	_terrain.draw_line(a, b, Color(LOOK.TRACK, 0.89), width + 4, true)
	_terrain.draw_line(a, b, Color(LOOK.ROAD, 0.82), width, true)
	# The selected-route itinerary names exact travel and stops. Repeating every
	# section length on a crowded chart would obscure the painted map.
	if _pins.size() > 5:
		return
	var minute := DataConvert.to_int(link["minutes"])
	var length := tr("%d h %02d m") % [minute / 60, minute % 60]
	var font := get_theme_default_font()
	var pixels := LOOK.scaled_font(15, _projection, 12)
	var label_width := font.get_string_size(length, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var offset := Vector2(-label_width * 0.5, -9.0)
	_paint_text(_terrain, font, (a + b) * 0.5 + offset, length, pixels, LOOK.INK)


func _paint_route() -> void:
	var path := _active_route if _route.is_empty() else _route
	var width := LOOK.scaled_target(7.0, _projection, 4)
	if not _route.is_empty() and _forecast.size() > _route.size():
		for i in range(_route.size(), _forecast.size()):
			_trails.draw_dashed_line(
				_point(_forecast[i - 1]),
				_point(_forecast[i]),
				Color(LOOK.GOLD, 0.62),
				width * 0.7,
				width * 2.5,
				true,
				true
			)
	for i in range(1, path.size()):
		var a := _point(path[i - 1])
		var b := _point(path[i])
		_trails.draw_line(a, b, LOOK.TRACK, width + 4.0, true)
		_trails.draw_line(a, b, LOOK.GOLD, width, true)
		var direction := (b - a).normalized()
		var middle := a.lerp(b, 0.59)
		var side := direction.orthogonal() * (width + 2.0)
		var tip := middle + direction * (width + 4.0)
		_trails.draw_colored_polygon(
			PackedVector2Array(
				[tip, middle - direction * width + side, middle - direction * width - side]
			),
			LOOK.GOLD
		)


func _paint_armies() -> void:
	if _chapter == null:
		return
	var font := get_theme_default_font()
	for army: String in _chapter.armies():
		if not _fogged or army == _chapter.army:
			_paint_army(army, marker(army), font)
	for army: String in _observed:
		_paint_sighting(army, _observed[army] as Dictionary, font)
	_paint_encounter()


func _paint_sighting(army: String, row: Dictionary, font: Font) -> void:
	# A transit report records a road, not a live point on it. Draw its
	# origin as a sighting marker and show the entire road in the sidebar.
	var node := str(row.get("node", ""))
	if node.is_empty():
		node = str(row.get("from", ""))
	if node.is_empty():
		return
	var at := _point(node)
	var stale := DataConvert.to_bool(row.get("stale"))
	var target := str(row.get("pursuit_to", ""))
	var pursuing := not target.is_empty() and not stale
	if pursuing:
		var end := _point(target)
		var width := LOOK.scaled_target(3.0, _projection, 2)
		_markers.draw_dashed_line(
			at, end, Color(LOOK.HOSTILE, 0.72), width, width * 2.5, true, true
		)
	_paint_army(army, at, font, "pursuit" if pursuing else "scout", stale)


func _paint_encounter() -> void:
	if _encounter.is_empty():
		return
	var node := str(_encounter["node"])
	var at := marker(_chapter.army) if node.is_empty() else _point(node)
	var radius := LOOK.scaled_target(30.0, _projection, 24)
	_markers.draw_circle(at, radius + 2.0, LOOK.TRACK, false, 5.0, true)
	_markers.draw_circle(at, radius, LOOK.HOSTILE, false, 3.0, true)
	var art := LOOK.icon("encounter")
	if art != null:
		var extent := Vector2.ONE * radius
		var corner := at + Vector2(radius * 0.68, -radius * 1.68)
		_markers.draw_texture_rect(art, Rect2(corner, extent), false)


func _paint_army(
	army: String, at: Vector2, font: Font, observed_badge: String = "", stale: bool = false
) -> void:
	var own := _chapter.actor_of(army) == _chapter.player
	var tint := LOOK.FRIENDLY if own else LOOK.HOSTILE
	if stale:
		tint = Color(tint, 0.66)
	var pixel_size := LOOK.scaled_target(38.0, _projection, 28)
	var lift := pixel_size * 0.52 + 8.0
	var above := at + Vector2(-9 if own else 9, -lift)
	above.y = maxf(_map_rect.position.y + pixel_size * 0.5, above.y)
	_markers.draw_line(at, above, Color(LOOK.TRACK, 0.92), 4.0, true)
	_markers.draw_line(at, above, tint, 2.0, true)
	var heraldry := "army_player" if own else "army_union"
	var art := LOOK.icon(heraldry if observed_badge.is_empty() else observed_badge)
	if art != null:
		var extent := Vector2.ONE * pixel_size
		_markers.draw_texture_rect(
			art, Rect2(above - extent * 0.5, extent), false, Color(1, 1, 1, tint.a)
		)
	else:
		_markers.draw_circle(above, pixel_size * 0.37, LOOK.TRACK, true, -1.0, true)
		_markers.draw_circle(above, pixel_size * 0.24, tint, true, -1.0, true)
	if own and _cargo_visible:
		var convoy_art := LOOK.icon("convoy")
		if convoy_art != null:
			var cart := Vector2.ONE * pixel_size * 0.75
			_markers.draw_texture_rect(
				convoy_art, Rect2(above + Vector2(pixel_size * 0.33, -cart.y * 0.5), cart), false
			)
	# Compact chart keeps heraldry, cargo and sighting marks; full army names
	# remain in the roster and scouting report instead of obscuring numbered pins.
	if _numbered:
		return
	var label := tr(_chapter.army_name(army))
	var pixels := LOOK.scaled_font(16, _projection, 12)
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var text_at := Vector2(
		clampf(above.x - width * 0.5, 8.0, maxf(8.0, size.x - width - 8.0)),
		above.y - pixel_size * 0.55 - 3.0
	)
	if text_at.y - pixels < _map_rect.position.y:
		text_at.y = above.y + pixel_size * 0.70
	_paint_text(_markers, font, text_at, label, pixels, tint)


static func _paint_text(
	layer: Control, font: Font, at: Vector2, text_value: String, pixels: int, tint: Color
) -> void:
	layer.draw_string_outline(
		font, at, text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 5, Color("21170e", 0.94)
	)
	layer.draw_string(font, at, text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)
