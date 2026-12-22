class_name PlayerCaptainEquipment
extends RefCounted
## Persistent item instances, one owner-slot per instance, two independent daily RNG domains.

const MARKET_DOMAIN := 0x474d4b
const FORGE_DOMAIN := 0x474652
const MAX_ITEMS := 8192
const SLOTS: Array[StringName] = [
	&"chest", &"weapon", &"ring_1", &"ring_2", &"ring_3", &"pendant", &"greaves", &"boots", &"cloak"
]
const MARKET_PAYMENT := "captain_equipment_market"
const FORGE_PAYMENT := "captain_equipment_forge"
const HONOR_PAYMENT := "captain_officers_honor"
const FORGE_TIRED := "The smith is tired. Come back tomorrow."


class Item:
	extends RefCounted
	var serial: int = 0
	var kind: StringName = &""
	var officer: int = 0
	var slot: StringName = &""


var items: Dictionary[int, Item] = {}
var market_day: String = ""
var sold: int = 0
var forge_day: String = ""
var crafted: int = 0
var honor_rank: int = 0
var revision: int = 0


## A committed scene transition gives a new morning; night and restore keep this exact identity.
static func day_key(state: CampaignState) -> String:
	return (
		"%d:%s:%d:%d"
		% [state.seed_value, String(state.story_id).uri_encode(), state.days_before, state.day]
	)


static func slot_type(slot: StringName) -> StringName:
	return &"ring" if slot in [&"ring_1", &"ring_2", &"ring_3"] else slot


static func _dice(stamp: String, domain: int, index: int = 0) -> RandomNumberGenerator:
	var dice := RandomNumberGenerator.new()
	dice.seed = stamp.hash() ^ domain ^ (index * 1000003)
	return dice


func empty() -> bool:
	return items.is_empty() and honor_rank == 0


func market_slots(state: CampaignState, db: GameDB) -> int:
	if not state.working("market") or state.story_assault:
		return 0
	var rules := db.rules.captain_equipment
	return (
		rules.market_rank_two_slots
		if state.building_count("market") >= 2
		else rules.market_rank_one_slots
	)


func offers(state: CampaignState, db: GameDB) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var count := market_slots(state, db)
	if count == 0 or db.captain_equipment == null or db.captain_equipment.entries.size() < count:
		return result
	var stamp := day_key(state)
	var dice := _dice(stamp, MARKET_DOMAIN)
	var pool := db.captain_equipment.entries.duplicate()
	for slot in count:
		# Draw sold slots too, preserving the rest of the day's lineup as market level changes.
		var entry: PlayerCaptainEquipmentCatalog.Entry = pool.pop_at(
			dice.randi_range(0, pool.size() - 1)
		)
		result.append(
			{
				"slot": slot,
				"kind": entry.id,
				"sold": market_day == stamp and bool(sold & (1 << slot))
			}
		)
	return result


func buy(state: CampaignState, db: GameDB, slot: int, expected: StringName) -> String:
	if not state.can_manage() or market_slots(state, db) == 0:
		return "A working market is required to buy officer equipment."
	var today := offers(state, db)
	if slot < 0 or slot >= today.size():
		return "Choose an offered item."
	var offer := today[slot]
	if offer["kind"] != expected or offer["sold"]:
		return "This equipment offer is no longer available."
	var entry: PlayerCaptainEquipmentCatalog.Entry = db.captain_equipment.by_id[expected]
	if items.size() >= MAX_ITEMS:
		return "The equipment inventory is full."
	if state.gold < entry.price:
		return "Not enough gold for this equipment."
	state.pay(MARKET_PAYMENT, entry.price)
	var stamp := day_key(state)
	if market_day != stamp:
		market_day = stamp
		sold = 0
	sold |= 1 << slot
	_receive(expected)
	return ""


func attempts_used(state: CampaignState) -> int:
	return crafted if forge_day == day_key(state) else 0


func craft(state: CampaignState, db: GameDB, wanted: StringName = &"") -> String:
	var refusal := _craft_refusal(state, db, wanted)
	if not refusal.is_empty():
		return refusal
	var rules := db.rules.captain_equipment
	var used := attempts_used(state)
	var entry := _forge_item(state, db, wanted, used)
	if entry == null:
		return "No equipment of that kind can be forged."
	state.pay(FORGE_PAYMENT, rules.forge_gold)
	state.metal -= rules.forge_metal
	forge_day = day_key(state)
	crafted = used + 1
	_receive(entry.id)
	return ""


func _craft_refusal(state: CampaignState, db: GameDB, wanted: StringName) -> String:
	if wanted != &"" and wanted not in PlayerCaptainEquipmentCatalog.FORGE:
		return "That equipment is only sold at the market."
	if (
		not state.can_manage()
		or state.story_assault
		or not state.working("smithy")
		or state.building_count("smithy") < 2
	):
		return "A working level II smithy is required to craft officer equipment."
	var rules := db.rules.captain_equipment
	if attempts_used(state) >= rules.forge_daily_limit:
		return FORGE_TIRED
	if state.gold < rules.forge_gold or state.metal < rules.forge_metal:
		return "Not enough gold or metal to craft this equipment."
	return "The equipment inventory is full." if items.size() >= MAX_ITEMS else ""


func _forge_item(
	state: CampaignState, db: GameDB, wanted: StringName, used: int
) -> PlayerCaptainEquipmentCatalog.Entry:
	if db.captain_equipment == null:
		return null
	var dice := _dice(day_key(state), FORGE_DOMAIN, used)
	var tier := db.rules.captain_equipment.forge_tier(dice.randi_range(0, 9999), honor_rank)
	var pool := db.captain_equipment.forge_pool(tier, wanted)
	return null if pool.is_empty() else pool[dice.randi_range(0, pool.size() - 1)]


func learn_honor(state: CampaignState, db: GameDB) -> String:
	if not state.can_manage() or not state.working("war_school"):
		return "A working School of War is required for Officer's Honor."
	var rules := db.rules.player_captains
	if honor_rank >= rules.max_doctrine_rank:
		return "Officer's Honor is fully trained."
	var fee := rules.doctrine_gold + rules.doctrine_gold_step * honor_rank
	if state.gold < fee:
		return "Not enough gold for officer training."
	state.pay(HONOR_PAYMENT, fee)
	honor_rank += 1
	revision += 1
	return ""


func _receive(kind: StringName) -> int:
	var item := Item.new()
	item.serial = items.size() + 1
	item.kind = kind
	items[item.serial] = item
	revision += 1
	return item.serial


func equipped(officer: int, slot: StringName) -> Item:
	for item: Item in items.values():
		if item.officer == officer and item.slot == slot:
			return item
	return null


func equip(state: CampaignState, db: GameDB, officer: int, slot: StringName, serial: int) -> String:
	if not state.can_manage() or not state.captains.owned.has(officer) or slot not in SLOTS:
		return "Choose an officer and a valid equipment slot between battles."
	var wearing := equipped(officer, slot)
	if serial == 0:
		if wearing != null:
			wearing.officer = 0
			wearing.slot = &""
			revision += 1
		return ""
	var item: Item = items.get(serial)
	if item == null or db.captain_equipment.by_id[item.kind].slot != slot_type(slot):
		return "This item does not fit that equipment slot."
	if item.officer != 0 and item != wearing:
		return "Unequip this item from its current slot first."
	if wearing != null and wearing != item:
		wearing.officer = 0
		wearing.slot = &""
	item.officer = officer
	item.slot = slot
	revision += 1
	return ""


func loadout(officer: int) -> Array[Array]:
	var result: Array[Array] = []
	for slot in SLOTS:
		var item := equipped(officer, slot)
		if item != null:
			result.append([item.serial, String(item.kind), String(slot)])
	return result


static func valid_loadout(raw: Variant, db: GameDB, used: Dictionary) -> bool:
	if not raw is Array:
		return false
	var rows: Array = raw
	if rows.size() > SLOTS.size():
		return false
	var slots: Array[StringName] = []
	for item: Variant in rows:
		var fields: Array = item if item is Array else []
		if fields.size() != 3:
			return false
		var id := PlayerCaptain.whole(fields[0])
		var slot := StringName(str(fields[2]))
		var entry: PlayerCaptainEquipmentCatalog.Entry = db.captain_equipment.by_id.get(
			StringName(str(fields[1]))
		)
		if (
			id < 1
			or id > MAX_ITEMS
			or used.has(id)
			or slot not in SLOTS
			or slot in slots
			or entry == null
			or entry.slot != slot_type(slot)
		):
			return false
		used[id] = true
		slots.append(slot)
	return true


static func bonuses(
	rows: Array, db: GameDB, company_role: StringName
) -> Dictionary[StringName, int]:
	var totals: Dictionary[StringName, int] = {}
	for row: Array in rows:
		var entry: PlayerCaptainEquipmentCatalog.Entry = db.captain_equipment.by_id[StringName(
			str(row[1])
		)]
		for key: StringName in entry.bonuses:
			var company := String(key).begins_with("company_")
			if company and (company_role == &"" or entry.role not in [&"any", company_role]):
				continue
			var cap := DataConvert.to_int(db.rules.captain_equipment.get(key))
			var prior: int = totals.get(key, 0)
			totals[key] = mini(cap, prior + entry.bonuses[key])
	return totals


func write() -> Dictionary:
	var rows: Array[Array] = []
	for id in range(1, items.size() + 1):
		var item := items[id]
		rows.append([item.serial, String(item.kind), item.officer, String(item.slot)])
	return {
		"items": rows,
		"market_day": market_day,
		"sold": sold,
		"forge_day": forge_day,
		"crafted": crafted,
		"honor_rank": honor_rank
	}


func read(raw: Variant, db: GameDB, officers: Dictionary[int, PlayerCaptain]) -> bool:
	var data: Dictionary = raw if raw is Dictionary else {}
	if data.size() != 6 or not data.get("items") is Array:
		return false
	var rows: Array = data["items"]
	var market: Variant = data.get("market_day")
	var forge: Variant = data.get("forge_day")
	var purchases := PlayerCaptain.whole(data.get("sold"))
	var attempts := PlayerCaptain.whole(data.get("crafted"))
	var honor := PlayerCaptain.whole(data.get("honor_rank"))
	if (
		rows.size() > MAX_ITEMS
		or (rows.is_empty() and (purchases > 0 or attempts > 0))
		or not _valid_day(market, purchases)
		or not _valid_day(forge, attempts)
		or purchases < 0
		or purchases >= 1 << db.rules.captain_equipment.market_rank_two_slots
		or attempts < 0
		or attempts > db.rules.captain_equipment.forge_daily_limit
		or honor < 0
		or honor > db.rules.player_captains.max_doctrine_rank
	):
		return false
	var loaded := _read_items(rows, db, officers)
	if loaded.size() != rows.size():
		return false
	items = loaded
	market_day = market
	sold = purchases
	forge_day = forge
	crafted = attempts
	honor_rank = honor
	return true


static func _valid_day(raw: Variant, activity: int) -> bool:
	if not raw is String:
		return false
	var day: String = raw
	if day.length() > 144:
		return false
	if day.is_empty():
		return activity == 0
	var parts := day.split(":")
	return (
		activity > 0
		and parts.size() == 4
		and parts[0].is_valid_int()
		and parts[2].is_valid_int()
		and parts[3].is_valid_int()
		and parts[3].to_int() >= 1
	)


static func _read_items(
	rows: Array, db: GameDB, officers: Dictionary[int, PlayerCaptain]
) -> Dictionary[int, Item]:
	var result: Dictionary[int, Item] = {}
	var occupied: Dictionary[String, bool] = {}
	for row: Variant in rows:
		var fields: Array = row if row is Array else []
		if fields.size() != 4:
			return {}
		var item := Item.new()
		item.serial = PlayerCaptain.whole(fields[0])
		item.kind = StringName(str(fields[1]))
		item.officer = PlayerCaptain.whole(fields[2])
		item.slot = StringName(str(fields[3]))
		var entry: PlayerCaptainEquipmentCatalog.Entry = db.captain_equipment.by_id.get(item.kind)
		if item.serial != result.size() + 1 or entry == null or item.officer < 0:
			return {}
		if item.officer == 0:
			if item.slot != &"":
				return {}
		else:
			var key := "%d:%s" % [item.officer, item.slot]
			if (
				not officers.has(item.officer)
				or item.slot not in SLOTS
				or entry.slot != slot_type(item.slot)
				or occupied.has(key)
			):
				return {}
			occupied[key] = true
		result[item.serial] = item
	return result
