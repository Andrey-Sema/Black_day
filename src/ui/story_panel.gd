class_name StoryPanel
extends PanelContainer

signal requested(action: String, argument: String)
signal endless_requested
signal options_requested

const PORTRAITS: Dictionary[String, Texture2D] = {
	"captain": preload("res://assets/art/portraits/captain.png"),
	"marshal": preload("res://assets/art/portraits/marshal.png"),
	"warden": preload("res://assets/art/portraits/warden.png"),
	"local_lord": preload("res://assets/art/portraits/local_lord.png"),
	"imperial_king": preload("res://assets/art/portraits/imperial_king.png"),
	"field_marshal": preload("res://assets/art/portraits/field_marshal.png"),
	"black_shafrano": preload("res://assets/art/portraits/black_shafrano.png"),
}

## Keep upgrade rules (renown costs and effects), set by the HUD.
var keep_rules: KeepRules
var _catalog: StoryCatalog
var _profile: StoryProfile
var _map := RouteBoard.new()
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
var _return_to_battle: Button
var _upgrades := VBoxContainer.new()


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("120f0d")
	add_theme_stylebox_override("panel", style)
	# The keep against its burning sky stands behind the chronicle, as on the title screen.
	var backdrop := TitleBackdrop.new()
	backdrop.modulate = Color(0.62, 0.6, 0.6)
	add_child(backdrop)
	var margin := MarginContainer.new()
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 30)
	add_child(margin)
	var scroll := ScrollContainer.new()
	margin.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	scroll.add_child(body)
	_title.add_theme_font_size_override("font_size", 37)
	_title.add_theme_color_override("font_color", Color("e9c47c"))
	_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_title.add_theme_constant_override("shadow_offset_y", 3)
	body.add_child(_title)
	_header(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	body.add_child(row)
	_map.custom_minimum_size = RouteBoard.MAP_SIZE
	row.add_child(_map)
	_map.selected.connect(_select)
	var card := PanelContainer.new()
	var paper := TitleMenuArt.card()
	if paper != null:
		card.add_theme_stylebox_override("panel", paper)
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(card)
	var briefing := VBoxContainer.new()
	briefing.custom_minimum_size.x = 560.0
	briefing.add_theme_constant_override("separation", 12)
	card.add_child(briefing)
	_briefing(briefing)
	_notice.add_theme_color_override("font_color", Color("f0c789"))
	body.add_child(_notice)


func _header(body: VBoxContainer) -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 6)
	body.add_child(row)
	var back := _button(row, tr("Main menu"), func() -> void: requested.emit("menu", ""))
	back.icon = TitleMenuArt.texture("icon_back")
	back.add_theme_constant_override("icon_max_width", 24)
	back.custom_minimum_size.y = 48
	back.focus_mode = Control.FOCUS_ALL
	for act in range(1, StoryCatalog.ACT_COUNT + 1):
		_button(row, tr("Act %d") % act, _choose_act.bind(act))
	_profile_name.placeholder_text = "Profile name"
	_profile_name.custom_minimum_size.x = 240
	row.add_child(_profile_name)
	_button(row, "Open profile", func() -> void: requested.emit("profile", _profile_name.text))
	_button(row, "Options", options_requested.emit)
	_button(row, "Return to battlefield", func() -> void: requested.emit("close", ""))
	_return_to_battle = row.get_child(row.get_child_count() - 1) as Button


func show_return(available: bool) -> void:
	_return_to_battle.visible = available


func _briefing(body: VBoxContainer) -> void:
	_mission.add_theme_font_size_override("font_size", 28)
	body.add_child(_mission)
	var scene := HBoxContainer.new()
	scene.add_theme_constant_override("separation", 18)
	body.add_child(scene)
	_portrait.custom_minimum_size = Vector2(108, 134)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	scene.add_child(_portrait)
	var prose := VBoxContainer.new()
	prose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scene.add_child(prose)
	_speaker.add_theme_font_size_override("font_size", 21)
	prose.add_child(_speaker)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size = Vector2(420, 100)
	prose.add_child(_line)
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_next.text = "Next line"
	TitleMenuArt.buttons(_next, false)
	_next.pressed.connect(
		func() -> void:
			_scene_index += 1
			_show_scene()
	)
	actions.add_child(_next)
	_deploy.text = "Deploy"
	TitleMenuArt.buttons(_deploy, true)
	_deploy.pressed.connect(func() -> void: requested.emit("deploy", _selected))
	actions.add_child(_deploy)
	var opponent := HBoxContainer.new()
	opponent.add_theme_constant_override("separation", 12)
	_opponent_portrait.custom_minimum_size = Vector2(64, 80)
	_opponent_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_opponent_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	opponent.add_child(_opponent_portrait)
	_opponent_name.add_theme_color_override("font_color", Color("e5c49e"))
	opponent.add_child(_opponent_name)
	body.add_child(opponent)
	body.add_child(_upgrades)


func bind(catalog: StoryCatalog, profile: StoryProfile, message: String) -> void:
	var changed := profile != _profile
	_catalog = catalog
	_profile = profile
	_title.text = "Black Day  /  Siege Chronicle"
	if changed:
		_profile_name.text = profile.name
		var active := _active()
		var hints := profile.unlocked(catalog)
		_selected = (
			active
			if not active.is_empty()
			else (hints[0] if not hints.is_empty() else catalog.finale)
		)
		_act = DataConvert.to_int(catalog.nodes[_selected]["act"])
		_scene_index = 0
	elif not _active().is_empty():
		_selected = _active()
	elif _profile.completed.has(_selected):
		var options := _profile.unlocked(catalog)
		if not options.is_empty():
			_selected = options[0]
			_act = DataConvert.to_int(catalog.nodes[_selected]["act"])
			_scene_index = 0
	_notice.text = UiText.t(message)
	if profile.completed.has(catalog.finale):
		_notice.text = tr("Campaign completed. ") + UiText.t(message)
	_board()
	_show_scene()
	_options()


func _board() -> void:
	_map.bind(_catalog, _profile, _act, _selected, _active())


func _select(id: String) -> void:
	_selected = id
	_scene_index = 0
	_board()
	_show_scene()


func _choose_act(act: int) -> void:
	if _catalog == null:
		return
	_act = act
	for id in _catalog.order:
		if DataConvert.to_int(_catalog.nodes[id]["act"]) == _act:
			_select(id)
			return


func _active() -> String:
	if _profile.battle == null or _profile.battle.phase == CampaignState.Phase.VICTORY:
		return ""
	return _profile.battle.story_id


func _show_scene() -> void:
	var entry := _catalog.nodes[_selected]
	var script: Array = entry["scene"]
	_scene_index = clampi(_scene_index, 0, script.size() - 1)
	var scene: Dictionary = script[_scene_index]
	var speaker := str(scene["speaker"])
	var foe := _catalog.opponent(DataConvert.to_int(entry["act"]))
	_mission.text = UiText.mission(_selected, str(entry["name"]))
	_speaker.text = _speaker_title(speaker)
	_line.text = tr(str(scene["line"]))
	_portrait.texture = PORTRAITS[speaker]
	_opponent_portrait.texture = PORTRAITS[foe]
	_opponent_name.text = tr("Opponent · %s") % _speaker_title(foe)
	var available := _selected in _profile.unlocked(_catalog)
	var active := _active()
	_next.disabled = _scene_index >= script.size() - 1
	_deploy.text = "Resume" if active == _selected else "Deploy"
	_deploy.disabled = not available or (not active.is_empty() and active != _selected)


static func _speaker_title(speaker: String) -> String:
	if StoryCatalog.OPPONENT_NAMES.has(speaker):
		return UiText.t(StoryCatalog.OPPONENT_NAMES[speaker])
	return UiText.unit(StringName(speaker))


func _options() -> void:
	for child in _upgrades.get_children():
		child.free()
	if not _active().is_empty():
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
	_keep_works()
	if not _profile.equipped.is_empty():
		var gear := Label.new()
		gear.text = tr("Relic equipped · ") + tr(str(_catalog.relics[_profile.equipped]["name"]))
		_upgrades.add_child(gear)


## Keep works: renown to spend and the next rank of each branch.
func _keep_works() -> void:
	if keep_rules == null:
		return
	var renown := _profile.renown(keep_rules, _catalog)
	var title := Label.new()
	title.text = tr("Keep works · renown %d (1 per scene won, 1 more for a boss)") % renown
	_upgrades.add_child(title)
	for branch in KeepWorks.BRANCHES:
		var rank := KeepWorks.rank(_profile.keep, branch)
		var cost := KeepWorks.next_cost(keep_rules, _profile.keep, branch)
		var name := tr(branch.capitalize())
		var text := (
			tr("%s %d/%d · complete") % [name, rank, KeepWorks.MAX_RANK]
			if cost == 0
			else (
				tr("%s %d/%d → rank %d · %d renown")
				% [name, rank, KeepWorks.MAX_RANK, rank + 1, cost]
			)
		)
		var button := Button.new()
		button.text = text
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = tr(UiHints.KEEP_WORKS[branch])
		button.disabled = cost == 0 or renown < cost
		button.pressed.connect(func() -> void: requested.emit("keep", branch))
		_upgrades.add_child(button)


func _option(item: Dictionary, kind: String) -> void:
	var id := str(item["id"])
	var label := "%s · %s" % [tr(kind.capitalize()), tr(str(item["name"]))]
	_button(_upgrades, label, func() -> void: requested.emit(kind, id))


static func _button(row: Control, text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	TitleMenuArt.buttons(button, false)
	button.pressed.connect(handler)
	row.add_child(button)
	return button
