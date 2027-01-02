extends VBoxContainer
## Full chart names and authored itinerary details in the scrollable sidebar.
## Route alternatives select the first waypoint; the normal confirm is still
## required and StrategicCampaign decides the march and every stop.

signal selected(node: String)
signal approaches_changed
const LOOK = preload("res://src/ui/strategic_map_look.gd")

var _places := OptionButton.new()
var _place_list := VBoxContainer.new()
var _list_toggle := Button.new()
var _location_buttons: Dictionary[String, Button] = {}
var _north := Button.new()
var _south := Button.new()
var _legend := Label.new()
var _complete := Label.new()
var _mission_mark := TextureRect.new()
var _vignette := TextureRect.new()
var _vignette_mission := ""
var _compact := false
var _chapter: StrategicChapter
var _plans: Dictionary = {}
var _projection := 1.0


func _init() -> void:
	add_theme_constant_override("separation", 8)
	LOOK.label("Locations and itinerary", self, 21, LOOK.GOLD)
	_places.set_meta(&"chart_font", 19)
	_places.set_meta(&"chart_target", 44)
	_places.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_places.fit_to_longest_item = false
	_places.size_flags_horizontal = SIZE_EXPAND_FILL
	_places.item_selected.connect(_select_index)
	add_child(_places)
	LOOK.setup_button(_list_toggle, self, "Choose a location", false)
	_list_toggle.toggle_mode = true
	_list_toggle.toggled.connect(func(open: bool) -> void: _place_list.visible = open)
	add_child(_place_list)
	_place_list.hide()
	_list_toggle.hide()
	LOOK.setup_button(_north, self, "Northern road", false)
	LOOK.setup_button(_south, self, "Southern road", false)
	_north.pressed.connect(_choose.bind("north"))
	_south.pressed.connect(_choose.bind("south"))
	var row := HBoxContainer.new()
	add_child(row)
	_mission_mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mission_mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_mission_mark.custom_minimum_size = Vector2.ONE * 42
	_mission_mark.size_flags_vertical = SIZE_SHRINK_BEGIN
	row.add_child(_mission_mark)
	LOOK.setup_label(_complete, row, 17, LOOK.INK)
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_vignette.custom_minimum_size.y = 146.0
	_vignette.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_vignette)
	_vignette.hide()
	resized.connect(_sync_vignette)
	LOOK.setup_label(_legend, self, 15, LOOK.SUBTLE)
	_legend.text = tr("Travel estimates exclude battle time, losses and unknown encounters.")
	hide()


func bind(
	campaign: StrategicCampaign, destination: String, preview: Dictionary, blocked: bool
) -> void:
	visible = _compact or campaign.chapter.places().size() > 5
	if not visible:
		_vignette_mission = ""
		_sync_vignette()
		if not _plans.is_empty():
			_plans.clear()
			_north.hide()
			_south.hide()
			approaches_changed.emit()
		return
	if _chapter != campaign.chapter:
		_chapter = campaign.chapter
		_places.clear()
		_list_toggle.set_pressed_no_signal(false)
		_place_list.hide()
		for child: Node in _place_list.get_children():
			_place_list.remove_child(child)
			child.queue_free()
		_location_buttons.clear()
		_places.add_item(tr("Choose a location"))
		_places.set_item_metadata(0, "")
		var nodes := _chapter.places()
		for i in nodes.size():
			var node := nodes[i]
			var label := "%d. %s" % [i + 1, tr(_chapter.place(node))]
			_places.add_item(label)
			_places.set_item_metadata(i + 1, node)
			var button := Button.new()
			LOOK.setup_button(button, _place_list, label, false)
			button.custom_minimum_size.y = LOOK.scaled_target(46.0, _projection, 44)
			button.add_theme_font_size_override("font_size", LOOK.scaled_font(19, _projection))
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.add_theme_constant_override(
				"icon_max_width", LOOK.scaled_font(32, _projection, 24)
			)
			button.pressed.connect(_choose_location.bind(node))
			_location_buttons[node] = button
	var index := _chapter.places().find(destination) + 1
	_places.select(index)
	var cannot_choose := (
		blocked
		or campaign.at_goal()
		or StrategicMapPreview.moving(campaign)
		or DataConvert.to_int(campaign.road_scout().get("due_minute", -1)) >= 0
	)
	_places.disabled = cannot_choose
	_list_toggle.disabled = cannot_choose
	_list_toggle.text = (
		tr("Choose a location") if destination.is_empty() else tr(_chapter.place(destination))
	)
	for node: String in _location_buttons:
		var button := _location_buttons[node]
		button.disabled = cannot_choose
		var mission_art := LOOK.mission_icon(campaign.mission_at(node))
		button.icon = (
			mission_art if mission_art != null else LOOK.icon(str(LOOK.PLACE_ICONS.get(node, "")))
		)
	var previous := _plans
	_plans = StrategicMapPreview.approaches(campaign)
	for side: String in ["north", "south"]:
		var button := _north if side == "north" else _south
		button.visible = _plans.has(side)
		button.disabled = cannot_choose
		if button.visible:
			var plan: Dictionary = _plans[side]
			button.text = (
				"%s\n%s"
				% [
					tr("Northern road") if side == "north" else tr("Southern road"),
					_summary(plan),
				]
			)
			button.tooltip_text = _details(campaign, plan)
			var stops: Array = plan["known_stops"]
			button.icon = (
				LOOK.mission_icon(str(stops[0]["mission"])) if not stops.is_empty() else null
			)
	_complete.visible = not preview.is_empty() or not _plans.is_empty()
	var pending := campaign.snapshot.pending_request()
	_vignette_mission = pending.mission_id if pending != null else str(preview.get("mission", ""))
	_mission_mark.texture = LOOK.mission_icon(_vignette_mission)
	_mission_mark.visible = _mission_mark.texture != null
	_sync_vignette()
	if not preview.is_empty():
		var full := preview
		for plan: Dictionary in _plans.values():
			if plan["waypoint"] == destination:
				full = plan
				break
		_complete.text = _details(campaign, full)
	elif not _plans.is_empty():
		_complete.text = tr(
			"Confirm the first waypoint, then choose the next destination after the stop."
		)
	else:
		_complete.text = ""
	if _plans != previous:
		approaches_changed.emit()


## The existing two Buttons retain their order, labels and signal connections.
## Only their visual parent changes; compact mode restores the original list.
func arrange_approaches(host: Container) -> void:
	var parent := host if host != null else self
	if _north.get_parent() == parent:
		return
	var focused := _north if _north.has_focus() else (_south if _south.has_focus() else null)
	for button: Button in [_north, _south]:
		button.reparent(parent, false)
		button.size_flags_horizontal = SIZE_EXPAND_FILL if host != null else SIZE_FILL
	if host == null:
		move_child(_north, _place_list.get_index() + 1)
		move_child(_south, _north.get_index() + 1)
	if focused != null:
		_restore_approach_focus.call_deferred(focused)


func has_approaches() -> bool:
	return visible and _plans.size() == 2


func _restore_approach_focus(button: Button) -> void:
	if (
		button.is_visible_in_tree()
		and not button.disabled
		and get_viewport().gui_get_focus_owner() == null
	):
		button.grab_focus()


## The forecast is visual only, beginning with the actual first order.
func forecast(destination: String, preview: Dictionary) -> PackedStringArray:
	if not visible or preview.is_empty():
		return []
	for plan: Dictionary in _plans.values():
		if plan["waypoint"] == destination:
			return plan["full_route"]
	return preview.get("full_route", PackedStringArray())


## Mobile location list uses actual Buttons instead of a tiny native popup.
func resize_projection(projection: float, compact: bool) -> void:
	_projection = projection
	_compact = compact
	_places.visible = not compact
	_list_toggle.visible = compact
	_place_list.visible = compact and _list_toggle.button_pressed
	_list_toggle.custom_minimum_size.y = LOOK.scaled_target(46.0, projection, 44)
	for button: Button in _location_buttons.values():
		button.custom_minimum_size.y = LOOK.scaled_target(46.0, projection, 44)
		button.add_theme_constant_override("icon_max_width", LOOK.scaled_font(32, projection, 24))
	var extent := LOOK.scaled_target(42.0, projection, 30)
	_mission_mark.custom_minimum_size = Vector2.ONE * extent
	for button: Button in [_north, _south]:
		button.add_theme_constant_override("icon_max_width", int(extent))
	_sync_vignette()


## Only a roomy desktop sidebar has meaningful space for a 2:1 illustration.
## Width gating is independent of this texture's height (no resize feedback).
## The existing text, forecast and confirm remain authoritative in every layout.
func _sync_vignette() -> void:
	var art: Texture2D
	if visible and not _compact and _projection >= 0.78 and size.x * _projection >= 320.0:
		art = LOOK.mission_scene(_vignette_mission)
	if _vignette.texture != art:
		_vignette.texture = art
	_vignette.visible = art != null


func _choose_location(node: String) -> void:
	_list_toggle.set_pressed_no_signal(false)
	_place_list.hide()
	selected.emit(node)


func _select_index(index: int) -> void:
	var node := str(_places.get_item_metadata(index))
	if not node.is_empty():
		selected.emit(node)


func _choose(side: String) -> void:
	var button := _north if side == "north" else _south
	if _plans.has(side) and button.is_visible_in_tree() and not button.disabled:
		selected.emit(str(_plans[side]["waypoint"]))


func _summary(plan: Dictionary) -> String:
	var minutes := DataConvert.to_int(plan["full_minutes"])
	return (
		tr("Travel only: %d h %02d m · %d known battles")
		% [minutes / 60, minutes % 60, (plan["known_stops"] as Array).size()]
	)


func _details(campaign: StrategicCampaign, plan: Dictionary) -> String:
	var names := PackedStringArray()
	for node: String in plan["full_route"] as PackedStringArray:
		names.append(tr(campaign.chapter.place(node)))
	var lines := PackedStringArray([_summary(plan), " → ".join(names)])
	for stop: Dictionary in plan["known_stops"]:
		var minutes := DataConvert.to_int(stop["minutes"])
		var entry: Dictionary = campaign.chapter.db.story.nodes.get(str(stop["mission"]), {})
		lines.append(
			(
				tr("After %d h %02d m of travel: %s")
				% [minutes / 60, minutes % 60, tr(str(entry.get("name", "")))]
			)
		)
	return "\n".join(lines)
