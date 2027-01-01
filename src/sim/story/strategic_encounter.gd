class_name StrategicEncounter
extends RefCounted
## Continuous contacts on an integer-minute road graph. A position is a node or a point
## on an edge, never a crossing drawn on the artwork. Both directions on one road have the
## same authored travel duration. Contacts are exact in half-minutes; the calendar commits
## at the first whole minute at or after contact.


static func first(
	map: StrategicRoadMap,
	armies: Dictionary[String, StrategicMarch],
	player: String,
	enemies: PackedStringArray,
	suppressed: PackedStringArray,
	horizon: int
) -> Dictionary:
	if horizon < 0 or not armies.has(player):
		return {}
	var own := _legs(map, armies[player], horizon)
	var result := {}
	for id: String in enemies:
		if not armies.has(id):
			continue
		var other := _legs(map, armies[id], horizon)
		var contact := _first_pair(own, other, id in suppressed, horizon)
		if contact.is_empty():
			continue
		var time := DataConvert.to_int(contact["at_half"])
		if result.is_empty() or time < DataConvert.to_int(result["at_half"]):
			contact["enemy"] = id
			result = contact
		elif time == DataConvert.to_int(result["at_half"]) and id < str(result["enemy"]):
			contact["enemy"] = id
			result = contact
	return result


## The last leg may be a point at the end of the clock budget. Include both sides
## of a waypoint so an arrival and a departure at the same instant can meet.
static func _legs(map: StrategicRoadMap, march: StrategicMarch, horizon: int) -> Array[Dictionary]:
	var raw := march.write()
	var from := str(raw["node"])
	var begin := -DataConvert.to_int(raw["elapsed"])
	var result: Array[Dictionary] = []
	for next: String in PackedStringArray(raw["route"] as Array):
		var end := begin + map.road_minutes(from, next)
		result.append({"from": from, "to": next, "begin": begin, "end": end})
		if end > horizon:
			return result
		from = next
		begin = end
	result.append({"from": from, "to": from, "begin": begin, "end": horizon})
	return result


static func _first_pair(
	ours: Array[Dictionary], theirs: Array[Dictionary], suppressed: bool, horizon: int
) -> Dictionary:
	var i := 0
	var j := 0
	var ignored_until := 0 if suppressed else -1
	while i < ours.size() and j < theirs.size():
		var a := ours[i]
		var b := theirs[j]
		var end_a := DataConvert.to_int(a["end"])
		var end_b := DataConvert.to_int(b["end"])
		var lo := maxi(0, maxi(DataConvert.to_int(a["begin"]), DataConvert.to_int(b["begin"])))
		var hi := mini(horizon, mini(end_a, end_b))
		if lo <= hi:
			var contact := _contact(a, b, lo, hi)
			if not contact.is_empty():
				var time := DataConvert.to_int(contact["at_half"])
				if time > ignored_until:
					contact.erase("through_half")
					return contact
				ignored_until = maxi(ignored_until, DataConvert.to_int(contact["through_half"]))
		if end_a <= end_b:
			i += 1
		if end_b <= end_a:
			j += 1
	return {}


static func _contact(a: Dictionary, b: Dictionary, lo: int, hi: int) -> Dictionary:
	var a_from := str(a["from"])
	var a_to := str(a["to"])
	var a_begin := DataConvert.to_int(a["begin"])
	var a_end := DataConvert.to_int(a["end"])
	var b_begin := DataConvert.to_int(b["begin"])
	var at_lo := _node_at(a, lo)
	var shared_lo := not at_lo.is_empty() and at_lo == _node_at(b, lo)
	var idle := a_from == a_to and str(b["from"]) == str(b["to"])
	if a_from == b["from"] and a_to == b["to"] and (idle or a_begin == b_begin):
		return _row(lo * 2, hi * 2, at_lo if shared_lo else "", a_from, a_to)
	if shared_lo:
		return _row(lo * 2, lo * 2, at_lo, "", "")
	if a_from != a_to and a_from == b["to"] and a_to == b["from"]:
		# A coordinate t-a_start equals its opponent's road_length-(t-b_start).
		var cross := a_end + b_begin
		# The caller's frame boundary is closed. Only the actual road endpoints
		# are open here, because endpoint meetings are node contacts instead.
		if (
			cross >= lo * 2
			and cross <= hi * 2
			and cross > maxi(a_begin, b_begin) * 2
			and cross < mini(a_end, DataConvert.to_int(b["end"])) * 2
		):
			return _row(cross, cross, "", a_from, a_to)
	var at_hi := _node_at(a, hi)
	if not at_hi.is_empty() and at_hi == _node_at(b, hi):
		return _row(hi * 2, hi * 2, at_hi, "", "")
	return {}


static func _node_at(leg: Dictionary, minute: int) -> String:
	if leg["from"] == leg["to"] or minute == DataConvert.to_int(leg["begin"]):
		return str(leg["from"])
	if minute == DataConvert.to_int(leg["end"]):
		return str(leg["to"])
	return ""


static func _row(at: int, through: int, node: String, from: String, to: String) -> Dictionary:
	return {
		"at_half": at,
		"through_half": through,
		"node": node,
		"from": from if node.is_empty() else "",
		"to": to if node.is_empty() else "",
	}
