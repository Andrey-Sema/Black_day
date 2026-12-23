class_name SiegeJournal
extends Control
## Read completed simulation notices after the runner hands the frame back to the view.

const HISTORY_LIMIT: int = 12
const BANNER_SECONDS: float = 3.5
const SEAL := preload("res://assets/art/ui/event_seal.png")
const EXPLANATIONS: Dictionary[String, String] = {
	"The King sends aid! Long live the King!":
	"The king's reinforcements have marched onto the field. Rally your garrison behind their line.",
	"Bandits were lying in wait by the barn!":
	"The purse was bait. Bandits have appeared near the old barn.",
	"Traitors! They threw the gate open and broke its mechanism":
	"The gate is stuck open. Hold the passage with infantry and repair the mechanism between battles.",
	"Saboteurs! A tower was blown up (%d damage)":
	"Saboteurs have damaged a defensive tower. Check the wall and prepare another firing position.",
	"Saboteurs! A tower is out of action for %d s":
	"A defensive tower holds its fire until its crew clears the damage.",
	"Saboteurs! A blast at the castle (%d damage)":
	"The blast damaged the castle directly. Keep attackers away from the courtyard.",
	"Saboteurs! %s is out of action tomorrow":
	"The building's services and bonuses will be unavailable the following day.",
	"Powder store exploded":
	"The explosion destroyed the store and its powder and damaged nearby troops and buildings.",
	"The well is poisoned": "Attackers contaminated the well. The garrison has lost the objective.",
	"The dead are rising":
	"The enemy has raised fallen soldiers. Prepare for fresh attackers on the battlefield.",
	"Breach: %s":
	"Attackers can walk through this gap. Move troops to the breach to protect the castle.",
	"The enemy comes from another side: %s":
	"A column has left the field's edge for this wall. The button of that side picks its guards.",
	"A column goes round the castle: %s":
	"The enemy found that wall too strong and marches to the opposite one. Move your men after him.",
	"Lucky find! +%d gold": "The gold has been added to the spoils of this battle.",
	"A lucky find by the old barn: a purse of %d gold!":
	"The purse has been recovered. Its gold will be added to the treasury after the battle.",
	"An ill omen: crows circle the keep": "The omen shakes the morale of the garrison.",
	"The General has fallen": "The loss of your General has ended the battle in defeat.",
}

var _card := Button.new()
var _banner := PanelContainer.new()
var _headline := Label.new()
var _details := PanelContainer.new()
var _list := VBoxContainer.new()
var _records: Array[Array] = []
var _queue := PackedStringArray()
var _elapsed: float = 0.0
var _seen: int = 0
var _preparing: bool = false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_card.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
	_card.offset_left = 16
	_card.offset_top = -14
	_card.offset_right = 285
	_card.custom_minimum_size.y = 52
	_card.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_card.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_card.icon = SEAL
	_card.add_theme_constant_override("icon_max_width", 30)
	_card.add_theme_stylebox_override("normal", _plaque(Color("2c201c")))
	_card.add_theme_stylebox_override("hover", _plaque(Color("49342b")))
	_card.tooltip_text = "Read the battle chronicle"
	_card.pressed.connect(_toggle_details)
	add_child(_card)

	_banner.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	_banner.grow_horizontal = GROW_DIRECTION_BOTH
	_banner.offset_top = 42
	_banner.mouse_filter = MOUSE_FILTER_IGNORE
	_banner.add_theme_stylebox_override("panel", _plaque(Color("32211eee")))
	_headline.add_theme_color_override("font_color", Color("f0d69c"))
	_headline.add_theme_font_size_override("font_size", 23)
	_headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_headline.custom_minimum_size.x = 510
	_banner.add_child(_headline)
	add_child(_banner)

	_details.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
	_details.offset_left = 16
	_details.offset_top = -245
	_details.offset_right = 370
	_details.offset_bottom = -20
	_details.add_theme_stylebox_override("panel", _plaque(Color("30251deb")))
	var body := VBoxContainer.new()
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Battle chronicle"
	title.add_theme_color_override("font_color", Color("f0d69c"))
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "✕"
	close.tooltip_text = "Close (Esc)"
	close.pressed.connect(_details.hide)
	header.add_child(close)
	body.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_list)
	body.add_child(scroll)
	_details.add_child(body)
	add_child(_details)
	reset()


func reset() -> void:
	new_scene()
	_records.clear()
	_queue.clear()
	_elapsed = 0.0
	_card.hide()
	_banner.hide()
	_details.hide()


func chatter_panels() -> Array[Control]:
	return [_card, _banner, _details]


func place_banner(top: float) -> void:
	_banner.offset_top = top


## During preparations the chronicle sits above the campaign report, not over it.
## Opening its history is deliberate; transient battle announcements stay in the history.
func set_preparing(active: bool) -> void:
	if active == _preparing:
		return
	_preparing = active
	_details.hide()
	_card.set_anchors_and_offsets_preset(PRESET_TOP_LEFT if active else PRESET_CENTER_LEFT)
	_card.offset_left = 16
	_card.offset_right = 285
	_card.offset_top = 72 if active else -14
	_card.offset_bottom = _card.offset_top + 52
	if active:
		_queue.clear()
		_elapsed = 0.0
		_banner.hide()


func new_scene() -> void:
	_seen = 0


func dismiss() -> bool:
	if not _details.visible:
		return false
	_details.hide()
	return true


func collect(siege: SiegeBattle) -> void:
	if siege == null:
		return
	var from := maxi(0, siege.notice_count - siege.notices.size())
	for index in range(maxi(0, _seen - from), siege.notices.size()):
		var entry := siege.notices[index]
		var template := str(entry[0])
		if (
			template
			in [
				"Hold the keep. Watch the ladders, ram and mining dust.",
				"Command the attackers. Breach the wall and reach the keep.",
				"%s · %s · %s",
			]
		):
			continue
		var headline := UiText.format_notice(entry)
		var explanation: String = EXPLANATIONS.get(template, "")
		if not _records.is_empty() and _records[0][0] == headline:
			continue
		_records.push_front([headline, tr(explanation) if not explanation.is_empty() else ""])
		if _records.size() > HISTORY_LIMIT:
			_records.pop_back()
		if not _preparing and _queue.size() < HISTORY_LIMIT:
			_queue.append(headline)
		_card.text = headline
		_card.show()
		if _details.visible:
			_refresh_details()
	_seen = siege.notice_count


func _process(delta: float) -> void:
	_elapsed = maxf(0.0, _elapsed - delta)
	if _elapsed > 0.0:
		return
	if _queue.is_empty():
		_banner.hide()
		return
	_headline.text = _queue[0]
	_queue.remove_at(0)
	_banner.show()
	_elapsed = BANNER_SECONDS


func _toggle_details() -> void:
	if _details.visible:
		_details.hide()
	else:
		_refresh_details()
		_details.show()


func _refresh_details() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for entry in _records:
		var title := Label.new()
		title.text = str(entry[0])
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.add_theme_color_override("font_color", Color("f5d596"))
		_list.add_child(title)
		if not str(entry[1]).is_empty():
			var details := Label.new()
			details.text = str(entry[1])
			details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_list.add_child(details)
		_list.add_child(HSeparator.new())


static func _plaque(background: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = Color("9d7650")
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(11)
	style.shadow_color = Color(0.08, 0.04, 0.03, 0.75)
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 3)
	return style
