class_name StoryCatalog
extends RefCounted

const PATH: String = "res://data/story.json"
const PROLOGUE_PATH: String = "res://data/prologue.json"
const LEGACY_WOYENS := "union_siege"
const FIRST_WOYENS := "woyens_first_siege"
const SECOND_WOYENS := "woyens_second_siege"
const BATTLE_ROLE := "battle_role"
const ROUTE_PAIRS := "route_pairs"
const WorldGeometry = preload("res://src/sim/story/story_world_geometry.gd")
const EXPEDITION_CONTRACT := "expedition_contract_v1"
const EXPEDITION_FRONT_FIELDS: Array[String] = [
	"faction", "terrain", "weather", "layout", "objective", "boss", "boss_id"
]
const REWARDS: Array[String] = ["powder", "mana", "gold", "troops"]
const EFFECTS: Array[String] = ["powder", "mana", "gold", "medicine", "training", "armor", "horses"]
const SPEAKERS: Array[String] = ["captain", "marshal", "warden"]
## Named people of the story who speak but are no unit, and their titles.
const PEOPLE: Dictionary[String, String] = {"bruno": "Bruno"}
## The campaign is Act 1 alone (0.29.0): later acts were removed; a new campaign will follow.
const ACT_COUNT: int = 1
const MISSION_COUNT: int = 12
const ROUTE_DEPTH_COUNT: int = 7
const OPPONENT_NAMES: Dictionary[String, String] = {
	"local_lord": "Local Lord",
	"imperial_king": "Imperial King",
	"field_marshal": "Field Marshal",
	"black_shafrano": "Black Shafrano",
}
## Bounds of a mission's enemy gold and assault length (seconds). CampaignBattle clamps
## replayed values with the same constants.
const MIN_BUDGET: int = 800
const MAX_BUDGET: int = 6500
const MIN_SECONDS: int = 49
const MAX_SECONDS: int = 190
## Optional terms of a scene's daylight battle, copied to its replay: "clock" is the whole
## length of the battle in seconds, march and level included (without it: "seconds", stretched
## by the level and the enemy's march); "wave_gap" the seconds between two waves;
## "hidden_purse" keeps the enemy's gold from the player until a doctrine tells it.
const BATTLE_TERMS: Array[String] = ["clock", "wave_gap", "hidden_purse"]
const TERM_LIMITS: Dictionary[String, Vector2i] = {
	"clock": Vector2i(60, 1200),
	"wave_gap": Vector2i(10, 600),
}
## Longest scene in days (0.19.0: an act's last scene is a ten-day siege).
const MAX_DAYS: int = 10

var errors: PackedStringArray = []
var start: String
## The default ending; any scene of the last act without exits also ends the campaign.
var finale: String
var order: Array[String] = []
## Scenes before the campaign's start, in their order. They are in [member nodes] but on no
## road: neither the route's length nor its budgets count them.
var prologue: Array[String] = []
## Optional authored replacement for the final legacy union_siege, only in
## new experimental strategic profiles. Ordinary campaign order is unchanged.
var strategic_sieges: Array[String] = []
var nodes: Dictionary[String, Dictionary] = {}
## Zero-based depth on the campaign route; parallel paths at the same depth share a budget.
var stages: Dictionary[String, int] = {}
var research: Array[Array] = []
var relics: Dictionary[String, Dictionary] = {}
var specialties: Dictionary[String, Dictionary] = {}
var act_opponents: PackedStringArray = []
var _route_pairs: Dictionary[String, String] = {}


static func load_default(db: GameDB) -> StoryCatalog:
	return parse(
		FileAccess.get_file_as_string(PATH), db, FileAccess.get_file_as_string(PROLOGUE_PATH)
	)


static func parse(text: String, db: GameDB, before: String = "") -> StoryCatalog:
	var result := StoryCatalog.new()
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		result.errors.append("story: expected an object")
		return result
	var root: Dictionary = raw
	result.start = str(root.get("start", ""))
	result.finale = str(root.get("finale", ""))
	result._read_opponents(root.get("act_opponents"))
	result._options(root)
	result._entries(root.get("entries"), db, result.order)
	if not before.is_empty():
		var opening := _object(DataConvert.parse_json(before))
		result._entries(opening.get("entries"), db, result.prologue)
		if opening.has("strategic_sieges"):
			result._entries(opening["strategic_sieges"], db, result.strategic_sieges)
			result._check_strategic_sieges()
	var predecessors := result._graph()
	result._read_route_pairs(root.get(ROUTE_PAIRS, []), predecessors)
	return result


## Keep the earlier signed and ordinary route distinct; never repurpose its ID.
func prologue_path(strategic: bool, legacy: bool = false) -> Array[String]:
	if not strategic or legacy or strategic_sieges.is_empty():
		return prologue.duplicate()
	var path: Array[String] = []
	for id: String in prologue:
		if id != LEGACY_WOYENS:
			path.append(id)
	path.append_array(strategic_sieges)
	return path


func is_prologue(id: String) -> bool:
	return id in prologue or id in strategic_sieges


func _check_strategic_sieges() -> void:
	if (
		strategic_sieges != [FIRST_WOYENS, SECOND_WOYENS]
		or prologue.is_empty()
		or prologue[-1] != LEGACY_WOYENS
	):
		errors.append("story: invalid strategic Woyens route")
		return
	for id: String in strategic_sieges:
		if (
			castle(id) != castle(LEGACY_WOYENS)
			or refusable(id)
			or is_assault(id)
			or DataConvert.to_int(nodes[id].get("days")) != 3
			or not _woyens_calendar(id)
		):
			errors.append("story: invalid strategic Woyens siege " + id)


## The author requires three actual defence days in the first siege, then
## two quiet preparation days and the final continuous assault on day three.
func _woyens_calendar(id: String) -> bool:
	var calendar: Variant = nodes[id].get("calendar")
	var days := PackedInt32Array([1, 2, 3]) if id == FIRST_WOYENS else PackedInt32Array([3])
	if not calendar is Array or (calendar as Array).size() != days.size():
		return false
	for index in days.size():
		var terms: Variant = calendar[index]
		if not terms is Dictionary:
			return false
		var row: Dictionary = terms
		if DataConvert.to_int(row.get("day")) != days[index] or row.get("goal", "stand") != "stand":
			return false
		if (DataConvert.to_int(row.get("exit_at")) > 0) != (id == SECOND_WOYENS):
			return false
	return true


func _read_opponents(raw: Variant) -> void:
	if not raw is Array or (raw as Array).size() != ACT_COUNT:
		errors.append("story: expected an opponent for each act")
		return
	for value: Variant in raw as Array:
		var id := str(value)
		if not OPPONENT_NAMES.has(id):
			errors.append("story: invalid opponent " + id)
		act_opponents.append(id)


func opponent(act: int) -> String:
	return act_opponents[act - 1] if act >= 1 and act <= act_opponents.size() else ""


func _options(root: Dictionary) -> void:
	_read_options(root.get("relics"), relics)
	_read_options(root.get("specialties"), specialties)
	var pairs: Variant = root.get("research")
	if not pairs is Array:
		errors.append("story: missing research")
		return
	var steps: Array = pairs
	var used: Dictionary[String, Dictionary] = {}
	var last := 0
	for raw: Variant in steps:
		if not raw is Array or (raw as Array).size() != 2:
			errors.append("story: research steps need two options")
			continue
		var pair: Array = raw
		_read_options(pair, used)
		var a := _object(pair[0])
		var b := _object(pair[1])
		var at := DataConvert.to_int(a.get("at"))
		if at <= last or at != DataConvert.to_int(b.get("at")):
			errors.append("story: invalid research threshold")
		last = at
		research.append(pair)


func _read_options(raw: Variant, out: Dictionary[String, Dictionary]) -> void:
	if not raw is Array or (raw as Array).is_empty():
		errors.append("story: expected options")
		return
	for item: Variant in raw:
		var entry := _object(item)
		var id := str(entry.get("id", ""))
		if not valid_id(id) or out.has(id) or str(entry.get("name", "")).is_empty():
			errors.append("story: invalid option " + id)
		elif str(entry.get("effect", "")) not in EFFECTS:
			errors.append("story: unknown effect for " + id)
		else:
			out[id] = entry


func _entries(raw: Variant, db: GameDB, list: Array[String]) -> void:
	if not raw is Array:
		errors.append("story: missing entries")
		return
	for item: Variant in raw:
		var row := _object(item)
		var id := str(row.get("id", ""))
		if not valid_id(id) or nodes.has(id):
			errors.append("story: invalid or duplicate node " + id)
			continue
		list.append(id)
		nodes[id] = row
		if not _valid_entry(row, db):
			errors.append("story: invalid content for " + id)


## The castle the scene is fought at (data/siege.json "castles"): its own, or its act's;
## 0 outside the story.
func castle(id: String) -> int:
	var row: Dictionary = nodes.get(id, {})
	if row.has(WorldGeometry.KEY):
		return WorldGeometry.descriptor_shape(row[WorldGeometry.KEY])
	return DataConvert.to_int(row.get("castle"), DataConvert.to_int(row.get("act")))


func _valid_entry(row: Dictionary, db: GameDB) -> bool:
	var act := DataConvert.to_int(row.get("act"))
	var seed_id := DataConvert.to_int(row.get("seed"), -1)
	var difficulty := DataConvert.to_int(row.get("difficulty"), -1)
	var oaths := DataConvert.to_int(row.get("oaths"), -1)
	var budget := DataConvert.to_int(row.get("budget"))
	var seconds := DataConvert.to_int(row.get("seconds"))
	var days := DataConvert.to_int(row.get("days"))
	var palette := DataConvert.to_int(row.get("palette"))
	if act not in range(1, ACT_COUNT + 1) or str(row.get("name", "")).is_empty() or seed_id < 0:
		return false
	if difficulty not in range(3) or oaths not in range(8) or palette not in [1, 2, 3]:
		return false
	if (
		budget not in range(MIN_BUDGET, MAX_BUDGET + 1)
		or seconds not in range(MIN_SECONDS, MAX_SECONDS + 1)
		or days not in range(1, MAX_DAYS + 1)
	):
		return false
	var built := not row.has("castle") or db.siege.castle(DataConvert.to_int(row["castle"])) != null
	if not built or str(row.get("reward", "")) not in REWARDS:
		return false
	var relic := str(row.get("relic", ""))
	if not relic.is_empty() and not relics.has(relic):
		return false
	var id := str(row["id"])
	return (
		terms_valid(row)
		and SceneCalendar.valid(row, db)
		and _front_valid(row, db)
		and _party_valid(row, db)
		and _valid_scene(row, db, opponent(act))
		and _role_valid(row)
		and _expedition_valid(row, id, db)
		and WorldGeometry.authored(row, db.siege, is_assault(id))
		and (
			not is_assault(id) or not authored_expedition(row) or expedition_geometry_supported(row)
		)
		and (
			not row.has("opening")
			or StoryOpening.scene_valid(id, row["opening"], is_assault(id), days)
		)
	)


## Calendar battles, exercises and errands are currently defender-side capabilities.
static func _role_valid(row: Dictionary) -> bool:
	if not row.has(BATTLE_ROLE):
		return true
	var role: Variant = row[BATTLE_ROLE]
	return (
		role is String
		and (
			str(role) == "defense"
			or (
				str(role) == "assault"
				and not row.has("calendar")
				and not DataConvert.to_bool(row.get("drill"))
				and not DataConvert.to_bool(row.get("errand"))
			)
		)
	)


## An assault may choose an existing fortress defense rather than depending on its route order.
func _expedition_valid(row: Dictionary, id: String, db: GameDB) -> bool:
	var key := ExpeditionDirector.AUTHORED_KEY
	var roster := ExpeditionDirector.GARRISON_KEY
	return (
		(not row.has(key) or (is_assault(id) and ExpeditionDirector.authored_plan(row[key]) >= 0))
		and (
			not row.has(roster)
			or (is_assault(id) and ExpeditionDirector.garrison_valid(row[roster], db, row))
		)
	)


## The opt-in constructor is stricter than the old assault reader.
static func authored_expedition(row: Dictionary) -> bool:
	if (
		row.has(BATTLE_ROLE)
		or row.has(WorldGeometry.KEY)
		or row.has(ExpeditionDirector.AUTHORED_KEY)
		or row.has(ExpeditionDirector.GARRISON_KEY)
	):
		return true
	var opening: Variant = row.get("opening")
	return opening is Dictionary and (opening as Dictionary).has("when")


## Expedition currently builds the default ring, not a Battlefront or another castle shape.
## Don't accept declarations whose physical geometry or objective we won't construct.
static func expedition_geometry_supported(row: Dictionary) -> bool:
	return not row.has("castle") and expedition_front_supported(row)


static func expedition_front_supported(fields: Dictionary) -> bool:
	for key in EXPEDITION_FRONT_FIELDS:
		if fields.has(key):
			return false
	return true


## Whether the player may pass the scene by: Bruno's exercise and the errands before the war.
func refusable(id: String) -> bool:
	var row: Dictionary = nodes.get(id, {})
	return DataConvert.to_bool(row.get("drill")) or DataConvert.to_bool(row.get("errand"))


## Whether nothing of the scene passes on to the next one: what comes before the prologue's siege.
func apart(id: String) -> bool:
	return id in prologue and refusable(id)


## The troops of a scene that brings its own instead of the usual garrison.
static func _party_valid(row: Dictionary, db: GameDB) -> bool:
	if not row.has("party"):
		return true
	if not row["party"] is Array or (row["party"] as Array).size() not in range(1, 13):
		return false
	for kind: Variant in row["party"]:
		if not db.has_unit(StringName(str(kind))):
			return false
	return true


## The number [param key] of [param source], inside its limits; 0 when the scene has none.
static func term(source: Dictionary, key: String) -> int:
	if not source.has(key):
		return 0
	var limit := TERM_LIMITS[key]
	return clampi(DataConvert.to_int(source[key]), limit.x, limit.y)


static func terms_valid(row: Dictionary) -> bool:
	for key: String in TERM_LIMITS:
		if row.has(key) and DataConvert.to_int(row[key]) != term(row, key):
			return false
	return not row.has("hidden_purse") or row["hidden_purse"] is bool


func _front_valid(row: Dictionary, db: GameDB) -> bool:
	return (
		not row.has("faction") or (db.factions != null and db.factions.mission_valid(row, db.siege))
	)


func _valid_scene(row: Dictionary, db: GameDB, foe: String) -> bool:
	var raw: Variant = row.get("scene")
	var at: Variant = row.get("at")
	if not raw is Array or not at is Array or (at as Array).size() != 2:
		return false
	var coordinates: Array = at
	if (
		DataConvert.to_int(coordinates[0], -1) not in range(7)
		or DataConvert.to_int(coordinates[1], -1) not in range(3)
	):
		return false
	var scene: Array = raw
	if scene.is_empty() or scene.size() > 6:
		return false
	for item: Variant in scene:
		var line := _object(item)
		var speaker := str(line.get("speaker", ""))
		var ally := speaker in SPEAKERS and db.has_unit(StringName(speaker))
		ally = ally or PEOPLE.has(speaker)
		if not ally and (speaker != foe or not OPPONENT_NAMES.has(speaker)):
			return false
		if str(line.get("line", "")).strip_edges().is_empty():
			return false
	return true


func _graph() -> Dictionary[String, PackedStringArray]:
	var predecessors: Dictionary[String, PackedStringArray] = {}
	var indices: Dictionary[String, int] = {}
	for index in order.size():
		indices[order[index]] = index
	if order.is_empty() or order.front() != start or not indices.has(finale):
		errors.append("story: invalid start or finale")
		return predecessors
	if (
		DataConvert.to_int(nodes[start].get("act")) != 1
		or DataConvert.to_int(nodes[finale].get("act")) != ACT_COUNT
	):
		errors.append("story: campaign acts must be reachable")
	stages = {start: 0}
	for id: String in order:
		var row := nodes[id]
		var links: Variant = row.get("next")
		if not links is Array or not stages.has(id):
			errors.append("story: missing or unreachable route at " + id)
			continue
		var exits: Array = links
		var ending := DataConvert.to_int(row.get("act")) == ACT_COUNT
		if (
			(exits.is_empty() and not ending)
			or (id == finale and not exits.is_empty())
			or exits.size() > 2
		):
			errors.append("story: route dead end or too many exits at " + id)
		_read_exits(id, exits, indices, predecessors)
	return predecessors


func _read_exits(
	id: String,
	exits: Array,
	indices: Dictionary[String, int],
	predecessors: Dictionary[String, PackedStringArray]
) -> void:
	var from_act := DataConvert.to_int(nodes[id].get("act"))
	for target: Variant in exits:
		var next := str(target)
		var index: int = indices.get(next, -1)
		if not target is String or index <= indices[id]:
			errors.append("story: invalid forward route %s → %s" % [id, next])
		elif DataConvert.to_int(nodes[next].get("act")) < from_act:
			errors.append("story: route reverses an act at " + id)
		else:
			var incoming: PackedStringArray = predecessors.get(next, PackedStringArray())
			if id in incoming:
				errors.append("story: duplicate route %s → %s" % [id, next])
				continue
			incoming.append(id)
			predecessors[next] = incoming
			stages[next] = maxi(DataConvert.to_int(stages.get(next)), stages[id] + 1)


## Both missions are offered at the same fork. Visiting either sibling is optional, and
## only while still at the fork. This is not a second edge in the forward mission graph.
func _read_route_pairs(raw: Variant, predecessors: Dictionary[String, PackedStringArray]) -> void:
	if not raw is Array or (raw as Array).size() * 2 > order.size():
		errors.append("story: expected a list of paired routes")
		return
	var before := errors.size()
	var paired: Dictionary[String, String] = {}
	for value: Variant in raw:
		if not value is Array or (value as Array).size() != 2:
			errors.append("story: paired route must name two missions")
			continue
		var pair := value as Array
		if not pair[0] is String or not pair[1] is String:
			errors.append("story: paired route IDs must be strings")
			continue
		var first: String = pair[0]
		var second: String = pair[1]
		if paired.has(first) or paired.has(second) or not _same_fork(first, second, predecessors):
			errors.append("story: invalid or repeated paired route %s / %s" % [first, second])
			continue
		paired[first] = second
		paired[second] = first
	if errors.size() == before:
		_route_pairs = paired


func _same_fork(
	first: String, second: String, predecessors: Dictionary[String, PackedStringArray]
) -> bool:
	if first == second or not predecessors.has(first) or not predecessors.has(second):
		return false
	var a := nodes[first]
	var b := nodes[second]
	var a_exits: Variant = a.get("next")
	var b_exits: Variant = b.get("next")
	return (
		stages[first] == stages[second]
		and predecessors[first] == predecessors[second]
		and DataConvert.to_int(a.get("act")) == DataConvert.to_int(b.get("act"))
		and a_exits is Array
		and not (a_exits as Array).is_empty()
		and b_exits is Array
		and not (b_exits as Array).is_empty()
	)


func paired_with(id: String) -> String:
	return str(_route_pairs.get(id, ""))


## True once the profile won a scene that ends the campaign (no exits).
func finished(completed: PackedStringArray) -> bool:
	for id: String in completed:
		if nodes.has(id) and next_after(id).is_empty():
			return true
	return false


## Authored roles are independent of map placement. Old scenes without a battle role keep
## the lower-lane convention; "at" for a role-bearing scene only moves its map pin.
func is_assault(id: String) -> bool:
	if not nodes.has(id):
		return false
	var row := nodes[id]
	if row.has(BATTLE_ROLE):
		return str(row[BATTLE_ROLE]) == "assault"
	var at: Array = row["at"]
	return DataConvert.to_int(at[1]) == 2


func next_after(id: String) -> PackedStringArray:
	if id.is_empty():
		return PackedStringArray([start])
	var exits: Array = nodes[id]["next"]
	return PackedStringArray(exits)


static func valid_id(id: String) -> bool:
	if id.length() < 1 or id.length() > 28:
		return false
	for i in id.length():
		if (
			id.unicode_at(i) not in range(97, 123)
			and id.unicode_at(i) not in range(48, 58)
			and id[i] != "_"
		):
			return false
	return true


static func _object(value: Variant) -> Dictionary:
	return value as Dictionary if value is Dictionary else {}
