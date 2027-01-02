class_name StoryPanel
extends PanelContainer

signal requested(action: String, argument: String)
signal endless_requested
signal options_requested

const Demo = preload("res://src/core/story_demo.gd")
const DemoEnd = preload("res://src/ui/story_demo_end.gd")

const PORTRAITS: Dictionary[String, Texture2D] = {
	"bruno": preload("res://assets/art/portraits/bruno.png"),
	"captain": preload("res://assets/art/portraits/captain.png"),
	"marshal": preload("res://assets/art/portraits/marshal.png"),
	"warden": preload("res://assets/art/portraits/warden.png"),
	"local_lord": preload("res://assets/art/portraits/local_lord.png"),
	"imperial_king": preload("res://assets/art/portraits/imperial_king.png"),
	"field_marshal": preload("res://assets/art/portraits/field_marshal.png"),
	"black_shafrano": preload("res://assets/art/portraits/black_shafrano.png"),
}

var keep_rules: KeepRules
var demo: bool = OS.has_feature("demo")
var _catalog: StoryCatalog
var _profile: StoryProfile
var _map := RouteBoard.new()
var _map_frame := AspectRatioContainer.new()
var _canvas := Control.new()
var _demo_end := DemoEnd.new()
var _act_nav: HFlowContainer
var _columns := BoxContainer.new()
var _scroll := ScrollContainer.new()
var _act_label := Label.new()
var _progress := Label.new()
var _status := Label.new()
var _line_count := Label.new()
var _prev := Button.new()
var _act_prev := Button.new()
var _act_next := Button.new()
var _acts: Array[Button] = []
var _last_choice: Dictionary[int, String] = {}
var _last_active: String = ""
var _profile_edit := VBoxContainer.new()
var _profile_notice := Label.new()
var _profile_button := Button.new()
var _resume_active := Button.new()
var _title := Label.new()
var _notice := Label.new()
var _profile_name := LineEdit.new()
var _selected: String = ""
var _scene_index: int = 0
var _act: int = 1
var _mission := Label.new()
var _speaker := Label.new()
var _portrait := TextureRect.new()
var _opponent_portrait := TextureRect.new()
var _opponent_name := Label.new()
var _line := Label.new()
var _next := Button.new()
var _deploy := Button.new()
var _offer := PrologueOffer.new()
var _return_to_battle: Button
var _upgrades := VBoxContainer.new()


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("120f0d")
	add_theme_stylebox_override("panel", style)
	var backdrop := TitleBackdrop.new()
	backdrop.centered = true
	backdrop.modulate = Color(0.74, 0.73, 0.73)
	add_child(backdrop)
	var margin := MarginContainer.new()
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.follow_focus = true
	margin.add_child(_scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(center)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	center.add_child(body)
	_scroll.resized.connect(_resize.bind(body))
	_title.text = "Story campaign"
	_title.add_theme_font_size_override("font_size", 34)
	_title.add_theme_color_override("font_color", Color("e9c47c"))
	_header(body)
	body.add_child(_title)
	body.add_child(_demo_end)
	_demo_end.back_requested.connect(func() -> void: requested.emit("menu", ""))
	_act_bar(body)
	_columns.add_theme_constant_override("separation", 22)
	body.add_child(_columns)
	_build_map()
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _briefing_style())
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_columns.add_child(card)
	var briefing := VBoxContainer.new()
	briefing.add_theme_constant_override("separation", 12)
	card.add_child(briefing)
	_briefing(briefing)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_theme_color_override("font_color", Color("f0c789"))
	body.add_child(_notice)
	body.add_child(_upgrades)
	_resize(body)


func _header(body: VBoxContainer) -> void:
	var row := _flow(body)
	var back := _button(row, "Back to main menu", func() -> void: requested.emit("menu", ""))
	_icon(back, "back")
	var options := _button(row, "Options", options_requested.emit)
	_icon(options, "options")
	_profile_button.text = tr("Campaign profile")
	_style_button(_profile_button, false)
	_icon(_profile_button, "story")
	_profile_button.pressed.connect(_toggle_profile)
	row.add_child(_profile_button)
	_return_to_battle = _button(row, "Return to battlefield", _return_requested)
	_return_to_battle.hide()
	_progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_progress)
	body.add_child(_profile_edit)
	_profile_edit.hide()
	var hint := Label.new()
	hint.text = "A profile is a separate campaign save. It does not change the difficulty."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_profile_edit.add_child(hint)
	var edit := _flow(_profile_edit)
	_profile_name.placeholder_text = "Profile name"
	_profile_name.custom_minimum_size = Vector2(220, 48)
	_profile_name.max_length = 28
	_profile_name.text_submitted.connect(_open_profile)
	edit.add_child(_profile_name)
	_button(edit, "Load or create profile", func() -> void: _open_profile(_profile_name.text))
	var default := _button(edit, "Open default profile", _open_profile.bind("default"))
	_icon(default, "continue")
	var rules := Label.new()
	rules.text = "Use Latin letters, digits or underscores (up to 28 characters)."
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_profile_edit.add_child(rules)
	_profile_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_profile_notice.add_theme_color_override("font_color", Color("f0c789"))
	_profile_edit.add_child(_profile_notice)
	_profile_notice.hide()


func _toggle_profile() -> void:
	if close_profile_editor():
		return
	_profile_edit.show()
	_profile_notice.hide()
	_profile_name.grab_focus()


func close_profile_editor() -> bool:
	if not _profile_edit.visible:
		return false
	_profile_edit.hide()
	_profile_button.grab_focus()
	return true


func _open_profile(text: String) -> void:
	requested.emit("profile", text)


func _return_requested() -> void:
	requested.emit("close", "")


func show_return(available: bool) -> void:
	_return_to_battle.visible = available and not _demo_end.visible


func _act_bar(body: VBoxContainer) -> void:
	var row := _flow(body)
	_act_nav = row
	_act_prev.text = "‹"
	_act_prev.accessibility_name = tr("Previous act")
	_act_prev.tooltip_text = tr("Previous act")
	_style_button(_act_prev, false)
	_act_prev.pressed.connect(func() -> void: _choose_act(_act - 1))
	row.add_child(_act_prev)
	for act in range(1, StoryCatalog.ACT_COUNT + 1):
		var tab := _button(row, tr("Act %d") % act, _choose_act.bind(act))
		tab.custom_minimum_size.x = 104
		_acts.append(tab)
	_act_next.text = "›"
	_act_next.accessibility_name = tr("Next act")
	_act_next.tooltip_text = tr("Next act")
	_style_button(_act_next, false)
	_act_next.pressed.connect(func() -> void: _choose_act(_act + 1))
	row.add_child(_act_next)
	_act_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_act_label.add_theme_color_override("font_color", Color("e8cca0"))
	row.add_child(_act_label)
	_resume_active.text = "Continue active siege"
	_style_button(_resume_active, true)
	_icon(_resume_active, "continue")
	_resume_active.pressed.connect(_resume_other)
	row.add_child(_resume_active)
	_resume_active.hide()


func _build_map() -> void:
	var area := VBoxContainer.new()
	area.add_theme_constant_override("separation", 12)
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.size_flags_stretch_ratio = 2.0
	_columns.add_child(area)
	_map_frame.ratio = RouteBoard.MAP_SIZE.aspect()
	_map_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.add_child(_map_frame)
	var legend := _flow(area)
	_legend(legend, "Available to play", Color("f0ce8e"))
	_legend(legend, "Siege completed", Color("b8d6a8"))
	_legend(legend, "Siege locked", Color("bac1c6"))
	_map_frame.add_child(_canvas)
	_canvas.add_child(_map)
	_map.size = RouteBoard.MAP_SIZE
	_map.selected.connect(_select)
	_canvas.resized.connect(_fit_map)


static func _legend(row: Control, text: String, ink: Color) -> void:
	var key := Label.new()
	key.text = text
	key.add_theme_color_override("font_color", ink)
	row.add_child(key)


func _resize(body: VBoxContainer) -> void:
	var width := clampf(_scroll.size.x - 20.0, 1.0, 1660.0)
	body.custom_minimum_size.x = width
	_columns.vertical = width < 1100.0
	_map_frame.custom_minimum_size.y = (
		minf(width * 0.6, 540.0) if _columns.vertical else minf(width * 0.35, 550.0)
	)


func _fit_map() -> void:
	var factor := minf(
		_canvas.size.x / RouteBoard.MAP_SIZE.x, _canvas.size.y / RouteBoard.MAP_SIZE.y
	)
	_map.scale = Vector2.ONE * maxf(0.001, factor)
	_map.position = (_canvas.size - RouteBoard.MAP_SIZE * factor) * 0.5


func _resume_other() -> void:
	var active := _active()
	if not active.is_empty():
		requested.emit("deploy", active)


static func _flow(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 6)
	parent.add_child(row)
	return row


static func _briefing_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.10, 0.087, 0.098, 0.95)
	box.border_color = Color("987350")
	box.set_border_width_all(1)
	box.border_width_top = 3
	box.set_corner_radius_all(7)
	box.set_content_margin_all(18.0)
	return box


func _briefing(body: VBoxContainer) -> void:
	_status.add_theme_color_override("font_color", Color("e3bc77"))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_status)
	_mission.add_theme_font_size_override("font_size", 30)
	_mission.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_mission)
	_deploy.text = "Start siege"
	_style_button(_deploy, true)
	_icon(_deploy, "commander")
	_deploy.pressed.connect(_deploy_selected)
	body.add_child(_deploy)
	_style_button(_offer.decline, false)
	_style_button(_offer.back, false)
	_offer.chosen.connect(_select)
	_offer.declined.connect(func() -> void: requested.emit("decline", _selected))
	body.add_child(_offer)
	var scene := HBoxContainer.new()
	scene.add_theme_constant_override("separation", 14)
	body.add_child(scene)
	_portrait.custom_minimum_size = Vector2(86, 108)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	scene.add_child(_portrait)
	var prose := VBoxContainer.new()
	prose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scene.add_child(prose)
	_speaker.add_theme_font_size_override("font_size", 20)
	_speaker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prose.add_child(_speaker)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size.y = 72
	prose.add_child(_line)
	var actions := _flow(body)
	_prev.text = "Previous line"
	_next.text = "Next line"
	for button: Button in [_prev, _next]:
		_style_button(button, false)
		actions.add_child(button)
	_prev.pressed.connect(_shift_line.bind(-1))
	_next.pressed.connect(_shift_line.bind(1))
	_line_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	actions.add_child(_line_count)
	var opponent := HBoxContainer.new()
	opponent.add_theme_constant_override("separation", 12)
	_opponent_portrait.custom_minimum_size = Vector2(48, 60)
	_opponent_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_opponent_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	opponent.add_child(_opponent_portrait)
	_opponent_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_opponent_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opponent_name.add_theme_color_override("font_color", Color("e5c49e"))
	opponent.add_child(_opponent_name)
	body.add_child(opponent)


func _shift_line(delta: int) -> void:
	_scene_index += delta
	_show_scene()


func _deploy_selected() -> void:
	if not _deploy.disabled:
		requested.emit("deploy", _selected)


func bind(catalog: StoryCatalog, profile: StoryProfile, message: String) -> void:
	var changed := profile != _profile or _prologue_over(catalog, profile)
	_catalog = catalog
	_profile = profile
	var active := _active()
	if changed or active != _last_active:
		if changed:
			_last_choice.clear()
			_profile_name.clear()
			_profile_edit.hide()
		_selected = catalog.start if demo else catalog.finale
		for id: String in profile.unlocked(catalog):
			if not demo or Demo.includes(catalog, id):
				_selected = id
				break
		var before := profile.prologue_scene(catalog)
		if not before.is_empty():
			_selected = before
		if not active.is_empty():
			_selected = active
		_act = _scene_act(_selected)
		_last_choice[_act] = _selected
		_scene_index = 0
	_last_active = active
	_profile_button.text = (
		tr("Campaign profile: %s")
		% (tr("Default profile") if profile.name == "default" else profile.name)
	)
	_profile_button.visible = not profile.strategic_prologue
	_map_frame.visible = not profile.strategic_prologue
	var progress := Vector2i(profile.completed.size(), catalog.order.size())
	if profile.strategic_prologue:
		progress = Vector2i(profile.prologue_done.size(), profile.prologue_path(catalog).size())
	if demo:
		progress = Demo.progress(catalog, profile)
	_progress.text = tr("Campaign stages completed: %d / %d") % [progress.x, progress.y]
	_notice.text = UiText.t(message)
	if catalog.finished(profile.completed):
		_notice.text = tr("Campaign completed. ") + UiText.t(message)
	_profile_notice.text = _notice.text
	_profile_notice.visible = _profile_edit.visible and not _notice.text.is_empty()
	_notice.visible = not _profile_edit.visible and not _notice.text.is_empty()
	var finished := Demo.completed(catalog, profile)
	_demo_end.visible = finished
	_act_nav.visible = not finished and not profile.strategic_prologue
	_columns.visible = not finished
	_upgrades.visible = not finished and not profile.strategic_prologue
	if finished:
		_return_to_battle.hide()
		_deploy.disabled = true
		return
	_board()
	_show_scene()
	_options()


func _scene_act(id: String) -> int:
	return DataConvert.to_int(_catalog.nodes[id]["act"])


func _board() -> void:
	_map.bind(_catalog, _profile, _act, _selected, _active())
	_act_prev.accessibility_name = tr("Previous act")
	_act_prev.tooltip_text = _act_prev.accessibility_name
	_act_next.accessibility_name = tr("Next act")
	_act_next.tooltip_text = _act_next.accessibility_name
	for index in _acts.size():
		var tab := _acts[index]
		tab.visible = not demo or index + 1 == Demo.ACT
		tab.text = tr("Act %d") % (index + 1)
		_style_button(tab, index + 1 == _act)
		tab.accessibility_name = (
			tr("Act %d (current)") % (index + 1) if index + 1 == _act else tab.text
		)
	var visible_acts := Demo.ACT if demo else _acts.size()
	_act_label.text = tr("Act %d of %d") % [_act, visible_acts]
	_act_prev.disabled = _act <= 1
	_act_next.disabled = _act >= visible_acts


func _select(id: String) -> void:
	if _catalog == null or not _catalog.nodes.has(id):
		return
	if (
		(_profile.strategic_prologue and id not in _profile.prologue_path(_catalog))
		or (demo and not Demo.includes(_catalog, id))
	):
		return
	_selected = id
	_last_choice[_act] = id
	_scene_index = 0
	_map.highlight(id)
	_show_scene()


func _choose_act(act: int) -> void:
	var max_act := Demo.ACT if demo else _acts.size()
	if _catalog == null or act == _act or act < 1 or act > max_act:
		return
	_act = act
	if _last_choice.has(act):
		_select(_last_choice[act])
	else:
		var open := _profile.unlocked(_catalog)
		var first := ""
		for id in _catalog.order:
			if _scene_act(id) != act:
				continue
			if first.is_empty():
				first = id
			if id in open:
				first = id
				break
		_select(first)
	_board()


func _active() -> String:
	if _profile.battle == null or _profile.battle.phase == CampaignState.Phase.VICTORY:
		return ""
	var id := _profile.battle.story_id
	return "" if demo and not Demo.includes(_catalog, id) else id


func _prologue_over(catalog: StoryCatalog, profile: StoryProfile) -> bool:
	return catalog.is_prologue(_selected) and _selected in profile.prologue_done


func _show_scene() -> void:
	var entry := _catalog.nodes[_selected]
	var script: Array = entry["scene"]
	_scene_index = clampi(_scene_index, 0, script.size() - 1)
	var scene: Dictionary = script[_scene_index]
	var speaker := str(scene["speaker"])
	var foe := _catalog.opponent(DataConvert.to_int(entry["act"]))
	var assault := _catalog.is_assault(_selected)
	_mission.text = (
		tr("%s · Assault") % UiText.mission(_selected, str(entry["name"]))
		if assault
		else UiText.mission(_selected, str(entry["name"]))
	)
	_speaker.text = _speaker_title(speaker)
	_line.text = tr(str(scene["line"]))
	_portrait.texture = PORTRAITS.get(speaker, PORTRAITS["captain"])
	# Before the campaign the enemy is a gang or the Union, not the act's lord.
	(_opponent_name.get_parent() as Control).visible = not _catalog.is_prologue(_selected)
	_opponent_portrait.texture = PORTRAITS[foe]
	_opponent_name.text = tr("Opponent · %s") % _speaker_title(foe)
	var available := _profile.available(_catalog, _selected)
	var active := _active()
	_prev.disabled = _scene_index <= 0
	_next.disabled = _scene_index >= script.size() - 1
	_line_count.text = tr("Briefing %d / %d") % [_scene_index + 1, script.size()]
	_resume_active.visible = not active.is_empty() and active != _selected
	_deploy.disabled = active != _selected and (not available or not active.is_empty())
	if active == _selected:
		_status.text = tr("Assault in progress") if assault else tr("Siege in progress")
		_deploy.text = tr("Continue assault") if assault else tr("Continue siege")
	elif _profile.completed.has(_selected):
		_status.text = tr("Siege completed")
		_deploy.text = tr("Siege completed")
	elif not active.is_empty():
		_status.text = tr("Finish the active siege before starting another.")
		_deploy.text = tr("Start siege")
	elif available:
		_status.text = tr("Attack the enemy keep.") if assault else tr("Available to play")
		_deploy.text = tr("Prepare assault") if assault else tr("Start siege")
	else:
		_status.text = tr("Complete the previous sieges to unlock this route.")
		_deploy.text = tr("Siege locked")
	if _offer.offer(_catalog, _profile, _selected, active):
		var drill := DataConvert.to_bool(entry.get("drill"))
		_status.text = (
			tr("Training battle. Nothing is lost in it.")
			if drill
			else tr("A short sortie with a few squads.")
		)
		_deploy.text = tr("Accept the exercise") if drill else tr("Set out")
		if _offer.insisted:
			_line.text = tr(PrologueOffer.INSISTS)
	_deploy.tooltip_text = _status.text


static func _speaker_title(speaker: String) -> String:
	if StoryCatalog.PEOPLE.has(speaker):
		return UiText.t(StoryCatalog.PEOPLE[speaker])
	if StoryCatalog.OPPONENT_NAMES.has(speaker):
		return UiText.t(StoryCatalog.OPPONENT_NAMES[speaker])
	return UiText.unit(StringName(speaker))


func _options() -> void:
	for child in _upgrades.get_children():
		child.free()
	if _profile.strategic_prologue or not _active().is_empty():
		return
	var options := _profile.research_options(_catalog)
	for item: Dictionary in options:
		_option(item, "research")
	if _profile.specialty.is_empty() and _profile.completed.size() >= 4:
		for item: Dictionary in _catalog.specialties.values():
			_option(item, "specialty")
	for id in _profile.relics:
		if id != _profile.equipped:
			_option(_catalog.relics[id], "relic")
	if keep_rules != null:
		var works := KeepWorksTray.new()
		works.add_theme_stylebox_override("panel", _briefing_style())
		_upgrades.add_child(works)
		for button in works.fill(keep_rules, _profile, _catalog):
			_style_button(button, false)
		works.bought.connect(func(branch: String) -> void: requested.emit("keep", branch))
	if not _profile.equipped.is_empty():
		var gear := Label.new()
		gear.text = tr("Relic equipped · ") + tr(str(_catalog.relics[_profile.equipped]["name"]))
		_upgrades.add_child(gear)


func _option(item: Dictionary, kind: String) -> void:
	var id := str(item["id"])
	var label := "%s · %s" % [tr(kind.capitalize()), tr(str(item["name"]))]
	_button(_upgrades, label, func() -> void: requested.emit(kind, id))


static func _button(row: Control, text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	_style_button(button, false)
	button.pressed.connect(handler)
	row.add_child(button)
	return button


static func _style_button(button: Button, primary: bool) -> void:
	button.custom_minimum_size.y = 49 if not primary else 55
	TitleMenuArt.buttons(button, primary)
	var ink := Color("281709") if primary else Color("f2ddbb")
	for state: String in ["", "hover_", "focus_", "pressed_", "hover_pressed_"]:
		button.add_theme_color_override("font_" + state + "color", ink)
	button.add_theme_color_override("font_disabled_color", Color("b0a393"))
	var disabled := StyleBoxFlat.new()
	disabled.bg_color = Color("242127")
	disabled.border_color = Color("554c46")
	disabled.set_border_width_all(1)
	disabled.set_corner_radius_all(5)
	disabled.set_content_margin_all(11.0)
	button.add_theme_stylebox_override("disabled", disabled)


static func _icon(button: Button, name: String) -> void:
	button.icon = TitleMenuArt.texture("icon_" + name)
	button.add_theme_constant_override("icon_max_width", 26)
