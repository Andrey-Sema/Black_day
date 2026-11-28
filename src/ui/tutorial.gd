class_name Tutorial
extends Control
## The first-battle tutorial: one instruction at a time, an arrow to what to use, and the
## step completes when the player does it (selects a squad, gives an order, opens the
## towers, clicks the wall...). "Next" skips a step, "Skip tutorial" ends it for good; the
## options can switch it on again. The battle reports facts, the tutorial only reads them.

signal finished

## [fact the step waits for, value that completes it, instruction, needs a siege].
const STEPS: Array[Array] = [
	[
		"selected",
		true,
		"Select a squad: left-click a soldier, or drag a box around several.",
		false
	],
	["orders", 1, "Give an order: right-click the field to send the selected squads there.", false],
	["tab", &"towers", "Open the Towers tab below (or press E) to build and upgrade towers.", true],
	[
		"popup",
		true,
		"Click a wall section: repair it, build a tower or select who stands on it.",
		true
	],
	[
		"tab",
		&"traps",
		"Building → Traps: stakes, pits and mines in front of the wall stop rams and ladders.",
		true
	],
	[
		"seen",
		true,
		"Statistics on the right show losses and your best squads. Hold the keep!",
		false
	],
]

var step: int = 0
## Finished or skipped; the battle shows the tutorial only while this is false.
var done: bool = false
## Screen point the arrow shows, or (-1, -1) for none. Set by the battle every frame.
var target := Vector2(-1, -1)
var _text := Label.new()
var _count := Label.new()
var _panel := PanelContainer.new()
var _pulse: float = 0.0
var _siege: bool = true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("1d2a35")
	style.border_color = Color("f2c94c")
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_panel.offset_top = 70
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var body := VBoxContainer.new()
	_panel.add_child(body)
	_count.add_theme_color_override("font_color", Color("f2c94c"))
	body.add_child(_count)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(520, 0)
	_text.add_theme_font_size_override("font_size", 19)
	body.add_child(_text)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(row)
	var next := Button.new()
	next.text = "Next"
	next.tooltip_text = "Skip this step."
	next.focus_mode = Control.FOCUS_NONE
	next.pressed.connect(_next)
	row.add_child(next)
	var skip := Button.new()
	skip.text = "Skip tutorial"
	skip.tooltip_text = "End the tutorial. The options can show it again."
	skip.focus_mode = Control.FOCUS_NONE
	skip.pressed.connect(finish)
	row.add_child(skip)
	_show()


## Advances when [param facts] (from the battle) satisfy the current step. [param siege]:
## steps about walls and towers are skipped in an open field.
func update_facts(facts: Dictionary, siege: bool, delta: float) -> void:
	if done:
		return
	_pulse += delta
	_siege = siege
	_skip_unused()
	if done:
		return
	var entry: Array = STEPS[step]
	var fact: Variant = facts.get(str(entry[0]))
	var goal: Variant = entry[1]
	var reached := false
	if goal is int and fact is int:
		reached = DataConvert.to_int(fact) >= DataConvert.to_int(goal)
	elif goal is bool and fact is bool:
		reached = fact == goal
	elif goal is StringName and (fact is StringName or fact is String):
		reached = StringName(str(fact)) == goal
	if reached:
		_next()
	queue_redraw()


## The fact the current step waits for ("" when finished).
func waiting_for() -> String:
	return str(STEPS[step][0]) if not done and step < STEPS.size() else ""


## The value the current step waits for (the tab to open, for example).
func wanted() -> Variant:
	return STEPS[step][1] if not done and step < STEPS.size() else null


func finish() -> void:
	if not done:
		done = true
		visible = false
		finished.emit()


func restart() -> void:
	step = 0
	done = false
	_show()


func _next() -> void:
	step += 1
	_skip_unused()
	if not done:
		_show()


## Steps about walls and towers do not apply in an open field.
func _skip_unused() -> void:
	while step < STEPS.size() and STEPS[step][3] and not _siege:
		step += 1
	if step >= STEPS.size():
		finish()


func _show() -> void:
	if step < STEPS.size():
		_count.text = tr("Tutorial %d/%d") % [step + 1, STEPS.size()]
		_text.text = tr(str(STEPS[step][2]))


func _draw() -> void:
	if target.x < 0.0:
		return
	var point := get_global_transform_with_canvas().affine_inverse() * target
	var start := _panel.position + Vector2(_panel.size.x * 0.5, _panel.size.y)
	var gold := Color("f2c94c")
	var direction := (point - start).normalized()
	var tip := point - direction * 22.0
	draw_line(start, tip, Color(0, 0, 0, 0.5), 6.0)
	draw_line(start, tip, gold, 3.0)
	var side := direction.orthogonal() * 9.0
	draw_colored_polygon(PackedVector2Array([tip + direction * 14.0, tip + side, tip - side]), gold)
	var radius := 18.0 + 5.0 * sin(_pulse * 5.0)
	draw_arc(point, radius, 0.0, TAU, 32, gold, 3.0)
