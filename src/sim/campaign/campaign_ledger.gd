class_name CampaignLedger
extends RefCounted
## Every change of a campaign's gold, with its reason and day. audit() replays the entries
## against the economy rules: the balance must add up, every entry must be one the game can
## produce (a battle reward pays for every kill without a cap, so it is bounded by gold_limit
## only; income comes once a day, spending never adds gold) and the running balance
## must stay within 0..gold_limit.
## A hand-edited save or a memory editor that changes gold alone fails the audit, and even a
## forged ledger cannot claim more gold than honest play could earn.

## Opening entries (exactly one, first): a new campaign, a story scene carrying gold from the
## previous scene, or a save written before the ledger existed.
const OPENINGS: Array[String] = ["start", "carry", "legacy"]
## Earnings that happen at most once per day ("stores": a story scene's warehouse stores,
## granted when the next scene opens).
const DAILY: Array[String] = ["income", "assault", "raid", "ransom", "stores"]
const SPENDING: Array[String] = ["hire", "build", "stock", "fort", "gear", "upkeep"]
## Story rewards granted when a scene starts: previous reward, research, relic, specialty.
const MAX_GRANTS: int = 8
## Entries a save may hold (a three-day campaign writes a few dozen).
const MAX_ENTRIES: int = 400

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
	economy: RulesCatalog.Economy, gold: int, day: int, progress: ProgressRules = null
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
		var problem := _check(economy, progress, reason, amount, index)
		if problem.is_empty() and (on_day < 1 or on_day > day):
			problem = "day %d outside 1..%d" % [on_day, day]
		if problem.is_empty() and reason in DAILY:
			problem = _repeat(daily, reason, on_day)
		if reason == "relic":
			grants += 1
			if grants > MAX_GRANTS:
				problem = "too many story grants"
		running += amount
		if problem.is_empty() and (running < 0 or running > economy.gold_limit):
			problem = "balance %d outside 0..%d" % [running, economy.gold_limit]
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
	economy: RulesCatalog.Economy, progress: ProgressRules, reason: String, amount: int, index: int
) -> String:
	if (reason in OPENINGS) != (index == 0):
		return "opening entries come first and only once"
	var limit := Vector2i(0, 0)
	match reason:
		"start":
			limit = Vector2i(economy.start_gold, economy.start_gold)
		"carry":
			limit = Vector2i(0, mini(economy.gold_limit, _most_carried(economy, progress)))
		"legacy":
			limit = Vector2i(0, economy.gold_limit)
		"income":
			var rent := economy.tenement_daily * economy.max_tenements
			limit = Vector2i(0, economy.income + economy.market_income + rent)
		"rent":
			var most := CampaignBattle.MAX_RENT_KILLS * economy.tenement_kill_gold
			limit = Vector2i(0, most * economy.max_tenements)
		"assault":
<<<<<<< HEAD
			limit = Vector2i(0, _best(economy, progress, economy.assault_reward))
		"raid":
			limit = Vector2i(0, _best(economy, progress, economy.raid_reward))
		"stores":
			limit = Vector2i(0, progress.story_warehouse_gold if progress != null else 0)
=======
			limit = Vector2i(0, economy.gold_limit)
		"raid":
			limit = Vector2i(0, economy.gold_limit)
>>>>>>> claude/game-balance-mechanics-gr5o5t
		"ransom":
			limit = Vector2i(0, CampaignBattle.RANSOM_LIMIT * economy.ransom_per_prisoner)
		"relic":
			limit = Vector2i(0, economy.relic_gold)
		_:
			if reason not in SPENDING:
				return "unknown reason"
			limit = Vector2i(-economy.gold_limit, 0)
	if amount < limit.x or amount > limit.y:
		return "amount outside %d..%d" % [limit.x, limit.y]
	return ""


## Largest battle reward for base [param base]: full loot, the best rating multiplier and the
## story reward boon.
static func _best(economy: RulesCatalog.Economy, progress: ProgressRules, base: int) -> int:
	var rating := maxi(economy.flawless_reward_percent, economy.light_loss_reward_percent)
	var amount := (base + economy.loot_cap) * rating / 100
	return amount * progress.boon_reward_percent / 100 if progress != null else amount


## Largest opening balance of a story scene: base gold, the previous scene's last battle
## reward carried whole (an assault and a raid at most) and a share of the gold limit.
static func _most_carried(economy: RulesCatalog.Economy, progress: ProgressRules) -> int:
	var most := economy.story_base_gold + economy.gold_limit / economy.story_gold_carry_divisor
	if progress != null:
		var rewards := (
			_best(economy, progress, economy.assault_reward)
			+ _best(economy, progress, economy.raid_reward)
		)
		most += rewards * progress.story_reward_carry_percent / 100
	return most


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
