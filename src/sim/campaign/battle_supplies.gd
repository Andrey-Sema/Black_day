class_name BattleSupplies
extends RefCounted
## Powder and mana carried into a campaign battle. Costs come from economy in rules.json.

## Most flat armour a campaign battle accepts: the smithy's 2 plus the garrison works'
## keep.armor (at most 10 by RulesLimits). It used to be 2, which silently swallowed the
## garrison's third rank whenever the smithy stood.
const MAX_ARMOR: int = 12
const KEEP_ARMOR: String = "keep_armor"
const SANCTUARY_LEVEL := "sanctuary_level"
const TYPED_STORELESS_DAY_TWO := "typed_storeless_day_two_v1"
const STAFFED_GATE_WORK := "staffed_gate_work_v1"
## Buildings with an effect in battle (rules.json "buildings"; the guild's and warehouse's
## shave misfortunes, see Misfortune).
const BATTLE_BUILDINGS: Array[String] = [
	"barracks", "infirmary", "warehouse", "guild", "war_school", "cathedral", "chapel"
]

var costs: RulesCatalog.Economy
var siege_tuning: bool
var powder: int
## Forecast telemetry: count expenditure, not magazine delta (destruction and supply changes).
var powder_spent: int = 0
var mana: int
var armor: int
## Positive provenance only on replays with a purchased Garrison rank. Zero is
## the old packet; -1 means the new fact was malformed and cannot enter the owner.
var keep_armor: int = 0
var warehouse_lost: bool = false
## Keep buildings standing for this battle (their small battle effects, rules "buildings").
var buildings: PackedStringArray = []
var sanctuary: TownLife.Sanctuary = TownLife.Sanctuary.NONE
var kills: int = 0
var bow_school_stage: int = 0
var shooter_gold: int = 0
## Extra gold earned by kills, by the tier of the fallen (economy.kill_bounty).
var bounty: int = 0
var found_gold: int = 0
var starting_gold: int = 0
var deployment: Dictionary[int, int] = {}
## Campaign officer id -> physical auxiliary squad, with the owner options in native input order.
var officer_matches: Dictionary[int, int] = {}
var officer_packet := PackedInt64Array()
var officer_deployment_failed: bool = false
var well_mustering: bool = false
## Older recordings preserve the unrestricted repair behavior when the key is absent.
var town_forge_rules: bool = false
## 0: archived/unmarked; 1: explicitly authored; -1: malformed explicit value.
var typed_storeless_town: int = 0
## Same tri-state semantics, for the new independent daylight forge contract.
var staffed_gate_work: int = 0
var smithy_working: bool = false
## The town's part (TownDrill): the garrison went hungry this morning; books of the art of war
## (branch -> two qualities).
var hungry: bool = false
var books: Dictionary = {}
## Battle effects of the campaign's doctrines (Doctrine.battle_effects, DoctrineDrill) and the
## mana crystals enemy mages and flyers dropped (rules doctrine.*_crystals, capped).
var doctrine: Dictionary[String, int] = {}
var crystals: int = 0
## Night raid: squads the player may still hire (RaidHireCommand) and those hired, with their
## types and prices (the campaign pays and enlists them after the raid).
var raid_room: int = 0
var general_raid_duty: bool = false
var raid_squads: PackedInt32Array = []
var raid_kinds: PackedStringArray = []
var raid_prices: PackedInt32Array = []
var raid_kits_used: int = 0
var _raid_kits: int = 0
var _raid_offers: Dictionary = {}


func _init(stocks: Dictionary, p_costs: RulesCatalog.Economy, p_siege_tuning: bool = false) -> void:
	costs = p_costs
	siege_tuning = p_siege_tuning
	bow_school_stage = clampi(DataConvert.to_int(stocks.get(BowSchool.KEY)), 0, BowSchool.STAGES)
	town_forge_rules = stocks.has("smithy_working")
	if stocks.has(TYPED_STORELESS_DAY_TWO):
		var marker: Variant = stocks[TYPED_STORELESS_DAY_TWO]
		typed_storeless_town = 1 if marker is bool and (marker as bool) else -1
	if stocks.has(STAFFED_GATE_WORK):
		var authored: Variant = stocks[STAFFED_GATE_WORK]
		staffed_gate_work = 1 if authored is bool and (authored as bool) else -1
	smithy_working = DataConvert.to_bool(stocks.get("smithy_working"))
	well_mustering = DataConvert.to_bool(stocks.get(CampaignDeployment.WELL_MUSTER))
	starting_gold = clampi(DataConvert.to_int(stocks.get("gold")), 0, costs.gold_limit)
	powder = maxi(0, DataConvert.to_int(stocks.get("powder")))
	mana = maxi(0, DataConvert.to_int(stocks.get("mana")))
	armor = clampi(DataConvert.to_int(stocks.get("armor")), 0, MAX_ARMOR)
	if stocks.has(KEEP_ARMOR):
		var keep := DataConvert.to_float(stocks[KEEP_ARMOR], -1.0)
		var total := DataConvert.to_float(stocks.get("armor"), -1.0)
		keep_armor = (
			int(keep)
			if keep >= 1 and keep <= MAX_ARMOR - 2 and keep == floorf(keep) and total == armor
			else -1
		)
	general_raid_duty = DataConvert.to_bool(stocks.get(CampaignCasualties.RAID_DUTY))
	raid_room = clampi(DataConvert.to_int(stocks.get("raid_room")), 0, 10)
	if raid_room > 0:
		var offers: Variant = stocks.get("raid_offers")
		if offers is Dictionary:
			_raid_offers = offers as Dictionary
		_raid_kits = clampi(DataConvert.to_int(stocks.get("raid_kits")), 0, TownLife.MAX_KITS)
	hungry = DataConvert.to_bool(stocks.get("hungry"))
	doctrine = Doctrine.read_battle(stocks.get("doctrine"))
	var taught: Variant = stocks.get("books", {})
	if taught is Dictionary:
		for branch: Variant in taught as Dictionary:
			if str(branch) in TownLife.BRANCHES and TownLife.valid_stats(taught[branch]):
				books[str(branch)] = (taught[branch] as Array).duplicate()
	var built: Variant = stocks.get("buildings", [])
	if built is Array:
		for name: Variant in built as Array:
			if str(name) in BATTLE_BUILDINGS and str(name) not in buildings:
				buildings.append(str(name))
	# Earlier replay setups called the single, weaker building a cathedral.
	var legacy := TownLife.Sanctuary.CHAPEL if "cathedral" in buildings else TownLife.Sanctuary.NONE
	var rank := DataConvert.to_int(stocks.get(SANCTUARY_LEVEL), legacy)
	if rank == TownLife.Sanctuary.CATHEDRAL and "cathedral" in buildings:
		sanctuary = TownLife.Sanctuary.CATHEDRAL
	elif rank == TownLife.Sanctuary.CHAPEL and ("chapel" in buildings or "cathedral" in buildings):
		sanctuary = TownLife.Sanctuary.CHAPEL


func spend_powder(amount: int) -> bool:
	if powder < amount:
		return false
	powder -= amount
	powder_spent += amount
	return true


func spend_mana(amount: int) -> bool:
	if mana < amount:
		return false
	mana -= amount
	return true


## -1 means a practice mode without stock accounting, not an empty magazine.
static func powder_stock(world: SimWorld) -> int:
	if world.supplies != null:
		return world.supplies.powder
	if world.commander != null and world.commander.camp != null:
		return world.commander.camp.powder
	return -1


static func charge_powder(world: SimWorld, amount: int) -> bool:
	if world.supplies != null:
		return world.supplies.spend_powder(amount)
	if world.commander != null and world.commander.camp != null:
		return world.commander.camp.spend_powder(amount)
	return true


static func pay_shot(world: SimWorld, unit: SimUnit) -> bool:
	if unit.team != (1 if world.assault_player != null else 0):
		return true
	if not unit.def.has_tag(&"gunpowder"):
		return true
	var cost := world.db.rules.economy.powder_per_shot
	var drill := SquadDrill.of(world, unit)
	if drill != null and drill.powder_save > 0:
		var stock := powder_stock(world)
		if stock >= 0 and stock < cost:
			return false  # conservation saves an available charge; it never creates powder
		if CriticalHits.roll(world, drill.powder_save):
			return true
	return charge_powder(world, cost)


## Current battles pay the full salvage payout; previous records retain their allowance.
func salvage(state: CampaignState, raid: bool, story: StoryCatalog) -> int:
	var economy := state.economy
	var payout := bounty
	payout += payout * Doctrine.value(state, "bounty_percent") / 100
	var raw := roundi(kills * economy.loot_per_kill) + payout
	var boost := 100 + economy.salvage_bonus_percent
	if state.story_id.is_empty():
		var cap := economy.raid_salvage_cap if raid else economy.assault_salvage_cap
		var payout_gold := raw * boost / 100
		return payout_gold if siege_tuning else mini(payout_gold, cap)
	var story_gold := raw * economy.story_salvage_percent * boost / 10000
	if siege_tuning:
		return story_gold
	var mission: Dictionary = story.nodes.get(state.story_id, {}) if story != null else {}
	var act := clampi(DataConvert.to_int(mission.get("act"), 1), 1, StoryCatalog.ACT_COUNT)
	var base_cap := economy.story_raid_salvage_cap if raid else economy.story_assault_salvage_cap
	var step := (
		economy.story_raid_salvage_per_act if raid else economy.story_assault_salvage_per_act
	)
	return mini(story_gold, base_cap + (act - 1) * step)


## Flat coins, added after reward percentages rather than amplified by them.
func kill_bonus() -> int:
	return kills * costs.battle_kill_gold_add if siege_tuning else 0


## Counts an enemy [param def] killed: one more kill and its tier's bounty.
func record_kill(def: UnitDef, rules: DoctrineRules = null) -> void:
	kills += 1
	if rules != null:
		var found := rules.mage_crystals if def.has_tag(&"mage") else 0
		found = maxi(found, rules.flyer_crystals if def.flyer else 0)
		crystals = mini(rules.kill_crystal_cap, crystals + found)
	var table := costs.kill_bounty
	if not table.is_empty():
		bounty += table[clampi(def.tier - 1, 0, table.size() - 1)]


## Everything the keep gives a garrison [param squad] that joins a battle: the School of War
## and the town (TownDrill: cathedral, books, hunger).
static func drill_garrison(world: SimWorld, squad: SimSquad) -> void:
	drill_at_war_school(world, squad)
	BowSchool.equip(world, squad)
	TownDrill.equip(world, squad)
	DoctrineDrill.equip(world, squad)


## The School of War's drill for a garrison [param squad] (rules buildings.war_school_*).
static func drill_at_war_school(world: SimWorld, squad: SimSquad) -> void:
	if squad.team != 0 or not Misfortune.has_building(world, "war_school"):
		return
	var rules := world.db.rules.buildings
	var drill := SquadDrill.ensure(squad)
	drill.damage_percent += rules.war_school_damage_percent
	drill.guard_percent += rules.war_school_guard_percent


## A missing quote is not an offer. A kit is spent in the sim before another order can use it.
func raid_price(kind: StringName) -> int:
	var raw: Variant = _raid_offers.get(String(kind))
	if not raw is Array or (raw as Array).size() != 2:
		return -1
	var prices := raw as Array
	var full := DataConvert.to_int(prices[0], -1)
	if full < 1:
		return -1
	var discounted := DataConvert.to_int(prices[1], -1)
	return (
		discounted
		if _raid_kits > raid_kits_used and discounted > 0 and discounted <= full
		else full
	)


## The full and kit prices of [param kind] ([-1, -1] when it is no offer), and the kits left.
func raid_quote(kind: StringName) -> Array[int]:
	var raw: Variant = _raid_offers.get(String(kind))
	if not raw is Array or (raw as Array).size() != 2:
		return [-1, -1]
	var prices := raw as Array
	return [DataConvert.to_int(prices[0], -1), DataConvert.to_int(prices[1], -1)]


func raid_kits() -> int:
	return _raid_kits


func record_raid_hire(squad: SimSquad, price: int) -> void:
	var prices: Array = _raid_offers[String(squad.def.id)]
	if _raid_kits > raid_kits_used and price == DataConvert.to_int(prices[1], -1):
		raid_kits_used += 1
	raid_squads.append(squad.id)
	raid_kinds.append(String(squad.def.id))
	raid_prices.append(price)


## Gold the raid's hires have taken from what the battle began with.
func raid_spent() -> int:
	var total := 0
	for price in raid_prices:
		total += price
	return total


func lose_warehouse() -> void:
	powder = 0
	warehouse_lost = true


func checksum() -> int:
	return hash(
		(
			[
				powder,
				mana,
				armor,
				warehouse_lost,
				kills,
				deployment,
				buildings,
				found_gold,
				bounty,
				raid_squads
			]
			+ ([bow_school_stage, shooter_gold] if bow_school_stage > 0 else [])
			+ ([crystals] if crystals > 0 else [])
			+ ([raid_prices, raid_kits_used] if not raid_prices.is_empty() else [])
		)  # battles without crystals keep their sums
	)


## The signed active campaign and the proposed display use the same yard wire.
func typed_town_matches(state: CampaignState) -> bool:
	return (
		typed_storeless_town == int(state.battle_typed_town)
		and staffed_gate_work == int(state.battle_staffed_gate_work)
	)


## The signed campaign, not a replay or the imported armor word, owns these facts.
func armor_matches(state: CampaignState) -> bool:
	var bought := KeepWorks.armor(state.keep_rules, state.keep) if state.keep_rules else 0
	return keep_armor == bought and armor == bought + (2 if CampaignSmithy.full(state) else 0)
