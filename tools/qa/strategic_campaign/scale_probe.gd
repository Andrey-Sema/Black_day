extends Node
## Combined v4 checkpoint size/readback probe. No game balance or performance claim.

const StateFixture = preload("res://tests/sim/test_story_strategic_checkpoint.gd")
const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const Tx = preload("res://src/core/story_strategic_transactions.gd")
const RUN := "qa_estate_capacity"
const SLOT := "scale"
const DAY := 2923
const STORES := 40
const ARMIES := 112


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var roads := _road_nodes()
	var turn := _long_turn(roads)
	if turn == null:
		get_tree().quit(1)
		return
	var estate := _estate(turn, roads)
	var author := StateFixture.new()
	var story := author._full_narrative()
	if not author.failures.is_empty() or estate.is_empty():
		get_tree().quit(1)
		return
	var snapshot := StoryStrategicSnapshot.capture(RUN, story, turn, SLOT)
	var combined := Tx.open(snapshot, estate)
	if combined == null:
		get_tree().quit(1)
		return
	var text := Store.encode_strategic(RUN, SLOT, combined)
	var bytes := text.to_utf8_buffer().size()
	var wrapper: Dictionary = DataConvert.parse_json(text)
	var payload: Dictionary = wrapper.get("payload", {})
	var strategic: Dictionary = payload.get("strategic", {})
	var parsed_estate: Dictionary = strategic.get("estate", {})
	var parsed_rosters: Dictionary = parsed_estate.get("rosters", {})
	var error := Store.save_strategic_slot(RUN, SLOT, combined)
	var restored := Store.load_strategic_slot(RUN, SLOT, turn.road_map())
	var ok := (
		error == OK
		and restored != null
		and bytes > Store.MAX_BYTES
		and bytes <= Store.ESTATE_MAX_BYTES
		and text == Store.encode_strategic(RUN, SLOT, restored)
	)
	print(
		"STRATEGIC_CAMPAIGN_SCALE ",
		(
			JSON
			. stringify(
				{
					"ok": ok,
					"save_error": error,
					"restored": restored != null,
					"days": DAY - 1,
					"sites": STORES,
					"sources": STORES * 2,
					"payments": (DAY - 1) * 2,
					"armies": ARMIES,
					"rosters": combined.estate.rosters.size(),
					"roster_bytes": JSON.stringify(estate["rosters"]).to_utf8_buffer().size(),
					"json_numeric_roster_bytes":
					JSON.stringify(parsed_rosters).to_utf8_buffer().size(),
					"ledger_bytes": JSON.stringify(estate["treasury"]).to_utf8_buffer().size(),
					"signed_bytes": bytes,
					"limit": Store.ESTATE_MAX_BYTES,
				}
			)
		)
	)
	get_tree().quit(0 if ok else 1)


func _road_nodes() -> PackedStringArray:
	var roads := PackedStringArray()
	for i in StrategicRoadMap.MAX_NODES:
		roads.append("n%027d" % i)
	return roads


func _long_turn(nodes: PackedStringArray) -> StrategicTurn:
	var roads: Array[Dictionary] = []
	for i in range(1, nodes.size()):
		roads.append({"a": nodes[i - 1], "b": nodes[i], "minutes": 1})
	var map := StrategicRoadMap.read({"nodes": Array(nodes), "roads": roads})
	var origins := {}
	for i: int in ARMIES:
		origins["a%027d" % i] = nodes[0]
	var turn := StrategicTurn.start(map, origins)
	if turn == null:
		return null
	var target := (DAY - 1) * StrategicTurn.DAY_MINUTES
	while turn.minute() < target:
		if turn.advance(target - turn.minute()) <= 0:
			return null
	var routes := 0
	for army: String in origins:
		if turn.plan(army, nodes):
			routes += 1
	return turn if routes >= 29 and routes < ARMIES else null


func _estate(turn: StrategicTurn, nodes: PackedStringArray) -> Dictionary:
	var catalog := _holdings(turn.road_map(), nodes)
	var holdings := StrategicHoldings.start(catalog)
	if holdings == null:
		return {}
	var treasury := _ledger(catalog, holdings)
	if treasury == null:
		return {}
	var rosters := _packed_rosters()
	return {
		"version": StoryStrategicEstate.VERSION,
		"catalog": catalog.write(),
		"holdings": holdings.write(),
		"treasury": treasury.write(),
		"rosters": rosters,
		"permits": {},
		"recovery_days": 2,
		"chain_stop": {},
	}


func _holdings(map: StrategicRoadMap, nodes: PackedStringArray) -> StrategicHoldingCatalog:
	var sites: Array[Dictionary] = []
	for index: int in STORES:
		(
			sites
			. append(
				{
					"id": "site_%02d" % index,
					"node": nodes[index],
					"title": "first",
					"controller": "first",
					"stock": "store_%02d" % index,
					"yields":
					[
						{
							"source": "tax_%02d" % index,
							"beneficiary": "controller",
							"access": "aligned",
							"amounts": {"gold": 1},
						},
						{
							"source": "powder_%02d" % index,
							"beneficiary": "stock",
							"access": "controlled",
							"amounts": {"powder": 1},
						},
					],
				}
			)
		)
	return (
		StrategicHoldingCatalog
		. read(
			map,
			{
				"version": 1,
				"actors": {"first": "first_treasury", "second": "second_treasury"},
				"sites": sites,
				"policies": [],
			}
		)
	)


func _ledger(catalog: StrategicHoldingCatalog, holdings: StrategicHoldings) -> StrategicTreasury:
	var balances := {"first_treasury": {"gold": 500}, "second_treasury": {"gold": 0}}
	for i: int in STORES:
		balances["store_%02d" % i] = {"powder": 0}
	var cash := StrategicTreasury.start(balances, catalog.income_rules())
	if cash == null:
		return null
	var grants := holdings.dawn_grants()
	for day: int in range(2, DAY + 1):
		if (
			not cash.post_dawn(day, grants)
			or not cash.transfer(
				"send_%023d" % day, "first_treasury", "second_treasury", {"gold": 1}
			)
			or not cash.transfer(
				"back_%023d" % day, "second_treasury", "first_treasury", {"gold": 1}
			)
		):
			return null
	return cash


func _packed_rosters() -> Dictionary:
	var rosters := {}
	var companies: Array[Dictionary] = []
	for i: int in 80:
		(
			companies
			. append(
				{
					"id": i + 1,
					"kind": "swordsman",
					"fit": 2,
					"wounded": [DAY + 1, DAY + 1, DAY + 2, DAY + 2, DAY + 3, DAY + 3],
					"xp": 0,
					"gear": 0,
					"options": {"name": "Campaign survivor"},
				}
			)
		)
	for i: int in StoryStrategicEstate.MAX_ROSTERS:
		var id := "a%027d" % i
		var roster := (
			StrategicArmyRoster
			. read(
				{
					"v": StrategicArmyRoster.VERSION,
					"army": id,
					"day": DAY,
					"next_id": 81,
					"squads": companies,
				}
			)
		)
		if roster == null:
			return {}
		rosters[id] = roster.write()
		if JSON.stringify(rosters).to_utf8_buffer().size() > StoryStrategicEstate.MAX_ROSTER_BYTES:
			rosters.erase(id)
			break
	return rosters
