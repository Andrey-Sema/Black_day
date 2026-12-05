class_name Tutorial
extends Control
## The tutorial: one instruction at a time, an arrow to what to use, and the step completes
## when the player does it (hires a squad, opens the towers, clicks the wall, selects a
## squad...). It starts on the first campaign morning, before the enemy comes (0.18.0: a
## player's friend could not tell what to do until the fighting began), and goes on in the
## battle. "Next" skips a step, "Skip tutorial" ends it for good; the options can switch it
## on again. The battle reports facts, the tutorial only reads them.

signal finished

## When a step is shown: the morning's preparations, the battle, or either.
enum Stage { NONE, MORNING, BATTLE, ANY }

## Each step: the fact it waits for, the value that completes it, the instruction, what the
## battle must have for it ("siege": walls and towers, "hero_present": the player's champion)
## and its stage. A morning step left undone when the assault starts is skipped. Every
## mechanic is shown in the morning, before the first fight (0.18.0); the battle only practises
## giving orders. A step waiting for "commands" is read and closed with "Next".
const STEPS: Array[Dictionary] = [
	{
		"fact": "hired",
		"goal": 1,
		"text":
		(
			"Morning: the enemy is not here yet, so prepare. Your gold is at the top left. "
			+ "Hire a squad: pick a tile on the Army page."
		),
		"need": "",
		"stage": Stage.MORNING,
	},
	{
		"fact": "tab",
		"goal": &"towers",
		"text":
		(
			"Open Building → Towers. A tower shoots on its own: pick one, then click a place "
			+ "on the field. Right-click to exit placement."
		),
		"need": "siege",
		"stage": Stage.ANY,
	},
	{
		"fact": "popup",
		"goal": true,
		"text": "Click a wall section to repair it, reinforce it or select its defenders.",
		"need": "siege",
		"stage": Stage.ANY,
	},
	{
		"fact": "aimed",
		"goal": 1,
		"text":
		(
			"Ballistas, catapults, cannons and bombards fire only into their sector, the wedge "
			+ "under the pointer; the rest is blind, and rams at the wall foot beside them are "
			+ "safe. Click such a tower and turn its field of fire with ⟲ ⟳: free in the "
			+ "morning, in battle it holds the next shot."
		),
		"need": "sector",
		"stage": Stage.ANY,
	},
	{
		"fact": "tab",
		"goal": &"traps",
		"text":
		"Building → Traps: stakes, pits and mines in front of the wall stop rams and ladders.",
		"need": "siege",
		"stage": Stage.ANY,
	},
	{
		"fact": "tab",
		"goal": &"keep",
		"text":
		(
			"Building → Keep: buildings in the courtyard give lasting bonuses, powder feeds "
			+ "cannons and mines. Select a building to demolish it for part of its price."
		),
		"need": "",
		"stage": Stage.MORNING,
	},
	{
		"fact": "doctrines",
		"goal": true,
		"text":
		(
			"Doctrines: mana crystals dropped by slain mages and flyers buy lasting upgrades of "
			+ "the army, the keep and your house."
		),
		"need": "",
		"stage": Stage.MORNING,
	},
	{
		"fact": "selected",
		"goal": true,
		"text":
		(
			"Select a squad: left-click a soldier, or drag a box around several. Shooters "
			+ "show how far they reach with a blue ring; towers show theirs under the pointer."
		),
		"need": "",
		"stage": Stage.ANY,
	},
	{
		"fact": "formation",
		"goal": 1,
		"text":
		(
			"Formations: with a squad selected, pick one in the panel at the bottom. Line lets "
			+ "every shooter fire, Column marches fast, Wedge breaks a line, Square stops "
			+ "cavalry, Turtle (shields) shrugs off arrows; tight or loose ranks change the gaps."
		),
		"need": "",
		"stage": Stage.ANY,
	},
	{
		"fact": "commands",
		"goal": true,
		"text":
		(
			"In battle, right-click the field to send the selected squads there, or an enemy "
			+ "to attack it. The side menu on the right holds the main orders and shows their "
			+ "keys: retreat, sortie, hold ground, attack move. Squads on the wall hold it."
		),
		"need": "",
		"stage": Stage.MORNING,
	},
	{
		"fact": "hero",
		"goal": true,
		"text":
		(
			"This is your hero, a champion. Select him: his ability button appears in the "
			+ "selection panel at the bottom."
		),
		"need": "hero_present",
		"stage": Stage.ANY,
	},
	{
		"fact": "assault",
		"goal": true,
		"text":
		(
			"Ready? Press Start assault. The enemy gold (top left) pays for its waves; enemy "
			+ "tents are marked red. Hold the keep until the last wave breaks."
		),
		"need": "",
		"stage": Stage.MORNING,
	},
	{
		"fact": "orders",
		"goal": 1,
		"text": "Give an order: right-click the field to send the selected squads there.",
		"need": "",
		"stage": Stage.BATTLE,
	},
	{
		"fact": "seen",
		"goal": true,
		"text": "Statistics on the right show losses and your best squads. Hold the keep!",
		"need": "",
		"stage": Stage.BATTLE,
	},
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
var _facts: Dictionary = {}
var _stage: Stage = Stage.NONE


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("1d2a35")
	style.border_color = Color("f2c94c")
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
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


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_panel.offset_top = 70
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_show()


## Advances when [param facts] (from the battle) satisfy the current step, in [param stage]
## (Stage.NONE hides the tutorial: a menu, the map, the night). The facts also say what the
## battle has: "siege" (walls and towers) and "hero_present" (the player's champion).
func update_facts(facts: Dictionary, stage: Stage, delta: float) -> void:
	_facts = facts
	_stage = stage
	if done:
		return
	_pulse += delta
	_skip_unused()
	if done:
		return
	visible = stage != Stage.NONE and showing(stage)
	if not visible:
		return
	var entry := STEPS[step]
	var fact: Variant = facts.get(str(entry["fact"]))
	var goal: Variant = entry["goal"]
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


## True when the current step belongs to [param stage] (a battle step waits for the battle).
func showing(stage: Stage) -> bool:
	if done or step >= STEPS.size():
		return false
	var own: Stage = STEPS[step]["stage"]
	return own == Stage.ANY or own == stage


## The fact the current step waits for ("" when finished).
func waiting_for() -> String:
	return str(STEPS[step]["fact"]) if not done and step < STEPS.size() else ""


## The value the current step waits for (the tab to open, for example).
func wanted() -> Variant:
	return STEPS[step]["goal"] if not done and step < STEPS.size() else null


func finish() -> void:
	if not done:
		done = true
		visible = false
		finished.emit()


func restart() -> void:
	step = 0
	done = false
	_show()


## Draws the tutorial's arrow from [param start] to [param point] on [param canvas] (also used
## by FirstSight to show what its hint is about).
## The visible pointer and pulsing target in viewport pixels. Short boxes follow the line
## so a diagonal pointer leaves space on both sides.
static func pointer_areas(transform: Transform2D, start: Vector2, to: Vector2) -> Array[Rect2]:
	var from := transform * start
	var scale := transform.get_scale().abs().length() / sqrt(2.0)
	var steps := maxi(1, ceili(from.distance_to(to) / 32.0))
	var areas: Array[Rect2] = []
	for index in steps:
		var a := from.lerp(to, index / float(steps))
		var b := from.lerp(to, (index + 1) / float(steps))
		areas.append(Rect2(a.min(b), (a - b).abs()).grow(4.0 * scale))
	var radius := Vector2.ONE * 27.0 * scale
	areas.append(Rect2(to - radius, radius * 2.0))
	return areas


static func draw_pointer(canvas: CanvasItem, start: Vector2, point: Vector2, pulse: float) -> void:
	var gold := Color("f2c94c")
	var direction := (point - start).normalized()
	var tip := point - direction * 22.0
	canvas.draw_line(start, tip, Color(0, 0, 0, 0.5), 6.0)
	canvas.draw_line(start, tip, gold, 3.0)
	var side := direction.orthogonal() * 9.0
	canvas.draw_colored_polygon(
		PackedVector2Array([tip + direction * 14.0, tip + side, tip - side]), gold
	)
	var radius := 18.0 + 5.0 * sin(pulse * 5.0)
	canvas.draw_arc(point, radius, 0.0, TAU, 32, gold, 3.0)


func _next() -> void:
	step += 1
	_skip_unused()
	if not done:
		_show()


## Skips the steps this battle has nothing for (walls in an open field, a hero nobody has) and
## the morning's steps once the battle runs.
func _skip_unused() -> void:
	while step < STEPS.size() and not _applies(STEPS[step]):
		step += 1
	if step >= STEPS.size():
		finish()


func _applies(entry: Dictionary) -> bool:
	var need := str(entry["need"])
	if not need.is_empty() and not DataConvert.to_bool(_facts.get(need), true):
		return false
	return not (entry["stage"] == Stage.MORNING and _stage == Stage.BATTLE)


func _show() -> void:
	if step < STEPS.size():
		_count.text = tr("Tutorial %d/%d") % [step + 1, STEPS.size()]
		_text.text = tr(str(STEPS[step]["text"]))


func pointer_reservations() -> Array[Rect2]:
	if target.x < 0.0 or not _panel.is_visible_in_tree():
		return []
	var start := _panel.position + Vector2(_panel.size.x * 0.5, _panel.size.y)
	return pointer_areas(get_global_transform_with_canvas(), start, target)


func _draw() -> void:
	if target.x < 0.0:
		return
	var point := get_global_transform_with_canvas().affine_inverse() * target
	var start := _panel.position + Vector2(_panel.size.x * 0.5, _panel.size.y)
	draw_pointer(self, start, point, _pulse)
