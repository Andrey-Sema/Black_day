# gdlint: disable=max-returns
extends Node
## Third process: continue the signed goal and exercise one actually offered promotion.

var _run: String
var _slot: String
var _unit: int


func _ready() -> void:
	var args := {}
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var pair := arg.substr(2).split("=", true, 1)
			args[pair[0]] = pair[1]
	_run = str(args.get("run", ""))
	_slot = str(args.get("slot", ""))
	_unit = str(args.get("squad", "-1")).to_int()
	var expected_gold := str(args.get("gold", "-1")).to_int()
	var expected_minute := str(args.get("minute", "-1")).to_int()
	if (
		not StoryCatalog.valid_id(_run)
		or not StoryCatalog.valid_id(_slot)
		or _unit <= 0
		or expected_gold < 0
		or expected_minute < 0
	):
		_fail("invalid actual goal/candidate arguments")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var chapter := StrategicChapter.load_default(db, true)
	var c := StrategicCampaign.load_slot(chapter, _run, _slot)
	if c == null or not c.at_goal():
		_fail("actual goal slot refused")
		return
	var before := c.base_offer()
	var row := _row(c)
	var q := c.training_quote(_unit)
	_report(
		"OPEN",
		{
			"minute": c.snapshot.turn.minute(),
			"day": c.snapshot.turn.day(),
			"gold": c.gold(),
			"base": before.get("base_node"),
			"equipment": before.get("equipment_available"),
			"row": row,
			"quote": q
		}
	)
	if (
		c.gold() != expected_gold
		or c.snapshot.turn.minute() != expected_minute
		or row.is_empty()
		or not DataConvert.to_bool(q.get("ok"))
	):
		_fail("actual base quote unavailable or opening mismatch")
		return
	var equipment := DataConvert.to_int(before.get("equipment_available"))
	if not c.start_training(_unit):
		_fail(c.problem)
		return
	var paid := c.gold()
	if (
		paid != expected_gold - DataConvert.to_int(q["gold"])
		or (
			DataConvert.to_int(c.base_offer().get("equipment_available"))
			!= equipment - DataConvert.to_int(q["equipment"])
		)
	):
		_fail("actual training debit mismatch")
		return
	if c.start_training(_unit) or c.gold() != paid:
		_fail("double training accepted")
		return
	for _i in 64:
		if not c.snapshot.estate.training_active():
			break
		if not c.road_encounter().is_empty():
			var e := c.road_encounter()
			if not c.choose_road_encounter(
				str(e["enemy"]), DataConvert.to_int(e["at_half"]), "bypass"
			):
				_fail("actual contact during base training refused " + c.problem)
				return
			_report("CONTACT", e)
			continue
		var passed := c.advance(StrategicTurn.DAY_MINUTES)
		_report(
			"DAY",
			{
				"passed": passed,
				"minute": c.snapshot.turn.minute(),
				"day": c.snapshot.turn.day(),
				"active": c.snapshot.estate.training_active(),
				"problem": c.problem
			}
		)
		if passed <= 0 and c.road_encounter().is_empty():
			_fail("actual training calendar stood still")
			return
	var after := _row(c)
	var again := StrategicCampaign.load_slot(chapter, _run, _slot)
	if (
		c.snapshot.estate.training_active()
		or after.get("kind") != q.get("to")
		or after.get("id") != row.get("id")
		or after.get("xp") != row.get("xp")
		or _people(after) != _people(row)
		or again == null
		or again.snapshot.write() != c.snapshot.write()
	):
		_fail("actual training not completed/reopened")
		return
	_report(
		"DONE",
		{
			"row": after,
			"gold": c.gold(),
			"equipment": c.base_offer().get("equipment_available"),
			"minute": c.snapshot.turn.minute(),
			"day": c.snapshot.turn.day(),
			"history": c.base_offer().get("history"),
			"reopened_equal": true
		}
	)
	get_tree().quit(0)


func _people(row: Dictionary) -> int:
	return DataConvert.to_int(row.get("fit")) + (row.get("wounded", []) as Array).size()


func _row(c: StrategicCampaign) -> Dictionary:
	for row: Dictionary in c.retinue_offer().get("roster", []):
		if DataConvert.to_int(row.get("id")) == _unit:
			return row
	return {}


func _report(kind: String, data: Dictionary) -> void:
	print("ACTUAL_TRAINING_%s %s" % [kind, JSON.stringify(data)])


func _fail(problem: String) -> void:
	print("ACTUAL_TRAINING_ERROR ", problem)
	get_tree().quit(1)
