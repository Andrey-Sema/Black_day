class_name GameDB
extends RefCounted
## Read-only registry of every loaded definition. Built once at startup and passed
## explicitly to whoever needs it (no global state, easy to build in tests).

const UNITS_PATH: String = "res://data/units.csv"

var units: Dictionary[StringName, UnitDef] = {}


static func load_default(tick_rate: int) -> GameDB:
	var result := DataLoader.load_units_file(UNITS_PATH, tick_rate)
	for message in result.errors:
		push_error(message)
	assert(result.errors.is_empty(), "game data has errors, see log")
	var db := GameDB.new()
	db.units = result.defs
	return db


func get_unit(id: StringName) -> UnitDef:
	assert(units.has(id), "unknown unit id '%s'" % id)
	return units[id]
