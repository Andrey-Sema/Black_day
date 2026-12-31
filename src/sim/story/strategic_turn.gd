# gdlint: disable=max-file-lines
class_name StrategicTurn
extends RefCounted
## Isolated strategic travel/turn cursor. The caller supplies explicit player/NPC routes;
## the map neither chooses orders nor resolves tactical battles, economy or plot consequences.

const VERSION := 1
const DAY_MINUTES := 1440
const WEEK_MINUTES := 7 * DAY_MINUTES
# Defensive decoder bounds; this is not a campaign duration or a game balance limit.
const MAX_MINUTE := 200000 * WEEK_MINUTES
const MAX_ARMIES := 1024
const MAX_ORDERS := 4096
## Bounded compact JSON inside the 3 MiB signed strategic envelope. The story
## state may use 2 MiB; scope, receipt and envelope metadata get 16 KiB.
const MAX_WIRE_BYTES := (1 << 20) - (16 << 10)
# All IDs are ASCII [a-z0-9_] of <=28 chars. 32 covers quoted ID + delimiter.
# The row constants dominate field names, numeric values, braces and key IDs.
const WIRE_FIXED := 4096  # clock, map digest, operations and bounded authored window
const WIRE_ARMY := 192
const WIRE_ORDER := 256
const WIRE_NODE := 32

var _map: StrategicRoadMap
var _armies: Dictionary[String, StrategicMarch] = {}
var _minute: int
var _week_target: int
var _operation_seq: int
var _intent: Dictionary = {}
var _pending: Dictionary = {}
var _last: Dictionary = {}
var _last_disposition: String
var _orders: Array[Dictionary] = []
var _next_order: int
var _window: StrategicOperationWindow


static func start(map: StrategicRoadMap, army_starts: Dictionary) -> StrategicTurn:
	if map == null or not _army_count_valid(army_starts):
		return null
	var turn := StrategicTurn.new()
	turn._map = map
	for id: Variant in army_starts:
		var node: Variant = army_starts[id]
		if not _army_id_valid(id) or not node is String or not map.has_node(str(node)):
			return null
		turn._armies[str(id)] = StrategicMarch.at(str(node))
	return turn if turn.wire_bytes_bound() <= MAX_WIRE_BYTES else null


func road_map() -> StrategicRoadMap:
	return _map


func minute() -> int:
	return _minute


func day() -> int:
	return _minute / DAY_MINUTES + 1


func week() -> int:
	return _minute / WEEK_MINUTES + 1


func position(army_id: String) -> Dictionary:
	return _armies[army_id].position(_map) if _armies.has(army_id) else {}


## A new order starts at the actual current node. An in-flight army cannot be teleported.
## The pilot supports one pending or queued tactical operation across all armies.
func plan(army_id: String, route: PackedStringArray, mission_id: String = "") -> bool:
	if (
		not _pending.is_empty()
		or _week_target > 0
		or route.size() < 2
		or route.size() > StrategicRoadMap.MAX_NODES
		or wire_bytes_bound() + WIRE_NODE * (route.size() - 1) > MAX_WIRE_BYTES
	):
		return false
	return _plan(army_id, route, mission_id)


## Both callers reserve wire growth first: public plan() checks the suffix,
## while each pending order already holds space for its future march copy.
func _plan(army_id: String, route: PackedStringArray, mission_id: String) -> bool:
	if not _armies.has(army_id):
		return false
	# A held army cannot march, and no second tactical request may interrupt
	# an authored window. The ordinary queue still records the refused order.
	if _window != null and (army_id == _pending["army_id"] or not mission_id.is_empty()):
		return false
	if (
		not mission_id.is_empty()
		and (not _intent.is_empty() or not StoryCatalog.valid_id(mission_id))
	):
		return false
	if not _armies[army_id].plan(_map, route):
		return false
	if not mission_id.is_empty():
		_intent = {"army_id": army_id, "mission_id": mission_id}
	return true


## The caller supplies an NPC order and its absolute time. IDs are unique per campaign.
## Only authored, physically connected paths are queued; their current origin is checked
## when the order actually becomes due. Equal-time orders are resolved by stable ID.
func schedule_order(
	order_id: String,
	due_minute: int,
	army_id: String,
	route: PackedStringArray,
	mission_id: String = ""
) -> bool:
	if (
		not _pending.is_empty()
		or _week_target > 0
		or due_minute <= _minute
		or _orders.size() >= MAX_ORDERS
		or route.size() < 2
		or route.size() > StrategicRoadMap.MAX_NODES
		or wire_bytes_bound() + _order_wire_bytes(route.size(), true) > MAX_WIRE_BYTES
	):
		return false
	for row: Dictionary in _orders:
		if row["id"] == order_id:
			return false
	var order := (
		StrategicOrderCodec
		. read(
			{
				"id": order_id,
				"minute": due_minute,
				"army_id": army_id,
				"route": Array(route),
				"mission_id": mission_id,
				"status": "pending",
			},
			_map,
			_armies,
			MAX_MINUTE
		)
	)
	if order.is_empty():
		return false
	_orders.append(order)
	_orders.sort_custom(StrategicOrderCodec.before)
	return true


func order_receipts() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index in _next_order:
		var row := _orders[index]
		result.append({"id": row["id"], "minute": row["minute"], "status": row["status"]})
	return result


## A due order gets exactly one deterministic attempt, not a retry when its army is free.
func _dispatch_orders() -> void:
	while _next_order < _orders.size():
		var row := _orders[_next_order]
		if SquadCommand.read_int(row["minute"]) != _minute:
			break
		# The pending receipt reserves both copies, so dispatch cannot need more
		# bytes than its budget. Status transition releases unused reservation.
		var accepted := _plan(
			str(row["army_id"]), PackedStringArray(row["route"] as Array), str(row["mission_id"])
		)
		row["status"] = "accepted" if accepted else "rejected"
		_next_order += 1


## Ordinary clock budget; stop at the current week's boundary or an operation.
func advance(minutes: int) -> int:
	if minutes <= 0 or _week_target > 0 or not _pending.is_empty():
		return 0
	return _walk(mini(minutes, _next_week() - _minute))


## Begin one fast-forward, not an extra week if the previous invocation paused at a battle.
func finish_week() -> int:
	if _week_target > 0 or not _pending.is_empty() or _minute >= MAX_MINUTE:
		return 0
	_week_target = _next_week()
	return _walk(_week_target - _minute)


func continue_week() -> int:
	if _week_target == 0 or not _pending.is_empty():
		return 0
	return _walk(_week_target - _minute)


## The caller explicitly chooses the strategic end, and may author subsequent phases.
## Switching from an interrupted week skip never carries its old target into a siege.
func begin_operation_window(end_minute: int, following: Array = []) -> bool:
	if _pending.is_empty() or _window != null:
		return false
	var window := StrategicOperationWindow.start(
		str(_pending["operation_id"]), _minute, end_minute, following
	)
	if window == null:
		return false
	_window = window
	_week_target = 0
	return true


func operation_window() -> Dictionary:
	return _window.write() if _window != null else {}


func operation_ready() -> bool:
	return not _pending.is_empty() and (_window == null or _minute == _window.end_minute)


## This is world time, not native battle ticks. Only the engaged army stays parked.
func advance_operation(minutes: int) -> int:
	if minutes <= 0 or _window == null or operation_ready():
		return 0
	return _walk(mini(minutes, _window.end_minute - _minute), true)


func _next_week() -> int:
	return mini(MAX_MINUTE, week() * WEEK_MINUTES)


func _walk(minutes: int, during_operation: bool = false) -> int:
	var before := _minute
	var target := _minute + minutes
	while _pending.is_empty() or during_operation:
		_dispatch_orders()
		if _minute >= target:
			break
		var step := target - _minute
		if _next_order < _orders.size():
			step = mini(step, SquadCommand.read_int(_orders[_next_order]["minute"]) - _minute)
		_move_armies(step)
	if _minute == _week_target:
		_week_target = 0
	return _minute - before


func _move_armies(minutes: int) -> void:
	var travelling: StrategicMarch
	var army_id := str(_intent.get("army_id", ""))
	if not _intent.is_empty():
		travelling = _armies[army_id]
		minutes = mini(minutes, travelling.minutes_left(_map))
	for army: StrategicMarch in _armies.values():
		army.advance(_map, minutes)
	_minute += minutes
	if travelling != null and not travelling.moving():
		_operation_seq += 1
		_pending = {
			"operation_id": _operation_id(_operation_seq),
			"army_id": army_id,
			"mission_id": _intent["mission_id"],
			"node_id": travelling.position(_map)["node"],
			"day": day(),
		}
		_intent.clear()


static func _operation_id(sequence: int) -> String:
	return "op_%d" % sequence


func pending_operation() -> Dictionary:
	return _pending.duplicate()


func last_operation() -> Dictionary:
	return _last.duplicate()


func last_disposition() -> String:
	return _last_disposition


## These are the only public release paths. The trusted coordinator supplies the current
## run/slot; the typed receipt must validate its signature, scope and exact pending request.
## The map consumes the lock only. Tactical settlement remains the adapter's responsibility.
## The funded campaign can stop a chain when no admitted successor army remains.
func resolve_operation(
	result: StoryOperationResult, run_id: String, slot_id: String, continue_chain: bool = true
) -> bool:
	var expected := _pending_request()
	if (
		not operation_ready()
		or result == null
		or expected == null
		or not result.matches(run_id, slot_id, expected)
	):
		return false
	var next_window: StrategicOperationWindow
	var mission := ""
	if (
		continue_chain
		and _window != null
		and result.succeeded()
		and result.ending in ["held", "won"]
	):
		mission = _window.next_mission()
		if not mission.is_empty():
			next_window = _window.successor(_operation_id(_operation_seq + 1))
			if next_window == null:
				return false
	return _release_operation("result", next_window, mission)


## A verified untouched t0 cancellation has no outcome, rewards, or tactical time.
func cancel_operation(
	cancellation: StoryOperationCancellation, run_id: String, slot_id: String
) -> bool:
	var expected := _pending_request()
	if (
		cancellation == null
		or expected == null
		or not cancellation.matches(run_id, slot_id, expected)
	):
		return false
	return _release_operation("cancelled")


func _pending_request() -> StoryOperationRequest:
	if _pending.is_empty():
		return null
	var data := _pending.duplicate()
	data["version"] = StoryOperationRequest.VERSION
	return StoryOperationRequest.read(data)


func _release_operation(
	disposition: String, next_window: StrategicOperationWindow = null, mission: String = ""
) -> bool:
	_last = _pending
	_last_disposition = disposition
	_pending = {}
	_window = next_window
	if _window != null:
		_operation_seq += 1
		_pending = {
			"operation_id": _window.operation_id,
			"army_id": _last["army_id"],
			"mission_id": mission,
			"node_id": _last["node_id"],
			"day": day(),
		}
	# An arrival takes precedence over an NPC order at precisely that instant.
	# Complete the deferred same-minute dispatch without adding time.
	_dispatch_orders()
	return true


## Conservative upper bound, not an exact allocation/measurement. Pending
## orders reserve their entire route a second time for an eventual accepted
## march. No serialization or per-node iteration is required to calculate this.
func wire_bytes_bound() -> int:
	var bytes := _army_wire_bytes()
	for row: Dictionary in _orders:
		bytes += _order_wire_bytes((row["route"] as Array).size(), str(row["status"]) == "pending")
	return bytes


func _army_wire_bytes() -> int:
	var bytes := WIRE_FIXED + WIRE_ARMY * _armies.size()
	for army: StrategicMarch in _armies.values():
		bytes += WIRE_NODE * army.remaining_nodes()
	return bytes


static func _order_wire_bytes(nodes: int, pending: bool) -> int:
	return WIRE_ORDER + WIRE_NODE * nodes * (2 if pending else 1)


func write() -> Dictionary:
	if wire_bytes_bound() > MAX_WIRE_BYTES:
		return {}
	var armies := {}
	for id: String in _armies:
		armies[id] = _armies[id].write()
	var data := {
		"version": VERSION,
		"map": _map.identity(),
		"minute": _minute,
		"week_target": _week_target,
		"operation_seq": _operation_seq,
		"armies": armies,
		"intent": _intent.duplicate(),
		"pending": pending_operation(),
		"last": last_operation(),
		"last_disposition": last_disposition(),
		"orders": _orders.duplicate(true),
		"next_order": _next_order,
	}
	# Unused prototype/legacy turns retain their exact version-1 wire form.
	if _window != null:
		data["operation_window"] = _window.write()
	return data


static func read(map: StrategicRoadMap, raw: Variant) -> StrategicTurn:
	if map == null or not raw is Dictionary:
		return null
	var data := raw as Dictionary
	if (
		data.size() != 12 + int(data.has("operation_window"))
		or SquadCommand.read_int(data.get("version")) != VERSION
		or not data.get("map") is String
		or data["map"] != map.identity()
	):
		return null
	var turn := StrategicTurn.new()
	turn._map = map
	if not turn._read_clock(data) or not turn._read_armies(data.get("armies")):
		return null
	if data.has("operation_window") and not turn._read_window(data):
		return null
	if not turn._read_operations(data) or not turn._read_orders(data):
		return null
	return turn


func _read_window(data: Dictionary) -> bool:
	if _week_target != 0 or not data.get("pending") is Dictionary:
		return false
	var pending: Dictionary = data["pending"]
	_window = StrategicOperationWindow.read(data["operation_window"])
	return (
		_window != null
		and _operation_seq >= _window.phase
		and _window.operation_id == pending.get("operation_id")
		and _window.chain_id == _operation_id(_operation_seq - _window.phase + 1)
		and _minute >= _window.start_minute
		and _minute <= _window.end_minute
	)


func _at_arrival() -> bool:
	return _window == null or (_window.phase == 1 and _minute == _window.start_minute)


func _read_clock(data: Dictionary) -> bool:
	_minute = SquadCommand.read_int(data.get("minute"))
	_week_target = SquadCommand.read_int(data.get("week_target"))
	_operation_seq = SquadCommand.read_int(data.get("operation_seq"))
	return (
		_minute >= 0
		and _minute <= MAX_MINUTE
		and _operation_seq >= 0
		and _operation_seq <= _minute
		and (_week_target == 0 or (_week_target > _minute and _week_target == _next_week()))
	)


static func _army_id_valid(raw: Variant) -> bool:
	return raw is String and StoryCatalog.valid_id(str(raw))


static func _army_count_valid(armies: Dictionary) -> bool:
	return not armies.is_empty() and armies.size() <= MAX_ARMIES


func _read_armies(raw: Variant) -> bool:
	if not raw is Dictionary or not _army_count_valid(raw as Dictionary):
		return false
	var armies := raw as Dictionary
	var bytes := WIRE_FIXED + WIRE_ARMY * armies.size()
	for id: Variant in armies:
		if not _army_id_valid(id) or not armies[id] is Dictionary:
			return false
		var row: Dictionary = armies[id]
		if not row.get("route") is Array:
			return false
		bytes += WIRE_NODE * (row["route"] as Array).size()
		if bytes > MAX_WIRE_BYTES:
			return false
		var army := StrategicMarch.read(_map, row)
		if army == null or SquadCommand.read_int(row.get("elapsed")) > _minute:
			return false
		_armies[str(id)] = army
	return true


func _read_operations(data: Dictionary) -> bool:
	for key: String in ["intent", "pending", "last"]:
		if not data.get(key) is Dictionary:
			return false
	var intent: Dictionary = data["intent"]
	var pending: Dictionary = data["pending"]
	var last: Dictionary = data["last"]
	if not _intent_valid(intent) or (not intent.is_empty() and not pending.is_empty()):
		return false
	if (
		not pending.is_empty()
		and (not _operation_valid(pending, _operation_seq) or not _pending_position_valid(pending))
	):
		return false
	var last_seq := _operation_seq - int(not pending.is_empty())
	if not _operation_valid(last, last_seq) or not _disposition_valid(data, last):
		return false
	# A skipped week can only be interrupted by an arrival. After acknowledgement its
	# cursor is still on that same calendar day until the explicit continuation.
	if _week_target > 0 and pending.is_empty() and SquadCommand.read_int(last.get("day")) != day():
		return false
	_intent = intent.duplicate()
	_pending = _canonical_order(pending)
	_last = _canonical_order(last)
	_last_disposition = str(data["last_disposition"])
	return _window == null or _window.follows(_last, _pending, _last_disposition)


static func _disposition_valid(data: Dictionary, last: Dictionary) -> bool:
	if not data.get("last_disposition") is String:
		return false
	var disposition: String = data["last_disposition"]
	return disposition == "" if last.is_empty() else disposition in ["result", "cancelled"]


static func _canonical_order(order: Dictionary) -> Dictionary:
	var copy := order.duplicate()
	if not copy.is_empty():
		copy["day"] = SquadCommand.read_int(order["day"])
	return copy


func _intent_valid(intent: Dictionary) -> bool:
	if intent.is_empty():
		return true
	var army_id := str(intent.get("army_id", ""))
	return (
		intent.size() == 2
		and intent.get("army_id") is String
		and _armies.has(army_id)
		and _armies[army_id].moving()
		and _army_id_valid(intent.get("mission_id"))
	)


func _operation_valid(order: Dictionary, sequence: int) -> bool:
	if sequence == 0:
		return order.is_empty()
	var at_day := SquadCommand.read_int(order.get("day"))
	return (
		sequence > 0
		and order.size() == 5
		and order.get("operation_id") is String
		and order["operation_id"] == _operation_id(sequence)
		and order.get("army_id") is String
		and _armies.has(str(order["army_id"]))
		and _army_id_valid(order.get("mission_id"))
		and order.get("node_id") is String
		and _map.has_node(str(order["node_id"]))
		and at_day >= 1
		and at_day <= day()
	)


func _pending_position_valid(order: Dictionary) -> bool:
	var army := _armies[str(order["army_id"])]
	var opened := day() if _window == null else _window.start_minute / DAY_MINUTES + 1
	return (
		not army.moving()
		and army.position(_map).get("node") == order["node_id"]
		and SquadCommand.read_int(order["day"]) == opened
	)


func _read_orders(data: Dictionary) -> bool:
	if not data.get("orders") is Array:
		return false
	var rows: Array = data["orders"]
	_next_order = SquadCommand.read_int(data.get("next_order"))
	if rows.size() > MAX_ORDERS or _next_order < 0 or _next_order > rows.size():
		return false
	var ids: Dictionary[String, bool] = {}
	var bytes := _army_wire_bytes()
	for index in rows.size():
		var order := StrategicOrderCodec.read(rows[index], _map, _armies, MAX_MINUTE)
		var deferred := not _pending.is_empty() and _at_arrival()
		if (
			order.is_empty()
			or not StrategicOrderCodec.receipt_valid(order, index < _next_order, _minute, deferred)
		):
			return false
		bytes += _order_wire_bytes(
			(order["route"] as Array).size(), str(order["status"]) == "pending"
		)
		if bytes > MAX_WIRE_BYTES:
			return false
		var id := str(order["id"])
		if ids.has(id) or (index > 0 and not StrategicOrderCodec.before(_orders[-1], order)):
			return false
		ids[id] = true
		_orders.append(order)
	return true


## A genuine loss can end the authored operation after the day actually fought.
## It cannot advance unplayed phases or commission the following battle.
func retreat_operation(result: StoryOperationResult, run_id: String, slot_id: String) -> bool:
	var expected := _pending_request()
	if (
		_window == null
		or expected == null
		or result == null
		or result.succeeded()
		or result.strategic == null
		or not result.matches(run_id, slot_id, expected)
	):
		return false
	var played_end := mini(
		_window.end_minute, _window.start_minute + result.strategic.completed_days() * DAY_MINUTES
	)
	if _minute != played_end:
		return false
	return _release_operation("result")
