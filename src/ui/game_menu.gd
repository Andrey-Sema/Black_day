class_name GameMenu
extends Control
## The title menu shown when the game starts and the pause menu on Esc in a battle. The menu
## only says what the player chose ([signal chosen]); the battle decides what that means.
## The battle stands still while the menu is open.
##
## The title shows all modes directly. Settings is one level deep; Back and Esc return to
## the item that opened it. Pause keeps its small side panel and confirmation for Quit.

signal chosen(action: StringName)

enum Mode { MAIN, PAUSE }

## Seconds the quit button waits for the second press that confirms it in a battle.
const CONFIRM_SECONDS: float = 3.0
const FIRST_PAGE: StringName = &"first"
## Pages of the title menu: page -> [action, title, what it does, a note or ""]. An action
## named as a page opens that page; "back" returns to the first one.
const MAIN_PAGES: Dictionary[StringName, Array] = {
	&"first":
	[
		[&"continue", "Continue", "Return to the battle you saved or were fighting.", ""],
		[
			&"continue_standalone",
			"Continue standalone battle",
			"Return to the single battle saved separately from the campaign.",
			""
		],
		[
			&"story",
			"Story campaign",
			"The world map: routes between battles, profiles and upgrades.",
			"Start here if this is your first time.",
		],
		[
			&"commander",
			"Commander's battle",
			"One siege with the difficulty and oaths you choose.",
			""
		],
		[
			&"endless",
			"Endless siege",
			"Wave after wave until the keep falls. Beat your record.",
			""
		],
		[&"assault", "Attack the keep", "Play the attacker: take the fortress by storm.", ""],
		[&"trial", "Test mode", "Any chapter, any gold for you and the enemy.", ""],
		[&"settings", "Settings", "Options and key bindings.", ""],
		[&"music", "Music", "Shuffle, the siege's music and your own playlists.", ""],
		[&"credits", "Credits", "The authors of the music and sounds, and their licenses.", ""],
		[&"quit", "Quit", "Close the game. Campaign progress is saved every morning.", ""],
	],
	&"settings":
	[
		[&"options", "Options", "Language, interface size, sound, captions and colors.", ""],
		[&"bindings", "Key bindings", "See and change the keyboard and mouse controls.", ""],
		[
			&"update_windows",
			"Update game",
			"Check the published Windows release and install it.",
			""
		],
		[&"back", "Back", "Return to the first page of the menu (Esc).", ""],
	],
}
const PAUSE_PAGES: Dictionary[StringName, Array] = {
	&"first":
	[
		[&"resume", "Resume", "Back to the battle (Esc).", ""],
		[&"restart", "Restart battle", "Start this battle again from the beginning.", ""],
		[
			&"save",
			"Save battle",
			'Save this battle. "Continue" in the main menu returns to it.',
			"",
		],
		[&"music", "Music", "Shuffle, the siege's music and your own playlists.", ""],
		[&"settings", "Settings", "Options and key bindings.", ""],
		[&"story", "World map", "Leave the battle for the story campaign map.", ""],
		[&"main", "Main menu", "Leave the battle for the title menu.", ""],
		[&"quit", "Quit game", "Close the game. This battle's progress is lost.", ""],
	],
	&"settings":
	[
		[&"options", "Options", "Language, interface size, sound, captions and colors.", ""],
		[&"bindings", "Key bindings", "See and change the keyboard and mouse controls.", ""],
		[&"back", "Back", "Return to the first page of the menu (Esc).", ""],
	],
}
## Titles over the pages past the first.
const PAGE_TITLES: Dictionary[StringName, String] = {&"settings": "Settings"}
## Actions that leave the menu for a battle or the map.
const CLOSING: Array[StringName] = [
	&"resume",
	&"continue",
	&"continue_standalone",
	&"restart",
	&"commander",
	&"endless",
	&"assault",
	&"story",
	&"trial",
]
## What the chronicle's scribes say when the title is clicked again and again (the fifth
## click on): the game's own two scribes, with a nod to the assistants that helped write it.
const SCRIBES: Array[String] = [
	(
		"This chronicle was kept by two scribes: Brother Claude, who weighs every word, and"
		+ " Brother Gepetto, who never runs short of them."
	),
	"Brother Claude asks your pardon: his limits were reset just in time for the siege.",
	"Brother Gepetto insists the keep had nine towers. Brother Claude counted four.",
	"Brother Claude would like to add that you are absolutely right.",
]
## Clicks on the title before the scribes speak.
const SCRIBE_CLICKS: int = 5
const GOLD := Color("f2c94c")
const PALE := Color("e8dcc4")
const MUTED := Color("9fb0bd")

var demo: bool = OS.has_feature("demo")
var mode: Mode = Mode.MAIN
## Tests that press every button switch this off so "Quit" does not end the test run.
var allow_quit: bool = true
## The page shown (a key of the mode's pages).
var page: StringName = FIRST_PAGE
## The session exposes standalone availability separately when the campaign owns Continue.
var standalone_available: Callable
var campaign_available: Callable
var _backdrop := TitleBackdrop.new()
var _column := VBoxContainer.new()
var _side := MarginContainer.new()
var _front := ModeMenuLayout.new()
var _masthead := VBoxContainer.new()
var _title := Label.new()
var _logo := TextureRect.new()
var _divider := TextureRect.new()
var _subtitle := Label.new()
var _heading := Label.new()
var _list := VBoxContainer.new()
var _footer := Label.new()
var _card := PanelContainer.new()
var _card_title := Label.new()
var _card_text := Label.new()
var _card_note := Label.new()
var _buttons: Dictionary[StringName, Button] = {}
## The page of each button (the same action may stand on one page only).
var _page_of: Dictionary[StringName, StringName] = {}
var _quit_armed_until: float = -1.0
var _can_continue: bool = true
var _time: float = 0.0
var _report: String = ""
var _title_clicks: int = 0
var _return_focus: StringName = &""
var _lead_action: StringName = &""
var _front_has_campaign: bool = false
var _front_has_standalone: bool = false


## Built when the menu is made: a menu freed without entering the tree leaves no orphans.
func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_front)
	_front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_front.offset_left = 20
	_front.offset_right = -20
	_front.offset_top = 24
	_front.offset_bottom = -24
	_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_side.offset_right = 520
	_side.add_theme_constant_override("margin_left", 72)
	_side.add_theme_constant_override("margin_top", 64)
	_side.add_theme_constant_override("margin_bottom", 40)
	add_child(_side)
	_column.add_theme_constant_override("separation", 6)
	_side.add_child(_column)
	_masthead.add_theme_constant_override("separation", 6)
	_column.add_child(_masthead)
	_title.add_theme_font_size_override("font_size", 64)
	_title.add_theme_color_override("font_color", GOLD)
	_title.add_theme_color_override("font_outline_color", Color("1a0d08"))
	_title.add_theme_constant_override("outline_size", 10)
	_title.mouse_filter = Control.MOUSE_FILTER_STOP
	_title.gui_input.connect(_on_title_input)
	_masthead.add_child(_title)
	_logo.texture = TitleMenuArt.texture("title_logo")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_logo.custom_minimum_size.y = 96.0
	_logo.tooltip_text = "Black Day"
	_logo.mouse_filter = Control.MOUSE_FILTER_STOP
	_logo.gui_input.connect(_on_title_input)
	_masthead.add_child(_logo)
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.add_theme_font_size_override("font_size", 20)
	_subtitle.add_theme_color_override("font_color", MUTED)
	_masthead.add_child(_subtitle)
	_divider.texture = TitleMenuArt.texture("divider")
	_divider.visible = _divider.texture != null
	_divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_divider.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_divider.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_divider.custom_minimum_size.y = 8.0
	_masthead.add_child(_divider)
	var gap := Control.new()
	gap.custom_minimum_size.y = 36
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(gap)
	_heading.add_theme_font_size_override("font_size", 18)
	_heading.add_theme_color_override("font_color", Color(GOLD, 0.8))
	_column.add_child(_heading)
	_list.add_theme_constant_override("separation", 4)
	_list.custom_minimum_size.x = 360
	_column.add_child(_list)
	var rest := Control.new()
	rest.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(rest)
	_footer.add_theme_font_size_override("font_size", 15)
	_footer.add_theme_color_override("font_color", Color(MUTED, 0.7))
	_column.add_child(_footer)
	_build_card()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	open(mode, _can_continue)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_show_items.call_deferred()


func _process(delta: float) -> void:
	_time += delta
	if _quit_armed_until >= 0.0 and _time > _quit_armed_until:
		_quit_armed_until = -1.0
		_show_items()


## Shows the menu in [param new_mode] at its first page. [param can_continue]: the title menu
## offers "Continue" only when there is a battle to return to.
func open(new_mode: Mode, can_continue: bool = true) -> void:
	mode = new_mode
	visible = true
	_quit_armed_until = -1.0
	_can_continue = can_continue
	_report = ""
	_return_focus = &""
	page = FIRST_PAGE
	_show_items()
	modulate.a = 0.0
	if is_inside_tree():
		create_tween().tween_property(self, "modulate:a", 1.0, 0.25)
	else:
		modulate.a = 1.0


## Esc: a page past the first goes back to it; then the pause menu closes, the title stays.
func back() -> void:
	if page != FIRST_PAGE:
		show_page(FIRST_PAGE)
	elif mode == Mode.PAUSE:
		choose(&"resume")


## Opens [param name], a page of the current menu (the first when there is no such page).
func show_page(name: StringName) -> void:
	if page == FIRST_PAGE and name == &"settings":
		_return_focus = &"first:settings"
	page = name if _pages().has(name) else FIRST_PAGE
	_show_page()


func choose(action: StringName) -> void:
	if demo and _demo_hidden(action):
		return
	if _pages().has(action) and action != FIRST_PAGE:
		show_page(action)
		return
	if action == &"back":
		back()
		return
	if action == &"quit" and mode == Mode.PAUSE and _quit_armed_until < 0.0:
		_quit_armed_until = _time + CONFIRM_SECONDS
		_buttons[&"quit"].text = tr("Press again to quit")
		_describe(&"quit")
		return
	if action == &"quit" and not allow_quit:
		return
	if action in CLOSING:
		visible = false
	chosen.emit(action)


## A short report under the title ("Battle saved.").
func say(text: String) -> void:
	_report = text
	_subtitle.text = tr(text)


## A click on the title; from the fifth on, a scribe of the chronicle speaks under it.
func click_title() -> void:
	_title_clicks += 1
	if mode == Mode.MAIN and _title_clicks >= SCRIBE_CLICKS:
		say(SCRIBES[(_title_clicks - SCRIBE_CLICKS) % SCRIBES.size()])


func _on_title_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		click_title()


## True when the menu offers [param action] on any of its pages.
func has_item(action: StringName) -> bool:
	return _buttons.has(action) and _offered(action)


func _pages() -> Dictionary[StringName, Array]:
	return MAIN_PAGES if mode == Mode.MAIN else PAUSE_PAGES


func _show_items() -> void:
	var front := mode == Mode.MAIN
	var host := _front.body if front else _column
	if _masthead.get_parent() != host:
		_masthead.get_parent().remove_child(_masthead)
		host.add_child(_masthead)
		host.move_child(_masthead, 0)
	_front.visible = front
	_side.visible = not front
	var alignment := HORIZONTAL_ALIGNMENT_CENTER if front else HORIZONTAL_ALIGNMENT_LEFT
	_title.horizontal_alignment = alignment
	_subtitle.horizontal_alignment = alignment
	_logo.stretch_mode = (
		TextureRect.STRETCH_KEEP_ASPECT_CENTERED if front else TextureRect.STRETCH_KEEP_ASPECT
	)
	_divider.stretch_mode = _logo.stretch_mode
	_logo.custom_minimum_size.y = 124.0 if front else 96.0
	_backdrop.scenery = front
	_backdrop.centered = front
	_front_has_campaign = (
		campaign_available.is_valid() and DataConvert.to_bool(campaign_available.call())
	)
	_front_has_standalone = (
		standalone_available.is_valid() and DataConvert.to_bool(standalone_available.call())
	)
	_backdrop.queue_redraw()
	_title.text = "BLACK DAY" if mode == Mode.MAIN else tr("Paused")
	_logo.visible = mode == Mode.MAIN and _logo.texture != null
	_title.visible = not _logo.visible
	if _report.is_empty():
		_subtitle.text = (
			tr("A siege chronicle")
			if mode == Mode.MAIN
			else tr("The battle stands still while this menu is open.")
		)
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	_footer.text = (
		tr("Version %s · Demo") % version if demo and front else tr("Version %s") % version
	)
	for old: Button in _buttons.values():
		old.get_parent().remove_child(old)
		old.queue_free()
	_buttons.clear()
	_page_of.clear()
	var pages := _pages()
	for name: StringName in pages:
		for item: Array in pages[name]:
			var action: StringName = item[0]
			if action == &"back" or pages.has(action):
				action = StringName("%s:%s" % [name, action])
			var button := _make_button(item, action)
			var target := _target(action)
			var parent := _button_parent(target, name)
			parent.add_child(button)
			if target == &"back":
				parent.move_child(button, 0)
			_buttons[action] = button
			_page_of[action] = name
	_show_page()


func _make_button(item: Array, action: StringName) -> Button:
	var target := _target(action)
	if mode == Mode.MAIN and ModeMenuCard.TINTS.has(target):
		var card := ModeMenuCard.new(target, tr(str(item[1])), tr(str(item[2])))
		card.pressed.connect(choose.bind(target))
		return card
	var button := Button.new()
	button.text = tr(str(item[1]))
	button.tooltip_text = tr(str(item[2]))
	if target == &"back":
		button.text = "‹  " + button.text
	if target == &"continue":
		if _front_has_campaign:
			button.text = tr("Continue campaign")
		elif _front_has_standalone:
			button.text = tr("Continue standalone battle")
	if _opens_page(action):
		button.text += "  ›"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var icon := _target(action)
	if icon == &"story" and mode == Mode.PAUSE:
		icon = &"map"
	button.icon = TitleMenuArt.texture("icon_" + String(icon))
	button.add_theme_constant_override("icon_max_width", 34)
	button.add_theme_constant_override("h_separation", 9)
	button.custom_minimum_size.y = 50
	button.add_theme_font_size_override("font_size", 24)
	button.pressed.connect(choose.bind(_target(action)))
	button.mouse_entered.connect(_describe.bind(action))
	button.focus_entered.connect(_describe.bind(action))
	return button


func _button_parent(action: StringName, name: StringName) -> Container:
	if mode == Mode.PAUSE:
		return _list
	if ModeMenuCard.TINTS.has(action):
		return _front.modes
	if action == &"continue" or action == &"continue_standalone":
		return _front.saves
	return _front.settings if name == &"settings" else _front.utilities


## The action a button does: page buttons are keyed "page:action" ("first:settings").
static func _target(action: StringName) -> StringName:
	return StringName(String(action).get_slice(":", 1)) if ":" in action else action


## True for a button that opens another page rather than doing something.
static func _opens_page(action: StringName) -> bool:
	return ":" in action and _target(action) != &"back"


func _show_page() -> void:
	var front := mode == Mode.MAIN
	_heading.text = tr(str(PAGE_TITLES.get(page, ""))).to_upper()
	_heading.visible = page != FIRST_PAGE
	if front:
		_front.set_page(page == &"settings", _footer.text)
	var lead: Button = null
	var preferred := _return_focus if page == FIRST_PAGE else &""
	for action: StringName in _buttons:
		var button := _buttons[action]
		button.visible = _page_of[action] == page and _offered(action)
		if button.visible and (lead == null or action == preferred):
			lead = button
	if page == FIRST_PAGE:
		_return_focus = &""
	for action: StringName in _buttons:
		var button := _buttons[action]
		if not button is ModeMenuCard:
			_style(button, action in [&"continue", &"resume"])
	_card.visible = not front and lead != null
	_lead_action = _action_of(lead)
	if lead != null:
		_describe(_lead_action)
		_focus_lead.call_deferred()


## The original action regains keyboard focus when the player backs out of Settings.
func _focus_lead() -> void:
	if not is_visible_in_tree() or not _buttons.has(_lead_action):
		return
	var button := _buttons[_lead_action]
	if button.is_visible_in_tree():
		button.grab_focus()


## Whether the menu offers [param action] at all (Continue needs a battle to return to).
func _offered(action: StringName) -> bool:
	if demo and _demo_hidden(action):
		return false
	if action == &"update_windows":
		return mode == Mode.MAIN and WindowsUpdateWindow.offered()
	if action == &"continue":
		return _can_continue
	if action == &"continue_standalone":
		return _front_has_campaign and _front_has_standalone
	if action == &"quit":
		return not OS.has_feature("web")
	return true


static func _demo_hidden(action: StringName) -> bool:
	return (
		action == &"trial"
		or (
			action
			in [&"continue_standalone", &"commander", &"endless", &"assault", &"update_windows"]
		)
	)


func _action_of(button: Button) -> StringName:
	for action: StringName in _buttons:
		if _buttons[action] == button:
			return action
	return &""


## Fills the card beside the list with what [param action] does.
func _describe(action: StringName) -> void:
	if mode == Mode.MAIN:
		return
	var item := _item(action)
	if item.is_empty():
		return
	_card_title.text = _buttons[action].text.trim_suffix("  ›") if _buttons.has(action) else ""
	_card_text.text = tr(str(item[2]))
	_card_note.text = tr(str(item[3])) if not str(item[3]).is_empty() else ""
	_card_note.visible = not _card_note.text.is_empty()
	_card.visible = true


func _item(action: StringName) -> Array:
	var name := _page_of.get(action, FIRST_PAGE) as StringName
	var items: Array = _pages().get(name, [])
	for item: Array in items:
		if item[0] == _target(action):
			return item
	return []


func _build_card() -> void:
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Under the list, on the menu's side: the picture keeps the other side to itself.
	_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_card.offset_left = 60
	_card.offset_right = 520
	_card.offset_top = -210
	_card.offset_bottom = -76
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var style: StyleBox = TitleMenuArt.card()
	if style == null:
		var plain := StyleBoxFlat.new()
		plain.bg_color = Color(0.05, 0.06, 0.08, 0.86)
		plain.border_color = Color(GOLD, 0.55)
		plain.border_width_left = 3
		plain.set_corner_radius_all(4)
		plain.set_content_margin_all(18)
		style = plain
	_card.add_theme_stylebox_override("panel", style)
	add_child(_card)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	_card.add_child(body)
	_card_title.add_theme_font_size_override("font_size", 24)
	_card_title.add_theme_color_override("font_color", GOLD)
	body.add_child(_card_title)
	for label: Label in [_card_text, _card_note]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 400
		label.add_theme_font_size_override("font_size", 18)
		body.add_child(label)
	_card_text.add_theme_color_override("font_color", PALE)
	_card_note.add_theme_color_override("font_color", Color("c8a45a"))


## A gold lead action and a shared focus, hover and pressed treatment.
func _style(button: Button, lead: bool) -> void:
	if not TitleMenuArt.buttons(button, lead):
		_plain_buttons(button, lead)
	var ink := Color("1c140a") if lead else PALE
	var lit := Color("1c140a") if lead else GOLD
	button.add_theme_color_override("font_color", ink)
	button.add_theme_color_override("font_focus_color", lit)
	button.add_theme_color_override("font_hover_color", lit)
	button.add_theme_color_override("font_pressed_color", lit)
	button.add_theme_color_override("font_hover_pressed_color", lit)
	var icon_tint := Color(0.56, 0.49, 0.40) if lead else Color.WHITE
	for state: String in ["normal", "focus", "hover", "pressed", "hover_pressed"]:
		button.add_theme_color_override("icon_%s_color" % state, icon_tint)


func _plain_buttons(button: Button, lead: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(GOLD, 0.92) if lead else Color(0, 0, 0, 0)
	normal.set_content_margin_all(10)
	normal.content_margin_left = 22
	normal.set_corner_radius_all(3)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("ffd970") if lead else Color(GOLD, 0.14)
	hover.border_color = GOLD
	hover.border_width_left = 4
	hover.content_margin_left = 34
	var pressed := hover.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("c8a045") if lead else Color(GOLD, 0.24)
	for state: String in ["normal", "disabled"]:
		button.add_theme_stylebox_override(state, normal)
	for state: String in ["hover", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(state, hover)
	button.add_theme_stylebox_override("pressed", pressed)
