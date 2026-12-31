# gdlint: disable=max-file-lines
class_name CampaignState
extends RefCounted
## Prices, limits and daily flow come from the "economy" section of data/rules.json
## ([member economy] is set by [method start] and by CampaignCodec when loading a save).

enum Phase { MORNING, ASSAULT, NIGHT, RAID, VICTORY, DEFEAT }
## Optional challenge rules, chosen before the first day and kept for the whole campaign.
enum Trial { ARCHERS_ONLY = 1, IRON_GATE = 2, BARE_WALLS = 4, LEAN_YEARS = 8, IRONMAN = 16 }

## Longest campaign a save may describe.
const MAX_DAYS: int = StoryCatalog.MAX_DAYS
const ALL_TRIALS: int = 31
## Squads remembered for "hire like yesterday".
const MAX_REMEMBERED_HIRES: int = 40
const MAX_SEED: int = 2147483647
const START_ARMY: Array[StringName] = [
	&"pikeman",
	&"pikeman",
	&"swordsman",
	&"swordsman",
	&"archer",
	&"archer",
	&"arquebusier",
	&"arquebusier",
	&"sapper",
	&"captain",
	&"medic",
	&"standard"
]
## Buildings in display order. Their prices are economy.building_cost.
## "castle" is the castle's upgrade (SiegeKeep): rank 1 then 2.
const BUILDINGS: Array[String] = [
	"castle",
	"market",
	"tenement",
	"smithy",
	"warehouse",
	"guild",
	"infirmary",
	"barracks",
	"house",
	"quarry",
	"tiltyard",
	"school",
	"war_school",
	"chapel",
	"cathedral",
	"armory",
	"mercenary_camp"
]
## Leveled buildings store their rank. Other counted buildings store the number standing.
const COUNTED: Array[String] = [
	"barracks", "tenement", "castle", "house", "market", "warehouse", "infirmary", "smithy"
]
const LEVELED: Array[String] = ["castle", "market", "warehouse", "infirmary", "smithy"]

var captains := PlayerCaptainRoster.new()
var seed_value: int = 1
var difficulty: int = AssaultDirector.Difficulty.VETERAN
var oaths: int = 0
var day: int = 1
var challenge: int = 0
var enemy_tactics: int = 0
var story_id: String = ""
var opening_support: int
var opening_convoy_saved: bool
## Derived from the authored mission on new preparations and on decoding.
var story_assault: bool = false
var expedition_limit: int = 0
## Of the authored scene too (SceneCalendar.bind): its days with a battle, a training battle.
var calendar: Array = []
var drill: bool = false
## How the scene's last battle ended: "held", "evacuated"... The profile remembers it.
var scene_end: String = ""
## The optional sealed cargo assigned once at the experimental second siege.
var evacuation_cargo: Dictionary = {}
## Explicit opt-in experimental route; normal prologue battles do not use cargo.
var strategic_prologue := false
var expedition_front: Dictionary = {}  ## Enemy fort and survivors, not the home castle.
## Paid camp sites for this expedition day only; combat hires/works remain in the replay.
var expedition_works: Dictionary[StringName, Vector2] = {}
## Paid kit is unchanged; these are the optional tick-zero starting sites.
var expedition_stage := PackedVector2Array()
var duration: int = 3
var phase: Phase = Phase.MORNING
## The blessing frozen at a battle's start. Older live saves did not record it.
var battle_sanctuary: int = -1
## Explicitly authored for a newly begun storeless second daylight defense.
## An older in-progress battle without this fact keeps its historical wire.
var battle_typed_town: bool = false
## Signed active daylight authoring fact; an older fight without it stays unmarked.
var battle_staffed_gate_work: bool = false
var gold: int:
	get:
		return _gold.value()
	set(amount):
		_gold.store(amount)
var powder: int:
	get:
		return _powder.value()
	set(amount):
		_powder.store(amount)
## Mana crystals (0.18.0): the currency of doctrines (Doctrine), carried through the story.
var mana: int:
	get:
		return _mana.value()
	set(amount):
		_mana.store(amount)
var heraldry: int = 0
var prisoners: int = 0
var next_id: int = 1
var raided: bool = false
## Active Trial flags.
var trials: int = 0
## Unit types hired this morning and on the previous morning ("hire like yesterday").
var hires_today: PackedStringArray = []
var hires_yesterday: PackedStringArray = []
## Story keep upgrade ranks (KeepWorks), copied from the profile for each scene.
var keep: Dictionary = {}
## Doctrine ranks bought (branch -> 1..10, Doctrine), market crystal packs bought today, and
## the doctrine data (set by start() and CampaignCodec; null in bare test states).
var doctrine: Dictionary = {}
var bow_school_stage: int = 0
var crystal_buys: int = 0
var doctrine_rules: DoctrineRules
var doctrines: DoctrineCatalog
## Hard-mode limits and battle events (rules.json "events"); null in bare states.
var event_rules: EventRules
var siege_catalog: SiegeCatalog
var masons_due: bool = false
var castle_event_record := CastleEventRecord.new()
## Days in a row without "Reset all limits!" (LimitsReset), carried through the story.
var limits_quiet: int = 0
## True on the morning "Reset all limits!" came (the morning report shows its banner).
var limits_reset: bool = false
var assault_intel: Dictionary = {}
## Days fought before this campaign's first day (the story's earlier scenes): the hard
## mode's reinforcements count every day of the act.
var days_before: int = 0
## Traitors broke the gate open (SiegeIncidents): it stays open until mended for gold or the
## campaign (the act) ends.
var gate_broken: bool = false
## The purse at the old barn was found (SiegeIncidents): it never lies there again.
var barn_found: bool = false
var traitor_bonus: int = 0
## Keep building -> last day its function is out of action (saboteurs).
var idle_buildings: Dictionary = {}
var keep_rules: KeepRules
## Campaign progression rules (set by start() and CampaignCodec; null in bare test states).
var progress_rules: ProgressRules
## The keep's townsfolk (Settlement): reservists at hand, the quarry's crew; null-safe rules.
var settlement_rules: SettlementRules
var reserve: int = 0
var quarry_crew: int = 0
var smithy_crew: int = 0
var metal: int:
	get:
		return _metal.value()
	set(amount):
		_metal.store(amount)
## Town life (TownLife, 0.17.0; null-safe rules): the garrison went without food this morning,
## the armory's weapon kits, the market stall's offers, mason's vouchers (building -> percent
## off once), books of the art of war (branch -> two qualities), mercenary squads hired today.
var town_rules: TownRules
var hungry: bool = false
var kits: int = 0
var barracks_upgrades: int = 0  # BarracksUpgrade: barracks raised to level 2
var stall: Array[Dictionary] = []
var market_preorder: String = ""
var vouchers: Dictionary = {}
var books: Dictionary = {}
var mercenaries_today: int = 0
var town_change: int = 0
## The attackers' field camp between days (EnemyCamp.write), empty before the first assault.
var enemy_camp: Dictionary = {}
## Lasting story boons of this scene (StoryBoons): effect names of research, relic, specialty.
var boons: PackedStringArray = []
var buildings: Dictionary = {"warehouse": true}
## (Powder spent, observed ticks) in the last settled battle of each type.
var powder_assault_sample := Vector2i.ZERO
var powder_raid_sample := Vector2i.ZERO
var roster: Array[Dictionary] = []
var fort: Dictionary = {}
## Towers and traps the keep had when its last battle began ({"towers", "traps"} in the
## format of [member fort]); CampaignFort.rebuild() buys them again ("Fortify as before").
## A story scene inherits the plan of the previous scene.
var fort_plan: Dictionary = {}
var summary: String = ""
## CampaignBattle.Rating of the last battle won, -1 before one (shown with the summary).
var last_rating: int = -1
var economy: RulesCatalog.Economy
## Every gold change (see CampaignLedger). Change gold only through earn() and pay().
var ledger: CampaignLedger = CampaignLedger.new()
## False once the economy failed an audit or the campaign came from an unsigned save. Such a
## campaign stays playable but earns no achievements and no records.
var verified: bool = true

var _gold := GuardedInt.new()
var _powder := GuardedInt.new()
var _mana := GuardedInt.new()
var _metal := GuardedInt.new()


func _init(p_economy: RulesCatalog.Economy) -> void:
	economy = p_economy
	duration = economy.days
	gold = economy.start_gold
	powder = economy.start_powder
	ledger.reopen(day, "start", gold)


## Adds [param amount] gold (capped at gold_limit) and returns what was actually added.
func earn(reason: String, amount: int) -> int:
	var added := clampi(amount, 0, gold_limit() - gold)
	gold += added
	ledger.record(day, reason, added)
	return added


## Spends [param amount] gold; the caller checked that the campaign can afford it.
func pay(reason: String, amount: int) -> void:
	gold -= amount
	ledger.record(day, reason, -amount)


## Replaces the balance with an opening entry (a story scene carrying gold forward).
func open_balance(reason: String, amount: int) -> void:
	gold = clampi(amount, 0, gold_limit())
	ledger.reopen(day, reason, gold)


## Economy problems; empty when every gold change is one the rules allow.
func audit() -> PackedStringArray:
	var problems := ledger.audit(economy, gold, day, progress_rules, expedition_limit)
	if not StoryOperationCargo.valid_for(self):
		problems.append("evacuation cargo does not reconcile with its committed debit")
	return problems


func gold_limit() -> int:
	return maxi(economy.gold_limit, expedition_limit)


## Marks the campaign unverified when its gold no longer matches its ledger or a guarded
## currency was edited in memory. Called at every day and battle boundary.
func check_integrity() -> bool:
	if verified and (tampered() or not audit().is_empty()):
		verified = false
	return verified


func tampered() -> bool:
	for guard: GuardedInt in [_gold, _powder, _mana, _metal]:
		guard.value()
		if guard.tampered:
			return true
	return false


static func start(db: GameDB, seed_id: int, level: int, active_oaths: int) -> CampaignState:
	var state := CampaignState.new(db.rules.economy)
	state.keep_rules = db.rules.keep
	state.progress_rules = db.rules.progress
	state.settlement_rules = db.rules.settlement
	state.town_rules = db.rules.town
	state.event_rules = db.rules.events
	state.siege_catalog = db.siege
	state.doctrine_rules = db.rules.doctrine
	state.doctrines = db.doctrine
	state.mana = db.rules.doctrine.start_crystals
	state.seed_value = clampi(seed_id, 0, MAX_SEED)
	state.difficulty = clampi(level, 0, AssaultDirector.Difficulty.OATHBOUND)
	state.oaths = active_oaths & 7
	for kind in START_ARMY:
		state.reinforce(db.get_unit(kind))
	var world := SimWorld.new(db, seed_id, db.siege.march_field())
	SiegeSetup.install(world, false)
	state.fort = CampaignFort.snapshot(world.siege)
	state.fort.erase("buildings")
	return state


func can_manage() -> bool:
	return phase in [Phase.MORNING, Phase.NIGHT]


## Squads the keep holds. The hard mode's lower cap only stops new hires: squads carried into
## a hard scene keep their places ([param for_hire] false: the cap a save may hold).
func squad_cap(for_hire: bool = true) -> int:
	var slots := KeepWorks.squad_slots(keep_rules, keep) if keep_rules != null else 0
	var hard := for_hire and CampaignEvents.hard(self)
	var base := event_rules.hard_squad_cap if hard else economy.squad_cap
	slots += Doctrine.value(self, "squad_slots")
	if story_assault:
		# Field companies bring the same slots as a fully staffed keep, not its buildings.
		var raised := economy.barracks_upgrade_squads * economy.max_barracks
		return economy.squad_cap + economy.barracks_squads * economy.max_barracks + raised + slots
	# The first castle upgrade gives two places; its autonomous guard fills one.
	var available_castle_slots := int(building_count("castle") >= 1)
	var barracks := (
		economy.barracks_squads * building_count("barracks") + BarracksUpgrade.squads(self)
	)
	return base + barracks + slots + available_castle_slots


## Whether the keep has [param kind] and saboteurs have not put it out of action today.
func working(kind: String, on_day: int = 0) -> bool:
	return (
		buildings.has(kind) and maxi(day, on_day) > DataConvert.to_int(idle_buildings.get(kind, 0))
	)


## How many of [param kind] stand in the keep. Barracks may be built several times (the
## save stores their number); other buildings once (stored as true).
func building_count(kind: String) -> int:
	if not buildings.has(kind):
		return 0
	var value: Variant = buildings[kind]
	return DataConvert.to_int(value) if value is int or value is float else 1


## Most of [param kind] the keep can hold.
func building_limit(kind: String, for_save: bool = false) -> int:
	match kind:
		"barracks":
			return economy.max_barracks
		"tenement":
			return (
				economy.max_tenements
				if for_save
				else mini(economy.max_tenements, Settlement.house_level(self))
			)
		"castle":
			return 2
		"house":
			return settlement_rules.house_caps.size() if settlement_rules != null else 1
		"market", "warehouse", "infirmary", "smithy":
			return economy.max_building_level
	return 1


func can_build(kind: String) -> bool:
	return not story_assault and kind in BUILDINGS and building_count(kind) < building_limit(kind)


func powder_cap() -> int:
	if story_assault:
		return economy.warehouse_powder if buildings.has("warehouse") else economy.base_powder
	return PowderForecast.capacity(economy, building_count("warehouse"))


func mana_cap() -> int:
	return doctrine_rules.crystal_cap if doctrine_rules != null else 999


## Hiring price of [param def]; mages cost extra without a guild, story boons cost less, the
## armory's kit takes a share off (TownLife.kit_price).
func hire_price(def: UnitDef, include_kit: bool = true) -> int:
	var fee := economy.guildless_mage_fee
	var extra := fee if HolyOrders.guild_mage(def) and not working("guild") else 0
	var price := StoryBoons.hire_price(self, def, def.cost_gold) + extra
	if BowSchool.active_stage(self) >= 2 and BowSchool.shooter(def):
		price = maxi(1, price * (100 - settlement_rules.school_hire_discount) / 100)
	if include_kit:
		price = TownLife.kit_price(self, def, price)
	return Doctrine.discount(self, "hire_percent", price)


## Gold price of [param kind]. A warehouse is only ever missing after it blew up, and the
## ruin is rebuilt for progress.warehouse_rebuild_percent of the price. A mason's voucher
## takes its percent off once.
func building_price(kind: String) -> int:
	var price := _list_price(kind)
	if vouchers.has(kind):
		price -= price * DataConvert.to_int(vouchers[kind]) / 100
	var quoted := Doctrine.discount(self, "building_percent", price)
	return TownLife.reduced_price(quoted) if vouchers.has(kind) else quoted


func _list_price(kind: String) -> int:
	var base: int = economy.building_cost.get(kind, 0)
	if kind in ["market", "smithy"] and town_rules != null and building_count(kind) > 0:
		return (
			town_rules.market_upgrade_cost if kind == "market" else town_rules.smithy_upgrade_cost
		)
	if kind == "barracks":
		return base + economy.barracks_price_step * building_count(kind)
	if kind == "castle":
		return base + economy.castle_price_step * building_count(kind)
	if kind == "house" and settlement_rules != null:
		return base + settlement_rules.house_price_step * building_count(kind)
	if kind == "warehouse" and building_count(kind) == 0 and progress_rules != null:
		return base * progress_rules.warehouse_rebuild_percent / 100
	return base


func fit_count() -> int:
	var count := 0
	for squad in roster:
		count += DataConvert.to_int(squad["fit"])
	return count


func hire(db: GameDB, kind: StringName) -> String:
	if phase != Phase.MORNING:
		return "Hire squads in the morning."
	if not db.has_unit(kind) or roster.size() >= squad_cap():
		return "No space for this squad."
	var def := db.get_unit(kind)
	if not def.is_player_offer():
		return "This squad is unavailable."
	var refusal := HolyOrders.hire_lock(db, self, def)
	if has_trial(Trial.ARCHERS_ONLY) and not def.is_ranged():
		refusal = "Challenge: only shooters may be hired."
	if not refusal.is_empty():
		return refusal
	var price := hire_price(def)
	if gold < price:
		return "This squad costs %d gold." % price
	pay("hire", price)
	if TownLife.uses_kit(self, def):
		kits -= 1
	if def.has_tag(&"mercenary"):
		mercenaries_today += 1
	reinforce(def)
	if hires_today.size() < MAX_REMEMBERED_HIRES:
		hires_today.append(String(kind))
	return ""


func has_trial(trial: Trial) -> bool:
	return (trials & trial) != 0


## Hires again what was hired on the previous morning, as far as gold and room allow.
## Returns a notice for the player.
func repeat_hires(db: GameDB) -> String:
	if phase != Phase.MORNING:
		return "Hire squads in the morning."
	if hires_yesterday.is_empty():
		return "Nothing was hired yesterday."
	var hired := 0
	var problem := ""
	for kind in hires_yesterday:
		problem = hire(db, StringName(kind))
		if not problem.is_empty():
			break
		hired += 1
	if hired == hires_yesterday.size():
		return "Hired %d squads, as yesterday." % hired
	return "Hired %d of %d squads: %s" % [hired, hires_yesterday.size(), problem]


func reinforce(def: UnitDef) -> void:
	roster.append(
		{
			"id": next_id,
			"kind": String(def.id),
			"fit": def.squad_size,
			"wounded": [],
			"xp": KeepWorks.recruit_xp(keep_rules, keep) if keep_rules != null else 0,
			"gear": 0
		}
	)
	next_id += 1


func dismiss(id: int) -> bool:
	if can_manage():
		for i in roster.size():
			if DataConvert.to_int(roster[i]["id"]) == id:
				roster.remove_at(i)
				captains.forget_squad(id)
				return true
	return false


func build(db: GameDB, kind: String, at: Vector2 = Vector2.INF) -> String:
	var refusal := CampaignBuildings.purchase_refusal(self, kind, at)
	if not refusal.is_empty():
		return refusal
	var cost := building_price(kind)
	if gold < cost:
		return "This building costs %d gold." % cost
	if kind not in LEVELED or (kind != "castle" and building_count(kind) == 0):
		# Saving the actual purchase protects the cathedral refund across price changes.
		var basis := cost if kind == "cathedral" or vouchers.has(kind) else -1
		var reason := CampaignBuildings.place(self, db, kind, at, basis)
		if not reason.is_empty():
			return reason
	elif kind == "castle" and fort.has("keep_hp"):  # a house or market level adds no keep health
		var extra := "keep_hp_rank_1" if building_count(kind) == 0 else "keep_hp_rank_2"
		fort["keep_hp"] = DataConvert.to_int(fort["keep_hp"]) + roundi(db.siege.number(extra))
	pay("build", cost)
	vouchers.erase(kind)
	buildings[kind] = building_count(kind) + 1 if kind in COUNTED else true
	Settlement.on_built(self, kind)
	TownLife.on_built(self, kind)
	return ""


func stock(resource: String) -> String:
	if resource == "metal":
		return CampaignSmithy.buys_metal(self)
	if resource == "mana":
		return Doctrine.buy_crystals(self)
	if not can_manage() or resource != "powder":
		return "Buy supplies in the morning or at night."
	var price := stock_price(resource)
	if gold < price:
		return "This shipment costs %d gold." % price
	if powder >= powder_cap():
		return "Storage is full."
	powder = mini(powder_cap(), powder + powder_shipment())
	pay("stock", price)
	return ""


## The keep market brings a larger shipment; other modes keep their baseline.
func powder_shipment() -> int:
	return economy.market_powder_shipment if working("market") else economy.powder_shipment


func stock_price(resource: String) -> int:
	if resource == "metal":
		return town_rules.metal_price if town_rules != null else 0
	if resource == "mana":
		return Doctrine.market_price(self)
	var market := buildings.has("market")
	return economy.market_powder_price if market else economy.powder_price


## Pays for the prisoners taken so far. advance() calls it at dawn, so prisoners are never
## lost to a forgotten click; with no prisoners nothing is written to the ledger (a ransom is
## once a day).
func ransom() -> int:
	if phase != Phase.NIGHT or prisoners <= 0:
		return 0  # nothing to release: no ledger entry (a second "ransom" fails the audit)
	var reward := earn("ransom", prisoners * economy.ransom_per_prisoner)
	prisoners = 0
	return reward


func advance() -> bool:
	if phase != Phase.NIGHT:
		return false
	if story_assault:
		check_integrity()
		expedition_works.clear()
		if day == duration:
			phase = Phase.VICTORY
			return true
		day += 1
		phase = Phase.MORNING
		last_rating = -1
		hires_yesterday = hires_today
		hires_today = PackedStringArray()
		recover_day()
		powder = mini(powder_cap(), maxi(powder, economy.start_powder))
		return true
	var ransomed := ransom()
	check_integrity()
	if day == duration:
		phase = Phase.VICTORY
		return true
	day += 1
	var masons := masons_due and siege_catalog != null and event_rules != null
	masons_due = false
	var repaired := MasonRepairs.at_dawn(self) if masons else 0
	phase = Phase.MORNING
	last_rating = -1
	raided = false
	hires_yesterday = hires_today
	hires_today = PackedStringArray()
	recover_day()
	crystal_buys = 0
	var income := DawnForecast.income(self)
	if event_rules != null:
		traitor_bonus /= 2  # each morning half of the fallen's weight is forgiven
	earn("income", income)
	var treasury := Doctrine.value(self, "income")
	if treasury > 0:
		earn("treasury", treasury)
	var smithy_gold := CampaignSmithy.income(self)
	if smithy_gold > 0:
		smithy_gold = earn("smithy", smithy_gold)
	var taxes := Settlement.dawn(self)
	var village := Settlement.village_tax(self)
	if village > 0:
		village = earn("village", village)
	var food := TownLife.feed(self)
	TownLife.morning(self)
	var upkeep := DawnForecast.upkeep(self)
	pay("upkeep", mini(gold, upkeep))
	if buildings.has("warehouse"):
		powder = mini(powder_cap(), powder + economy.warehouse_powder_daily)
	if working("guild") and doctrine_rules != null:
		mana = mini(mana_cap(), mana + doctrine_rules.guild_crystals)
	var lines := PackedStringArray(["Income %d gold · upkeep %d gold" % [income, upkeep]])
	if ransomed > 0:
		lines[0] = "Income %d gold · upkeep %d gold · ransom %d gold" % [income, upkeep, ransomed]
	lines.append_array(TownLife.income_notes(self, taxes, village, smithy_gold, treasury, food))
	if masons:
		lines.append("Masons' brigade: repairs worth %d gold" % repaired)
	summary = "\n".join(lines)
	return true


func recover_day() -> void:
	captains.dawn(day)
	for squad in roster:
		var fit := DataConvert.to_int(squad["fit"])
		var wounded: Array = squad["wounded"]
		var recovering: Array[int] = []
		var general := CampaignCasualties.clear_dawn_wounds(squad)
		for raw: Variant in wounded:
			var recovery := DataConvert.to_int(raw)
			if general or recovery <= day:
				fit += 1
			else:
				recovering.append(recovery)
		squad["fit"] = fit
		squad["wounded"] = recovering
