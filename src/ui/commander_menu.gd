class_name CommanderMenu
extends HBoxContainer

var difficulty := AssaultDirector.Difficulty.VETERAN
var oaths: int = 0
var raid: bool = false
var night := CheckButton.new()


func _ready() -> void:
	var levels := OptionButton.new()
	levels.tooltip_text = (
		"Difficulty of the next battle (press Restart to apply): Recruit attacks the gate,"
		+ " Veteran adapts to your army, Oathbound adds a second front."
	)
	levels.add_item("Recruit")
	levels.add_item("Veteran")
	levels.add_item("Oathbound")
	levels.select(difficulty)
	levels.item_selected.connect(
		func(index: int) -> void: difficulty = index as AssaultDirector.Difficulty
	)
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
	add_child(button)
