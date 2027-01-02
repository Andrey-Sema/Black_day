extends RefCounted
## Shared page definitions extracted to leave the menu controller within its size limit.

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
		[
			&"strategic",
			"Strategic chapter (experimental)",
			"Lead the column on the road to Reinhard. Separate experimental save.",
			""
		],
		[
			&"strategic_expanded",
			"Expanded strategic chapter (experimental)",
			"Two roads and new battles on the road to Reinhard. Separate progress.",
			""
		],
		[
			&"strategic_expeditions",
			"Expeditions (experimental)",
			"Start a separate run or continue a verified save. Existing progress stays.",
			"",
		],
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


static func build_pause_card(
	host: Control,
	card: PanelContainer,
	title: Label,
	body_text: Label,
	note: Label,
	gold: Color,
	pale: Color
) -> void:
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Under the list, on the menu's side: the picture keeps the other side to itself.
	card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	card.offset_left = 60
	card.offset_right = 520
	card.offset_top = -210
	card.offset_bottom = -76
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var style: StyleBox = TitleMenuArt.card()
	if style == null:
		var plain := StyleBoxFlat.new()
		plain.bg_color = Color(0.05, 0.06, 0.08, 0.86)
		plain.border_color = Color(gold, 0.55)
		plain.border_width_left = 3
		plain.set_corner_radius_all(4)
		plain.set_content_margin_all(18)
		style = plain
	card.add_theme_stylebox_override("panel", style)
	host.add_child(card)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	card.add_child(body)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", gold)
	body.add_child(title)
	for label: Label in [body_text, note]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 400
		label.add_theme_font_size_override("font_size", 18)
		body.add_child(label)
	body_text.add_theme_color_override("font_color", pale)
	note.add_theme_color_override("font_color", Color("c8a45a"))
