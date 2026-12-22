class_name SquadGroupLayout
extends RefCounted
## Bounded, UI-only roster grouping. Keyboard assignments can overlap; a drag moves a squad.

const COUNT: int = 10
const MAX_ITEMS: int = 1024

var groups: Dictionary[int, PackedInt32Array] = {}
var order := PackedInt32Array()
var revision: int = 0


func members(slot: int) -> PackedInt32Array:
	return groups.get(slot, PackedInt32Array())


func group_of(id: int) -> int:
	for slot in range(1, COUNT + 1):
		if id in members(slot):
			return slot
	return 0


func set_group(slot: int, ids: PackedInt32Array) -> void:
	if slot <= 0 or slot > COUNT:
		return
	var cleaned := _read_ids(Array(ids))
	if members(slot) == cleaned:
		return
	if cleaned.is_empty():
		groups.erase(slot)
	else:
		groups[slot] = cleaned
	revision += 1


func move(id: int, slot: int) -> void:
	if id <= 0 or slot < 0 or slot > COUNT:
		return
	for previous in range(1, COUNT + 1):
		if previous == slot:
			continue
		var old := members(previous).duplicate()
		if id in old:
			old.remove_at(old.find(id))
			set_group(previous, old)
	if slot > 0:
		var next := members(slot).duplicate()
		if not id in next:
			next.append(id)
			set_group(slot, next)


func combine(from_id: int, to_id: int) -> bool:
	if from_id == to_id or from_id <= 0 or to_id <= 0:
		return false
	var slot := group_of(to_id)
	if slot == 0:
		for possible in range(1, COUNT + 1):
			if members(possible).is_empty():
				slot = possible
				break
		if slot == 0:
			return false
		move(to_id, slot)
	if from_id in members(slot) and group_of(from_id) == slot and from_id in order:
		order.remove_at(order.find(from_id))
		var at := order.find(to_id)
		order.insert(at if at >= 0 else order.size(), from_id)
		revision += 1
	else:
		move(from_id, slot)
	return true


func keep(ids: PackedInt32Array) -> void:
	var valid := _identity(ids)
	order = _remap_ids(order, valid)
	for slot in range(1, COUNT + 1):
		var current := members(slot)
		var kept := _remap_ids(current, valid)
		if current != kept:
			revision += 1
		if kept.is_empty():
			groups.erase(slot)
		else:
			groups[slot] = kept


func translated(mapping: Dictionary[int, int]) -> SquadGroupLayout:
	var out := SquadGroupLayout.new()
	out.order = _remap_ids(order, mapping)
	for slot in range(1, COUNT + 1):
		out.set_group(slot, _remap_ids(members(slot), mapping))
	return out


func remember(ids: PackedInt32Array) -> void:
	keep(ids)
	for id: int in ids:
		if not id in order:
			order.append(id)


## Updating a live formation must not erase a wounded or temporarily absent squad.
func absorb_live(live: SquadGroupLayout, roster_to_battle: Dictionary[int, int]) -> void:
	var inverse: Dictionary[int, int] = {}
	for id: int in roster_to_battle:
		inverse[roster_to_battle[id]] = id
		move(id, 0)
	var update := live.translated(inverse)
	for slot in range(1, COUNT + 1):
		set_group(slot, members(slot) + update.members(slot))
	var recent := update.order.duplicate()
	for id: int in order:
		if not id in recent:
			recent.append(id)
	order = recent


func to_dict() -> Dictionary:
	var rows: Array[Array] = []
	for slot in range(1, COUNT + 1):
		rows.append(Array(members(slot)))
	return {"slots": rows, "order": Array(order)}


static func read(raw: Variant) -> SquadGroupLayout:
	var out := SquadGroupLayout.new()
	if not raw is Dictionary:
		return out
	var data: Dictionary = raw
	var rows: Variant = data.get("slots")
	if rows is Array:
		var source: Array = rows
		for index in mini(COUNT, source.size()):
			out.set_group(index + 1, _read_ids(source[index]))
	out.order = _read_ids(data.get("order"))
	return out


static func _read_ids(raw: Variant) -> PackedInt32Array:
	var result := PackedInt32Array()
	if not raw is Array:
		return result
	var rows: Array = raw
	for index in mini(MAX_ITEMS, rows.size()):
		var id := DataConvert.to_int(rows[index])
		if id > 0 and id <= 2147483647 and not id in result:
			result.append(id)
	return result


static func _identity(ids: PackedInt32Array) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for id: int in ids:
		result[id] = id
	return result


static func _remap_ids(ids: PackedInt32Array, mapping: Dictionary[int, int]) -> PackedInt32Array:
	var result := PackedInt32Array()
	for id: int in ids:
		var translated_id: int = mapping.get(id, 0)
		if translated_id > 0 and not translated_id in result:
			result.append(translated_id)
	return result
