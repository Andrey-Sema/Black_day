class_name StrategicMapBoard
extends Control
## Schematic campaign board. The authored map coordinates, road lengths and saved march
## suffixes are read once per committed action. Between commits only the markers move.

signal selected(node: String)

const BOARD := Vector2(1045, 550)
const GOLD := Color("e8c17d")
const PALE := Color("e9dec5")
const FRIENDLY := Color("9ec895")
const HOSTILE := Color("e58b78")
const UNKNOWN := Color("a5a6a1")

var _chapter: StrategicChapter
var _pins: Dictionary[String, Button] = {}
var _marches: Dictionary = {}
var _extent := Rect2(Vector2.ZERO, BOARD)
var _pin_height: float = 88.0
var _links: Array = []
var _selected: String
var _route: PackedStringArray = []
var _active_route: PackedStringArray = []
var _elapsed: float = 0.0
var _legend := Label.new()


func _init() -> void:
	custom_minimum_size = Vector2(260, 370)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_layout_pins)
	_legend.mouse_filter = MOUSE_FILTER_IGNORE
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.add_theme_color_override("font_color", PALE)
	_legend.add_theme_font_size_override("font_size", 15)
	add_child(_legend)


func bind(campaign: StrategicCampaign) -> void:
	if campaign.chapter != _chapter:
		_chapter = campaign.chapter
		_links = _chapter.links()
		_rebuild_pins()
	# The turn exposes the queued suffix even at elapsed == 0, when position() is a node.
	_marches = campaign.snapshot.turn.write()["armies"]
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
		var owner := _ownership(controller)
		var mission := campaign.mission_at(node)
		var suffix := " · " + tr("Battle ahead") if not mission.is_empty() else ""
		pin.text = "%s\n%s%s" % [tr(_chapter.place(node)), owner, suffix]
		pin.tooltip_text = pin.text
		if not site.is_empty():
			pin.tooltip_text += "\n" + tr("Legal owner: %s") % _ownership(holdings.title_of(site))
		pin.accessibility_name = pin.tooltip_text
		_style_pin(pin, _tint(controller), node == _selected)
	_legend.text = (
		"%s   •   %s" % [tr("Green: our column / holdings"), tr("Red: Union army / occupation")]
	)
	_layout_pins()


func highlight(node: String, path: PackedStringArray = PackedStringArray()) -> void:
	_selected = node
	_route = path.duplicate()
	for id: String in _pins:
		var pin := _pins[id]
		pin.set_pressed_no_signal(id == node)
	queue_redraw()


func animate(minutes: float) -> void:
	_elapsed = maxf(0.0, minutes)
	queue_redraw()


func place_button(node: String) -> Button:
	return _pins.get(node)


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
	var places := _chapter.places()
	if not places.is_empty():
		_extent = Rect2(_chapter.point(places[0]), Vector2.ZERO)
		for node: String in places:
			_extent = _extent.expand(_chapter.point(node))
	for node: String in places:
		var pin_button := Button.new()
		pin_button.toggle_mode = true
		pin_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pin_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		pin_button.add_theme_font_size_override("font_size", 17)
		pin_button.pressed.connect(selected.emit.bind(node))
		_pins[node] = pin_button
		add_child(pin_button)


func _pin_extent() -> Vector2:
	return Vector2(clampf(size.x * 0.16, 120.0, 205.0), 88.0 if size.x < 760 else 76.0)


func _point(node: String) -> Vector2:
	var inset := Vector2(_pin_extent().x * 0.5 + 12, _pin_height * 0.5 + 43)
	var useful := (size - inset * 2.0 - Vector2(0, 26)).max(Vector2.ONE)
	return (
		inset + useful * ((_chapter.point(node) - _extent.position) / _extent.size.max(Vector2.ONE))
	)


func _layout_pins() -> void:
	if _chapter == null:
		return
	_pin_height = 0.0
	for button: Button in _pins.values():
		button.size = _pin_extent()
		_pin_height = maxf(_pin_height, button.size.y)
	for node: String in _pins:
		var button := _pins[node]
		button.position = _point(node) - button.size * 0.5
	_legend.position = Vector2(14, size.y - 43)
	_legend.size = Vector2(maxf(1.0, size.x - 28), 40)
	queue_redraw()


func _ownership(actor: String) -> String:
	if actor == _chapter.player:
		return tr("Our holdings")
	if actor == "union":
		return tr("Union")
	return tr("No recorded owner") if actor.is_empty() else tr(actor)


func _tint(actor: String) -> Color:
	if actor == _chapter.player:
		return FRIENDLY
	return HOSTILE if actor == "union" else UNKNOWN


static func _style_pin(pin_button: Button, tint: Color, active: bool) -> void:
	var base := StyleBoxFlat.new()
	base.bg_color = Color("22292a")
	base.border_color = Color(tint, 0.88)
	base.set_border_width_all(2)
	base.set_corner_radius_all(5)
	base.set_content_margin_all(4)
	base.shadow_color = Color(0.03, 0.02, 0.01, 0.68)
	base.shadow_size = 4
	var hover := base.duplicate() as StyleBoxFlat
	hover.bg_color = Color("39423b")
	var pressed := base.duplicate() as StyleBoxFlat
	pressed.border_color = GOLD
	pressed.bg_color = Color("544633")
	var focus := base.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.border_color = PALE
	pin_button.add_theme_stylebox_override("normal", base)
	pin_button.add_theme_stylebox_override("hover", hover)
	pin_button.add_theme_stylebox_override("pressed", pressed)
	pin_button.add_theme_stylebox_override("hover_pressed", pressed)
	pin_button.add_theme_stylebox_override("focus", focus)
	pin_button.add_theme_color_override("font_color", tint)
	pin_button.set_pressed_no_signal(active)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("303b37"))
	draw_rect(Rect2(Vector2(5, 5), size - Vector2(10, 10)), Color("8c7754"), false, 2)
	if _chapter == null:
		return
	# Orientation and contours are schematic; no invented settlements or geography.
	for x: int in range(1, 8):
		var p := size.x * x / 8.0
		draw_line(Vector2(p, 8), Vector2(p, size.y - 45), Color("3c4840"), 1)
	for y: int in range(1, 5):
		var p := (size.y - 42.0) * y / 5.0
		draw_line(Vector2(8, p), Vector2(size.x - 8, p), Color("3c4840"), 1)
	var font := get_theme_default_font()
	draw_string(font, Vector2(14, 23), tr("West"), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, PALE)
	draw_string(
		font, Vector2(size.x - 78, 23), tr("East"), HORIZONTAL_ALIGNMENT_RIGHT, 64, 16, PALE
	)
	for link: Dictionary in _links:
		var a := _point(str(link["a"]))
		var b := _point(str(link["b"]))
		draw_line(a, b, Color("171e1c"), 9, true)
		draw_line(a, b, Color("9c8a64"), 4, true)
		var midpoint := (a + b) * 0.5
		var cost := (
			tr("%d h %02d m")
			% [DataConvert.to_int(link["minutes"]) / 60, DataConvert.to_int(link["minutes"]) % 60]
		)
		draw_string(
			font, midpoint + Vector2(-32, -10), cost, HORIZONTAL_ALIGNMENT_CENTER, 64, 14, PALE
		)
	var path := _active_route if _route.is_empty() else _route
	for i in range(1, path.size()):
		draw_line(_point(path[i - 1]), _point(path[i]), GOLD, 7, true)
	for army: String in _chapter.armies():
		_draw_army(army, font)


func _draw_army(army: String, font: Font) -> void:
	var at := marker(army)
	var own := _chapter.actor_of(army) == _chapter.player
	var tint := FRIENDLY if own else HOSTILE
	var above := at + Vector2(-14 if own else 14, -_pin_height * 0.5 - 13)
	draw_line(at, above, tint, 2.5, true)
	draw_circle(above, 12, Color("131917"))
	draw_circle(above, 9, tint)
	var label := tr(_chapter.army_name(army))
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var text_at := Vector2(
		clampf(above.x - width * 0.5, 10, maxf(10, size.x - width - 10)), above.y - 15
	)
	draw_string(font, text_at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, tint)
