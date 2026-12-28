extends SceneTree

const RUN := "qa_run"
const SLOT := "qa_slot"
const PROOF := "defense-v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"


func _initialize() -> void:
	var opening := {
		"qa_player": {"gold": 1000},
		"qa_rival": {"gold": 10},
		"qa_supply_company": {},
		"qa_army_stock": {}
	}
	var known: Dictionary = {}
	var grants: Array[Dictionary] = []
	for i in 40:
		var account := "fort_stock_%02d" % i
		opening[account] = {"powder": 1}
		var tax := "holding_%02d_tax" % i
		var stock := "holding_%02d_stock" % i
		known[tax] = {"gold": 2}
		known[stock] = {"powder": 3}
		grants.append({"source": tax, "account": "qa_player", "amounts": {"gold": 2}})
		grants.append({"source": stock, "account": account, "amounts": {"powder": 3}})
	var ledger := StrategicTreasury.start(opening, known)
	var completed := 0
	var cancelled := 0
	for day in range(2, 2924):
		grants[0]["account"] = "qa_rival" if day == 100 else "qa_player"
		if not ledger.post_dawn(day, grants):
			_fail("dawn", day, completed, cancelled, ledger)
			return
		if not ledger.transfer("t%027d" % (day * 2), "qa_player", "qa_supply_company", {"gold": 1}):
			_fail("transfer gold", day, completed, cancelled, ledger)
			return
		if not ledger.transfer(
			"t%027d" % (day * 2 + 1), "fort_stock_39", "qa_army_stock", {"powder": 1}
		):
			_fail("transfer powder", day, completed, cancelled, ledger)
			return
		completed += 1
		if day % 30 == 0:
			var req := StoryOperationRequest.make(
				"qa_op_%d" % day, "qa_army", "qa_defense", "qa_fort", day
			)
			if (
				not ledger.reserve_from(
					req,
					{"gold": "qa_player", "powder": "fort_stock_39"},
					{"gold": 10, "powder": 1},
					RUN,
					SLOT
				)
				or not ledger.cancel(StoryOperationCancellation._issue(RUN, SLOT, req, PROOF))
			):
				_fail("reserve/cancel", day, completed, cancelled, ledger)
				return
			cancelled += 1
	var text := JSON.stringify(ledger.write())
	var reopened := StrategicTreasury.read(JSON.parse_string(text))
	if (
		reopened == null
		or JSON.stringify(reopened.write()) != text
		or reopened.last_dawn() != 2923
		or reopened.balance("qa_supply_company") != 2922
		or reopened.balance("qa_army_stock", "powder") != 2922
		or reopened.balance("qa_rival") != 12
		or reopened.balance("qa_player") != 1000 + 2922 * 80 - 2922 - 2
		or reopened.balance("fort_stock_39", "powder") != 1 + 2922 * 2
		or reopened.transfer("t%027d" % 4, "qa_player", "qa_supply_company", {"gold": 1})
		or reopened.post_dawn(2923, grants)
		or reopened.reserve(
			StoryOperationRequest.make("qa_op_30", "qa_army", "qa_defense", "qa_fort", 2923),
			"qa_player",
			{"gold": 1},
			RUN,
			SLOT
		)
	):
		_fail("roundtrip", 2923, completed, cancelled, ledger)
		return
	print(
		(
			"TREASURY_PAYMENT_LONG_PASS bytes=%d dawns=%d payments=%d cancellations=%d rows=%d accounts=%d"
			% [
				text.length(),
				completed,
				completed * 2,
				cancelled,
				completed * 3 + cancelled * 2,
				opening.size()
			]
		)
	)
	quit(0)


func _fail(
	why: String, day: int, completed: int, cancelled: int, ledger: StrategicTreasury
) -> void:
	print(
		(
			"TREASURY_PAYMENT_LONG_FAIL reason=%s day=%d completed=%d cancellations=%d bytes=%d"
			% [why, day, completed, cancelled, JSON.stringify(ledger.write()).length()]
		)
	)
	quit(1)
