class_name StoryOperationCargo
extends RefCounted
## Strategic custody, not a second battle rule: the player seals actual stores
## in two of the authored native resident companies before the final siege.
## Gold goes in the first designated company, powder in the next. An empty
## load does not claim a company. A damaged company still carries its load if
## at least one living member reaches the native exit; a destroyed or abandoned
## company carries nothing. No new soldiers, combat movement or cargo physics.

const KEY := "evacuation_cargo_v1"
const PAYMENT := "evacuation_cargo"
const MISSION := StoryCatalog.LEGACY_WOYENS
const SECOND_MISSION := StoryCatalog.SECOND_WOYENS
const COMMODITIES: Array[String] = ["gold", "powder"]


static func is_mission(id: String) -> bool:
	return id in [MISSION, SECOND_MISSION]


static func choose(state: CampaignState, gold: int, powder: int) -> bool:
	if (
		state == null
		or not state.strategic_prologue
		or not is_mission(state.story_id)
		or state.day != state.duration
		or state.phase != CampaignState.Phase.MORNING
		or not state.evacuation_cargo.is_empty()
		or gold < 0
		or powder < 0
		or gold > state.gold
		or powder > state.powder
		or not state.audit().is_empty()
	):
		return false
	var terms := SceneCalendar.terms(state, state.day)
	if (
		DataConvert.to_int(terms.get("exit_at")) <= 0
		or carriers(gold, powder) > DataConvert.to_int(terms.get("residents"))
	):
		return false
	state.evacuation_cargo = {
		"day": state.day,
		"gold": gold,
		"powder": powder,
		"gold_before": state.gold,
		"powder_before": state.powder,
	}
	state.pay(PAYMENT, gold)  # even a zero selection has a unique committed receipt
	state.powder -= powder
	return true


static func carriers(gold: int, powder: int) -> int:
	return int(gold > 0) + int(powder > 0)


static func read(raw: Variant) -> Dictionary:
	if not raw is Dictionary or (raw as Dictionary).size() != 5:
		return {}
	var row: Dictionary = raw
	var values := {}
	for key: String in ["day", "gold", "powder", "gold_before", "powder_before"]:
		var n := SquadCommand.read_int(row.get(key))
		if n < 0 or not (row.get(key) is int or row.get(key) is float):
			return {}
		values[key] = n
	if (
		values["day"] < 1
		or values["gold"] > values["gold_before"]
		or values["powder"] > values["powder_before"]
	):
		return {}
	return values


## The committed purse is independently reconciled to its exact signed ledger
## position. The signed optional cargo payload records the physical powder debit.
static func valid_for(state: CampaignState) -> bool:
	var cargo := state.evacuation_cargo
	if not cargo.is_empty() and (not state.strategic_prologue or read(cargo).is_empty()):
		return false
	var hits := 0
	var purse := 0
	for row: Dictionary in state.ledger.entries:
		if row["reason"] == PAYMENT:
			if (
				cargo.is_empty()
				or row["day"] != cargo["day"]
				or row["amount"] != -DataConvert.to_int(cargo["gold"])
			):
				return false
			if purse != DataConvert.to_int(cargo["gold_before"]):
				return false
			hits += 1
		purse += DataConvert.to_int(row["amount"])
	if cargo.is_empty():
		return hits == 0
	var terms := SceneCalendar.terms(state, state.day)
	return (
		hits == 1
		and not read(cargo).is_empty()
		and is_mission(state.story_id)
		and state.day == state.duration
		and cargo["day"] == state.day
		and DataConvert.to_int(cargo["gold_before"]) <= state.gold_limit()
		and DataConvert.to_int(cargo["powder_before"]) <= 100000
		and DataConvert.to_int(terms.get("exit_at")) > 0
		and (
			carriers(DataConvert.to_int(cargo["gold"]), DataConvert.to_int(cargo["powder"]))
			<= DataConvert.to_int(terms.get("residents"))
		)
	)


static func load_of(cargo: Dictionary) -> Dictionary:
	return {} if cargo.is_empty() else {"gold": cargo["gold"], "powder": cargo["powder"]}


static func read_load(raw: Variant, residents: int) -> Dictionary:
	if not raw is Dictionary or (raw as Dictionary).size() != 2:
		return {}
	var row: Dictionary = raw
	var load := {}
	for kind: String in COMMODITIES:
		if not (row.get(kind) is int or row.get(kind) is float):
			return {}
		var amount := SquadCommand.read_int(row.get(kind))
		if amount < 0 or amount > 1000000:
			return {}
		load[kind] = amount
	return (
		load
		if (
			carriers(DataConvert.to_int(load["gold"]), DataConvert.to_int(load["powder"]))
			<= residents
		)
		else {}
	)


## Verified native receipt: all player RESIDENT companies in immutable native
## slot order. Existing authored script reports the number successfully placed.
## In an AWAY receipt the only positive-health player slots are those the C++
## owner recorded as departed. Escaped morale counters are NOT custody.
static func receipt(world: SimWorld, raw: Dictionary, kinds: Array[StringName]) -> Dictionary:
	var script := world.siege.scripted
	if script == null or script.cargo.is_empty():
		return empty_receipt()
	var report: PackedInt64Array = raw.get("script") as PackedInt64Array
	if report.size() != 10 or report[0] != ScriptedBattle.Outcome.AWAY:
		return {}
	var squads: PackedInt64Array = raw["squads"]
	var troops: PackedInt64Array = raw["troops"]
	var companies: Array[Dictionary] = []
	var cursor := 0
	for i in range(0, squads.size(), 5):
		var count := squads[i + 1]
		var kind := kinds[troops[cursor + 1]]
		if squads[i] == 0 and kind == ScriptedBattle.RESIDENT:
			var native_id := 1 + i / 5
			if (
				native_id in world.supplies.deployment.values()
				or count != world.db.get_unit(kind).squad_size
			):
				return {}  # not a newly authored resident company
			var alive := 0
			for j in count:
				alive += int(troops[cursor + j * 4 + 2] > 0)
			companies.append({"squad": native_id, "survived": alive})
		cursor += count * 4
	# No orphan/non-script civilian groups can masquerade as a cargo company.
	if companies.size() != report[7]:
		return {}
	var result := empty_receipt()
	var index := 0
	for kind: String in COMMODITIES:
		var amount: int = script.cargo[kind]
		if amount == 0:
			continue
		var company: Dictionary = (
			companies[index] if index < companies.size() else {"squad": 0, "survived": 0}
		)
		result[kind] = {
			"load": amount,
			"squad": company["squad"],
			"survived": company["survived"],
			"delivered": amount if DataConvert.to_int(company["survived"]) > 0 else 0
		}
		index += 1
	return read_receipt(result)


static func empty_receipt() -> Dictionary:
	return {
		"gold": {"load": 0, "squad": 0, "survived": 0, "delivered": 0},
		"powder": {"load": 0, "squad": 0, "survived": 0, "delivered": 0}
	}


static func read_receipt(raw: Variant) -> Dictionary:
	if not raw is Dictionary or (raw as Dictionary).size() != 2:
		return {}
	var body: Dictionary = raw
	var result := {}
	var assigned := {}
	for kind: String in COMMODITIES:
		var value: Variant = body.get(kind)
		if not value is Dictionary or (value as Dictionary).size() != 4:
			return {}
		var row: Dictionary = value
		var checked := {}
		for key: String in ["load", "squad", "survived", "delivered"]:
			var n := SquadCommand.read_int(row.get(key))
			if n < 0 or not (row.get(key) is int or row.get(key) is float):
				return {}
			checked[key] = n
		var squad: int = checked["squad"]
		var load: int = checked["load"]
		var survived: int = checked["survived"]
		if (
			load > 1000000
			or survived > StrategicArmyRoster.MAX_COUNT
			or (load == 0 and (squad != 0 or survived != 0))
			or (squad == 0 and survived != 0)
			or (squad > 0 and assigned.has(squad))
			or checked["delivered"] != (load if survived > 0 else 0)
		):
			return {}
		if squad > 0:
			assigned[squad] = true
		result[kind] = checked
	return result
