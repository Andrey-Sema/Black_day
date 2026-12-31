class_name StrategicTalk
extends PanelContainer
## Read-only story projection. A click calls the owning campaign's choice transaction.
## The map owns time/input blocking; this panel never advances the campaign.

signal choice_committed

var _title := Label.new()
var _body := Label.new()
var _options := VBoxContainer.new()
var _notice := Label.new()
var _submit := Callable()
var _english: Dictionary[String, String] = {}
var _current: StoryEventRules.Offer
var _confirming := false


func _init() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", UiTheme.panel_style(0.0, 0.97, true))
	var outer := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		outer.add_theme_constant_override("margin_" + side, 20)
	add_child(outer)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 14)
	scroll.add_child(stack)
	_title.add_theme_font_size_override("font_size", 24)
	_title.add_theme_color_override("font_color", UiTheme.GOLD)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.modulate = UiTheme.GOLD
	stack.add_child(_title)
	stack.add_child(_body)
	stack.add_child(_options)
	stack.add_child(_notice)


## Present only the current offer, then ask for the next after its receipt.
func present(
	offers: Array[StoryEventRules.Offer], commit: Callable, english: Dictionary[String, String]
) -> bool:
	if _confirming:
		return true
	if offers.is_empty() or not commit.is_valid():
		hide()
		_current = null
		return false
	_submit = commit
	_english = english
	_current = offers[0]
	_title.text = _word(_current.title_key)
	_body.text = _word(_current.body_key)
	_notice.text = ""
	_clear_options()
	for id: String in _current.choices:
		var button := _button(_word(_current.choice_labels[id]))
		button.pressed.connect(_choose.bind(id))
	show()
	_focus_first()
	return true


func _choose(id: String) -> void:
	if _current == null or _confirming or id not in _current.choices:
		return
	var label := _word(_current.choice_labels[id])
	var accepted: Variant = _submit.call(_current.id, id)
	if not accepted is bool or not DataConvert.to_bool(accepted):
		_notice.text = _word("road.ui.refused")
		return
	# The option label states the resulting directional attitude, when it has one.
	_confirming = true
	_notice.text = _word("road.ui.recorded") + "\n" + label
	_clear_options()
	var next := _button(_word("road.ui.continue"))
	next.pressed.connect(_finish)
	_focus_first()


func _finish() -> void:
	if not _confirming:
		return
	_confirming = false
	_current = null
	hide()
	choice_committed.emit()


func _button(label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.y = 48
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_options.add_child(button)
	return button


func _clear_options() -> void:
	for child: Node in _options.get_children():
		_options.remove_child(child)
		child.queue_free()


func _focus_first() -> void:
	if _options.get_child_count() > 0:
		var first := _options.get_child(0) as Control
		first.grab_focus()


func _word(key: String) -> String:
	var translated := tr(key)
	return _english.get(key, key) if translated == key else translated
