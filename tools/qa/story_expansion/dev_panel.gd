extends PanelContainer
## Manually launched developer preview. This panel projects model state and queues actions.

const Run = preload("res://tools/qa/story_expansion/dev_run.gd")
const ACTORS: Array[String] = ["dispatch_officer", "other_officer"]

var run := Run.new()
var _actor: String = ACTORS[0]
var _nodes: Dictionary[String, Label] = {}
var _marches: Dictionary[String, Label] = {}
var _choices := VBoxContainer.new()
var _grid := GridContainer.new()
var _clock := Label.new()
var _road_notes := Label.new()
var _preview := Label.new()
var _npc_log := Label.new()
var _readout := Label.new()
var _knowledge := Label.new()
var _problem := Label.new()
var _actor_picker := OptionButton.new()
var _start: Button
var _launch: Button
var _move: Button
var _step: Button
var _play: Button
var _week: Button
var _auto: bool


func _ready() -> void:
	set_process(false)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(scroll)
	var margins := MarginContainer.new()
	margins.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "top", "right", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 12)
	scroll.add_child(margins)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	margins.add_child(body)
	var title := Label.new()
	title.text = "Story extension · developer fixture (not canon)"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 22)
	body.add_child(title)
	_add_text(body, _clock)
	_add_text(body, _road_notes)
	_add_text(body, _preview)
	_grid.columns = 2
	body.add_child(_grid)
	for army: String in [Run.GUARDS, Run.SCOUTS]:
		var label := Label.new()
		_add_text(body, label)
		_marches[army] = label
	_add_text(body, _npc_log)
	_add_text(body, _readout)
	_build_actions(body)
	var actors := HFlowContainer.new()
	body.add_child(actors)
	_actor_picker.name = "ActorView"
	_actor_picker.custom_minimum_size.y = 48
	_actor_picker.accessibility_name = "Character viewpoint"
	for actor in ACTORS:
		_actor_picker.add_item(_caption(actor))
	_actor_picker.item_selected.connect(_change_actor)
	actors.add_child(_actor_picker)
	_button(actors, "Reset fixture", "ResetFixture", _reset)
	_add_text(body, _knowledge)
	body.add_child(_choices)
	_add_text(body, _problem)
	_problem.add_theme_color_override("font_color", Color("d58e78"))
	resized.connect(_resize)
	_reset()


func _build_actions(body: VBoxContainer) -> void:
	var actions := HFlowContainer.new()
	body.add_child(actions)
	_start = _button(actions, "Begin week", "BeginWeek", func() -> void: _perform(run.begin_week))
	_launch = _button(
		actions, "Launch C++ defense", "LaunchDefense", func() -> void: _perform(run.launch_defense)
	)
	_move = _button(
		actions, "Order squad into yard", "OrderMove", func() -> void: _perform(run.order_to_yard)
	)
	_step = _button(
		actions, "+100 native ticks", "StepDefense", func() -> void: _perform(run.step_defense)
	)
	_play = _button(actions, "Play defense", "PlayDefense", _toggle_play)
	_week = _button(
		actions, "Continue week", "ContinueWeek", func() -> void: _perform(run.continue_week)
	)


func _reset() -> void:
	_auto = false
	set_process(false)
	run = Run.new()
	run.load_fixture()
	_actor = ACTORS[0]
	_actor_picker.select(0)
	_rebuild_map()
	_resize()
	_refresh()


func _rebuild_map() -> void:
	_nodes.clear()
	_clear(_grid)
	var names: Array = run.map.get("nodes", [])
	for value: Variant in names:
		var node := str(value)
		var label := Label.new()
		label.name = "Node_" + node
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_color_override("font_color", Color("e9c47c"))
		_add_text(_grid, label)
		_nodes[node] = label
	var roads: Array = run.map.get("roads", [])
	var notes := PackedStringArray()
	for value: Variant in roads:
		var row: Dictionary = value
		notes.append(
			"%s ↔ %s · %d min" % [_caption(str(row["a"])), _caption(str(row["b"])), row["minutes"]]
		)
	_road_notes.text = "Roads: " + " | ".join(notes)


func _change_actor(index: int) -> void:
	if index < 0 or index >= ACTORS.size():
		return
	_actor = ACTORS[index]
	_refresh()


func _perform(action: Callable) -> void:
	action.call()
	_refresh()


func _toggle_play() -> void:
	_auto = not _auto and run.stage() == Run.Stage.BATTLE
	set_process(_auto)
	_refresh()


func _process(_delta: float) -> void:
	# One bounded authoritative battle step per frame, never a synchronous bulk loop.
	if not _auto or not run.step_defense() or run.stage() != Run.Stage.BATTLE:
		_auto = false
		set_process(false)
	_refresh()


func _refresh() -> void:
	var stage := run.stage()
	var fighting := stage == Run.Stage.BATTLE
	_start.disabled = stage != Run.Stage.HOME
	_launch.disabled = stage != Run.Stage.ROUTE_REPORT or not run.can_launch_native()
	_move.disabled = not fighting
	_step.disabled = not fighting or _auto
	_play.disabled = not fighting
	_play.text = "Pause defense" if _auto else "Play defense"
	_week.disabled = stage != Run.Stage.AFTERMATH
	_problem.text = run.problem
	_problem.visible = not run.problem.is_empty()
	_clock.text = (
		"Day %d · Week %d · %d elapsed min" % [run.turn.day(), run.turn.week(), run.turn.minute()]
		if run.turn != null
		else "No strategic turn"
	)
	_refresh_positions()
	_refresh_preview()
	_refresh_battle(stage)
	_refresh_choices()


func _refresh_positions() -> void:
	if run.turn == null:
		return
	var orders := run.turn.order_receipts()
	_npc_log.text = "No scheduled order resolved."
	if not orders.is_empty():
		var order := orders.back() as Dictionary
		_npc_log.text = (
			"NPC order · %s · %s at minute %d"
			% [
				_caption(str(order["id"])),
				str(order["status"]),
				order["minute"],
			]
		)
	var occupants: Dictionary[String, PackedStringArray] = {}
	for army: String in _marches:
		var position := run.turn.position(army)
		var row := _marches[army]
		if position.has("node"):
			var node := str(position["node"])
			var here: PackedStringArray = occupants.get(node, PackedStringArray())
			here.append(_caption(army))
			occupants[node] = here
			row.text = "%s · at %s" % [_caption(army), _caption(node)]
		elif position.has("from"):
			row.text = (
				"%s · %s → %s · %d / %d min"
				% [
					_caption(army),
					_caption(str(position["from"])),
					_caption(str(position["to"])),
					position["elapsed"],
					position["duration"],
				]
			)
	for node: String in _nodes:
		var here: PackedStringArray = occupants.get(node, PackedStringArray())
		_nodes[node].text = (
			"%s\n%s" % [_caption(node), " · ".join(here) if not here.is_empty() else "—"]
		)


func _refresh_preview() -> void:
	var lines := PackedStringArray()
	for row: Dictionary in run.preview_routes():
		var army := _caption(str(row["army"]))
		var detail: Dictionary = row["preview"]
		if detail.is_empty():
			lines.append("%s · no permitted route" % army)
			continue
		var names := PackedStringArray()
		for node: String in detail["route"]:
			names.append(_caption(node))
		lines.append("%s preview · %s · %d min" % [army, " → ".join(names), detail["minutes"]])
	_preview.visible = not lines.is_empty()
	_preview.text = "\n".join(lines)


func _refresh_battle(stage: Run.Stage) -> void:
	match stage:
		Run.Stage.ROUTE_REPORT:
			_readout.text = (
				"Week paused for %s. %s"
				% [
					run.pending_id(),
					(
						"Read the report or launch the native defense."
						if run.can_launch_native()
						else "The C++ owner is unavailable in this build."
					),
				]
			)
		Run.Stage.BATTLE:
			_readout.text = "Real C++ defense · native tick %d" % run.battle_tick()
		Run.Stage.AFTERMATH, Run.Stage.WEEK_DONE:
			var receipt := run.receipt
			_readout.text = (
				"Native receipt · %s · %d ticks · %s"
				% [
					receipt.ending.capitalize(),
					receipt.ticks,
					receipt.request.operation_id,
				]
			)
			var evidence := receipt.evidence
			if evidence != null:
				_readout.text += (
					"\nTactical party: %d alive, %d escaped, %d lost"
					% [
						evidence.alive,
						evidence.escaped,
						evidence.lost,
					]
				)

		_:
			_readout.text = "No live defense. This preview does not modify campaign saves."


func _refresh_choices() -> void:
	_clear(_choices)
	var known := run.story.knows(_actor, "route_report")
	_knowledge.text = (
		"%s · %s"
		% [
			_caption(_actor),
			"Confirmed route report" if known else "No confirmed route report",
		]
	)
	for memory: Dictionary in run.story.memories_of(_actor):
		_knowledge.text += (
			"\nMemory · %s · day %d · %s"
			% [
				_caption(str(memory["tag"])),
				memory["day"],
				_caption(str(memory["context"])),
			]
		)
	if _actor == ACTORS[0] and run.story.choice_for("follow_up") == "open_followup":
		_knowledge.text += "\nFollow-up accepted."
	var offers := run.offers(_actor)
	var presented := PackedStringArray()
	var locale := TranslationServer.get_locale()
	for offer: Dictionary in offers:
		var key := str(offer["event"])
		var choice := str(offer["choice"])
		var title := run.presentation_copy(str(offer["title_key"]), locale)
		var body := run.presentation_copy(str(offer["body_key"]), locale)
		var label := run.presentation_copy(str(offer["label_key"]), locale)
		if not title.is_empty() and key not in presented:
			var note := Label.new()
			note.name = "Offer_" + key
			note.text = "%s\n%s" % [title, body]
			_add_text(_choices, note)
			presented.append(key)
		var caption := label if not label.is_empty() else _caption(choice)
		_button(_choices, caption, key + "_" + choice, _choose.bind(_actor, key, choice))
	if offers.is_empty():
		var empty := Label.new()
		empty.text = "No story choices for this viewpoint now."
		_add_text(_choices, empty)


func _choose(actor: String, event: String, choice: String) -> void:
	if actor == _actor:
		run.choose(actor, event, choice)
		_refresh()


func _resize() -> void:
	_grid.columns = 4 if size.x >= 850.0 else 2


static func _button(parent: Container, title: String, key: String, action: Callable) -> Button:
	var button := Button.new()
	button.name = key
	button.text = title
	button.custom_minimum_size.y = 48
	button.pressed.connect(action)
	parent.add_child(button)
	return button


static func _add_text(parent: Container, label: Label) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)


static func _clear(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


static func _caption(key: String) -> String:
	return key.trim_prefix("qa_").replace("_", " ").capitalize()
