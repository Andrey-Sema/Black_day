extends RefCounted
## Input replay for the initial battle only. The scenario SHA covers all commands
## and their order. The camera and samples start after the last order is taken.
const MAX_ORDERS := 256

var seed := 0
var commands: Array[SimCommand] = []
var cursor := 0
var digest := ""


func read(data: Dictionary, until_tick: int) -> String:
	if not data.has("journal"):
		return ""
	if not data.journal is Dictionary:
		return "journal must be an object"
	var raw: Dictionary = data.journal
	seed = DataConvert.to_int(raw.get("seed"))
	if seed <= 0 or seed != raw.get("seed") or not raw.get("orders") is Array:
		return "journal requires an integer seed and an array of orders"
	var error := _parse(raw.orders as Array, until_tick)
	if error.is_empty():
		digest = JSON.stringify(raw).sha256_text()
	return error


func _parse(orders: Array, until_tick: int) -> String:
	if orders.is_empty() or orders.size() > MAX_ORDERS:
		return "journal requires 1..%d orders" % MAX_ORDERS
	var last := 1
	for item: Variant in orders:
		if not item is Dictionary:
			return "invalid order"
		var fields: Dictionary = item
		if str(fields.get("type")) not in ["attack_move", "story_assault", "siege"]:
			return "unsupported order"
		var cmd := SimCommand.from_dict(fields)
		if (
			cmd == null
			or not _allowed(cmd)
			or DataConvert.parse_json(JSON.stringify(cmd.to_dict())) != fields
		):
			return "invalid or unsupported order"
		if cmd.tick < last or cmd.tick > until_tick:
			return "orders must be sorted and within the skip window"
		last = cmd.tick
		commands.append(cmd)
	return ""


func _allowed(cmd: SimCommand) -> bool:
	if cmd is SiegeCommand:
		var op := (cmd as SiegeCommand).operation
		return op >= SiegeCommand.Action.OPEN_GATE and op <= SiegeCommand.Action.LOWER_GRATE
	if cmd is AssaultPlayerCommand:
		return (cmd as AssaultPlayerCommand).action == AssaultPlayerCommand.Action.ADVANCE
	return cmd is AttackMoveCommand


## Only call after the scene joins the worker, just before dispatching its next job.
## SimWorld retimes late orders; that would silently invalidate a comparison.
func submit(runner: SimRunner, replay: Replay) -> String:
	if runner.is_running():
		return "outstanding simulation job"
	var w := runner.world
	if w.rng_seed != seed:
		return "unexpected battle seed"
	while cursor < commands.size():
		var cmd := commands[cursor]
		if cmd.tick > w.tick + 1:
			break
		if cmd.tick <= w.tick or not runner.queue_command(cmd):
			return "order %d missed or refused at tick %d" % [cursor, w.tick]
		replay.record(cmd)
		cursor += 1
	return ""


func limit(bound: int) -> int:
	if cursor == commands.size():
		return bound
	return mini(bound, commands[cursor].tick - 1)
