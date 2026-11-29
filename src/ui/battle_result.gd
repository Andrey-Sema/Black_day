class_name BattleResult
extends PanelContainer
## End-of-battle banner: who won, why, and what to do next. Before it the only sign of a
## finished battle was a line in the status text, so a lost siege looked like a frozen game.

signal restart_requested
signal retry_requested
signal map_requested

var _title := Label.new()
var _detail := Label.new()
var _restart := Button.new()
var _retry := Button.new()
var _map := Button.new()
var _dismissed: bool = false


func _ready() -> void:
	visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172028")
	style.border_color = Color("c8a45a")
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(22)
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	_title.add_theme_font_size_override("font_size", 40)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.custom_minimum_size = Vector2(460, 0)
	box.add_child(_detail)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	for entry: Array in [
		[_restart, "Play again", restart_requested],
		[_retry, "Retry day", retry_requested],
		[_map, "World map", map_requested],
	]:
		var button: Button = entry[0]
		var pressed: Signal = entry[2]
		button.text = str(entry[1])
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(pressed.emit)
		row.add_child(button)
	var close := Button.new()
	close.text = "Keep watching"
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = "Hide this panel; the battle field stays as it ended."
	close.pressed.connect(func() -> void: _dismissed = true)
	row.add_child(close)
	_restart.tooltip_text = "Start this battle again from the beginning."
	_retry.tooltip_text = "Return to this day's morning preparations and try again."
	_map.tooltip_text = "Open the campaign map."


## A new battle started: the banner may show again.
func reset() -> void:
	_dismissed = false
	visible = false


## [param outcome]: 1 the player won, -1 lost, 0 a draw; [param over] whether it is final.
## [param campaign]: a campaign day, which is retried from its morning instead of restarted.
func show_outcome(
	over: bool, outcome: int, detail: String, campaign: bool, can_retry: bool = true
) -> void:
	visible = over and not _dismissed
	if not visible:
		return
	_title.text = tr("Victory") if outcome > 0 else (tr("Defeat") if outcome < 0 else tr("Draw"))
	var color := (
		Color("9fd36b") if outcome > 0 else (Color("e0644f") if outcome < 0 else Color.WHITE)
	)
	_title.add_theme_color_override("font_color", color)
	_detail.text = detail
	# A lost ironman campaign starts anew, and so does one that held to its last day.
	_restart.visible = not campaign or not can_retry or outcome > 0
	_retry.visible = campaign and outcome < 0 and can_retry
	_restart.text = tr("New campaign") if campaign and outcome > 0 else tr("Play again")
