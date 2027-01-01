class_name StrategicMapContact
extends Control
## A signed road contact pauses the map. The facade advertises the legal choices
## and exact convoy loss; this panel has no authority to invent a battle or a cost.

signal committed
signal back_requested

const LOOK = preload("res://src/ui/strategic_map_look.gd")

var _campaign: StrategicCampaign
var _row: Dictionary = {}
var _covered := false
var _card := PanelContainer.new()
var _title := Label.new()
var _place := Label.new()
var _cost := Label.new()
var _exit := OptionButton.new()
var _battle := Button.new()
var _withdraw := Button.new()
var _bypass := Button.new()
var _notice := Label.new()


func _init() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color("140c06", 0.72)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_card.add_theme_stylebox_override("panel", LOOK.panel(24))
	add_child(_card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	_card.add_child(content)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	content.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 9)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(stack)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 5)
	content.add_child(actions)
	_build_controls(stack, actions)
	resized.connect(_layout)


func _ready() -> void:
	get_window().size_changed.connect(_layout)
	_layout()


func _build_controls(stack: VBoxContainer, actions: HFlowContainer) -> void:
	LOOK.setup_label(_title, stack, 27, LOOK.GOLD)
	LOOK.setup_label(_place, stack, 20, LOOK.INK)
	LOOK.setup_label(_cost, stack, 19, LOOK.HOSTILE)
	_exit.set_meta(&"chart_font", 19)
	_exit.set_meta(&"chart_target", 42)
	stack.add_child(_exit)
	LOOK.setup_button(_battle, actions, "Prepare for battle", true)
	LOOK.setup_button(_withdraw, actions, "Withdraw from contact", false)
	LOOK.setup_button(_bypass, actions, "Bypass on the road", false)
	_battle.pressed.connect(_choose.bind("battle"))
	_withdraw.pressed.connect(_choose.bind("withdraw"))
	_bypass.pressed.connect(_choose.bind("bypass"))
	LOOK.setup_label(_notice, stack, 18, LOOK.GOLD)
	_notice.hide()
	var back := Button.new()
	LOOK.setup_button(back, actions, "Back to main menu", false)
	for button: Button in [_battle, _withdraw, _bypass, back]:
		button.autowrap_mode = TextServer.AUTOWRAP_OFF
	back.pressed.connect(back_requested.emit)


func bind(campaign: StrategicCampaign) -> void:
	_campaign = campaign
	var next := campaign.road_encounter()
	if next != _row:
		_row = next
		_notice.hide()
		if active():
			_show_contact()
	_sync_visibility()


func active() -> bool:
	return not _row.is_empty()


func covered(value: bool) -> void:
	_covered = value
	_sync_visibility()


func _sync_visibility() -> void:
	var shown := active() and not _covered
	var newly_shown := shown and not visible
	visible = shown
	if newly_shown:
		_layout()
		for action: Button in [_battle, _bypass, _withdraw]:
			if action.visible:
				action.grab_focus.call_deferred()
				break


func _show_contact() -> void:
	var enemy := str(_row["enemy"])
	_title.text = tr("Road encounter: %s") % tr(_campaign.chapter.army_name(enemy))
	var node := str(_row["node"])
	_place.text = tr(_campaign.chapter.place(node))
	if node.is_empty():
		_place.text = (
			tr("On the road: %s → %s")
			% [
				tr(_campaign.chapter.place(str(_row["from"]))),
				tr(_campaign.chapter.place(str(_row["to"])))
			]
		)
	var choices: Array = _row["choices"]
	_battle.visible = "battle" in choices
	_withdraw.visible = "withdraw" in choices
	_bypass.visible = "bypass" in choices
	var losses: Dictionary = _row.get("cargo_lost", {})
	_cost.visible = _withdraw.visible
	_cost.text = (
		tr("Withdrawal does not lose convoy cargo.")
		if losses.is_empty()
		else (
			tr("Withdrawal loses %d powder and %d supplies.")
			% [
				DataConvert.to_int(losses.get("powder", 0)),
				DataConvert.to_int(losses.get("supplies", 0))
			]
		)
	)
	_exit.clear()
	var exits: Array = _row.get("withdraw_to", [])
	for id: String in exits:
		_exit.add_item(tr(_campaign.chapter.place(id)))
		_exit.set_item_metadata(_exit.item_count - 1, id)
	_exit.visible = _withdraw.visible and not exits.is_empty()
	if not exits.is_empty():
		_exit.select(0)


func _choose(action: String) -> void:
	if _campaign == null or not active() or _covered:
		return
	var target := str(_exit.get_item_metadata(_exit.selected)) if _exit.selected >= 0 else ""
	if _campaign.choose_road_encounter(
		str(_row["enemy"]), DataConvert.to_int(_row["at_half"]), action, target
	):
		committed.emit()
	else:
		_notice.text = tr("The encounter choice was refused. Your strategic save was not changed.")
		_notice.show()


func _layout() -> void:
	var scale := LOOK.projected_scale(self)
	var factor := LOOK.scaled_target(40.0, scale, 32) / 40.0
	_card.size = (Vector2(840, 500) * factor).min(size)
	_card.position = (size - _card.size) * 0.5
	LOOK.resize_controls(_card, scale)
