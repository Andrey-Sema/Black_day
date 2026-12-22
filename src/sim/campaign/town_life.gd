class_name TownLife
extends RefCounted
## The townsfolk's mornings (0.17.0): taxes, food from the market, hunger, the houses filling
## or emptying, the armory's weapon kits, the market's stall and the mercenaries' daily hires.
## Rolls come from the campaign's seed and the day (not a shared generator), so a retried day
## has the same luck. Numbers: the "town" section of rules.json (TownRules).

enum Sanctuary { NONE, CHAPEL, CATHEDRAL }

## Bounds a save may hold.
const MAX_KITS: int = 30
const MAX_STALL: int = 6
const RESERVED_SUPPLY_PERCENT: int = 80
const MAX_MERCENARIES: int = 10
## Qualities a book of the art of war may teach; "aim" only to shooters and mages.
const STATS: Array[String] = ["damage", "health", "morale", "aim"]
const AIMED_BRANCHES: Array[String] = ["shooters", "mages"]
const BRANCHES: Array[String] = ["swords", "polearms", "shooters", "cavalry", "mages", "special"]
const OFFERS: Array[String] = ["powder", "voucher", "book"]
const PREORDERS: Array[String] = ["powder", "mana", "voucher", "book"]


static func rules_of(state: CampaignState) -> TownRules:
	return state.town_rules


## Townsfolk of the keep: the reserve at hand and the quarry's crew.
static func population(state: CampaignState) -> int:
	return state.reserve + state.quarry_crew + state.smithy_crew


## Soldiers who eat: every man of the roster, fit or wounded.
static func soldiers(state: CampaignState) -> int:
	var count := 0
	for row in state.roster:
		var wounded: Array = row["wounded"]
		count += DataConvert.to_int(row["fit"]) + wounded.size()
	return count


## Gold the day's food costs at the market (town.food_tenths a mouth, rounded up).
static func food_cost(state: CampaignState, new_townsfolk: int = 0) -> int:
	var rules := rules_of(state)
	if rules == null:
		return 0
	return (rules.food_tenths * (population(state) + soldiers(state) + new_townsfolk) + 9) / 10


## Dawn, before the upkeep: the market sells the day's food. Without a working market, or
## without the gold for all of it, the garrison goes hungry today. Returns the gold paid.
static func feed(state: CampaignState) -> int:
	var rules := rules_of(state)
	state.hungry = false
	if rules == null:
		return 0
	if not state.working("market"):
		state.hungry = true
		return 0
	var cost := food_cost(state)
	var paid := mini(state.gold, cost)
	if paid > 0:
		state.pay("food", paid)
	state.hungry = paid < cost
	return paid


## The strongest working sanctuary has the blessing; an idle cathedral yields to a chapel.
static func sanctuary(state: CampaignState) -> Sanctuary:
	if state.working("cathedral"):
		return Sanctuary.CATHEDRAL
	if state.working("chapel"):
		return Sanctuary.CHAPEL
	return Sanctuary.NONE


## Project the start of a battle, preserving the absent-field legacy replay contract.
static func project_sanctuary(state: CampaignState, stocks: Dictionary) -> void:
	if not state.buildings.has("chapel") and not state.buildings.has("cathedral"):
		return
	var level := state.battle_sanctuary
	if state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]:
		level = sanctuary(state)
	if level >= 0:
		stocks[BattleSupplies.SANCTUARY_LEVEL] = level


static func betrayal_ward(state: CampaignState, legacy: bool = false) -> int:
	var rules := rules_of(state)
	if rules == null:
		return 0
	if legacy:
		return rules.chapel_traitor_percent if state.working("cathedral") else 0
	match sanctuary(state):
		Sanctuary.CHAPEL:
			return rules.chapel_traitor_percent
		Sanctuary.CATHEDRAL:
			return rules.cathedral_traitor_percent
	return 0


## The morning tax of every townsman: tax_low or tax_high gold, with a sanctuary's chance
## to yield tax_top instead.
static func tax(state: CampaignState) -> int:
	var rules := rules_of(state)
	if rules == null:
		return 0
	var chance := 0
	match sanctuary(state):
		Sanctuary.CHAPEL:
			chance = rules.chapel_top_tax_percent
		Sanctuary.CATHEDRAL:
			chance = rules.cathedral_top_tax_percent
	var total := 0
	for i in population(state):
		if chance > 0 and roll(state, "tithe", i, 100) < chance:
			total += rules.tax_top
		else:
			total += rules.tax_high if roll(state, "tax", i, 2) == 1 else rules.tax_low
	return total


## Most tax a morning can bring (the ledger's bound).
static func most_tax(rules: TownRules) -> int:
	return Settlement.MAX_RESERVE * maxi(rules.tax_top, rules.tax_high) if rules != null else 0


## The houses at dawn: settlement.house_daily_reserve newcomers (market_growth_percent more
## with a working market); without one, hungry_loss_min..max townsfolk leave. The idle reserve
## leaves first, then the quarry's crew. Returns the change.
static func settle_houses(state: CampaignState) -> int:
	var rules := rules_of(state)
	var houses := state.settlement_rules
	if rules == null or houses == null or Settlement.house_level(state) == 0:
		return 0
	var before := population(state)
	var market := state.working("market")
	state.reserve += house_growth(state, market)
	if not market:
		var spread := rules.hungry_loss_max - rules.hungry_loss_min + 1
		var loss := rules.hungry_loss_min + roll(state, "exodus", 0, spread)
		var from_reserve := mini(loss, state.reserve)
		state.reserve -= from_reserve
		var from_quarry := mini(loss - from_reserve, state.quarry_crew)
		state.quarry_crew -= from_quarry
		state.smithy_crew = maxi(0, state.smithy_crew - (loss - from_reserve - from_quarry))
	return population(state) - before


## New people arrive before the bill for breakfast. Shared by the forecast and actual dawn.
static func house_growth(state: CampaignState, market: bool) -> int:
	var rules := rules_of(state)
	if rules == null or state.settlement_rules == null:
		return 0
	var growth := state.settlement_rules.house_daily_reserve
	if market:
		growth = growth * (100 + rules.market_growth_percent) / 100
	return mini(growth, maxi(0, Settlement.reserve_cap(state) - population(state)))


## The morning's lines for the summary: food bought or hunger, townsfolk come or gone.
static func morning_notes(state: CampaignState, food: int) -> PackedStringArray:
	var rules := rules_of(state)
	var notes: PackedStringArray = []
	if rules == null:
		return notes
	if state.hungry and not state.working("market"):
		notes.append(
			"No market, no food: the garrison is hungry today (-%d%%)" % rules.hunger_percent
		)
	elif state.hungry:
		notes.append(
			"Not enough gold for food: the garrison is hungry today (-%d%%)" % rules.hunger_percent
		)
	elif food > 0:
		notes.append("Food from the market: -%d gold" % food)
	if state.town_change > 0:
		notes.append("Townsfolk came: +%d" % state.town_change)
	elif state.town_change < 0:
		notes.append("Townsfolk left the keep: %d" % -state.town_change)
	return notes


static func income_notes(
	state: CampaignState, taxes: int, village: int, smithy_gold: int, treasury: int, food: int
) -> PackedStringArray:
	var lines := PackedStringArray()
	if taxes > 0:
		lines.append("Townsfolk taxes: +%d gold" % taxes)
	if village > 0:
		lines.append("Village taxes: +%d gold" % village)
	if smithy_gold > 0:
		lines.append("Smithy sales: +%d gold" % smithy_gold)
	if treasury > 0:
		lines.append("Doctrines: +%d gold" % treasury)
	lines.append_array(morning_notes(state, food))
	return lines


## Dawn: the armory forges its kits, the mercenaries' camp opens anew, the stall is restocked.
static func morning(state: CampaignState) -> void:
	state.mercenaries_today = 0
	var rules := rules_of(state)
	if rules != null:
		state.metal = mini(rules.metal_cap, state.metal + CampaignSmithy.metal_at_dawn(state))
	forge(state)
	if state.working("market") and not state.market_preorder.is_empty():
		var category := state.market_preorder
		state.market_preorder = ""
		open_stall(state, false, category)
	else:
		open_stall(state)


static func forge(state: CampaignState) -> void:
	var rules := rules_of(state)
	if rules == null or not state.working("armory") or not CampaignSmithy.staffed(state):
		return
	var free := maxi(0, rules.armory_kit_cap - state.kits)
	var yield_count := mini(
		mini(free, rules.armory_daily_kits), state.metal / rules.armor_kit_metal
	)
	state.kits += yield_count
	state.metal -= yield_count * rules.armor_kit_metal


## A building just raised: the armory's first kits, or a new market delivery.
static func on_built(state: CampaignState, kind: String) -> void:
	if kind == "armory":
		forge(state)
	elif kind == "market":
		open_stall(state, state.building_count("market") == 2)


## Price of [param def] for this campaign: a regular squad takes one of the armory's kits and
## costs armory_kit_percent less (mercenaries and heroes bring their own arms).
static func kit_price(state: CampaignState, def: UnitDef, price: int) -> int:
	var rules := rules_of(state)
	if rules == null or not uses_kit(state, def):
		return price
	return price * (100 - rules.armory_kit_percent) / 100


static func uses_kit(state: CampaignState, def: UnitDef) -> bool:
	return (
		state.kits > 0
		and state.working("armory")
		and not def.has_tag(&"mercenary")
		and not def.has_tag(&"hero")
	)


## Why the camp cannot send [param def] today ("" when it can, or when it is no mercenary).
static func mercenary_lock(state: CampaignState, def: UnitDef) -> String:
	var rules := rules_of(state)
	if not def.has_tag(&"mercenary") or rules == null:
		return ""
	if not state.working("mercenary_camp"):
		return "Mercenaries are hired at a mercenary camp."
	if state.mercenaries_today >= rules.mercenary_daily_hires:
		return "The camp sends %d mercenary squads a day." % rules.mercenary_daily_hires
	return ""


## Fresh deliveries at dawn. Upgrading adds the extra slots without refilling old ones.
static func reserve_stall(state: CampaignState, category: String) -> String:
	if not state.can_manage():
		return "The stall trades in the morning or at night."
	if rules_of(state) == null or not state.working("market"):
		return "A working market is required."
	if not state.market_preorder.is_empty():
		return "A delivery is already reserved."
	if category not in PREORDERS or _offer(state, rules_of(state), 96, category).is_empty():
		return "Nothing can be reserved in this category."
	state.market_preorder = category
	return ""


static func open_stall(
	state: CampaignState, expanding: bool = false, reserved: String = ""
) -> void:
	if not expanding:
		state.stall.clear()
	var rules := rules_of(state)
	if rules == null or not state.working("market"):
		return
	var limit := offer_slots(state)
	var attempt := 0
	if expanding:
		attempt = 64
		limit = mini(limit, state.stall.size() + maxi(0, limit - rules.stall_basic_offers))
	if not expanding and limit > 0 and reserved in PREORDERS:
		var delivery := _offer(state, rules, 96, reserved)
		if not delivery.is_empty():
			if reserved in ["powder", "mana"]:
				delivery["reserved"] = true
				delivery["price"] = maxi(1, offer_price(delivery) * RESERVED_SUPPLY_PERCENT / 100)
			state.stall.append(delivery)
	var end := attempt + maxi(24, limit * 8)
	while state.stall.size() < limit and attempt < end:
		var offer := _offer(state, rules, attempt)
		attempt += 1
		if not offer.is_empty() and not _offered(state, offer):
			state.stall.append(offer)


static func offer_slots(state: CampaignState) -> int:
	var rules := rules_of(state)
	if rules == null:
		return 0
	return (
		rules.stall_offers
		if state.building_count("market") >= 2
		else mini(rules.stall_basic_offers, rules.stall_offers)
	)


static func _offer(
	state: CampaignState, rules: TownRules, attempt: int, forced: String = ""
) -> Dictionary:
	var category := (
		forced if not forced.is_empty() else OFFERS[roll(state, "offer", attempt, OFFERS.size())]
	)
	match category:
		"powder":
			return _deal("powder", "", 0, [], rules.stall_powder_price)
		"mana":
			var price := Doctrine.market_price(state, true)
			return _deal("mana", "", 0, [], price) if price > 0 else {}
		"voucher":
			var sites: Array[String] = []
			for kind in CampaignState.BUILDINGS:
				if kind in ["warehouse", "cathedral"]:
					continue
				# The chapel takes the old sanctuary lottery slot. This keeps the other
				# seeded offers in place; cathedral vouchers already held remain usable.
				if (
					kind == "chapel"
					and (state.buildings.has("cathedral") or state.vouchers.has("cathedral"))
				):
					continue
				if state.can_build(kind) and not state.vouchers.has(kind):
					sites.append(kind)
			if sites.is_empty():
				return {}
			var site := sites[roll(state, "site", attempt, sites.size())]
			var spread := rules.voucher_max_percent - rules.voucher_min_percent + 1
			var percent := rules.voucher_min_percent + roll(state, "cut", attempt, spread)
			var saved := state.building_price(site) * percent / 100
			return _deal(
				"voucher", site, percent, [], maxi(1, saved * rules.voucher_price_percent / 100)
			)
		_:
			var open: Array[String] = []
			for branch in BRANCHES:
				if not state.books.has(branch):
					open.append(branch)
			if open.is_empty():
				return {}
			var branch := open[roll(state, "branch", attempt, open.size())]
			var stats := book_stats(state, branch, attempt)
			return _deal("book", branch, rules.book_percent, stats, rules.book_price)


static func _deal(
	kind: String, target: String, percent: int, stats: Array, price: int
) -> Dictionary:
	return {"kind": kind, "target": target, "percent": percent, "stats": stats, "price": price}


static func _offered(state: CampaignState, offer: Dictionary) -> bool:
	for other in state.stall:
		if other["kind"] == offer["kind"] and other["target"] == offer["target"]:
			return true
	return false


## Two different qualities a book teaches [param branch] (aim only to shooters and mages).
static func book_stats(state: CampaignState, branch: String, attempt: int) -> Array:
	var pool: Array[String] = ["damage", "health", "morale"]
	if branch in AIMED_BRANCHES:
		pool.append("aim")
	var first := pool[roll(state, "first", attempt, pool.size())]
	pool.erase(first)
	return [first, pool[roll(state, "second", attempt, pool.size())]]


## Prices stored in old saves are list prices; quote and checkout apply the same reduction.
static func offer_price(offer: Dictionary) -> int:
	var price := DataConvert.to_int(offer.get("price"))
	return reduced_price(price) if str(offer.get("kind")) == "book" else price


static func reduced_price(price: int) -> int:
	return maxi(1, (price * 3 + 2) / 4) if price > 0 else price


## An input event can outlast a popup refresh. Buy the named lot, never the next row.
static func offer_key(offer: Dictionary) -> String:
	return "%s:%s" % [str(offer.get("kind")), str(offer.get("target"))]


static func buy_named(state: CampaignState, key: String) -> String:
	for index in state.stall.size():
		if offer_key(state.stall[index]) == key:
			return buy(state, index)
	return "This offer is no longer available."


## Buys stall offer [param index]. Returns a notice ("" when done).
static func buy(state: CampaignState, index: int) -> String:
	if not state.can_manage():
		return "The stall trades in the morning or at night."
	if not state.working("market"):
		return "A working market is required."
	if index < 0 or index >= state.stall.size():
		return "Choose an offer."
	var offer := state.stall[index]
	var price := offer_price(offer)
	if state.gold < price:
		return "This costs %d gold." % price
	var target := str(offer["target"])
	match str(offer["kind"]):
		"mana":
			var notice := Doctrine.buy_crystals(state, price)
			if not notice.is_empty():
				return notice
		"powder":
			if state.powder >= state.powder_cap():
				return "Storage is full."
			var shipment := powder_lot_size(state, offer)
			state.powder = mini(state.powder_cap(), state.powder + shipment)
			state.pay("stock", price)
		"voucher":
			state.vouchers[target] = DataConvert.to_int(offer["percent"])
			state.pay("market", price)
		"book":
			state.books[target] = (offer["stats"] as Array).duplicate()
			state.pay("market", price)
	state.stall.remove_at(index)
	return ""


static func powder_lot_size(state: CampaignState, offer: Dictionary) -> int:
	var shipment := rules_of(state).stall_powder_shipment
	return shipment * 3 / 2 if DataConvert.to_bool(offer.get("reserved")) else shipment


## A roll in 0..[param sides]-1 for [param what] (the [param index]th of the day).
static func roll(
	state: CampaignState, what: String, index: int, sides: int, on_day: int = 0
) -> int:
	if sides <= 1:
		return 0
	return posmod(
		hash([state.seed_value, state.days_before, maxi(state.day, on_day), what, index]), sides
	)


## Whether stall offer [param raw] read from a save is one the game can make.
static func valid_offer(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var offer: Dictionary = raw
	var kind := str(offer.get("kind"))
	var target := str(offer.get("target"))
	var price := DataConvert.to_int(offer.get("price"), -1)
	var stats: Variant = offer.get("stats")
	if kind not in PREORDERS or price < 1 or price > 20000 or not stats is Array:
		return false
	var reserved: Variant = offer.get("reserved", false)
	if not reserved is bool or (reserved and kind not in ["powder", "mana"]):
		return false
	match kind:
		"mana":
			return reserved and target.is_empty()
		"voucher":
			return target in CampaignState.BUILDINGS and valid_percent(offer.get("percent"))
		"book":
			return target in BRANCHES and valid_stats(stats)
	return target.is_empty()


static func valid_percent(raw: Variant) -> bool:
	var value := DataConvert.to_int(raw, -1)
	return value >= 1 and value <= 90


static func valid_stats(raw: Variant) -> bool:
	if not raw is Array or (raw as Array).size() != 2:
		return false
	var stats: Array = raw
	return str(stats[0]) in STATS and str(stats[1]) in STATS and str(stats[0]) != str(stats[1])


## The town's state for a save (CampaignCodec).
static func write(state: CampaignState) -> Dictionary:
	var data := {
		"hungry": state.hungry,
		"kits": state.kits,
		"metal": state.metal,
		"smithy_crew": state.smithy_crew,
		"stall": state.stall,
		"vouchers": state.vouchers,
		"books": state.books,
		"mercenaries": state.mercenaries_today,
	}
	if state.bow_school_stage > 0:
		data[BowSchool.KEY] = state.bow_school_stage
	if not state.market_preorder.is_empty():
		data["preorder"] = state.market_preorder
	if state.powder_assault_sample != Vector2i.ZERO:
		var sample := state.powder_assault_sample
		data["powder_assault"] = [sample.x, sample.y]
	if state.powder_raid_sample != Vector2i.ZERO:
		var sample := state.powder_raid_sample
		data["powder_raid"] = [sample.x, sample.y]
	return data


## Reads [method write]'s dictionary into [param state]; false for anything the game could
## not have written.
static func read(state: CampaignState, raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw
	var kits := DataConvert.to_int(data.get("kits"), -1)
	var rules := rules_of(state)
	var metal_limit := rules.metal_cap if rules != null else 0
	var crew_limit := (
		rules.smithy_crew_cap if rules != null and state.buildings.has("smithy") else 0
	)
	var metal := DataConvert.to_int(data.get("metal", 0), -1)
	var smithy_crew := DataConvert.to_int(data.get("smithy_crew", 0), -1)
	if metal < 0 or metal > metal_limit or smithy_crew < 0 or smithy_crew > crew_limit:
		return false
	var hired := DataConvert.to_int(data.get("mercenaries"), -1)
	var stall: Variant = data.get("stall", [])
	var vouchers: Variant = data.get("vouchers", {})
	var books: Variant = data.get("books", {})
	var preorder: Variant = data.get("preorder", "")
	if not BowSchool.read(state, data.get(BowSchool.KEY, 0)):
		return false
	if not preorder is String or (preorder != "" and preorder not in PREORDERS):
		return false
	if kits < 0 or kits > MAX_KITS or hired < 0 or hired > MAX_MERCENARIES:
		return false
	if not stall is Array or (stall as Array).size() > MAX_STALL:
		return false
	if not vouchers is Dictionary or not books is Dictionary:
		return false
	for offer: Variant in stall as Array:
		if not valid_offer(offer):
			return false
	for kind: Variant in vouchers as Dictionary:
		if str(kind) not in CampaignState.BUILDINGS or not valid_percent(vouchers[kind]):
			return false
	for branch: Variant in books as Dictionary:
		if str(branch) not in BRANCHES or not valid_stats(books[branch]):
			return false
	state.powder_assault_sample = PowderForecast.read_sample(data.get("powder_assault"))
	state.powder_raid_sample = PowderForecast.read_sample(data.get("powder_raid"))
	state.hungry = DataConvert.to_bool(data.get("hungry"))
	state.kits = kits
	state.metal = metal
	state.smithy_crew = smithy_crew
	state.mercenaries_today = hired
	state.market_preorder = str(preorder)
	state.stall.clear()
	for offer: Variant in stall as Array:
		state.stall.append(offer as Dictionary)
	state.vouchers.clear()
	for kind: Variant in vouchers as Dictionary:
		state.vouchers[str(kind)] = DataConvert.to_int(vouchers[kind])
	state.books.clear()
	for branch: Variant in books as Dictionary:
		var stats: Array = books[branch]
		state.books[str(branch)] = [str(stats[0]), str(stats[1])]
	return true
