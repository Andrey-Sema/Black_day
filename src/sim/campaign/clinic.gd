class_name Clinic
extends RefCounted
## The infirmary between battles: who lies there, when he is back and the gold that puts one
## soldier back in the ranks at once. The free recovery at dawn stays in CampaignState.

const PAYMENT: String = "clinic"


## Roster rows with wounded soldiers, in roster order. The General is left out: he always
## recovers by himself at dawn.
static func patients(state: CampaignState) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for row in state.roster:
		var wounded: Array = row["wounded"]
		if not wounded.is_empty() and str(row["kind"]) != "captain":
			rows.append(row)
	return rows


## Soldiers of [param row] by the day of their free return.
static func returns(row: Dictionary) -> Dictionary[int, int]:
	var days: Dictionary[int, int] = {}
	var wounded: Array = row["wounded"]
	for raw: Variant in wounded:
		var day := DataConvert.to_int(raw)
		days[day] = days.get(day, 0) + 1
	days.sort()
	return days


## Gold for one soldier: a share of what hiring his whole squad costs today. A man of a
## small squad is a larger part of it, so his share is larger.
static func price(state: CampaignState, def: UnitDef) -> int:
	var rules := state.progress_rules
	var percent := (
		rules.clinic_small_squad_percent
		if def.squad_size <= rules.clinic_small_squad
		else rules.clinic_soldier_percent
	)
	return maxi(1, ceili(state.hire_price(def, false) * percent / 100.0))


static func refusal(state: CampaignState, db: GameDB, row: Dictionary, count: int = 1) -> String:
	if not state.can_manage() or state.story_assault:
		return "Soldiers leave the infirmary in the morning or at night."
	if not state.working("infirmary"):
		return "A working infirmary is required."
	if row not in patients(state) or count < 1:
		return "This squad has no wounded."
	var wounded: Array = row["wounded"]
	if count > wounded.size():
		return "This squad has no wounded."
	var cost := count * price(state, db.get_unit(StringName(str(row["kind"]))))
	if state.gold < cost:
		return "You need %d gold for the treatment." % cost
	return ""


## Pays for [param count] soldiers of squad [param id]: those with the longest wait go first.
static func treat(state: CampaignState, db: GameDB, id: int, count: int) -> String:
	for row in state.roster:
		if DataConvert.to_int(row["id"]) != id:
			continue
		var problem := refusal(state, db, row, count)
		if not problem.is_empty():
			return problem
		state.pay(PAYMENT, count * price(state, db.get_unit(StringName(str(row["kind"])))))
		var wounded: Array = row["wounded"]
		wounded.sort()
		wounded.resize(wounded.size() - count)
		row["fit"] = DataConvert.to_int(row["fit"]) + count
		return ""
	return "This squad has no wounded."
