class_name CommanderMenu
extends HBoxContainer

var difficulty := AssaultDirector.Difficulty.VETERAN
var oaths: int = 0
var raid: bool = false


func _ready() -> void:
	var levels := OptionButton.new()
	levels.tooltip_text = "Difficulty for the next battle"
	levels.add_item("Recruit")
	levels.add_item("Veteran")
	levels.add_item("Oathbound")
	levels.select(difficulty)
	levels.item_selected.connect(
		func(index: int) -> void: difficulty = index as AssaultDirector.Difficulty
	)
	add_child(levels)
	_oath("Two fronts", AssaultDirector.Oath.DOUBLE_FRONT)
	_oath("Night raids", AssaultDirector.Oath.NIGHT_RAIDS)
	_oath("Dread", AssaultDirector.Oath.DREAD)
	var night := CheckButton.new()
	night.text = "Night scenario"
	night.toggled.connect(func(enabled: bool) -> void: raid = enabled)
	add_child(night)


func _oath(label: String, flag: int) -> void:
	var button := CheckButton.new()
	button.text = label
	button.tooltip_text = "Applies when starting a new battle"
	button.toggled.connect(
		func(enabled: bool) -> void: oaths = (oaths | flag) if enabled else (oaths & ~flag)
	)
	add_child(button)
