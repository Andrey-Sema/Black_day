class_name StoryOperationRetreat
extends RefCounted
## A strategic decision derived from the immutable native defeat. The native
## receipt is never re-signed or rewritten. Old wounds are outside its deployed
## slots, so the additional penalty can only remove actual original survivors.


static func token(result: StoryOperationResult) -> String:
	return ("black-day.retreat.v1:" + JSON.stringify(result.write())).sha256_text()


static func half(value: int) -> int:
	return (value + 1) >> 1


static func quote(result: StoryOperationResult) -> Dictionary:
	if result == null or result.succeeded() or result.strategic == null or result.ending != "lost":
		return {}
	var finance := result.funding_evidence()
	var facts := result.strategic.originals()
	var ids := facts.keys()
	ids.sort()
	var people := 0
	var lost := 0
	var wounded := 0
	var escaped := 0
	for id: int in ids:
		var fact: Array = facts[id]
		people += DataConvert.to_int(fact[2])
		lost += DataConvert.to_int(fact[6])
		wounded += DataConvert.to_int(fact[4])
		escaped += DataConvert.to_int(fact[5])
	var extra := maxi(0, half(people) - lost)
	var remaining := extra
	var squads: Array[Dictionary] = []
	for id: int in ids:
		var fact: Array = facts[id]
		var fit_extra := mini(remaining, DataConvert.to_int(fact[3]))
		remaining -= fit_extra
		var wound_extra := mini(remaining, DataConvert.to_int(fact[4]))
		remaining -= wound_extra
		var escape_extra := mini(remaining, DataConvert.to_int(fact[5]))
		remaining -= escape_extra
		squads.append(
			{
				"id": id,
				"kind": fact[1],
				"deployed": fact[2],
				"native_lost": fact[6],
				"native_wounded": fact[4],
				"native_escaped": fact[5],
				"extra_fit": fit_extra,
				"extra_wounded": wound_extra,
				"extra_escaped": escape_extra,
				"fit_return": DataConvert.to_int(fact[3]) - fit_extra,
				"wounded_return":
				(
					DataConvert.to_int(fact[4])
					+ DataConvert.to_int(fact[5])
					- wound_extra
					- escape_extra
				)
			}
		)
	if remaining != 0:
		return {}
	var gold := DataConvert.to_int(finance["gold_open"])
	var powder := DataConvert.to_int(finance["powder_open"])
	var gold_native := DataConvert.to_int(finance["gold_spent"])
	var powder_native := (
		DataConvert.to_int(finance["powder_spent"]) + DataConvert.to_int(finance["powder_lost"])
	)
	var gold_loss := maxi(gold_native, half(gold))
	var powder_loss := maxi(powder_native, half(powder))
	return {
		"token": token(result),
		"local_day": result.strategic.completed_days(),
		"people_open": people,
		"people_native_lost": lost,
		"people_native_wounded": wounded,
		"people_native_escaped": escaped,
		"people_extra_lost": extra,
		"people_lost": lost + extra,
		"people_return": people - lost - extra,
		"gold_open": gold,
		"gold_native_lost": gold_native,
		"gold_extra_lost": gold_loss - gold_native,
		"gold_lost": gold_loss,
		"gold_return": gold - gold_loss,
		"powder_open": powder,
		"powder_native_lost": powder_native,
		"powder_extra_lost": powder_loss - powder_native,
		"powder_lost": powder_loss,
		"powder_return": powder - powder_loss,
		"squads": squads
	}


static func adjusted_originals(result: StoryOperationResult) -> Dictionary:
	var decision := quote(result)
	if decision.is_empty():
		return {}
	var facts := result.strategic.originals()
	for row: Dictionary in decision["squads"] as Array:
		var fact: Array = facts[row["id"]]
		for pair: Array in [[3, "extra_fit"], [4, "extra_wounded"], [5, "extra_escaped"]]:
			var loss := DataConvert.to_int(row[pair[1]])
			fact[pair[0]] -= loss
			fact[6] += loss
	return facts
