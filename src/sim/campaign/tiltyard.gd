class_name Tiltyard
extends RefCounted
## Daily training and promotions at the keep. The roster keeps men and experience, not
## additional drill buffs: the battle receives at most two trained squads at a time.

const PROMOTED_DAY: String = "tiltyard_promoted_day"
const PAYMENT: String = "promotion"
const ACTIVE: String = "tiltyard_daily"
const INFANTRY: Array[StringName] = [&"swords", &"polearms"]


static func training(db: GameDB, roster: Array) -> PackedInt32Array:
	var preferred: PackedInt32Array = []
	var others: PackedInt32Array = []
	for row: Dictionary in roster:
		if DataConvert.to_int(row["fit"]) <= 0:
			continue
		var def := db.get_unit(StringName(str(row["kind"])))
		if def == null or not Settlement.suits(def, Settlement.TILTYARD):
			continue
		var id := DataConvert.to_int(row["id"])
		if str(row.get(Settlement.DRILL, "")) == Settlement.TILTYARD:
			preferred.append(id)
		else:
			others.append(id)
	preferred.sort()
	others.sort()
	preferred.append_array(others)
	preferred.resize(mini(preferred.size(), db.rules.settlement.tiltyard_daily_squads))
	return preferred


static func equip(world: SimWorld, squad: SimSquad) -> void:
	var rules := world.db.rules.settlement
	var drill := SquadDrill.ensure(squad)
	drill.damage_percent += rules.tiltyard_damage_percent / 2
	drill.guard_percent += roundi(rules.tiltyard_health_percent * 0.5)
	drill.resolve += squad.def.morale * rules.tiltyard_morale_percent / 100
	drill.fearless = true


static func eligible(def: UnitDef) -> bool:
	return (
		def != null
		and def.is_hireable()
		and not def.has_tag(&"mercenary")
		and not def.has_tag(&"hero")
		and not def.has_tag(&"specialist")
		and not def.has_tag(&"order")  # an order is sworn, never promoted into
		and (
			(def.branch == &"cavalry" and def.has_tag(&"cavalry"))
			or (def.branch in INFANTRY and def.has_tag(&"infantry") and not def.is_ranged())
		)
	)


static func options(db: GameDB, from: UnitDef) -> Array[StringName]:
	var result: Array[StringName] = []
	if eligible(from):
		for id: StringName in db.units:
			if next_rank(from, db.units[id]):
				result.append(id)
	result.sort()
	return result


static func next_rank(from: UnitDef, to: UnitDef) -> bool:
	return eligible(from) and eligible(to) and from.branch == to.branch and to.tier == from.tier + 1


static func used(state: CampaignState) -> int:
	var count := 0
	# Entries survive dismissing an already promoted squad and round-trip with checkpoints.
	for entry in state.ledger.entries:
		if DataConvert.to_int(entry["day"]) == state.day and str(entry["reason"]) == PAYMENT:
			count += 1
	return count


static func refusal(
	state: CampaignState, db: GameDB, row: Dictionary, target: StringName, used_today: int = -1
) -> String:
	if not state.can_manage() or state.story_assault:
		return "Promote squads in the morning or at night."
	if not state.working(Settlement.TILTYARD):
		return "A working tiltyard is required."
	if row.is_empty() or DataConvert.to_int(row.get("fit")) <= 0:
		return "Choose a fit squad."
	if not db.has_unit(target):
		return "Choose a unit of the next rank in the same branch."
	var original := db.get_unit(StringName(str(row["kind"])))
	var def := db.get_unit(target)
	if not next_rank(original, def):
		return "Choose a unit of the next rank in the same branch."
	if state.has_trial(CampaignState.Trial.ARCHERS_ONLY) and not def.is_ranged():
		return "Challenge: only shooters may be hired."
	var lock := CampaignEvents.hire_lock(state, def)
	if not lock.is_empty():
		return lock
	if DataConvert.to_int(row.get(PROMOTED_DAY, 0)) == state.day:
		return "This squad was already promoted today."
	var spent := used(state) if used_today < 0 else used_today
	if spent >= state.settlement_rules.tiltyard_daily_promotions:
		return "No promotions left today."
	var price := state.settlement_rules.tiltyard_price
	if state.gold < price:
		return "You need %d gold to promote this squad." % price
	return ""


static func promote(state: CampaignState, db: GameDB, id: int, target: StringName) -> String:
	for row in state.roster:
		if DataConvert.to_int(row.get("id")) != id:
			continue
		var lock := refusal(state, db, row, target)
		if not lock.is_empty():
			return lock
		state.pay(PAYMENT, state.settlement_rules.tiltyard_price)
		var def := db.get_unit(target)
		var fit := mini(DataConvert.to_int(row["fit"]), def.squad_size)
		var wounded: Array = row["wounded"]
		wounded.sort()
		wounded.resize(mini(wounded.size(), def.squad_size - fit))
		row["fit"] = fit
		row["kind"] = String(target)
		row[PROMOTED_DAY] = state.day
		if row.has(Settlement.DRILL) and not Settlement.suits(def, str(row[Settlement.DRILL])):
			row.erase(Settlement.DRILL)
		return ""
	return "Choose a fit squad."


static func valid_day(row: Dictionary, today: int) -> bool:
	var promoted := SquadCommand.read_int(row.get(PROMOTED_DAY, 0))
	return promoted >= 0 and promoted <= today
