class_name StrategicTalk
extends Control
## Read-only story projection. The first click on a branching answer previews it;
## only the separate confirmation calls the owning campaign's choice transaction.
## The map owns time/input blocking; this panel never advances the campaign.

signal choice_committed
signal exit_requested

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const Layout = preload("res://src/ui/strategic_retinue_layout.gd")
# Some touch emulators supply no double-click flag. Only a rapid repeat in the
# original pointer's small neighbourhood is ignored. Distinct pointer/keyboard
# intent is immediately available; there is no global modal timer.
const POINTER_REPEAT_MS := 350
const POINTER_REPEAT_RADIUS := 26.0
const ILLUSTRATION: Dictionary[String, String] = {
	"fork_council": "fork",
	"fork_inventory": "fork",
	"mill_road": "mills",
	"road_dawn": "dawn",
	"river_held": "river",
	"river_lost": "river",
	"river_occupation": "river",
	"quarry_held": "quarry",
	"quarry_lost": "quarry",
	"quarry_occupation": "quarry",
	"road_letter": "letter",
	"reinhard_council": "reinhard",
	"reinhard_open": "reinhard",
	"reinhard_reserved": "reinhard",
}

var _layout := Layout.new()
var _card := _layout.frame
var _title := Label.new()
var _scroll := ScrollContainer.new()
var _stack := VBoxContainer.new()
var _illustration := TextureRect.new()
var _body := Label.new()
var _options := VBoxContainer.new()
var _notice := Label.new()
var _submit := Callable()
var _english: Dictionary[String, String] = {}
var _current: StoryEventRules.Offer
var _owner: StrategicCampaign
var _confirming := false
var _selected := ""
var _revision := 0
var _refused := false
var _answer_press_at := -1
var _answer_press_point := Vector2.ZERO
var _block_pointer_confirm := false
var _projection: float = 1.0


func _init() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_layout)
	_layout.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_layout.frame_limit = Vector2(880.0, 650.0)
	_layout.dim_background()
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	_card.add_child(content)
	LOOK.setup_label(_title, content, 27, LOOK.GOLD)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size.y = 48.0
	content.add_child(_scroll)
	_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stack.add_theme_constant_override("separation", 10)
	_scroll.add_child(_stack)
	LOOK.setup_label(_notice, _stack, 19, LOOK.GOLD)
	_notice.hide()
	_illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_illustration.custom_minimum_size.y = 220.0
	_stack.add_child(_illustration)
	LOOK.setup_label(_body, _stack, 20, LOOK.INK)
	_options.add_theme_constant_override("separation", 7)
	content.add_child(_options)
	_layout.fitted.connect(_fit_art)


func _fit_art(extent: Vector2) -> void:
	var transform := LOOK.window_transform(self)
	var pixels := (transform * Rect2(Vector2.ZERO, size)).size
	var compact := pixels.y < 560.0 or pixels.x < 600.0
	var scale_pixels := transform.get_scale().abs()
	var gain := clampf(
		1.0 / maxf(0.2, minf(scale_pixels.x, scale_pixels.y)), 1.0, Layout.MAX_ENLARGEMENT
	)
	_projection = minf(1.0, scale_pixels.y * gain)
	LOOK.resize_controls(self, _projection, 44)
	# Desktop retains the full scene painting above the prose. On small or
	# short windows the first visible part of the scroll must be narrative,
	# not the painting with only the tops of the next line beneath it.
	var first: Control = _body if compact else _illustration
	if first.get_index() != 1:
		_stack.move_child(first, 1)
		_scroll.set_deferred("scroll_vertical", 0)
	_illustration.custom_minimum_size.y = (
		clampf(extent.y * 0.20, 62.0, 130.0) if compact else clampf(extent.y * 0.38, 105.0, 250.0)
	)


## A new campaign instance cannot inherit an unsubmitted preview or the previous
## owner's in-memory receipt acknowledgement (including on cold reopen).
func reset() -> void:
	_confirming = false
	_refused = false
	_answer_press_at = -1
	_block_pointer_confirm = false
	_selected = ""
	_current = null
	_owner = null
	_submit = Callable()
	_english = {}
	_clear_options()
	hide()


## Present only the current offer, then ask for the next after its receipt.
func present(
	offers: Array[StoryEventRules.Offer],
	commit: Callable,
	english: Dictionary[String, String],
	owner: StrategicCampaign = null
) -> bool:
	if _owner != owner or (_submit.is_valid() and _submit != commit):
		reset()
	_owner = owner
	if _confirming:
		return true
	if offers.is_empty() or not commit.is_valid():
		reset()
		return false
	_submit = commit
	_english = english
	var next := offers[0]
	# Refreshes of the same owner/offer must not silently change a preview.
	if (
		_current != null
		and _current.id == next.id
		and _current.choices == next.choices
		and _current.choice_labels == next.choice_labels
		and visible
	):
		_current = next
		return true
	_current = next
	_selected = ""
	_title.text = _word(_current.title_key)
	var scene := str(ILLUSTRATION.get(_current.id, ""))
	_illustration.texture = (
		LOOK.texture(LOOK.ART + "ui_story_" + scene + ".webp") if not scene.is_empty() else null
	)
	_illustration.visible = _illustration.texture != null
	_body.text = _word(_current.body_key)
	_show_choices()
	_layout.use_art()
	show()
	_focus_first()
	return true


func _show_choices() -> void:
	_selected = ""
	_refused = false
	_answer_press_at = -1
	_block_pointer_confirm = false
	_notice.text = ""
	_notice.hide()
	_clear_options()
	for id: String in _current.choices:
		var button := _button(_word(_current.choice_labels[id]), false)
		button.gui_input.connect(_remember_answer_press.bind(button, _revision))
		button.pressed.connect(_choose.bind(id, _revision))
	_scroll.scroll_vertical = 0
	_focus_first()


func _choose(id: String, revision: int) -> void:
	if (
		revision != _revision
		or _current == null
		or _confirming
		or not _selected.is_empty()
		or id not in _current.choices
	):
		return
	# A one-option acknowledgement is not a branching decision.
	if _current.choices.size() == 1:
		_commit(id, revision)
		return
	_selected = id
	_notice.text = (
		tr("Selected decision: %s") % _word(_current.choice_labels[id])
		+ "\n"
		+ tr("Nothing is recorded until you confirm the decision.")
	)
	_notice.show()
	_clear_options()
	var confirm := _button(tr("Confirm decision"), true)
	confirm.gui_input.connect(_check_confirmation_press.bind(confirm, _revision))
	confirm.pressed.connect(_confirm_choice.bind(_revision))
	var change := _button(tr("Choose another answer"), false)
	change.pressed.connect(_change_answer.bind(_revision))
	_scroll.scroll_vertical = 0
	# Keyboard users land on the reversible action. Confirmation is deliberate.
	change.grab_focus()


## Window-positioned pointer presses, not a simulated action or keyboard event.
static func _pointer_press(event: InputEvent, button: Button) -> Dictionary:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			return {
				"point": LOOK.window_transform(button) * mouse.position,
				"double": mouse.double_click
			}
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			return {
				"point": LOOK.window_transform(button) * touch.position, "double": touch.double_tap
			}
	return {}


func _remember_answer_press(event: InputEvent, button: Button, revision: int) -> void:
	if revision != _revision:
		return
	var pointer := _pointer_press(event, button)
	if not pointer.is_empty():
		_answer_press_at = Time.get_ticks_msec()
		_answer_press_point = pointer["point"]
	elif event.is_action_pressed("ui_accept"):
		_answer_press_at = -1


func _check_confirmation_press(event: InputEvent, button: Button, revision: int) -> void:
	if revision != _revision:
		return
	var pointer := _pointer_press(event, button)
	if not pointer.is_empty():
		var point: Vector2 = pointer["point"]
		var near_previous := (
			_answer_press_at >= 0
			and Time.get_ticks_msec() - _answer_press_at < POINTER_REPEAT_MS
			and point.distance_to(_answer_press_point) < POINTER_REPEAT_RADIUS
		)
		_block_pointer_confirm = DataConvert.to_bool(pointer["double"]) or near_previous
	elif event.is_action_pressed("ui_accept"):
		_block_pointer_confirm = false


## Escape discards a reversible preview. After a write refusal only, the player
## may leave to reopen the durable checkpoint instead of being trapped here.
func back_preview() -> void:
	if not visible or _confirming:
		return
	if _refused:
		_exit_refused(_revision)
	elif not _selected.is_empty():
		_show_choices()


func _confirm_choice(revision: int) -> void:
	if not _block_pointer_confirm and not _selected.is_empty():
		_commit(_selected, revision)


func _change_answer(revision: int) -> void:
	if revision == _revision and not _selected.is_empty() and not _confirming:
		_show_choices()


func _commit(id: String, revision: int) -> void:
	if revision != _revision or _current == null or _confirming or id not in _current.choices:
		return
	var label := _word(_current.choice_labels[id])
	var accepted: Variant = _submit.call(_current.id, id)
	if not accepted is bool or not DataConvert.to_bool(accepted):
		if not _refused:
			var leave := _button(tr("Back to main menu"), false)
			leave.pressed.connect(_exit_refused.bind(_revision))
		_refused = true
		_notice.text = (
			_word("road.ui.refused")
			+ "\n"
			+ label
			+ "\n"
			+ tr("You may return to the main menu and reopen the chapter.")
		)
		_notice.show()
		_scroll.scroll_vertical = 0
		return
	# The recorded label describes Ferdinand's own directional attitude, if any.
	_confirming = true
	_refused = false
	_selected = ""
	_notice.text = _word("road.ui.recorded") + "\n" + label
	_notice.show()
	_clear_options()
	var next := _button(_word("road.ui.continue"), true)
	next.pressed.connect(_finish.bind(_revision))
	_scroll.scroll_vertical = 0
	_focus_first()


func _exit_refused(revision: int) -> void:
	if revision != _revision or not _refused or _confirming:
		return
	reset()
	exit_requested.emit()


func _finish(revision: int) -> void:
	if revision != _revision or not _confirming:
		return
	reset()
	choice_committed.emit()


func _button(label: String, lead: bool) -> Button:
	var button := Button.new()
	LOOK.setup_button(button, _options, label, lead)
	LOOK.resize_controls(button, _projection, 44)
	return button


func _clear_options() -> void:
	_revision += 1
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
