class_name StrategicBaseState
extends RefCounted
## One building's strategic training state. The enclosing signed checkpoint owns both
## this history and its matching treasury spend; this class never touches either disk or money.

const VERSION := 1
const MAX_HISTORY := 256
const MAX_DAY := StoryCampaignState.MAX_DAY
const ROW_SIZE := 12

var _serial: int
var _active: Dictionary = {}
var _history: Array[Dictionary] = []


static func start() -> StrategicBaseState:
	return StrategicBaseState.new()


func serial() -> int:
	return _serial


func next_id() -> String:
	return "base_%d" % (_serial + 1)


func active() -> Dictionary:
	return _active.duplicate(true)


func history() -> Array[Dictionary]:
	return _history.duplicate(true)


func write() -> Dictionary:
	return {"v": VERSION, "serial": _serial, "active": active(), "history": history()}


static func read(raw: Variant) -> StrategicBaseState:
	if not raw is Dictionary:
		return null
	var wire: Dictionary = raw
	if (
		wire.size() != 4
		or _integer(wire.get("v")) != VERSION
		or not wire.get("active") is Dictionary
		or not wire.get("history") is Array
	):
		return null
	var serial_value := _integer(wire.get("serial"))
	var active_row: Dictionary = wire["active"]
	var history_rows: Array = wire["history"]
	if (
		serial_value < 0
		or serial_value > MAX_HISTORY
		or serial_value != history_rows.size() + int(not active_row.is_empty())
	):
		return null
	var state := start()
	state._serial = serial_value
	var last_day := 1
	for i in history_rows.size():
		var row := _read_row(history_rows[i], i + 1, last_day, true)
		if row.is_empty():
			return null
		state._history.append(row)
		last_day = DataConvert.to_int(row["completed"])
	if not active_row.is_empty():
		state._active = _read_row(active_row, serial_value, last_day, false)
		if state._active.is_empty() or state._active["action"] != "train":
			return null
	return state


static func _read_row(raw: Variant, serial_value: int, last_day: int, terminal: bool) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var row: Dictionary = raw
	if (
		row.size() != ROW_SIZE + int(terminal)
		or row.get("id") != "base_%d" % serial_value
		or not row.get("action") in ["train", "recruit"]
		or not _id(row.get("army"))
		or not _id(row.get("node"))
		or not _id(row.get("to"))
	):
		return {}
	var started := _integer(row.get("started"))
	var due := _integer(row.get("due"))
	var squad := _integer(row.get("squad"))
	var gold := _integer(row.get("gold"))
	var equipment := _integer(row.get("equipment"))
	var men := _integer(row.get("men"))
	if (
		started < last_day
		or due < started
		or due > MAX_DAY
		or squad < 1
		or squad > StrategicArmyRoster.MAX_ID
		or gold < 1
		or gold > StrategicTreasuryWire.MAX_BALANCE
		or equipment < 0
		or equipment > StrategicTreasuryWire.MAX_BALANCE
		or men < 1
		or men > StrategicArmyRoster.MAX_COUNT
		or (terminal and _integer(row.get("completed")) != due)
	):
		return {}
	var train: bool = row["action"] == "train"
	if train:
		if not _id(row.get("from")) or row["from"] == row["to"] or due == started or equipment == 0:
			return {}
	elif row.get("from") != "" or due != started or equipment != 0 or not terminal:
		return {}
	var normalized := {
		"id": row["id"],
		"action": row["action"],
		"army": row["army"],
		"squad": squad,
		"node": row["node"],
		"started": started,
		"due": due,
		"from": row["from"],
		"to": row["to"],
		"gold": gold,
		"equipment": equipment,
		"men": men,
	}
	if terminal:
		normalized["completed"] = due
	return normalized


func begin_training(row: Dictionary) -> StrategicBaseState:
	if not _active.is_empty() or _serial >= MAX_HISTORY:
		return null
	var candidate := write()
	candidate["serial"] = _serial + 1
	candidate["active"] = row.duplicate(true)
	return read(candidate)


func complete_training(day: int) -> StrategicBaseState:
	if _active.is_empty() or day < DataConvert.to_int(_active["due"]) or day > MAX_DAY:
		return null
	var candidate := write()
	var row := active()
	row["completed"] = row["due"]
	(candidate["history"] as Array).append(row)
	candidate["active"] = {}
	return read(candidate)


func record_recruit(row: Dictionary) -> StrategicBaseState:
	if not _active.is_empty() or _serial >= MAX_HISTORY or row.get("action") != "recruit":
		return null
	var candidate := write()
	var terminal := row.duplicate(true)
	terminal["completed"] = terminal.get("due")
	(candidate["history"] as Array).append(terminal)
	candidate["serial"] = _serial + 1
	return read(candidate)


static func _integer(raw: Variant) -> int:
	return StrategicTreasuryWire.number(raw)


static func _id(raw: Variant) -> bool:
	return StrategicTreasuryWire.id(raw)
