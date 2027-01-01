class_name StrategicTalk
extends Control
## Read-only story projection. A click calls the owning campaign's choice transaction.
## The map owns time/input blocking; this panel never advances the campaign.

signal choice_committed

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const ILLUSTRATION: Dictionary[String, String] = {
	"fork_council": "fork",
	"fork_inventory": "fork",
	"river_held": "river",
	"river_lost": "river",
	"river_occupation": "river",
	"quarry_held": "quarry",
	"quarry_lost": "quarry",
	"quarry_occupation": "quarry",
}

var _card := PanelContainer.new()
var _title := Label.new()
var _illustration := TextureRect.new()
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
	var scrim := ColorRect.new()
	scrim.color = Color("140e09", 0.72)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)
	scrim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_card.add_theme_stylebox_override("panel", LOOK.panel(24.0))
	add_child(_card)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 12)
	scroll.add_child(stack)
	LOOK.setup_label(_title, stack, 28, LOOK.GOLD)
	_illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_illustration.clip_contents = true
	stack.add_child(_illustration)
	LOOK.setup_label(_body, stack, 20, LOOK.INK)
	_options.add_theme_constant_override("separation", 9)
	stack.add_child(_options)
	LOOK.setup_label(_notice, stack, 18, LOOK.GOLD)
	resized.connect(_layout)


func _ready() -> void:
	get_window().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var projection := LOOK.projected_scale(self)
	var scale_factor := LOOK.scaled_target(40.0, projection, 32) / 40.0
	var show_art := _illustration.texture != null and size.y * projection >= 450.0
	_illustration.visible = show_art
	_illustration.custom_minimum_size.y = 158.0 * scale_factor
	var extent := Vector2(880, 565 if show_art else 390) * scale_factor
	_card.size = extent.min(size)
	_card.position = (size - _card.size) * 0.5
	LOOK.resize_controls(_card, projection)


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
	var scene := str(ILLUSTRATION.get(_current.id, ""))
	_illustration.texture = (
		LOOK.texture(LOOK.ART + "ui_story_" + scene + ".webp") if not scene.is_empty() else null
	)
	_body.text = _word(_current.body_key)
	_notice.text = ""
	_clear_options()
	for id: String in _current.choices:
		var button := _button(_word(_current.choice_labels[id]))
		button.pressed.connect(_choose.bind(id))
	_layout()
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
	LOOK.setup_button(button, _options, label, true)
	LOOK.resize_controls(button, LOOK.projected_scale(self))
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
