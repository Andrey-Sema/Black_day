class_name StoryOperationReturnCapture
extends RefCounted
## Constructs the return from the already checked native army and local book.
## It is not an alternate simulation and never reads an unverified combat snapshot.

const SQUAD_STRIDE := 5
const TROOP_STRIDE := 4

var _manifest: Dictionary
var _rows: Array[Array] = []
var _gold_spent: int
var _powder_spent: int
var _powder_lost: int
var _powder_return: int
var _xp_open: Dictionary[int, int] = {}


static func manifest(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var values: Dictionary = raw
	if (
		values.size() != 3 + int(values.has("plan_digest"))
		or not StoryOperationReturn.valid_digest(values.get("roster_digest"))
	):
		return {}
	var gold_raw: Variant = values.get("gold")
	var powder_raw: Variant = values.get("powder")
	if not (gold_raw is int or gold_raw is float) or not (powder_raw is int or powder_raw is float):
		return {}
	var gold := SquadCommand.read_int(gold_raw)
	var powder := SquadCommand.read_int(powder_raw)
	if gold < 0 or powder < 0:
		return {}
	var result := {"gold": gold, "powder": powder, "roster_digest": values["roster_digest"]}
	if values.has("plan_digest"):
		if not StoryOperationReturn.valid_digest(values["plan_digest"]):
			return {}
		result["plan_digest"] = values["plan_digest"]
	return result


## Before native admission or before converting the exact result, require a bijection
## between all deployed original squads and the proposal. A spawn that failed or an
## unsupported troop is not silently removed from the permanent army.
static func deployment(state: CampaignState, world: SimWorld, check_fit: bool) -> Dictionary:
	var out := {}
	var mapping := world.supplies.deployment
	var team := int(state.story_assault)
	for row: Dictionary in state.roster:
		var fit := DataConvert.to_int(row["fit"])
		var stable := DataConvert.to_int(row["id"])
		var native: int = mapping.get(stable, 0)
		if fit == 0 and native == 0:
			continue
		if fit <= 0 or native < 1 or out.has(native):
			return {}
		if check_fit:
			var squad := world.get_squad(native)
			if (
				squad == null
				or squad.team != team
				or String(squad.def.id) != row["kind"]
				or squad.members.size() != fit
			):
				return {}
		out[native] = {"id": stable, "fit": fit, "kind": str(row["kind"])}
	return out if out.size() == mapping.size() else {}


## The session owner has validated each tuple and reconstructed native squad slots,
## phase, fort, script, and expedition logistics before calling this.
static func observe(
	state: CampaignState,
	world: SimWorld,
	raw: Dictionary,
	kinds: Array[StringName],
	spec: Dictionary
) -> StoryOperationReturnCapture:
	var binding := manifest(spec)
	var mapping := deployment(state, world, false)
	if binding.is_empty() or mapping.is_empty():
		return null
	var value := StoryOperationReturnCapture.new()
	value._manifest = binding
	if binding.has("plan_digest"):
		for row: Dictionary in state.roster:
			value._xp_open[DataConvert.to_int(row["id"])] = DataConvert.to_int(row["xp"])
	if not value._roster(state, world, raw, kinds, mapping) or not value._stocks(state, raw):
		return null
	return value


func _roster(
	state: CampaignState,
	world: SimWorld,
	raw: Dictionary,
	kinds: Array[StringName],
	mapping: Dictionary
) -> bool:
	var price_by_slot := {}
	if state.story_assault:
		var assault := world.assault_player
		for hire: SimSquad in assault.hired:
			var price: int = assault.offers.get(hire.def.id, 0)
			if price < 1 or price_by_slot.has(hire.id) or mapping.has(hire.id):
				return false
			price_by_slot[hire.id] = price
	var squads: PackedInt64Array = raw["squads"]
	var troops: PackedInt64Array = raw["troops"]
	var cursor := 0
	var matched := 0
	var priced := 0
	for i in range(0, squads.size(), SQUAD_STRIDE):
		var count := squads[i + 1]
		var native := 1 + i / SQUAD_STRIDE
		if squads[i] == int(state.story_assault):
			var kind := String(kinds[troops[cursor + 1]])
			var origin: Dictionary = mapping.get(native, {})
			if not origin.is_empty():
				if origin["kind"] != kind or origin["fit"] != count:
					return false
				matched += 1
			var price: int = price_by_slot.get(native, 0)
			priced += int(price > 0)
			var info := _disposition(troops, cursor, count, bool(squads[i + 2]), squads[i + 3])
			if info[3] < 0 or _rows.size() >= StoryOperationReturn.MAX_SQUADS:
				return false
			_rows.append(
				[
					origin.get("id", 0),
					kind,
					count,
					info[0],
					info[1],
					info[2],
					info[3],
					native,
					price
				]
			)
		cursor += count * TROOP_STRIDE
	return matched == mapping.size() and priced == price_by_slot.size()


static func _disposition(
	troops: PackedInt64Array, first: int, count: int, routed: bool, escaped: int
) -> PackedInt64Array:
	var fit := 0
	var injured := 0
	for i in count:
		var at := first + i * TROOP_STRIDE
		var hp := troops[at + 2]
		if hp > 0:
			if CampaignCasualties.battle_unfit(routed, hp, troops[at + 3]):
				injured += 1
			else:
				fit += 1
	return PackedInt64Array([fit, injured, escaped, count - fit - injured - escaped])


func _stocks(state: CampaignState, raw: Dictionary) -> bool:
	var reserved: int = _manifest["powder"]
	if state.story_assault:
		# The expedition camp has its own supplied stock and no ABI97 per-source
		# powder journal. This bounded route carries no strategic powder into it.
		_gold_spent = raw["spent"]
		return reserved == 0
	_gold_spent = 0
	_powder_spent = raw["powder_spent"]
	_powder_return = raw["powder"]
	_powder_lost = reserved - _powder_spent - _powder_return
	return (
		_powder_spent >= 0
		and _powder_return >= 0
		and _powder_lost >= 0
		and (_powder_lost == 0 or raw["warehouse_lost"])
	)


func finish(before: Array, state: CampaignState) -> StoryOperationReturn:
	var ledger := state.ledger.to_array()
	var gold: int = _manifest["gold"]
	if (
		before.size() != 1
		or before[0][2] != gold
		or not state.audit().is_empty()
		or before != ledger.slice(0, before.size())
	):
		return null
	var entries := ledger.slice(before.size())
	var spent := 0
	var credited := 0
	for item: Array in entries:
		var amount: int = item[2]
		spent += maxi(0, -amount)
		credited += maxi(0, amount)
	if spent != _gold_spent or spent > gold or gold + credited - spent != state.gold:
		return null
	var out := {
		"v": StoryOperationReturn.VERSION,
		"roster": _manifest["roster_digest"],
		"finance":
		{
			"gold_open": gold,
			"gold_spent": spent,
			"gold_local_credits": credited,
			"gold_return": gold - spent,
			"powder_open": _manifest["powder"],
			"powder_spent": _powder_spent,
			"powder_lost": _powder_lost,
			"powder_return": _powder_return,
			"gold_rows": entries,
		},
		"squads": _rows,
	}
	if _manifest.has("plan_digest"):
		var xp: Variant = _settled_experience(state)
		if xp == null:
			return null
		out["v"] = StoryOperationReturn.RETINUE_VERSION
		out["plan"] = _manifest["plan_digest"]
		out["experience"] = xp
	return StoryOperationReturn.read(out)


## One genuine local day of a longer funded defence. Unlike finish(), this
## does not claim the strategic opening or make a treasury return. The day
## owner has checked the exact arena; verify the actual appended local book.
func daily(before: Array, state: CampaignState) -> Dictionary:
	var ledger := state.ledger.to_array()
	if (
		before.is_empty()
		or not state.audit().is_empty()
		or before != ledger.slice(0, before.size())
	):
		return {}
	var balance := 0
	for entry: Array in before:
		balance += DataConvert.to_int(entry[2])
	if balance != _manifest["gold"]:
		return {}
	var spent := 0
	var earned := 0
	for entry: Array in ledger.slice(before.size()):
		var amount := DataConvert.to_int(entry[2])
		spent += maxi(0, -amount)
		earned += maxi(0, amount)
	if spent != _gold_spent or balance + earned - spent != state.gold:
		return {}
	var out := {
		"squads": _rows.duplicate(true),
		"powder_before": _manifest["powder"],
		"powder_spent": _powder_spent,
		"powder_lost": _powder_lost,
		"powder_return": _powder_return
	}

	if _manifest.has("plan_digest"):
		var xp: Variant = _settled_experience(state)
		if xp == null:
			return {}
		out["experience"] = xp
	return out


func _settled_experience(state: CampaignState) -> Variant:
	var by_id := {}
	for row: Dictionary in state.roster:
		by_id[DataConvert.to_int(row["id"])] = DataConvert.to_int(row["xp"])
	var observations: Array[Array] = []
	for fact: Array in _rows:
		var id := DataConvert.to_int(fact[0])
		if (
			id <= 0
			or (
				(
					DataConvert.to_int(fact[3])
					+ DataConvert.to_int(fact[4])
					+ DataConvert.to_int(fact[5])
				)
				== 0
			)
		):
			continue
		if (
			not by_id.has(id)
			or not _xp_open.has(id)
			or DataConvert.to_int(by_id[id]) < _xp_open[id]
		):
			return null
		observations.append([id, by_id[id]])
	observations.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return observations
