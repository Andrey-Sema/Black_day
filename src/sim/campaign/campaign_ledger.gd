class_name CampaignLedger
extends RefCounted
## Every change of a campaign's gold, with its reason and day. audit() replays the entries
## against the economy rules: the balance must add up, every entry must be one the game can
## produce (treasury capacity bounds any single credit; income comes once a day, spending
## never adds gold) and the running balance must stay within the active treasury limit.
## A save that changes gold alone fails the audit; amounts above the broad limits and
## duplicate daily payouts are rejected.

## Opening entries (exactly one, first): a new campaign, a story scene carrying gold from the
## previous scene, or a save written before the ledger existed.
const OPENINGS: Array[String] = ["start", "carry", "legacy", "expedition", "drill"]
## Earnings that happen at most once per day ("stores": a story scene's warehouse stores,
## granted when the next scene opens).
const DAILY: Array[String] = [
	"income",
	"assault",
	"raid",
	"ransom",
	"stores",
	"reservists",
	"village",
	"corruption",
	"school_assault",
	"school_raid",
	"smithy",
	"test_daily_gold",
	"evacuation_cargo"
]
const SPENDING: Array[String] = [
	"hire",
	"build",
	"stock",
	"fort",
	"gear",
	"upkeep",
	"food",
	"market",
	"engines",
	"promotion",
	"clinic",
	"captain_training",
	"captain_hire",
	"captain_doctrine",
	"captain_equipment_market",
	"captain_equipment_forge",
	"captain_officers_honor",
	"evacuation_cargo",
]
## Story rewards granted when a scene starts: previous reward, research, relic, specialty.
const MAX_GRANTS: int = 8
## economy.start_gold of the earlier versions.
const PAST_STARTS: Array[int] = [2295, 2515, 2915, 7290]
## Bound rebuild work for a signed save. Long story scenes last ten days, with over 250
## individual transactions on heavily prepared days. Never discard the earlier transactions.
const MAX_ENTRIES: int = 4096
## Most gold one doctrine payment may bring (a morning's income or a battle's royal treasury).
const MAX_TREASURY: int = 20000
const TEST_DAILY_GOLD: int = 5000
const TEST_DAILY_REASON: String = "test_daily_gold"
## Gold of the author's test mode (docs/TEST_MODE.md). Its first entry, of nothing, marks the
## campaign as a trial; such a campaign is never verified.
const TRIAL_REASON: String = "test_gift"

var entries: Array[Dictionary] = []


func record(day: int, reason: String, amount: int) -> void:
	entries.append({"day": day, "reason": reason, "amount": amount})


func reopen(day: int, reason: String, amount: int) -> void:
	entries.clear()
	record(day, reason, amount)


func total() -> int:
	var sum := 0
	for entry in entries:
		sum += DataConvert.to_int(entry["amount"])
	return sum


## Problems with the ledger for a campaign holding [param gold] on [param day]; empty if sound.
## [param progress] widens the bounds for story carry and boons (null: a bare test state).
func audit(
	economy: RulesCatalog.Economy,
	gold: int,
	day: int,
	progress: ProgressRules = null,
	expedition_limit: int = 0
) -> PackedStringArray:
	var problems: PackedStringArray = []
	if entries.is_empty() or str(entries[0]["reason"]) not in OPENINGS:
		problems.append("ledger has no opening entry")
		return problems
	var running := 0
	var daily: Dictionary[String, int] = {}
	var grants := 0
	for index in entries.size():
		var entry := entries[index]
		var reason := str(entry["reason"])
		var amount: int = entry["amount"]
		var on_day: int = entry["day"]
		var problem := _check(economy, progress, reason, amount, index, expedition_limit)
		if problem.is_empty() and (on_day < 1 or on_day > day):
			problem = "day %d outside 1..%d" % [on_day, day]
		if problem.is_empty() and reason in DAILY:
			problem = _repeat(daily, reason, on_day)
		if reason == "relic":
			grants += 1
			if grants > MAX_GRANTS:
				problem = "too many story grants"
		running += amount
		var maximum := maxi(economy.gold_limit, expedition_limit)
		if problem.is_empty() and (running < 0 or running > maximum):
			problem = "balance %d outside 0..%d" % [running, maximum]
		if not problem.is_empty():
			problems.append("entry %d (%s %+d): %s" % [index, reason, amount, problem])
	if running != gold:
		problems.append("ledger adds up to %d, campaign holds %d" % [running, gold])
	return problems


## Counts a daily earning in [param daily]; a problem when the day already had its share.
## A ransom may come twice on a day with a night raid: the raid takes prisoners of its own,
## and the day's assault prisoners may have been released before it.
static func _repeat(daily: Dictionary[String, int], reason: String, day: int) -> String:
	var key := "%s/%d" % [reason, day]
	var allowed := 1
	if reason == "ransom" and daily.has("raid/%d" % day):
		allowed = 2
	daily[key] = daily.get(key, 0) + 1
	if daily[key] > allowed:
		return "second %s on day %d" % [reason, day]
	return ""


static func _check(
	economy: RulesCatalog.Economy,
	progress: ProgressRules,
	reason: String,
	amount: int,
	index: int,
	expedition_limit: int
) -> String:
	if (reason in OPENINGS) != (index == 0):
		return "opening entries come first and only once"
	var limit := Vector2i(0, 0)
	match reason:
		"start":
			# The tests' recorded campaigns keep the opening of their own version.
			var known := amount in PAST_STARTS or amount in economy.challenge_starts()
			var opening := amount if known else economy.start_gold
			limit = Vector2i(opening, opening)
		"carry":
			limit = Vector2i(0, mini(economy.gold_limit, _most_carried(economy, progress)))
		"expedition":
			if expedition_limit <= 0:
				return "expedition balance outside assault"
			limit = Vector2i(1, expedition_limit)
		"legacy":
			limit = Vector2i(0, economy.gold_limit)
		"drill":
			limit = Vector2i(0, economy.start_gold)
		"income":
			# Preserve ledgers signed before the tenement dawn payment fell from 120.
			var rent := maxi(120, economy.tenement_daily) * economy.max_tenements
			limit = Vector2i(0, economy.income + economy.market_income + rent)
		"school_assault", "school_raid", "rent", "assault", "raid", "spoils":
			limit = Vector2i(0, maxi(economy.gold_limit, expedition_limit))
		"stores":
			limit = Vector2i(0, progress.story_warehouse_gold if progress != null else 0)
		"ransom":
			limit = Vector2i(0, CampaignBattle.RANSOM_LIMIT * economy.ransom_per_prisoner)
		"relic":
			limit = Vector2i(0, economy.relic_gold)
		"reservists":
			limit = Vector2i(0, Settlement.MAX_RESERVE * 100)
		"village":
			limit = Vector2i(0, Settlement.MAX_VILLAGE_TAX)
		"treasury":
			limit = Vector2i(0, MAX_TREASURY)
		"smithy":
			limit = Vector2i(0, 1000)  # maximum permitted town.smithy_gold_upgrade_max
		"corruption":
			limit = Vector2i(0, 20000)  # bounded by EventRules and global treasury cap
		TEST_DAILY_REASON:
			limit = Vector2i(0, TEST_DAILY_GOLD)
		TRIAL_REASON:
			limit = Vector2i(0, maxi(economy.gold_limit, expedition_limit))
		"bot_assist":  # tools/act1_bot_assist.gd: the test bot's visible grant (unverified)
			limit = Vector2i(0, economy.gold_limit)
		"demolish":  # CampaignDemolition: part of a tower's or building's price
			limit = Vector2i(0, economy.gold_limit)
		_:
			if reason not in SPENDING:
				return "unknown reason"
			limit = Vector2i(-maxi(economy.gold_limit, expedition_limit), 0)
	if amount < limit.x or amount > limit.y:
		return "amount outside %d..%d" % [limit.x, limit.y]
	return ""


## Largest opening balance of a story scene. Without story progress: base gold and a share of
## the gold limit. With it the previous scene's last battle reward carries whole, and battle
## loot has no cap, so only the gold limit bounds it.
static func _most_carried(economy: RulesCatalog.Economy, progress: ProgressRules) -> int:
	if progress != null:
		return economy.gold_limit
	return economy.story_base_gold + economy.gold_limit / economy.story_gold_carry_divisor


## A capped grant can be zero; only -1 means the dawn is unclaimed.
func test_daily_amount(day: int) -> int:
	for index in range(entries.size() - 1, -1, -1):
		var row := entries[index]
		if DataConvert.to_int(row["day"]) == day and row["reason"] == TEST_DAILY_REASON:
			return DataConvert.to_int(row["amount"])
	return -1


## The caller is an opted-in campaign/test entry point, not a combat rule.
static func grant_test_dawn(state: CampaignState) -> int:
	if state.phase != CampaignState.Phase.MORNING or state.ledger.test_daily_amount(state.day) >= 0:
		return -1
	state.verified = false
	return state.earn(TEST_DAILY_REASON, TEST_DAILY_GOLD)


func is_trial() -> bool:
	return entries.any(func(row: Dictionary) -> bool: return row["reason"] == TRIAL_REASON)


## A trial campaign's battles take TestCommand (BattleSetup.TRIAL).
func stamp(replay: Replay) -> void:
	if is_trial():
		replay.setup[BattleSetup.TRIAL] = true


## Opens the test mode's powers for [param state]. Repeating it changes nothing.
static func mark_trial(state: CampaignState) -> void:
	state.verified = false
	if not state.ledger.is_trial():
		state.earn(TRIAL_REASON, 0)


func to_array() -> Array:
	var rows: Array = []
	for entry in entries:
		rows.append([entry["day"], entry["reason"], entry["amount"]])
	return rows


## Reads rows written by to_array(); false for anything malformed.
func read(raw: Variant) -> bool:
	if not raw is Array or (raw as Array).size() > MAX_ENTRIES:
		return false
	entries.clear()
	for row: Variant in raw as Array:
		if not row is Array or (row as Array).size() != 3:
			return false
		var cells: Array = row
		if not (cells[0] is int or cells[0] is float) or not cells[1] is String:
			return false
		if not (cells[2] is int or cells[2] is float):
			return false
		record(DataConvert.to_int(cells[0]), str(cells[1]), DataConvert.to_int(cells[2]))
	return true
