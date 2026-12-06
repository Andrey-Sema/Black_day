class_name BowSchool
extends RefCounted
## Permanent school research; each fight's drill is derived from the living roster in
## stable recruitment order. Repeat previews and replay reconstruction never spend gold.

const STAGES: int = 4
const KEY: String = "bow_school_stage"
const TRAINED: String = "bow_school_drilled"


static func active_stage(state: CampaignState) -> int:
	return state.bow_school_stage if not state.story_assault and state.working("school") else 0


static func upgrade_refusal(state: CampaignState, expected: int) -> String:
	if state.story_assault or not state.can_manage():
		return "Research at the school in the morning or at night."
	if not state.working("school"):
		return "The school is not working."
	if state.bow_school_stage >= STAGES:
		return "All school research is complete."
	if expected != state.bow_school_stage + 1:
		return "Research the previous stage first."
	if state.gold < state.settlement_rules.school_upgrade_cost:
		return "Not enough gold."
	return ""


static func upgrade(state: CampaignState, expected: int) -> String:
	var reason := upgrade_refusal(state, expected)
	if not reason.is_empty():
		return reason
	state.pay("build", state.settlement_rules.school_upgrade_cost)
	state.bow_school_stage = expected
	return ""


static func shooter(def: UnitDef) -> bool:
	return def.is_ranged() and not def.flyer and not def.has_tag(&"hero")


static func trained(roster: Array, db: GameDB, limit: int) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for row: Dictionary in roster:
		if DataConvert.to_int(row.get("fit")) <= 0:
			continue
		var kind := StringName(str(row.get("kind")))
		if db.has_unit(kind) and shooter(db.get_unit(kind)):
			ids.append(DataConvert.to_int(row.get("id")))
	ids.sort()
	return ids.slice(0, limit)


static func prepare(state: CampaignState, db: GameDB, works: Dictionary) -> void:
	if db == null:
		return
	var stage := active_stage(state)
	var roster: Array = works["roster"]
	for row: Dictionary in roster:
		if str(row.get(Settlement.DRILL)) == Settlement.SCHOOL:
			row.erase(Settlement.DRILL)
	if state.story_assault or not state.working("school"):
		return
	works[KEY] = stage
	var rules := db.rules.settlement
	var limit := rules.school_master_drill if stage == STAGES else rules.drilled_squads
	var ids := trained(roster, db, limit)
	works[TRAINED] = Array(ids)
	for row: Dictionary in roster:
		if DataConvert.to_int(row.get("id")) in ids:
			row[Settlement.DRILL] = Settlement.SCHOOL


static func equip(world: SimWorld, squad: SimSquad) -> void:
	if world.supplies == null or squad.team != 0 or not shooter(squad.def):
		return
	var stage := world.supplies.bow_school_stage
	if stage < 1:
		return
	var rules := world.db.rules.settlement
	var drill := SquadDrill.ensure(squad)
	if squad.def.has_tag(&"gunpowder"):
		drill.powder_save = rules.school_powder_save_percent
	if stage >= 2:
		drill.school_crit = rules.school_stage_crit
		drill.shot_percent = rules.school_shot_percent
	if stage >= 3:
		drill.kill_gold = rules.school_kill_gold
	if stage == STAGES:
		drill.extra_reach = rules.school_extra_reach
		drill.engine_percent = rules.school_engine_percent
		for unit in squad.members:
			unit.max_hp += rules.school_extra_hp
			unit.hp += rules.school_extra_hp


## Optional field in signed town saves. No field means the old campaign had no research.
static func read(state: CampaignState, raw: Variant) -> bool:
	var stage := DataConvert.to_float(raw, -1.0)
	if (
		stage < 0.0
		or stage > STAGES
		or stage != floorf(stage)
		or (stage > 0 and state.story_assault)
	):
		return false
	state.bow_school_stage = int(stage)
	return true


static func engine_damage(world: SimWorld, unit: SimUnit, damage: int, shot: bool = true) -> int:
	var drill := SquadDrill.of(world, unit)
	if drill == null or (drill.shot_percent == 0 and drill.engine_percent == 0):
		return damage
	var ranged := roundi(damage * (100 + drill.shot_percent) / 100.0) if shot else damage
	return roundi(ranged * (100 + drill.engine_percent) / 100.0)
