class_name PlayerCaptainRoster
extends RefCounted
## War School transactions. Only the campaign owner spends, exposes and persists offers.

const KEY := "player_captains"
const TRAIN_PAYMENT := "captain_training"
const HIRE_PAYMENT := "captain_hire"
const DOCTRINE_PAYMENT := "captain_doctrine"
const TRAIN_DOMAIN := 0x434150

var owned: Dictionary[int, PlayerCaptain] = {}
var offers: Dictionary[int, Dictionary] = {}
var trained: Dictionary[int, int] = {}
var next_id: int = 1
var equipment := PlayerCaptainEquipment.new()


func for_squad(squad_id: int) -> PlayerCaptain:
	if squad_id <= 0:
		return null
	for officer: PlayerCaptain in owned.values():
		if officer.squad_id == squad_id:
			return officer
	return null


static func squad_row(state: CampaignState, id: int) -> Dictionary:
	for row: Dictionary in state.roster:
		if PlayerCaptain.whole(row.get("id")) == id:
			return row
	return {}


static func can_lead(db: GameDB, row: Dictionary) -> bool:
	if row.is_empty() or DataConvert.to_int(row.get("fit")) <= 0:
		return false
	var kind := StringName(str(row.get("kind", "")))
	if not db.has_unit(kind):
		return false
	var def := db.get_unit(kind)
	return not def.has_tag(&"hero") and not def.has_tag(&"undead")


static func bishop_origin(def: UnitDef) -> bool:
	return def.has_tag(&"priest") or def.has_tag(&"patriarch")


static func chance(rules: PlayerCaptainRules, rank: int) -> int:
	return mini(
		rules.recruit_max_percent,
		rules.recruit_base_percent + (clampi(rank, 1, 5) - 1) * rules.recruit_rank_step_percent
	)


static func _dice(state: CampaignState, squad_id: int) -> RandomNumberGenerator:
	# A separate fixed domain: looking at offers cannot advance combat RNG.
	var rng := RandomNumberGenerator.new()
	rng.seed = TRAIN_DOMAIN ^ (state.seed_value * 1000003 + squad_id * 733 + state.day * 2039)
	return rng


func train(state: CampaignState, db: GameDB, squad_id: int) -> String:
	if not state.can_manage() or not state.working("war_school"):
		return "A working School of War is required to train a squad."
	var row := squad_row(state, squad_id)
	if not can_lead(db, row):
		return "Choose a fit squad for officer training."
	if trained.get(squad_id, 0) == state.day or offers.has(squad_id):
		return "This squad has already trained or has an officer offer."
	var fee := db.rules.player_captains.training_gold
	if state.gold < fee:
		return "Not enough gold for squad training."
	state.pay(TRAIN_PAYMENT, fee)
	trained[squad_id] = state.day
	var def := db.get_unit(StringName(str(row["kind"])))
	var rng := _dice(state, squad_id)
	if _discovery_roll(rng, db, def.tier):
		var pick := db.player_captains.entries[rng.randi_range(0, PlayerCaptainCatalog.COUNT - 1)]
		offers[squad_id] = {
			"kind": String(pick.id), "rank": def.tier, "episcopal": bishop_origin(def)
		}
	return ""


func _discovery_roll(rng: RandomNumberGenerator, db: GameDB, rank: int) -> bool:
	var base := chance(db.rules.player_captains, rank)
	if equipment.honor_rank == 0:
		return rng.randi_range(1, 100) <= base
	var uplift := db.rules.captain_equipment.honor_recruit_bps_per_rank * equipment.honor_rank
	return (
		rng.randi_range(1, 10000)
		<= mini(db.rules.player_captains.recruit_max_percent * 100, base * 100 + uplift)
	)


func hire(state: CampaignState, db: GameDB, squad_id: int) -> String:
	if not state.can_manage() or not state.working("war_school") or not offers.has(squad_id):
		return "Choose an officer offer in a working School of War."
	if owned.size() >= db.rules.player_captains.max_owned:
		return "The officer roster is full."
	var row := offers[squad_id]
	var kind := StringName(str(row["kind"]))
	var def: PlayerCaptainCatalog.Entry = db.player_captains.by_id[kind]
	if state.gold < def.cost:
		return "Not enough gold to hire this officer."
	var officer := PlayerCaptain.new()
	officer.id = next_id
	officer.kind = kind
	officer.origin_rank = PlayerCaptain.whole(row["rank"])
	officer.episcopal = DataConvert.to_bool(row["episcopal"])
	if can_lead(db, squad_row(state, squad_id)) and for_squad(squad_id) == null:
		officer.squad_id = squad_id
	state.pay(HIRE_PAYMENT, def.cost)
	owned[next_id] = officer
	next_id += 1
	offers.erase(squad_id)
	return ""


func assign(state: CampaignState, db: GameDB, id: int, squad_id: int) -> String:
	if not state.can_manage() or not owned.has(id):
		return "Choose an officer between battles."
	if squad_id != 0 and not can_lead(db, squad_row(state, squad_id)):
		return "Choose a fit squad for the officer."
	var prior := for_squad(squad_id)
	if prior != null and prior.id != id:
		return "This squad already has an officer."
	owned[id].squad_id = squad_id
	return ""


func study(state: CampaignState, db: GameDB, id: int, doctrine: StringName) -> String:
	if not state.can_manage() or not owned.has(id) or not state.working("war_school"):
		return "A working School of War is required to train an officer."
	if doctrine not in PlayerCaptain.DISCIPLINES:
		return "Choose an officer doctrine."
	var officer := owned[id]
	var rank: int = officer.learned.get(doctrine, 0)
	var rules := db.rules.player_captains
	if rank >= rules.max_doctrine_rank:
		return "This officer doctrine is fully trained."
	var fee := rules.doctrine_gold + rules.doctrine_gold_step * rank
	if state.gold < fee:
		return "Not enough gold for officer training."
	state.pay(DOCTRINE_PAYMENT, fee)
	officer.learned[doctrine] = rank + 1
	officer.active_doctrine = doctrine
	return ""


func select_doctrine(state: CampaignState, id: int, doctrine: StringName) -> String:
	if not state.can_manage() or not owned.has(id):
		return "Choose an officer between battles."
	if doctrine != &"" and not owned[id].learned.has(doctrine):
		return "Train this officer doctrine first."
	owned[id].active_doctrine = doctrine
	return ""


## Native receipts may mark an assigned officer unfit; he is never removed from ownership.
func injure_from_receipt(id: int, day: int, rules: PlayerCaptainRules) -> void:
	if owned.has(id):
		var officer := owned[id]
		officer.rest_until = maxi(officer.rest_until, day + 1 + rules.doctor_rest_days)


func forget_squad(squad_id: int) -> void:
	var officer := for_squad(squad_id)
	if officer != null:
		officer.squad_id = 0
	offers.erase(squad_id)
	trained.erase(squad_id)


func prune(state: CampaignState) -> void:
	var ids := PackedInt32Array()
	for officer: PlayerCaptain in owned.values():
		if officer.squad_id > 0 and squad_row(state, officer.squad_id).is_empty():
			ids.append(officer.squad_id)
	for id: int in offers:
		if squad_row(state, id).is_empty() and id not in ids:
			ids.append(id)
	for id: int in trained:
		if squad_row(state, id).is_empty() and id not in ids:
			ids.append(id)
	for id: int in ids:
		forget_squad(id)


func dawn(day: int) -> void:
	trained.clear()
	for officer: PlayerCaptain in owned.values():
		if not officer.resting(day):
			officer.rest_until = 0


func copy_to_next_scene(previous: PlayerCaptainRoster, db: GameDB, old: CampaignState) -> void:
	read(previous.write(), db, old)
	trained.clear()
	for officer: PlayerCaptain in owned.values():
		officer.rest_until = maxi(0, officer.rest_until - old.day)


func store(data: Dictionary) -> void:
	if (
		not owned.is_empty()
		or not offers.is_empty()
		or not trained.is_empty()
		or not equipment.empty()
	):
		data[KEY] = write()


func restore_optional(data: Dictionary, db: GameDB, state: CampaignState) -> bool:
	return not data.has(KEY) or read(data[KEY], db, state)


func write() -> Dictionary:
	var people: Array[Dictionary] = []
	for officer: PlayerCaptain in owned.values():
		people.append(officer.write())
	var pending: Array[Dictionary] = []
	for squad: int in offers:
		var offer := offers[squad].duplicate()
		offer["squad"] = squad
		pending.append(offer)
	var drills: Array[Array] = []
	for squad: int in trained:
		drills.append([squad, trained[squad]])
	var record := {"next_id": next_id, "owned": people, "offers": pending, "drills": drills}
	if not equipment.empty():
		record["equipment"] = equipment.write()
	return record


func read(raw: Variant, db: GameDB, state: CampaignState) -> bool:
	if not raw is Dictionary:
		return false
	var root: Dictionary = raw
	var raw_people: Variant = root.get("owned")
	var raw_pending: Variant = root.get("offers")
	var raw_drills: Variant = root.get("drills")
	if not raw_people is Array or not raw_pending is Array or not raw_drills is Array:
		return false
	var people: Array = raw_people
	var pending: Array = raw_pending
	var drills: Array = raw_drills
	var sequence := PlayerCaptain.whole(root.get("next_id"))
	if (
		people.size() > db.rules.player_captains.max_owned
		or pending.size() > state.roster.size()
		or drills.size() > state.roster.size()
		or sequence != people.size() + 1
	):
		return false
	var load: Dictionary[int, PlayerCaptain] = {}
	var used_squads: PackedInt32Array = []
	for person: Variant in people:
		var officer := PlayerCaptain.read(person, db, state.day)
		if (
			officer == null
			or officer.id >= sequence
			or load.has(officer.id)
			or (
				officer.squad_id > 0
				and (
					squad_row(state, officer.squad_id).is_empty() or officer.squad_id in used_squads
				)
			)
		):
			return false
		if officer.squad_id > 0:
			used_squads.append(officer.squad_id)
		load[officer.id] = officer
	var open_offers := _read_offers(pending, state, db)
	var day_drills := _read_drills(drills, state)
	var restored := PlayerCaptainEquipment.new()
	if (
		open_offers.size() != pending.size()
		or day_drills.size() != drills.size()
		or (root.has("equipment") and not restored.read(root["equipment"], db, load))
	):
		return false
	equipment = restored
	next_id = sequence
	owned = load
	offers = open_offers
	trained = day_drills
	return true


static func _read_offers(
	rows: Array, state: CampaignState, db: GameDB
) -> Dictionary[int, Dictionary]:
	var result: Dictionary[int, Dictionary] = {}
	for offer: Variant in rows:
		if not offer is Dictionary:
			continue
		var row: Dictionary = offer
		var squad := PlayerCaptain.whole(row.get("squad"))
		var kind := StringName(str(row.get("kind", "")))
		var rank := PlayerCaptain.whole(row.get("rank"))
		if (
			squad > 0
			and not squad_row(state, squad).is_empty()
			and not result.has(squad)
			and db.player_captains.by_id.has(kind)
			and rank in range(1, 6)
			and row.get("episcopal") is bool
		):
			result[squad] = {"kind": String(kind), "rank": rank, "episcopal": row["episcopal"]}
	return result


static func _read_drills(rows: Array, state: CampaignState) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for raw: Variant in rows:
		if not raw is Array:
			continue
		var row: Array = raw
		if row.size() != 2:
			continue
		var squad := PlayerCaptain.whole(row[0])
		var day := PlayerCaptain.whole(row[1])
		if squad > 0 and not squad_row(state, squad).is_empty() and day == state.day:
			result[squad] = day
	return result
