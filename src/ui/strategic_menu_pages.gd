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
