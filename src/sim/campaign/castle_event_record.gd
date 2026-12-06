class_name CastleEventRecord
extends RefCounted
## Epochs survive checkpoint saves; live state is reconstructed by deterministic replay.

const KEY: String = "castle_events"
const MAX_TRACKED: int = 128

var cavalry_day: int = 0
var gold_day: int = 0
var guard_used: bool = false
var breaches: PackedInt32Array
var hit_towers: PackedInt32Array


func active() -> bool:
	return (
		cavalry_day != 0
		or gold_day != 0
		or guard_used
		or not breaches.is_empty()
		or not hit_towers.is_empty()
	)


func write() -> Dictionary:
	return {
		"cavalry_day": cavalry_day,
		"gold_day": gold_day,
		"guard_used": guard_used,
		"breaches": Array(breaches),
		"hit_towers": Array(hit_towers),
	}


static func store(state: CampaignState, data: Dictionary) -> void:
	if state.castle_event_record.active():
		data[KEY] = state.castle_event_record.write()


static func restore(state: CampaignState, data: Dictionary) -> bool:
	var record := read(data.get(KEY, {}), state.day)
	if record == null:
		return false
	state.castle_event_record = record
	return true


static func read(raw: Variant, today: int) -> CastleEventRecord:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	var cavalry := SquadCommand.read_int(row.get("cavalry_day", 0))
	var treasury := SquadCommand.read_int(row.get("gold_day", 0))
	var guard: Variant = row.get("guard_used", false)
	if cavalry < 0 or cavalry > today or treasury < 0 or treasury > today or not guard is bool:
		return null
	var breaches_raw: Variant = row.get("breaches", [])
	var losses_raw: Variant = row.get("hit_towers", [])
	if not _ids_valid(breaches_raw, 0, 512) or not _ids_valid(losses_raw, -10000, 30000):
		return null
	var record := CastleEventRecord.new()
	record.cavalry_day = cavalry
	record.gold_day = treasury
	record.guard_used = DataConvert.to_bool(guard)
	for value: Variant in breaches_raw as Array:
		record.breaches.append(SquadCommand.read_int(value))
	for value: Variant in losses_raw as Array:
		record.hit_towers.append(SquadCommand.read_int(value))
	return record


static func _ids_valid(raw: Variant, low: int, high: int) -> bool:
	if not raw is Array:
		return false
	var ids: Array = raw
	if ids.size() > MAX_TRACKED:
		return false
	var seen: Dictionary[int, bool] = {}
	for value: Variant in ids:
		var id := SquadCommand.read_int(value, low - 1)
		if id < low or id > high or seen.has(id):
			return false
		seen[id] = true
	return true
