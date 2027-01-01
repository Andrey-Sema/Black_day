class_name StrategicBaseRules
extends RefCounted
## A single experimental base and promotion edge. Reads immutable policy and detached roster,
## returns quotes and candidates; only the facade may commit them with a signed treasury debit.

const PATH := "res://data/strategic_base.json"
const VERSION := 1
const MAX_RECRUIT_NODES := 4
const WEEK_DAYS := StrategicTurn.WEEK_MINUTES / StrategicTurn.DAY_MINUTES
const POLICY_FIELDS: Array[String] = [
	"v",
	"node",
	"building",
	"from_kind",
	"to_kind",
	"training_days",
	"min_xp",
	"training_gold",
	"equipment_resource",
	"training_equipment",
	"recruit_gold",
	"recruit_kind",
	"recruit_men",
	"max_men",
	"slots",
	"recruit_nodes",
]

var errors: PackedStringArray = []
var node: String
var building: String
var from_kind: String
var to_kind: String
var training_days: int
var min_xp: int
var training_gold: int
var equipment_resource: String
var training_equipment: int
var recruit_gold: int
var recruit_kind: String
var recruit_men: int
var max_men: int
var slots: int
var recruit_nodes: Array[String] = []


static func load_default(db: GameDB) -> StrategicBaseRules:
	return parse(DataConvert.parse_json(FileAccess.get_file_as_string(PATH)), db)


## Resolve the authored source keys to the game's real costs and unit definitions once.
## The resolved policy is stored in the signed strategic snapshot for deterministic replay.
static func parse(raw: Variant, db: GameDB) -> StrategicBaseRules:
	var source := StrategicBaseRules.new()
	if not raw is Dictionary or db == null or db.rules == null:
		return source._invalid("base: expected authored object and game data")
	var data: Dictionary = raw
	if (
		data.size() != 14
		or _integer(data.get("version")) != VERSION
		or not data.get("_doc") is String
		or data.get("min_xp_source") != "progress.battle_xp"
		or data.get("training_gold_source") != "settlement.tiltyard_price"
	):
		return source._invalid("base: invalid authored fields")
	var from := StringName(str(data.get("from_kind", "")))
	var to := StringName(str(data.get("to_kind", "")))
	var recruit_id := StringName(str(data.get("recruit_kind", "")))
	if not db.has_unit(from) or not db.has_unit(to) or not db.has_unit(recruit_id):
		return source._invalid("base: unknown unit")
	var before := db.get_unit(from)
	var after := db.get_unit(to)
	var tier_one := db.get_unit(recruit_id)
	if (
		not _ordinary(before)
		or not _ordinary(after)
		or not _ordinary(tier_one)
		or before.tier != 1
		or tier_one.tier != 1
		or after.tier != 2
		or before.branch != after.branch
		or after.squad_size < before.squad_size
	):
		return source._invalid("base: invalid one-edge training path")
	var wire := {
		"v": VERSION,
		"node": data.get("node"),
		"building": data.get("building"),
		"from_kind": str(from),
		"to_kind": str(to),
		"training_days": data.get("training_days"),
		"min_xp": db.rules.progress.battle_xp,
		"training_gold": db.rules.settlement.tiltyard_price,
		"equipment_resource": data.get("equipment_resource"),
		"training_equipment": data.get("training_equipment"),
		"recruit_gold": tier_one.cost_gold,
		"recruit_kind": str(recruit_id),
		"recruit_men": tier_one.squad_size,
		"max_men": after.squad_size,
		"slots": data.get("slots"),
		"recruit_nodes": data.get("recruit_nodes"),
	}
	var checked := read(wire)
	return checked if checked != null else source._invalid("base: invalid resolved policy")


static func _ordinary(unit: UnitDef) -> bool:
	return unit != null and not unit.civilian and unit.is_player_offer()


func _invalid(why: String) -> StrategicBaseRules:
	errors.append(why)
	return self


func write() -> Dictionary:
	if not errors.is_empty():
		return {}
	var row := {}
	for key: String in POLICY_FIELDS:
		if key == "recruit_nodes":
			row[key] = recruit_nodes.duplicate()
		else:
			row[key] = VERSION if key == "v" else get(key)
	return row


static func read(raw: Variant) -> StrategicBaseRules:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if row.size() != POLICY_FIELDS.size() or _integer(row.get("v")) != VERSION:
		return null
	for key: String in [
		"node", "building", "from_kind", "to_kind", "equipment_resource", "recruit_kind"
	]:
		if not StrategicTreasuryWire.id(row.get(key)):
			return null
	if (
		row["from_kind"] == row["to_kind"]
		or row["equipment_resource"] in ["gold", "powder"]
		or row["from_kind"] != row["recruit_kind"]
	):
		return null
	var bounds := {
		"training_days": WEEK_DAYS,
		"min_xp": ProgressRules.MAX_XP,
		"training_gold": StrategicTreasuryWire.MAX_BALANCE,
		"training_equipment": StrategicTreasuryWire.MAX_BALANCE,
		"recruit_gold": StrategicTreasuryWire.MAX_BALANCE,
		"recruit_men": StrategicArmyRoster.MAX_COUNT,
		"max_men": StrategicArmyRoster.MAX_COUNT,
		"slots": StrategicArmyRoster.MAX_SQUADS,
	}
	var result := StrategicBaseRules.new()
	for key: String in POLICY_FIELDS:
		if key in ["v", "recruit_nodes"]:
			continue
		if bounds.has(key):
			var value := _integer(row.get(key))
			if value < 1 or value > DataConvert.to_int(bounds[key]):
				return null
			result.set(key, value)
		else:
			result.set(key, row[key])
	if (
		result.training_days != WEEK_DAYS
		or not result._read_recruit_nodes(row.get("recruit_nodes"))
	):
		return null
	return result


func _read_recruit_nodes(raw: Variant) -> bool:
	if not raw is Array or (raw as Array).is_empty() or (raw as Array).size() > MAX_RECRUIT_NODES:
		return false
	for item: Variant in raw as Array:
		if not StrategicTreasuryWire.id(item) or str(item) in recruit_nodes:
			return false
		recruit_nodes.append(str(item))
	return node in recruit_nodes


func valid_state(base: StrategicBaseState) -> bool:
	if base == null or not errors.is_empty():
		return false
	for row: Dictionary in base.history():
		if not _matches_policy(row):
			return false
	var active := base.active()
	return active.is_empty() or _matches_policy(active)


func _matches_policy(row: Dictionary) -> bool:
	if row["action"] == "train":
		return (
			row["node"] == node
			and row["from"] == from_kind
			and row["to"] == to_kind
			and row["gold"] == training_gold
			and row["equipment"] == training_equipment
			and row["due"] == row["started"] + training_days
			and row["men"] <= max_men
		)
	return (
		row["node"] in recruit_nodes
		and row["to"] == recruit_kind
		and row["gold"] == recruit_gold
		and row["men"] == recruit_men
	)


func training_locked(base: StrategicBaseState, army: String, squad_id: int) -> bool:
	var active := base.active() if base != null else {}
	return not active.is_empty() and active["army"] == army and active["squad"] == squad_id


func quote_training(
	base: StrategicBaseState,
	roster: StrategicArmyRoster,
	squad_id: int,
	at_node: String,
	day: int,
	gold: int,
	equipment: int
) -> Dictionary:
	var squad := _squad(roster, squad_id)
	var men := 0 if squad.is_empty() else _people(squad)
	var quote := _quote(base, roster, squad_id, day, "train", men)
	var problem := _common_refusal(base, roster, day)
	if problem.is_empty():
		if at_node != node:
			problem = "base_unavailable"
		elif squad.is_empty() or squad["kind"] != from_kind or men > max_men:
			problem = "base_wrong_unit"
		elif squad["fit"] <= 0:
			problem = "base_not_ready"
		elif squad["xp"] < min_xp:
			problem = "base_experience"
		elif gold < training_gold:
			problem = "base_gold"
		elif equipment < training_equipment:
			problem = "base_equipment"
	return quote if problem.is_empty() else _refuse(quote, problem)


func begin_training(
	base: StrategicBaseState,
	roster: StrategicArmyRoster,
	squad_id: int,
	at_node: String,
	day: int,
	gold: int,
	equipment: int
) -> StrategicBaseState:
	var quote := quote_training(base, roster, squad_id, at_node, day, gold, equipment)
	return base.begin_training(_row(quote)) if DataConvert.to_bool(quote["ok"]) else null


## Applies only a paid, already committed job. Normal calendar healing is the owner's
## separate roster.advance_to() step; promotion never changes that roster's date or wounds.
func advance(base: StrategicBaseState, roster: StrategicArmyRoster, day: int) -> Dictionary:
	if (
		not valid_state(base)
		or roster == null
		or day < roster.day()
		or day > StrategicBaseState.MAX_DAY
	):
		return {}
	var active := base.active()
	if active.is_empty():
		return {"base": base, "roster": roster}
	if active["army"] != roster.army_id() or day < active["started"]:
		return {}
	var squad := _squad(roster, DataConvert.to_int(active["squad"]))
	if (
		squad.is_empty()
		or squad["kind"] != active["from"]
		or _people(squad) != active["men"]
		or squad["xp"] < min_xp
	):
		return {}
	if day < active["due"]:
		return {"base": base, "roster": roster}
	var wire := roster.write()
	for row: Dictionary in wire["squads"]:
		if row["id"] == active["squad"]:
			row["kind"] = active["to"]
	var next_roster := StrategicArmyRoster.read(wire)
	var next_base := base.complete_training(day)
	return (
		{"base": next_base, "roster": next_roster}
		if next_base != null and next_roster != null
		else {}
	)


func quote_recruit(
	base: StrategicBaseState, roster: StrategicArmyRoster, at_node: String, day: int, gold: int
) -> Dictionary:
	var id := 0 if roster == null else DataConvert.to_int(roster.write()["next_id"])
	var quote := _quote(base, roster, id, day, "recruit", recruit_men)
	quote["node"] = at_node
	var problem := _common_refusal(base, roster, day)
	if not problem.is_empty():
		return _refuse(quote, problem)
	if at_node not in recruit_nodes:
		return _refuse(quote, "base_unavailable")
	if roster.squads().size() >= slots or id > StrategicArmyRoster.MAX_ID:
		return _refuse(quote, "base_full")
	if gold < recruit_gold:
		return _refuse(quote, "base_gold")
	return quote


## A newly paid tier-one squad consumes a fresh ID. Existing wounded or depleted squads
## are never resized, healed or resurrected by this safety-net action.
func recruit(
	base: StrategicBaseState, roster: StrategicArmyRoster, at_node: String, day: int, gold: int
) -> Dictionary:
	var quote := quote_recruit(base, roster, at_node, day, gold)
	if not DataConvert.to_bool(quote["ok"]):
		return {}
	var wire := roster.write()
	var id := DataConvert.to_int(quote["squad"])
	(
		(wire["squads"] as Array)
		. append(
			{
				"id": id,
				"kind": recruit_kind,
				"fit": recruit_men,
				"wounded": [],
				"xp": 0,
				"gear": 0,
				"options": {},
			}
		)
	)
	wire["next_id"] = id + 1
	var next_roster := StrategicArmyRoster.read(wire)
	var next_base := base.record_recruit(_row(quote))
	return (
		{"base": next_base, "roster": next_roster}
		if next_base != null and next_roster != null
		else {}
	)


func _common_refusal(base: StrategicBaseState, roster: StrategicArmyRoster, day: int) -> String:
	if (
		not valid_state(base)
		or roster == null
		or day < roster.day()
		or day > StrategicBaseState.MAX_DAY - training_days
		or base.serial() >= StrategicBaseState.MAX_HISTORY
	):
		return "base_invalid"
	if not base.active().is_empty():
		return "base_busy"
	var history := base.history()
	if not history.is_empty() and day < DataConvert.to_int(history[-1]["completed"]):
		return "base_invalid"
	return ""


func _quote(
	base: StrategicBaseState,
	roster: StrategicArmyRoster,
	id: int,
	day: int,
	action: String,
	men: int
) -> Dictionary:
	var train := action == "train"
	return {
		"ok": true,
		"problem": "",
		"id": "" if base == null else base.next_id(),
		"action": action,
		"army": "" if roster == null else roster.army_id(),
		"squad": id,
		"node": node,
		"started": day,
		"due": day + training_days if train else day,
		"from": from_kind if train else "",
		"to": to_kind if train else recruit_kind,
		"gold": training_gold if train else recruit_gold,
		"equipment": training_equipment if train else 0,
		"men": men,
	}


static func _row(quote: Dictionary) -> Dictionary:
	var row := quote.duplicate(true)
	row.erase("ok")
	row.erase("problem")
	return row


static func _refuse(quote: Dictionary, reason: String) -> Dictionary:
	quote["ok"] = false
	quote["problem"] = reason
	return quote


static func _squad(roster: StrategicArmyRoster, id: int) -> Dictionary:
	if roster != null:
		for row: Dictionary in roster.squads():
			if row["id"] == id:
				return row
	return {}


static func _people(row: Dictionary) -> int:
	return DataConvert.to_int(row["fit"]) + (row["wounded"] as Array).size()


static func _integer(raw: Variant) -> int:
	return StrategicTreasuryWire.number(raw)
