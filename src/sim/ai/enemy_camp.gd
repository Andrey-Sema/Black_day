class_name EnemyCamp
extends RefCounted
## The attackers' field camp (0.16.0), on their side of the field (camp.distance beyond the
## wall). It holds:
## - buildings: weaker copies of the keep's (barracks, smithy, infirmary, market, guild,
##   warehouse), up to camp.free_buildings new ones each day for free, the keep's own kinds
##   first;
## - tents: pavilions of a troop branch bought with the assault's gold (camp.tent_cost,
##   upgrades camp.tent_upgrade_cost up to camp.tent_levels). A tent lends its branch's
##   soldiers damage and guard (CampWorks.equip) and sends a free squad of its branch, tier
##   level + 1, with every assault;
## - stakes: a palisade before the tents that hurts and slows the defenders (CampWorks).
## Every structure is a SiegeMachine of mode "camp" the defenders can sally out to destroy
## (soldiers do camp.tent_troop_percent damage to tents). A destroyed tent pays the defenders
## camp.tent_spoils_percent of the gold spent on it. The campaign keeps what still stands
## between days (write/read). Purchases are decided once, when the first wave is sent.

const BRANCHES: Array[StringName] = [
	&"swords", &"polearms", &"shooters", &"cavalry", &"mages", &"monsters"
]
## Soldiers a tent sends, by branch and level. The authored slot chooses the troop.
const TENT_SQUADS: Dictionary[StringName, Array] = {
	&"swords": [&"swordsman", &"rondashier", &"greatsword"],
	&"polearms": [&"billman", &"pikeman", &"halberdier"],
	&"shooters": [&"archer", &"crossbowman", &"arquebusier"],
	&"cavalry": [&"dragoon", &"reiter", &"winged_hussar"],
	&"mages": [&"fire_mage", &"life_mage", &"curse_mage"],
	&"monsters": [&"orc_raider", &"bone_guard", &"wight"],
}
## Camp buildings in the order the camp raises them (the keep's own kinds first).
const BUILDINGS: Array[String] = ["barracks", "smithy", "infirmary", "market", "guild", "warehouse"]
## Most gold a battle's destroyed tents can pay (bounds the ledger check).
const MAX_SPOILS: int = 6000
const MAX_STAKES: int = 12

var buildings: Array[String] = []
## {"branch": String, "level": int, "spent": int}
var tents: Array[Dictionary] = []
var stakes: int = 0
## The last campaign day the camp received its free buildings.
var day: int = 0
## Battle state (not saved): machine ids of the buildings and tents (by index), stake spots.
var building_ids: Array[int] = []
var tent_ids: Array[int] = []
var stake_points: Array[Vector2] = []
var opened: bool = false
## Pitched without opening (a night raid, 0.26.0): the camp sleeps. Its tents, buildings and
## stakes stand on the field, the stakes hurt and what burns stays burnt, but it buys nothing,
## sends no free squads and lends no drill.
var asleep: bool = false
## Gold the camp spent in this battle.
var spent: int = 0
var _fallen: Dictionary[int, bool] = {}


## Keep the native muster slots stable; old recordings keep the original mage in slot zero.
static func tent_kinds(branch: StringName, db: GameDB = null) -> Array:
	var kinds: Array = TENT_SQUADS[branch]
	if db == null or not db.legacy_frost or branch != &"mages":
		return kinds
	var old := kinds.duplicate()
	old[0] = GameDB.RETIRED_FROST_MAGE
	return old


## A camp from campaign data (null data: a new, empty camp). Invalid data gives an empty camp.
static func read(raw: Variant) -> EnemyCamp:
	var camp := EnemyCamp.new()
	if not valid(raw):
		return camp
	var data: Dictionary = raw
	for kind: Variant in data.get("buildings", []):
		camp.buildings.append(str(kind))
	for row: Variant in data.get("tents", []):
		var tent: Dictionary = row
		(
			camp
			. tents
			. append(
				{
					"branch": str(tent["branch"]),
					"level": DataConvert.to_int(tent["level"]),
					"spent": DataConvert.to_int(tent["spent"]),
				}
			)
		)
	camp.stakes = DataConvert.to_int(data.get("stakes", 0))
	camp.day = DataConvert.to_int(data.get("day", 0))
	return camp


static func valid(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw
	var kinds: Variant = data.get("buildings", [])
	var rows: Variant = data.get("tents", [])
	if not kinds is Array or not rows is Array:
		return false
	if (kinds as Array).size() > BUILDINGS.size() or (rows as Array).size() > BRANCHES.size():
		return false
	var seen: Dictionary[String, bool] = {}
	for kind: Variant in kinds:
		if str(kind) not in BUILDINGS or seen.has(str(kind)):
			return false
		seen[str(kind)] = true
	var branches: Dictionary[String, bool] = {}
	for row: Variant in rows:
		if not row is Dictionary:
			return false
		var tent: Dictionary = row
		var branch := str(tent.get("branch"))
		if StringName(branch) not in BRANCHES or branches.has(branch):
			return false
		branches[branch] = true
		var level := DataConvert.to_float(tent.get("level"), -1.0)
		var paid := DataConvert.to_float(tent.get("spent"), -1.0)
		if level < 1 or level > 3 or level != floorf(level) or paid < 0 or paid > MAX_SPOILS:
			return false
	var count := DataConvert.to_float(data.get("stakes", 0), -1.0)
	var on_day := DataConvert.to_float(data.get("day", 0), -1.0)
	return count >= 0 and count <= MAX_STAKES and on_day >= 0 and on_day <= 1000


## What still stands, for the campaign's next day.
func write(world: SimWorld) -> Dictionary:
	var kept_buildings: Array = []
	var kept_tents: Array = []
	for i in buildings.size():
		if i >= building_ids.size() or not _fell_in(world, building_ids[i]):
			kept_buildings.append(buildings[i])
	for i in tents.size():
		if i >= tent_ids.size() or not _fell_in(world, tent_ids[i]):
			kept_tents.append(tents[i].duplicate())
	return {"buildings": kept_buildings, "tents": kept_tents, "stakes": stakes, "day": day}


## Gold the defenders earn for the tents destroyed in this battle.
func spoils(world: SimWorld) -> int:
	var rules := world.db.rules.camp
	var gold := 0
	for i in mini(tents.size(), tent_ids.size()):
		if _fell_in(world, tent_ids[i]):
			gold += DataConvert.to_int(tents[i]["spent"]) * rules.tent_spoils_percent / 100
	return gold if world.siege_tuning else mini(MAX_SPOILS, gold)


func checksum() -> int:
	return hash([buildings, tents, stakes, day, building_ids, tent_ids, spent, opened, asleep])


## Whether a camp [param kind] building still stands in this battle.
func has_building(world: SimWorld, kind: String) -> bool:
	var index := buildings.find(kind)
	if index < 0 or index >= building_ids.size():
		return false
	var machine := world.siege.get_machine(building_ids[index])
	return machine != null and machine.active()


## Level of the standing tent of [param branch], 0 for none.
func tent_level(world: SimWorld, branch: StringName) -> int:
	for i in mini(tents.size(), tent_ids.size()):
		if StringName(str(tents[i]["branch"])) == branch:
			var machine := world.siege.get_machine(tent_ids[i])
			if machine != null and machine.active():
				return DataConvert.to_int(tents[i]["level"])
	return 0


## A night raid: what the camp holds stands on the field, asleep (no free buildings, purchases
## or free squads; the day is not counted, so tomorrow's assault still raises its buildings).
func pitch_asleep(world: SimWorld) -> void:
	asleep = true
	CampWorks.pitch(world, self, world.db.rules.camp)


## Whether the camp stands on the field in this battle (opened for an assault or asleep).
func pitched() -> bool:
	return opened or asleep


## Before the first wave: the day's free buildings, the purchases out of the assault's gold,
## the structures on the field and the tents' free squads.
func open(world: SimWorld, director: AssaultDirector, campaign_day: int, keep: Array) -> void:
	opened = true
	var rules := world.db.rules.camp
	if campaign_day > day:
		day = campaign_day
		_raise_buildings(world, rules, keep)
	if has_kind("market"):
		director.budget += director.budget * rules.market_gold_percent / 100
	if director.budget_ceiling >= 0:
		director.budget = mini(director.budget, director.budget_ceiling - director.west_budget)
	var level := clampi(director.difficulty, 0, 2)
	var purse := director.budget * rules.camp_budget_percent[level] / 100
	_buy(world, rules, level, purse)
	director.budget -= spent
	CampWorks.pitch(world, self, rules)
	if has_kind("warehouse"):
		world.siege.engine_rate += rules.warehouse_reload_percent
	# Old single-front recordings included both calls. New battles rally once, with the wave.
	if not world.siege.fortress.west_field:
		CampWorks.muster(world, self, director)
	if not tents.is_empty() or not buildings.is_empty():
		AssaultDirector.announce(
			world, "The enemy camp: %d tents, %d buildings", [tents.size(), buildings.size()]
		)


func has_kind(kind: String) -> bool:
	return kind in buildings


## Keeps track of fallen camp structures and tells the player.
func watch(world: SimWorld) -> void:
	for i in tent_ids.size():
		var id := tent_ids[i]
		if not _fallen.has(id) and _fell_in(world, id):
			_fallen[id] = true
			var share := world.db.rules.camp.tent_spoils_percent
			var refund := DataConvert.to_int(tents[i]["spent"]) * share / 100
			world.siege.message("Enemy tent destroyed: +%d gold after the battle", [refund])
	for id in building_ids:
		if not _fallen.has(id) and _fell_in(world, id):
			_fallen[id] = true
			world.siege.message("An enemy camp building burns")


static func _fell_in(world: SimWorld, id: int) -> bool:
	var machine := world.siege.get_machine(id)
	return machine == null or not machine.active()


func _raise_buildings(world: SimWorld, rules: CampRules, keep: Array) -> void:
	var order: Array[String] = []
	for kind in BUILDINGS:
		if kind in keep:
			order.append(kind)
	var start := posmod(world.rng_seed, BUILDINGS.size())
	for i in BUILDINGS.size():
		var kind := BUILDINGS[(start + i) % BUILDINGS.size()]
		if kind not in order:
			order.append(kind)
	var raised := 0
	var most := rules.max_buildings - DoctrineDrill.camp_cut(world, "camp_buildings")
	for kind in order:
		if raised >= rules.free_buildings or buildings.size() >= most:
			return
		if kind not in buildings:
			buildings.append(kind)
			raised += 1


## Spends at most [param purse] gold: a new tent while below the cap, a palisade stake for
## every tent, then the weakest tent's upgrade.
func _buy(world: SimWorld, rules: CampRules, level: int, purse: int) -> void:
	var start := posmod(world.rng_seed / 7, BRANCHES.size())
	var guard := 0
	while guard < 40:
		guard += 1
		var left := purse - spent
		var cap := rules.tent_cap[level] - DoctrineDrill.camp_cut(world, "camp_tents")
		if tents.size() < cap and left >= rules.tent_cost:
			var branch := _next_branch(start)
			tents.append({"branch": String(branch), "level": 1, "spent": rules.tent_cost})
			spent += rules.tent_cost
			continue
		if stakes < mini(rules.stake_cap[level], tents.size()) and left >= rules.stake_cost:
			stakes += 1
			spent += rules.stake_cost
			continue
		var weakest := -1
		for i in tents.size():
			var tent_level_now := DataConvert.to_int(tents[i]["level"])
			if tent_level_now < rules.tent_levels:
				if weakest < 0 or tent_level_now < DataConvert.to_int(tents[weakest]["level"]):
					weakest = i
		if weakest >= 0 and left >= rules.tent_upgrade_cost:
			tents[weakest]["level"] = DataConvert.to_int(tents[weakest]["level"]) + 1
			tents[weakest]["spent"] = (
				DataConvert.to_int(tents[weakest]["spent"]) + rules.tent_upgrade_cost
			)
			spent += rules.tent_upgrade_cost
			continue
		return


func _next_branch(start: int) -> StringName:
	for i in BRANCHES.size():
		var branch := BRANCHES[(start + i) % BRANCHES.size()]
		var taken := false
		for tent in tents:
			taken = taken or str(tent["branch"]) == String(branch)
		if not taken:
			return branch
	return BRANCHES[start]
