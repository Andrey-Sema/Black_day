class_name StoryOperationDayChain
extends RefCounted
## A funded author's defence across several real campaign days. The enclosing
## BattleSave signs this journal beside the exact current native replay. No
## day is a new deposit; only the final native result can settle the map.
## Original fit slots form an expedition: the newly wounded and routed are
## withheld until the operation ends, alongside the original strategic wounds.
## Local gifts/clinic recovery are not additional permanent deployed people.

const KEY := "story_operation_day_chain_v1"
const VERSION := 1
const MAX_BYTES := 192 * 1024
const MAX_DAYS := StoryCatalog.MAX_DAYS
const Returns = preload("res://src/sim/story/story_operation_return_capture.gd")
const GoldWire = preload("res://src/sim/story/strategic_treasury_wire.gd")

var duration: int
var opening: Dictionary
var roster: StrategicArmyRoster
var opening_digest: String
var days: Array[Dictionary] = []
var _facts: Dictionary[int, Array] = {}
var _xp: Dictionary[int, int] = {}
var _book: Array[Array] = []
var _gold: int
var _powder: int
var _reserve_powder: int
var _spent_powder: int
var _lost_powder: int
var _ticks: int


static func start(state: CampaignState, manifest: Dictionary) -> StoryOperationDayChain:
	if state == null or state.day != 1 or state.duration < 2:
		return null
	var opening_roster := StrategicArmyRoster.capture("operation_army", state, 1)
	if opening_roster == null:
		return null
	return read(
		{
			"v": VERSION,
			"duration": state.duration,
			"opening": manifest,
			"roster": opening_roster.write(),
			"start": CampaignCodec.encode(state).sha256_text(),
			"days": []
		}
	)


func write() -> Dictionary:
	return {
		"v": VERSION,
		"duration": duration,
		"opening": opening.duplicate(true),
		"roster": roster.write(),
		"start": opening_digest,
		"days": days.duplicate(true)
	}


static func read(raw: Variant) -> StoryOperationDayChain:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if (
		row.size() != 6
		or GoldWire.number(row.get("v")) != VERSION
		or not StoryOperationReturn.valid_digest(row.get("start"))
		or not row.get("days") is Array
	):
		return null
	var chain := StoryOperationDayChain.new()
	chain.duration = GoldWire.number(row.get("duration"))
	chain.opening = Returns.manifest(row.get("opening"))
	chain.roster = StrategicArmyRoster.read(row.get("roster"))
	chain.opening_digest = row["start"]
	var rows: Array = row["days"]
	if (
		chain.duration < 2
		or chain.duration > MAX_DAYS
		or chain.opening.is_empty()
		or chain.roster == null
		or chain.roster.army_id() != "operation_army"
		or chain.roster.day() != 1
		or rows.size() > chain.duration
	):
		return null
	chain._gold = chain.opening["gold"]
	chain._powder = chain.opening["powder"]
	chain._reserve_powder = chain._powder
	for squad: Dictionary in chain.roster.squads():
		var fit: int = squad["fit"]
		if fit > 0:
			var id: int = squad["id"]
			chain._facts[id] = [id, squad["kind"], fit, fit, 0, 0, 0, id, 0]
			chain._xp[id] = DataConvert.to_int(squad["xp"])
	if chain._facts.is_empty():
		return null
	for value: Variant in rows:
		if not value is Dictionary or not chain._apply(value as Dictionary):
			return null
	if JSON.stringify(chain.write()).to_utf8_buffer().size() > MAX_BYTES:
		return null
	return chain


func local_day() -> int:
	return days.size() + 1


func ticks() -> int:
	return _ticks


func active_digest() -> String:
	return opening_digest if days.is_empty() else str(days[-1]["next"])


func active_matches(state: CampaignState) -> bool:
	if (
		state == null
		or state.day != local_day()
		or state.duration != duration
		or state.phase != CampaignState.Phase.ASSAULT
	):
		return false
	return (
		CampaignCodec.encode(state).sha256_text() == active_digest()
		and state.gold == _gold
		and state.powder == _powder
		and _book_matches(state.ledger.to_array())
	)


func authored_matches(state: CampaignState) -> bool:
	if state == null or state.duration != duration:
		return false
	for row: Dictionary in days:
		var terms := SceneCalendar.terms(state, DataConvert.to_int(row["day"]))
		if terms.is_empty() != (row["ticks"] == 0):
			return false
	return true


## The per-day native transaction sees the actual local purse/stock. The initial
## manifest remains the only strategic reservation identity.
func day_manifest(state: CampaignState) -> Dictionary:
	var manifest := {
		"gold": state.gold, "powder": state.powder, "roster_digest": opening["roster_digest"]
	}
	if opening.has("plan_digest"):
		manifest["plan_digest"] = opening["plan_digest"]
	return manifest


func _book_matches(book: Array) -> bool:
	if book.size() != _book.size() + 1 or book[0] != [1, "carry", opening["gold"]]:
		return false
	return book.slice(1) == _book


## Before another morning, only the actual surviving fit slots continue. A
## fresh local gift, clinic resurrection or routine recovery does not turn an
## already withdrawn expedition fighter into a second native deployment.
func project_fit(state: CampaignState, today: Array = [], today_xp: Array = []) -> bool:
	var fit_by_id := {}
	for id: int in _facts:
		fit_by_id[id] = _facts[id][3]
	if not today.is_empty():
		for fact: Array in today:
			if fact[0] > 0:
				if not fit_by_id.has(fact[0]) or fit_by_id[fact[0]] != fact[2]:
					return false
				fit_by_id[fact[0]] = fact[3]
	var xp := _xp.duplicate()
	for observation: Array in today_xp:
		xp[observation[0]] = observation[1]
	var rows: Array[Dictionary] = []
	for original: Dictionary in roster.squads():
		var fit: int = fit_by_id.get(original["id"], 0)
		if fit <= 0:
			continue
		var row := {
			"id": original["id"],
			"kind": original["kind"],
			"fit": fit,
			"wounded": [] as Array[int],
			"xp": xp.get(original["id"], original["xp"]),
			"gear": original["gear"]
		}
		row.merge(original["options"] as Dictionary)
		rows.append(row)
	state.roster = rows
	state.next_id = DataConvert.to_int(roster.write()["next_id"])
	state.captains.prune(state)
	return true


## Commit a completed local day and its real dawn (if a following day exists).
## `before_text` is the signed pre-day state that the native owner actually
## accepted. `next` is after the authored next morning or final outcome.
func completed_day(
	before_text: String, tick: int, proof: String, facts: Dictionary, next: CampaignState
) -> StoryOperationDayChain:
	if next == null or before_text.sha256_text() != active_digest():
		return null
	var book := next.ledger.to_array()
	if book.size() < _book.size() + 1 or not _book_matches(book.slice(0, _book.size() + 1)):
		return null
	var row := {
		"day": local_day(),
		"ticks": tick,
		"proof": proof,
		"start": before_text.sha256_text(),
		"next": CampaignCodec.encode(next).sha256_text(),
		"gold_rows": book.slice(_book.size() + 1),
		"powder_before": facts.get("powder_before", _powder),
		"powder_spent": facts.get("powder_spent", 0),
		"powder_lost": facts.get("powder_lost", 0),
		"powder_return": facts.get("powder_return", _powder),
		"powder_next": next.powder,
		"squads": facts.get("squads", [])
	}
	if opening.has("plan_digest"):
		row["experience"] = facts.get("experience", [])
	var raw := write()
	var entries: Array = raw["days"]
	entries.append(row)
	return read(raw)


func continues(previous: StoryOperationDayChain) -> bool:
	return (
		previous != null
		and duration == previous.duration
		and opening == previous.opening
		and roster.write() == previous.roster.write()
		and opening_digest == previous.opening_digest
		and days.size() >= previous.days.size()
		and days.slice(0, previous.days.size()) == previous.days
	)


func _apply(row: Dictionary) -> bool:
	if (
		not _day_head(row)
		or not _apply_facts(row)
		or not _apply_experience(row)
		or not _wallet(row)
		or not _stocks(row)
	):
		return false
	_ticks += GoldWire.number(row["ticks"])
	var normalized := row.duplicate(true)
	for key: String in [
		"day",
		"ticks",
		"powder_before",
		"powder_spent",
		"powder_lost",
		"powder_return",
		"powder_next"
	]:
		normalized[key] = GoldWire.number(row[key])
	days.append(normalized)
	return true


func _day_head(row: Dictionary) -> bool:
	if (
		row.size() != 12 + int(opening.has("plan_digest"))
		or GoldWire.number(row.get("day")) != local_day()
		or row.get("start") != active_digest()
		or not StoryOperationReturn.valid_digest(row.get("next"))
		or not row.get("proof") is String
		or not row.get("squads") is Array
		or not row.get("gold_rows") is Array
	):
		return false
	var tick := GoldWire.number(row.get("ticks"))
	return (
		(tick == 0 and row["proof"] == "" and (row["squads"] as Array).is_empty())
		or (
			tick > 0
			and StoryOperationResult.valid_proof(row["proof"] as String)
			and str(row["proof"]).begins_with("defense-v")
		)
	)


func _apply_facts(row: Dictionary) -> bool:
	if GoldWire.number(row["ticks"]) == 0:
		return true
	var taken := {}
	var previous := 0
	for value: Variant in row["squads"] as Array:
		var fact := StoryOperationReturn._squad(value, previous)
		if fact.is_empty() or fact[8] != 0:
			return false  # local battle hire/assault not supported by this defence bridge
		previous = fact[7]
		var id: int = fact[0]
		if id == 0:
			continue
		var old: Array = _facts.get(id, [])
		if old.is_empty() or taken.has(id) or old[1] != fact[1] or old[3] != fact[2]:
			return false
		taken[id] = true
		old[3] = fact[3]
		for index in range(4, 7):
			old[index] += fact[index]
	for id: int in _facts:
		if not taken.has(id) and _facts[id][3] > 0:
			return false
	return true


func _apply_experience(row: Dictionary) -> bool:
	if not opening.has("plan_digest"):
		return true
	var originals := {}
	for fact: Array in row["squads"] as Array:
		if fact[0] > 0:
			originals[DataConvert.to_int(fact[0])] = fact
	var observed: Variant = StoryOperationReturn.experience_rows(row.get("experience"), originals)
	if observed == null:
		return false
	for entry: Array in observed as Array:
		var id: int = entry[0]
		var value: int = entry[1]
		if not _xp.has(id) or value < _xp[id]:
			return false
		_xp[id] = value
	return true


func _wallet(row: Dictionary) -> bool:
	var day := local_day()
	for value: Variant in row["gold_rows"] as Array:
		if not value is Array or (value as Array).size() != 3:
			return false
		var entry: Array = value
		var on := GoldWire.number(entry[0])
		var amount := GoldWire.number(entry[2])
		if (
			(on != day and (on != day + 1 or day == duration))
			or not GoldWire.id(entry[1])
			or not (entry[2] is int or entry[2] is float)
			or entry[2] != amount
			or (_book.size() > 0 and _book[-1][0] > on)
		):
			return false
		if amount < 0 and entry[1] not in CampaignLedger.SPENDING:
			return false
		if entry[1] in CampaignLedger.OPENINGS:
			return false
		_gold += amount
		if _gold < 0:
			return false
		_book.append([on, entry[1], amount])
	return _book.size() <= StoryOperationReturn.MAX_GOLD_ROWS


func _stocks(row: Dictionary) -> bool:
	var before := GoldWire.number(row.get("powder_before"))
	var spent := GoldWire.number(row.get("powder_spent"))
	var lost := GoldWire.number(row.get("powder_lost"))
	var left := GoldWire.number(row.get("powder_return"))
	var following := GoldWire.number(row.get("powder_next"))
	if (
		before != _powder
		or spent < 0
		or lost < 0
		or left < 0
		or following < 0
		or before != spent + lost + left
	):
		return false
	if GoldWire.number(row["ticks"]) == 0 and (spent != 0 or lost != 0):
		return false
	var used := mini(_reserve_powder, spent)
	_spent_powder += used
	_reserve_powder -= used
	var gone := mini(_reserve_powder, lost + maxi(0, left - following))
	_lost_powder += gone
	_reserve_powder -= gone
	_powder = following  # dawn production is local-only, not a new reserve
	return _reserve_powder <= _powder


func digest() -> String:
	return JSON.stringify(write()).sha256_text()


func receipt_prefix(result: StoryOperationReturn, local_tick: int) -> bool:
	if result == null or not result.multiday() or result.completed_days() != local_day():
		return false
	var record: Dictionary = result.write()["calendar"]
	if record["duration"] != duration or record["prefix"] != digest():
		return false
	var proofs: Array = record["proofs"]
	for i: int in days.size():
		var entry: Dictionary = days[i]
		if proofs[i] != [entry["day"], entry["ticks"], entry["proof"]]:
			return false
	return (
		proofs[-1][1] >= local_tick
		and (result.funding_evidence()["gold_rows"] as Array).slice(0, _book.size()) == _book
	)


func finish(allow_early := false) -> StoryOperationReturn:
	if (
		days.is_empty()
		or (not allow_early and days.size() != duration)
		or GoldWire.number(days[-1]["ticks"]) <= 0
	):
		return null
	var squad_facts: Array[Array] = []
	for id: int in _facts:
		squad_facts.append(_facts[id])
	squad_facts.sort_custom(func(a: Array, b: Array) -> bool: return a[7] < b[7])
	var spent := 0
	var credits := 0
	for entry: Array in _book:
		spent += maxi(0, -DataConvert.to_int(entry[2]))
		credits += maxi(0, DataConvert.to_int(entry[2]))
	var gold: int = opening["gold"]
	var reserved_spent := mini(gold, spent)
	var prefix := write()
	(prefix["days"] as Array).pop_back()
	var summary: Array[Array] = []
	for row: Dictionary in days:
		summary.append([row["day"], row["ticks"], row["proof"]])
	var raw := {
		"v": StoryOperationReturn.MULTIDAY_VERSION,
		"roster": opening["roster_digest"],
		"calendar":
		{
			"duration": duration,
			"proofs": summary,
			"digest": digest(),
			"prefix": JSON.stringify(prefix).sha256_text()
		},
		"finance":
		{
			"gold_open": gold,
			"gold_spent": reserved_spent,
			"gold_local_spent": spent - reserved_spent,
			"gold_local_credits": credits,
			"gold_return": gold - reserved_spent,
			"gold_rows": _book,
			"powder_open": opening["powder"],
			"powder_spent": _spent_powder,
			"powder_lost": _lost_powder,
			"powder_return": _reserve_powder
		},
		"squads": squad_facts
	}
	if opening.has("plan_digest"):
		var observations: Array[Array] = []
		for fact: Array in squad_facts:
			if (
				(
					DataConvert.to_int(fact[3])
					+ DataConvert.to_int(fact[4])
					+ DataConvert.to_int(fact[5])
				)
				> 0
			):
				observations.append([fact[0], _xp[fact[0]]])
		observations.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		raw["v"] = StoryOperationReturn.RETINUE_MULTIDAY_VERSION
		raw["plan"] = opening["plan_digest"]
		raw["experience"] = observations
	return StoryOperationReturn.read(raw)
