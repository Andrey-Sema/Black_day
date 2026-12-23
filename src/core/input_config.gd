class_name InputConfig
extends RefCounted
## Stores sandbox bindings as validated key and button descriptors in a ConfigFile.

const PATH: String = "user://input.cfg"
const SECTION: String = "bindings"
const ACTIONS: Dictionary[StringName, String] = {
	&"select": "Select",
	&"order": "Issue order",
	&"add_to_selection": "Extend selection / queue order",
	&"group_assign": "Save group modifier",
	&"group_1": "Group 1",
	&"group_2": "Group 2",
	&"group_3": "Group 3",
	&"group_4": "Group 4",
	&"group_5": "Group 5",
	&"group_6": "Group 6",
	&"group_7": "Group 7",
	&"group_8": "Group 8",
	&"group_9": "Group 9",
	&"group_10": "Group 10",
	&"pause": "Pause",
	&"speed_1": "Normal speed",
	&"speed_2": "Double speed",
	&"speed_3": "Triple speed",
	&"pan_up": "Pan up",
	&"pan_down": "Pan down",
	&"pan_left": "Pan left",
	&"pan_right": "Pan right",
	&"zoom_in": "Zoom in",
	&"zoom_out": "Zoom out",
	&"focus_selection": "Center on selection",
	&"side_north": "Squads of the northern wall",
	&"side_east": "Squads of the eastern wall",
	&"side_south": "Squads of the southern wall",
	&"side_west": "Squads of the western wall",
	&"formation_line": "Line",
	&"formation_column": "Column",
	&"formation_wedge": "Wedge",
	&"formation_square": "Square",
	&"formation_tight": "Tight ranks",
	&"formation_loose": "Loose ranks",
	&"formation_turtle": "Turtle",
	&"stance_aggressive": "Aggressive",
	&"stance_defensive": "Defensive",
	&"stance_hold": "Hold ground",
	&"fire_at_will": "Fire at will",
	&"fire_volley": "Volley",
	&"fire_hold_fire": "Hold fire",
	&"attack_move": "Attack move",
	&"retreat": "Retreat",
	&"sortie": "Sortie",
	&"set_rally_point": "Set rally point",
	&"restart_battle": "Restart",
	&"switch_battlefield": "Switch battlefield",
	&"toggle_debug": "Toggle debug",
	&"bug_report": "Save report",
	&"open_bindings": "Key bindings",
	&"open_guide": "Field guide",
	&"tab_previous": "Previous command tab",
	&"tab_next": "Next command tab",
}
const MOUSE_ACTIONS: Array[StringName] = [&"select", &"order", &"zoom_in", &"zoom_out"]

var _path: String
var _defaults: Dictionary[StringName, Array] = {}
var _overrides: Dictionary[StringName, InputEvent] = {}


func _init(path: String = PATH) -> void:
	_path = path
	for action: StringName in ACTIONS:
		var definition: Dictionary = ProjectSettings.get_setting("input/" + String(action))
		var events: Array = definition["events"]
		_defaults[action] = events


## Empty string on success. Defaults apply to the entire map if the file is invalid.
func load_bindings() -> String:
	var config := ConfigFile.new()
	var status := config.load(_path)
	var candidate: Dictionary[StringName, InputEvent] = {}
	var problem := ""
	if status != OK and status != ERR_FILE_NOT_FOUND:
		problem = "Cannot read %s (%s)" % [_path, error_string(status)]
	elif status == OK:
		problem = _read(config, candidate)
	if not problem.is_empty():
		candidate.clear()
	_overrides = candidate
	_apply()
	return problem


func rebind(action: StringName, captured: InputEvent) -> String:
	if not ACTIONS.has(action):
		return "Unknown action"
	var event := _normalized(captured)
	if event == null or not _allowed(action, event):
		return "Choose a keyboard key for this action."
	var candidate := _overrides.duplicate()
	candidate[action] = event
	var problem := _conflict(candidate)
	return _save(candidate) if problem.is_empty() else problem


func reset() -> String:
	return _save({})


## Exact chords take precedence over bindings used with a held order/group modifier.
static func action_pressed(event: InputEvent) -> StringName:
	for exact: bool in [true, false]:
		for action: StringName in ACTIONS:
			if event.is_action_pressed(action, false, exact):
				return action
	return &""


static func shortcut(action: StringName) -> String:
	var labels := PackedStringArray()
	for event in InputMap.action_get_events(action):
		labels.append(event.as_text().trim_suffix(" (Physical)").trim_suffix(" - Physical"))
	return " / ".join(labels)


func _read(config: ConfigFile, candidate: Dictionary[StringName, InputEvent]) -> String:
	for section in config.get_sections():
		if section != SECTION:
			return "Unknown input configuration section"
	if not config.has_section(SECTION):
		return ""
	for name in config.get_section_keys(SECTION):
		var action := StringName(name)
		var event := _decode(config.get_value(SECTION, name))
		if not ACTIONS.has(action) or event == null or not _allowed(action, event):
			return "Invalid binding for '%s'" % name
		candidate[action] = event
	return _conflict(candidate)


func _save(candidate: Dictionary[StringName, InputEvent]) -> String:
	var config := ConfigFile.new()
	for action: StringName in candidate:
		config.set_value(SECTION, String(action), _encode(candidate[action]))
	var temporary := _path + ".tmp"
	var status := config.save(temporary)
	if status == OK:
		status = DirAccess.rename_absolute(temporary, _path)
	if status != OK:
		return "Cannot save bindings (%s)" % error_string(status)
	_overrides = candidate
	_apply()
	return ""


func _apply() -> void:
	for action: StringName in ACTIONS:
		InputMap.action_erase_events(action)
		for event: InputEvent in _bindings(action, _overrides):
			InputMap.action_add_event(action, event)


func _bindings(action: StringName, overrides: Dictionary[StringName, InputEvent]) -> Array:
	return [overrides[action]] if overrides.has(action) else _defaults[action]


func _conflict(candidate: Dictionary[StringName, InputEvent]) -> String:
	for action: StringName in candidate:
		for other: StringName in ACTIONS:
			if action == other:
				continue
			for existing: InputEvent in _bindings(other, candidate):
				if candidate[action].is_match(existing, true):
					return "Already assigned to %s" % ACTIONS[other]
	return ""


static func _allowed(action: StringName, event: InputEvent) -> bool:
	return event is InputEventKey or (event is InputEventMouseButton and action in MOUSE_ACTIONS)


static func _normalized(event: InputEvent) -> InputEvent:
	if event is InputEventKey:
		var key := event as InputEventKey
		var normalized := InputEventKey.new()
		normalized.physical_keycode = (
			key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		)
		normalized.alt_pressed = key.alt_pressed and normalized.physical_keycode != KEY_ALT
		normalized.ctrl_pressed = key.ctrl_pressed and normalized.physical_keycode != KEY_CTRL
		normalized.shift_pressed = key.shift_pressed and normalized.physical_keycode != KEY_SHIFT
		normalized.meta_pressed = key.meta_pressed and normalized.physical_keycode != KEY_META
		return normalized if normalized.physical_keycode != KEY_NONE else null
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		var button := InputEventMouseButton.new()
		button.button_index = mouse.button_index
		return button if button.button_index > MOUSE_BUTTON_NONE else null
	return null


static func _encode(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var key := event as InputEventKey
		return {
			"key": key.physical_keycode,
			"alt": key.alt_pressed,
			"ctrl": key.ctrl_pressed,
			"shift": key.shift_pressed,
			"meta": key.meta_pressed,
		}
	var mouse := event as InputEventMouseButton
	return {"button": mouse.button_index}


static func _decode(raw: Variant) -> InputEvent:
	if not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if data.has("key") and data["key"] is int:
		var key := InputEventKey.new()
		var code: int = data["key"]
		if code <= 0 or code > KEY_UNKNOWN:
			return null
		for modifier: String in ["alt", "ctrl", "shift", "meta"]:
			if not data.get(modifier, false) is bool:
				return null
		key.physical_keycode = code as Key
		key.alt_pressed = DataConvert.to_bool(data.get("alt"))
		key.ctrl_pressed = DataConvert.to_bool(data.get("ctrl"))
		key.shift_pressed = DataConvert.to_bool(data.get("shift"))
		key.meta_pressed = DataConvert.to_bool(data.get("meta"))
		return key
	if data.has("button") and data["button"] is int:
		var code: int = data["button"]
		if code > MOUSE_BUTTON_NONE and code <= MOUSE_BUTTON_XBUTTON2:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = code as MouseButton
			return mouse
	return null
