class_name TrialPanel
extends PanelContainer
## The author's test mode (docs/TEST_MODE.md): any chapter, any gold for either side and the
## battle's outcome at will. Opened with the toolbar's "Test mode" button or F10. It only says
## what was asked ([signal requested]); BattleSession turns it into a TestCommand or a campaign
## request once the world is its own again.

## [param side] matters for a STRIKE only (TestCommand.Front).
signal battle_requested(kind: TestCommand.Kind, amount: int, side: TestCommand.Front)
signal campaign_requested(action: String, amount: int)
signal scene_requested(id: String)
signal speed_requested(scale: float)
signal map_requested

const KEY: Key = KEY_F10
const KIND := TestCommand.Kind
const SIDE := TestCommand.Front
const PRESETS: Array[int] = [1000, 5000, 20000, 75000]
const SPEEDS: Array[float] = [1.0, 2.0, 4.0]
const POWERS: Array[Array] = [
	[KIND.REPAIR, "Mend walls", "Every wall stands again; standing towers and the keep are whole."],
	[KIND.HEAL, "Heal my troops", "Every living soldier of yours is whole again."],
	[KIND.POWDER, "+500 powder", "Powder for this battle."],
	[
		KIND.SLAY,
		"Slay the enemies here",
		"The enemies on the field fall. The next waves still come."
	],
	[KIND.WIN, "Win the battle", "The rest of the battle is won at once."],
	[KIND.LOSE, "Lose the battle", "The battle is lost at once."],
]
const MORNING: Array[Array] = [
	["trial_stocks", "Full powder and crystals", "Fill the campaign's stores."],
	["trial_heal", "Heal the wounded", "Every wounded soldier returns to his squad."],
	["trial_skip", "Skip this battle", "The assault or the night raid counts as held."],
]
const POWDER_GIFT: int = 500

var _chapters := OptionButton.new()
var _amount := SpinBox.new()
var _guard := CheckButton.new()
var _notice := Label.new()
var _ids: PackedStringArray = []
var _strikes: Array[Button] = []
var _powers: Dictionary[TestCommand.Kind, Button] = {}
var _enemy: Button
var _morning: Array[Button] = []


func _init() -> void:
	hide()
	position = Vector2(16, 96)
	custom_minimum_size.x = 430.0
	add_theme_stylebox_override("panel", UiTheme.panel_style(10.0, 0.97, true))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := _label("Test mode", Color("f2c94c"))
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_button(header, "✕", "Close (F10)", hide)
	_build_chapters(body)
	_build_gold(body)
	_build_battle(body)
	_build_morning(body)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_theme_color_override("font_color", Color("f0c789"))
	body.add_child(_notice)


func _build_chapters(body: VBoxContainer) -> void:
	body.add_child(_label("Chapter: starts from its first morning"))
	var row := HFlowContainer.new()
	body.add_child(row)
	_chapters.focus_mode = Control.FOCUS_NONE
	_chapters.custom_minimum_size.x = 220.0
	row.add_child(_chapters)
	_button(row, "Enter chapter", "Open the chosen chapter now.", _enter_chapter)
	_button(row, "World map", "The test campaign's map.", map_requested.emit)


func _build_gold(body: VBoxContainer) -> void:
	body.add_child(_label("Gold: any amount, at any moment"))
	var row := HFlowContainer.new()
	body.add_child(row)
	_amount.max_value = TestCommand.MOST_GOLD
	_amount.step = 1
	_amount.value = 5000
	_amount.custom_minimum_size.x = 130.0
	row.add_child(_amount)
	for sum in PRESETS:
		_button(row, str(sum), "", _amount.set_value.bind(float(sum)))
	var give := HFlowContainer.new()
	body.add_child(give)
	_button(give, "Give me", "Add the gold to your treasury.", _give_player)
	_enemy = _button(
		give,
		"Give the enemy",
		"The enemy's next waves are bought with it. With no wave left it marches at once.",
		_ask.bind(KIND.ENEMY_GOLD)
	)


func _build_battle(body: VBoxContainer) -> void:
	body.add_child(_label("Attack now with this gold, from:"))
	var sides := HFlowContainer.new()
	body.add_child(sides)
	var names: Array[String] = ["East", "North", "West", "South"]
	for side in SIDE.size():
		_strikes.append(
			_button(
				sides,
				names[side],
				"A column with ladders and engines marches in now.",
				_ask.bind(KIND.STRIKE, side)
			)
		)
	body.add_child(_label("In battle"))
	_guard.text = "My troops and walls take no harm"
	_guard.focus_mode = Control.FOCUS_NONE
	_guard.toggled.connect(
		func(on: bool) -> void: battle_requested.emit(KIND.GUARD, int(on), SIDE.EAST)
	)
	body.add_child(_guard)
	var row := HFlowContainer.new()
	body.add_child(row)
	for power: Array in POWERS:
		var kind: TestCommand.Kind = power[0]
		_powers[kind] = _button(row, str(power[1]), str(power[2]), _use.bind(kind))
	var speeds := HFlowContainer.new()
	body.add_child(speeds)
	for speed in SPEEDS:
		_button(speeds, "×%d" % int(speed), "Battle speed.", speed_requested.emit.bind(speed))


func _build_morning(body: VBoxContainer) -> void:
	body.add_child(_label("Between battles"))
	var row := HFlowContainer.new()
	body.add_child(row)
	for power: Array in MORNING:
		_morning.append(
			_button(
				row, str(power[1]), str(power[2]), campaign_requested.emit.bind(str(power[0]), 0)
			)
		)


## The chapters of [param story], in the story's order; [param current] is chosen.
func bind(story: StoryCatalog, current: String) -> void:
	_ids = story.order.duplicate()
	_chapters.clear()
	for index in _ids.size():
		_chapters.add_item("%d. %s" % [index + 1, tr(str(story.nodes[_ids[index]]["name"]))])
	select_chapter(current)


func select_chapter(id: String) -> void:
	var index := _ids.find(id)
	if index >= 0:
		_chapters.select(index)


## What applies now: [param fighting] a battle, [param assault] one where the player attacks.
func refresh(fighting: bool, assault: bool) -> void:
	if not visible:
		return
	for button in _strikes:
		button.disabled = assault
	_enemy.disabled = assault
	_guard.disabled = not fighting
	for kind: TestCommand.Kind in _powers:
		_powers[kind].disabled = not fighting or (assault and kind == KIND.REPAIR)
	for button in _morning:
		button.disabled = fighting


## A new battle starts vulnerable, whatever the last one was.
func reset_battle() -> void:
	_guard.set_pressed_no_signal(false)


func say(text: String) -> void:
	_notice.text = text
	_notice.visible = not text.is_empty()


func toggle() -> void:
	visible = not visible
	if not visible:
		_amount.get_line_edit().release_focus()


func _enter_chapter() -> void:
	if _chapters.selected >= 0 and _chapters.selected < _ids.size():
		scene_requested.emit(_ids[_chapters.selected])


func _sum() -> int:
	_amount.apply()
	_amount.get_line_edit().release_focus()
	return int(_amount.value)


func _give_player() -> void:
	campaign_requested.emit("trial_gold", _sum())


func _ask(kind: TestCommand.Kind, side: int = SIDE.EAST) -> void:
	battle_requested.emit(kind, _sum(), side as TestCommand.Front)


func _use(kind: TestCommand.Kind) -> void:
	battle_requested.emit(kind, POWDER_GIFT if kind == KIND.POWDER else 0, SIDE.EAST)


static func _label(text: String, tint: Color = Color("c9dcf2")) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", tint)
	return label


static func _button(parent: Container, text: String, tip: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button
