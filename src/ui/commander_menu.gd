class_name CommanderMenu
extends HBoxContainer

var difficulty := AssaultDirector.Difficulty.VETERAN
var oaths: int = 0
var raid: bool = false
## CampaignState.Trial flags for a new standalone campaign.
var trials: int = 0
var night := CheckButton.new()
var challenges := MenuButton.new()
var _oath_buttons: Dictionary[int, CheckButton] = {}


func _ready() -> void:
	var levels := OptionButton.new()
	levels.tooltip_text = (
		"Difficulty of the next battle (press Restart to apply): Recruit attacks the gate,"
		+ " Veteran adapts to your army, Oathbound forces Two fronts and Dread."
	)
	levels.add_item("Recruit")
	levels.add_item("Veteran")
	levels.add_item("Oathbound")
	levels.select(difficulty)
	levels.item_selected.connect(_select_difficulty)
	add_child(levels)
	_oath(
		"Two fronts",
		AssaultDirector.Oath.DOUBLE_FRONT,
		"Oath: every wave also climbs a second wall section."
	)
	_oath(
		"Night raids", AssaultDirector.Oath.NIGHT_RAIDS, "Oath: the enemy raids during the night."
	)
	_oath("Dread", AssaultDirector.Oath.DREAD, "Oath: undead wights replace the enemy reserve.")
	_select_difficulty(difficulty)
	_challenges()
	night.text = "Night scenario"
	night.tooltip_text = "The next battle is a single night raid against the walls."
	night.toggled.connect(func(enabled: bool) -> void: raid = enabled)
	add_child(night)


func _oath(label: String, flag: int, hint: String) -> void:
	var button := CheckButton.new()
	button.text = label
	button.tooltip_text = tr(hint) + "\n" + tr("Applies when starting a new battle")
	button.toggled.connect(
		func(enabled: bool) -> void: oaths = (oaths | flag) if enabled else (oaths & ~flag)
	)
	_oath_buttons[flag] = button
	add_child(button)


func _select_difficulty(index: int) -> void:
	difficulty = index as AssaultDirector.Difficulty
	var active := AssaultDirector.effective_oaths(difficulty, oaths)
	for flag in _oath_buttons:
		var button := _oath_buttons[flag]
		button.disabled = (
			difficulty == AssaultDirector.Difficulty.OATHBOUND
			and (AssaultDirector.HARD_OATHS & flag) != 0
		)
		button.set_pressed_no_signal((active & flag) != 0)


func _challenges() -> void:
	challenges.text = "Challenges"
	challenges.tooltip_text = "Special rules for a new campaign. Winning with them earns awards."
	challenges.flat = false
	var popup := challenges.get_popup()
	popup.hide_on_checkable_item_selection = false
	for entry: Array in UiHints.TRIALS:
		popup.add_check_item(str(entry[1]), DataConvert.to_int(entry[0]))
		popup.set_item_tooltip(popup.item_count - 1, str(entry[2]))
	popup.id_pressed.connect(
		func(id: int) -> void:
			var index := popup.get_item_index(id)
			popup.toggle_item_checked(index)
			trials = (trials | id) if popup.is_item_checked(index) else (trials & ~id)
			var active := 0
			for entry: Array in UiHints.TRIALS:
				active += int((trials & DataConvert.to_int(entry[0])) != 0)
			challenges.text = tr("Challenges") if active == 0 else tr("Challenges: %d") % active
	)
	add_child(challenges)
