class_name StrategicChapter
extends RefCounted
## One chapter of the strategic campaign as the author wrote it (data/strategy.json): the map,
## the holdings, the armies, who pays for which battle, and the battles themselves. It only
## reads and checks; the campaign's state lives in StoryStrategicSnapshot. A chapter with any
## diagnostics opens no campaign.

const PATH := "res://data/strategy.json"
const EXPANDED_PATH := "res://data/strategy_expanded.json"
const LIVE_ROAD_PATH := "res://data/strategy_live_road.json"
const VERSION := 1
const MAX_ID := 28
const FIELDS: Array[String] = [
	"_doc",
	"version",
	"id",
	"name",
	"player",
	"army",
	"goal",
	"recovery_days",
	"nodes",
	"roads",
	"holdings",
	"stocks",
	"armies",
	"orders",
	"permits",
	"entries",
	"retinue",
	"live_road",
]
## Everything one battle can earn. That gold is spent and kept inside the battle, and the
## treasury must know each sort by name: one it does not know refuses the whole verdict.
const BATTLE_CREDITS: Array[String] = [
	"assault",
	"raid",
	"school_assault",
	"school_raid",
	"rent",
	"treasury",
	"corruption",
	"demolish",
	"ransom",
	"income",
	"smithy",
	"village",
	"spoils",
	"reservists",
	"stores",
	"relic",
]

var errors: PackedStringArray = []
var id: String
var title: String
var player: String
var army: String
var goal: String
## The game's data with this chapter's battles as its only opening scenes.
var db: GameDB
var roads: StrategicRoadMap
var retinue_rules: Dictionary = {}
var live_road_rules: Dictionary = {}
var base_rules: StrategicBaseRules
var _names: Dictionary[String, String] = {}
var _points: Dictionary[String, Vector2] = {}
var _links: Array = []
var _army_rows: Dictionary[String, Dictionary] = {}
var _orders: Array[Dictionary] = []
var _missions: Dictionary[String, String] = {}  # by node
var _permits: StoryStrategicFunding
var _holdings: StrategicHoldingCatalog
var _stocks: Dictionary = {}
var _recovery_days: int


## The original experiment remains independently loadable for its original slots
## and exact deterministic fixtures. The expanded experiment has a different map
## identity and deliberately does not fall back to the old chapter.
static func load_default(source: GameDB, expanded: bool = false) -> StrategicChapter:
	var path := EXPANDED_PATH if expanded else PATH
	var base: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	if base is Dictionary and FileAccess.file_exists(LIVE_ROAD_PATH):
		var data: Dictionary = base
		data["live_road"] = DataConvert.parse_json(FileAccess.get_file_as_string(LIVE_ROAD_PATH))
	return _parse(base, source)


static func parse(text: String, source: GameDB) -> StrategicChapter:
	return _parse(DataConvert.parse_json(text), source)


static func _parse(raw: Variant, source: GameDB) -> StrategicChapter:
	var chapter := StrategicChapter.new()
	if source == null or not raw is Dictionary:
		chapter.errors.append("strategy: expected an object")
		return chapter
	var data: Dictionary = raw
	for key: Variant in data:
		if key not in FIELDS:
			chapter.errors.append("strategy: unknown field %s" % key)
	if StoryStrategicFunding.integer(data.get("version")) != VERSION:
		chapter.errors.append("strategy: expected version %d" % VERSION)
	chapter.id = chapter._id(data.get("id"), "id")
	chapter.title = str(data.get("name", ""))
	chapter.player = chapter._id(data.get("player"), "player")
	chapter.army = chapter._id(data.get("army"), "army")
	chapter.goal = chapter._id(data.get("goal"), "goal")
	chapter._recovery_days = StoryStrategicFunding.integer(data.get("recovery_days"))
	if data.has("retinue"):
		chapter.retinue_rules = StrategicRetinuePlan.limits(data["retinue"])
		if chapter.retinue_rules.is_empty():
			chapter.errors.append("strategy: invalid retinue limits")
		else:
			var authored: Dictionary = data["retinue"]
			chapter.retinue_rules["army"] = chapter.army
			chapter.retinue_rules["actor"] = chapter.player
			if not authored.get("equipment_account", "") is String:
				chapter.errors.append("strategy: invalid retinue equipment account")
			chapter.retinue_rules["equipment_account"] = str(authored.get("equipment_account", ""))
			for key: Variant in authored:
				if key not in ["deployed", "reserve", "equipment_account", "base"]:
					chapter.errors.append("strategy: unknown retinue field %s" % key)
			chapter.base_rules = (
				StrategicBaseRules.parse(authored["base"], source)
				if authored.has("base")
				else StrategicBaseRules.load_default(source)
			)
			chapter.errors.append_array(chapter.base_rules.errors)
	chapter._read_map(data)
	if chapter.roads != null:
		chapter._read_holdings(data)
		if chapter.base_rules != null and chapter.base_rules.errors.is_empty():
			if not chapter.roads.has_node(chapter.base_rules.node):
				chapter.errors.append("strategy: no experimental base node")
			for node: String in chapter.base_rules.recruit_nodes:
				if not chapter.roads.has_node(node):
					chapter.errors.append("strategy: unknown replenishment node")
		chapter._read_armies(data, source)
		if data.has("live_road"):
			chapter._read_live_road(data["live_road"])
		chapter._read_battles(data, source)
	if chapter.errors.is_empty():
		chapter._check_opening()
	return chapter


func valid() -> bool:
	return errors.is_empty()


func place(node: String) -> String:
	return _names.get(node, "")


func point(node: String) -> Vector2:
	return _points.get(node, Vector2.ZERO)


func places() -> PackedStringArray:
	return PackedStringArray(_names.keys())


## Every road as {a, b, minutes}, for the board and the route preview.
func links() -> Array:
	return _links.duplicate(true)


func armies() -> PackedStringArray:
	return PackedStringArray(_army_rows.keys())


func army_name(army_id: String) -> String:
	var row: Dictionary = _army_rows.get(army_id, {})
	return str(row.get("name", ""))


func actor_of(army_id: String) -> String:
	var row: Dictionary = _army_rows.get(army_id, {})
	return str(row.get("actor", ""))


## The battle written for [param node], or "".
func mission_at(node: String) -> String:
	return _missions.get(node, "")


## The world fact a battle's verdict leaves behind; conditions of story events may read it.
static func outcome_fact(mission: String, ending: String) -> String:
	return "%s_%s" % [mission, ending]


## The mornings of [param mission] before the reserved gold, powder and army are put in.
func prepare(mission: String, challenge: int = 0) -> CampaignState:
	if db == null or mission not in db.story.prologue:
		return null
	var profile := StoryProfile.new()
	for before: String in db.story.prologue:
		if before == mission:
			break
		profile.prologue_done.append(before)
	var state := profile.prepare(db, mission)
	if state != null:
		ChallengeLevel.choose(state, challenge)
	return state


## The first snapshot of a new campaign. [param survivors] is the state the prologue ended
## with: its people march on. Without it the army is the chapter's own party.
func open(
	run: String,
	slot: String,
	survivors: CampaignState = null,
	evacuation: StoryOperationEvacuated = null
) -> StoryStrategicSnapshot:
	var verified := StoryOperationEvacuated.read(evacuation.write()) if evacuation != null else null
	if not valid() or (evacuation != null and (survivors != null or verified == null)):
		return null
	# Re-read the authenticated value rather than accepting mutable public fields.
	evacuation = verified
	var starts := {}
	var rosters := {}
	for army_id: String in _army_rows:
		starts[army_id] = _army_rows[army_id]["node"]
		var squads := (
			evacuation.roster_for(army_id)
			if evacuation != null and army_id == army
			else _squads(army_id, survivors if army_id == army else null)
		)
		if squads == null:
			return null
		if not squads.squads().is_empty() or (army_id == army and not retinue_rules.is_empty()):
			rosters[army_id] = squads.write()
	var turn := StrategicTurn.start(roads, starts)
	if turn == null:
		return null
	for row: Dictionary in _orders:
		if not turn.schedule_order(
			str(row["id"]),
			DataConvert.to_int(row["minute"]),
			str(row["army"]),
			PackedStringArray(row["route"] as Array)
		):
			return null
	var lands := StrategicHoldings.start(_holdings)
	var opening := _stocks.duplicate(true)
	if evacuation != null:
		# The treasury starts with the exported purse, not the prototype's party
		# grant. River and quarry stocks have independent geographic provenance.
		opening[_holdings.account_for(player)] = {
			"gold": evacuation.gold, "powder": evacuation.powder
		}
	var treasury := StrategicTreasury.start(
		opening, _holdings.income_rules(), turn.day(), BATTLE_CREDITS
	)
	var bare := StoryStrategicSnapshot.capture(run, StoryCampaignState.new(), turn, slot)
	if lands == null or treasury == null or bare == null:
		return null
	var estate := {
		"version": StoryStrategicEstate.VERSION,
		"catalog": _holdings.write(),
		"holdings": lands.write(),
		"treasury": treasury.write(),
		"rosters": rosters,
		"permits": _permits.write(),
		"recovery_days": _recovery_days,
		"chain_stop": {},
	}
	if not retinue_rules.is_empty():
		estate["version"] = StoryStrategicEstate.RETINUE_VERSION
		estate["retinue_rules"] = retinue_rules.duplicate(true)
		estate["retinue_plan"] = {}
		estate["base_rules"] = base_rules.write()
		estate["base_state"] = StrategicBaseState.start().write()
	return _with_road(StoryStrategicTransactions.open(bare, estate), evacuation)


func _with_road(
	result: StoryStrategicSnapshot, evacuation: StoryOperationEvacuated
) -> StoryStrategicSnapshot:
	if result == null:
		return null
	result.evacuation = evacuation
	return result if _configure_road(result) else null


func _configure_road(result: StoryStrategicSnapshot) -> bool:
	if live_road_rules.is_empty():
		return true
	var foes: Dictionary = live_road_rules["pursuers"]
	result.live_road = StrategicScout.start(live_road_rules)
	return (
		result.live_road != null
		and result.turn.configure_encounters(
			army,
			PackedStringArray(foes.keys()),
			DataConvert.to_int(live_road_rules.get("pursuit_delay_minutes", 0))
		)
		and result.road_valid()
	)


func _squads(army_id: String, survivors: CampaignState) -> StrategicArmyRoster:
	var state := survivors
	if state == null:
		state = CampaignState.start(db, 1, 0, 0)
		state.roster.clear()
		for kind: String in _army_rows[army_id]["party"]:
			state.reinforce(db.get_unit(StringName(kind)))
	return StrategicArmyRoster.capture(army_id, state, 1)


func _id(raw: Variant, place_name: String) -> String:
	if StoryStrategicFunding.valid_id(raw):
		return str(raw)
	errors.append("strategy: invalid %s" % place_name)
	return ""


func _rows(data: Dictionary, key: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var raw: Variant = data.get(key)
	if not raw is Array:
		errors.append("strategy: %s must be a list" % key)
		return rows
	for item: Variant in raw as Array:
		if item is Dictionary:
			rows.append(item as Dictionary)
		else:
			errors.append("strategy: %s holds something else than objects" % key)
	return rows


func _read_map(data: Dictionary) -> void:
	for row in _rows(data, "nodes"):
		var node := _id(row.get("id"), "node")
		var at: Variant = row.get("at")
		if str(row.get("name", "")).is_empty() or not at is Array or (at as Array).size() != 2:
			errors.append("strategy: node %s needs a name and a point" % node)
			continue
		var spot: Array = at
		_names[node] = str(row["name"])
		_points[node] = Vector2(DataConvert.to_float(spot[0]), DataConvert.to_float(spot[1]))
	_links = _rows(data, "roads")
	roads = StrategicRoadMap.read({"nodes": _names.keys(), "roads": _links})
	if roads == null:
		errors.append("strategy: the roads do not join the listed nodes")
	elif not roads.has_node(goal):
		errors.append("strategy: the goal is not on the map")


func _read_holdings(data: Dictionary) -> void:
	_holdings = StrategicHoldingCatalog.read(roads, data.get("holdings"))
	_permits = StoryStrategicFunding.read(roads, data.get("permits"))
	if _holdings == null:
		errors.append("strategy: invalid holdings")
	elif _holdings.account_for(player).is_empty():
		errors.append("strategy: the player has no treasury")
	if _permits == null:
		errors.append("strategy: invalid permits")
	if data.get("stocks") is Dictionary:
		_stocks = data["stocks"]
	else:
		errors.append("strategy: missing stocks")


func _read_armies(data: Dictionary, source: GameDB) -> void:
	for row in _rows(data, "armies"):
		var army_id := _id(row.get("id"), "army")
		if (
			not roads.has_node(str(row.get("node", "")))
			or str(row.get("name", "")).is_empty()
			or not row.get("party") is Array
			or (_holdings != null and _holdings.account_for(str(row.get("actor", ""))).is_empty())
		):
			errors.append("strategy: army %s needs a name, an actor, a node, a party" % army_id)
			continue
		for kind: Variant in row["party"] as Array:
			if not source.has_unit(StringName(str(kind))):
				errors.append("strategy: army %s has no such unit: %s" % [army_id, kind])
		_army_rows[army_id] = row
	if not _army_rows.has(army):
		errors.append("strategy: the player's army is not listed")
	elif not retinue_rules.is_empty() and _army_rows[army].get("actor") != player:
		errors.append("strategy: retinue army is not the player's army")
	for row in _rows(data, "orders"):
		if not _army_rows.has(str(row.get("army", ""))) or not row.get("route") is Array:
			errors.append("strategy: invalid order %s" % row.get("id"))
		else:
			_orders.append(row)


func _read_live_road(raw: Variant) -> void:
	var actors := {}
	for army_id: String in _army_rows:
		actors[army_id] = actor_of(army_id)
	live_road_rules = StrategicScout.authored(raw, army, player, goal, actors)
	if live_road_rules.is_empty() or actor_of(army) != player:
		errors.append("strategy: invalid live road policy")


func _read_battles(data: Dictionary, source: GameDB) -> void:
	var story := StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH),
		source,
		JSON.stringify({"entries": data.get("entries")})
	)
	errors.append_array(story.errors)
	db = source.with_story(story)
	if _permits == null:
		return
	var permits := _permits.write()
	for mission: String in story.prologue:
		if not permits.has(mission):
			errors.append("strategy: nobody pays for the battle " + mission)
		var entry: Dictionary = story.nodes[mission]
		var duration := DataConvert.to_int(entry.get("days"))
		if duration > 1:
			var calendar: Array = entry.get("calendar", [])
			var permit: Dictionary = permits.get(mission, {})
			var calendar_ok := not story.is_assault(mission) and not calendar.is_empty()
			calendar_ok = (
				calendar_ok
				and (
					DataConvert.to_int(permit.get("minutes"))
					== duration * StrategicTurn.DAY_MINUTES
				)
			)
			if calendar_ok:
				calendar_ok = DataConvert.to_int((calendar[0] as Dictionary).get("day")) == 1
				for terms: Dictionary in calendar:
					if (
						DataConvert.to_int(terms.get("day")) < duration
						and terms.get("goal", "stand") != "stand"
					):
						calendar_ok = false
			if not calendar_ok:
				errors.append(
					"strategy: battle %s needs a funded authored defence calendar" % mission
				)
		for ending in StoryOperationResult.ENDINGS:
			if outcome_fact(mission, ending).length() > MAX_ID:
				errors.append("strategy: the name of the battle %s is too long" % mission)
				break
	for mission: String in permits:
		var node := str((permits[mission] as Dictionary)["node"])
		if mission not in story.prologue:
			errors.append("strategy: a permit for an unwritten battle " + mission)
		elif _missions.has(node):
			errors.append("strategy: two battles at " + node)
		else:
			_missions[node] = mission


## Orders, stocks and rosters are checked by the campaign's own readers, on a throwaway copy.
func _check_opening() -> void:
	if open("chapter_check", "chapter_check") == null:
		errors.append("strategy: the armies, orders or stocks do not make a campaign")
