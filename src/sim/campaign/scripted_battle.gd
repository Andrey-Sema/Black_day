class_name ScriptedBattle
extends RefCounted
## A battle the campaign's author has written out by the clock (docs/tasks/PROLOGUE.md): which
## columns take the field, when and from where, and the order to give the castle up and lead
## everyone to a place in the field. The rules run in C++ only (native/src/battle_script.cpp);
## here are the data, the check and what the owner reports back.

enum Outcome { OPEN, HELD, AWAY, LOST }
## What the battle asks for: hold the castle, beat every enemy, bring the convoy in. The last
## two are lost when the time is up.
enum Goal { STAND, ROUT, CONVOY }

const DIRECTOR = preload("res://src/sim/siege/siege_session_director.gd")
const KEY: String = "script"
const INVALID: StringName = &"invalid_battle_script"
const GOALS: Array[String] = ["stand", "rout", "convoy"]
## The sides of the castle in the owner's order; the west is the way out.
const SIDES: Array[String] = ["east", "north", "west", "south"]
## Kinds of a march that are not troops of the director, by the owner's negative numbers.
const ENGINES: Array[StringName] = [&"ram", &"ladder", &"catapult", &"general"]
const RESIDENT: StringName = &"refugees"
const GENERAL: StringName = &"drill_captain"
const MAX_MARCHES: int = 128
const MAX_SQUADS: int = 1000
const MAX_CROWD: int = 6000
const MAX_RESIDENTS: int = 40
## Seconds before encoding to the integer tick fields of Core::configure_script.
const MAX_AT: int = 1000000 / SimWorld.TICK_RATE
const MAX_GRACE: int = 100000 / SimWorld.TICK_RATE
const TERMS: Dictionary[String, Vector2i] = {
	"exit_at": Vector2i(0, MAX_AT),
	"share": Vector2i(0, 100),
	"grace": Vector2i(0, MAX_GRACE),
	"residents": Vector2i(0, MAX_RESIDENTS),
	"patience": Vector2i(0, 600),
	"crowd": Vector2i(1, MAX_CROWD),
}
const EXIT_RADIUS: float = 220.0
const EXIT_MARGIN: float = 240.0

## [tick, side, kind, squads] in the order of their ticks.
var marches: Array[Array] = []
var exit_tick: int = 0  ## 0: nobody has to leave
var exit_point := Vector2.ZERO
var exit_radius: float = EXIT_RADIUS
var share: int = 0  ## percent of the people that must get away
var grace_ticks: int = 0
var crowd: int = 0
var cargo: Dictionary = {}  ## sealed strategic cargo, native resident custody by ordinal
## Display-only immutable native IDs, observed on joins before they can disappear.
var resident_company_ids := PackedInt32Array()
var residents: int = 0
var goal: Goal = Goal.STAND
var patience_ticks: int = 0  ## the convoy is lost after so long in enemy hands
var gold: int = 0  ## what the written columns cost, shown with the enemy's purse
## The owner's report.
var outcome: Outcome = Outcome.OPEN
var away: int = 0
var people: int = 0
var general_id: int = -1
var open: bool = false
var resident_squads: int = 0
var plunder_ticks: int = 0


## The script of [param terms] (a scene's day) as a battle's setting: men become squads, the
## level's percent is applied. Data only, so a replay needs neither the scene nor the level.
static func setting(terms: Dictionary, percent: int, db: GameDB) -> Dictionary:
	if not terms_valid(terms, db) or percent <= 0:
		return {}
	var rows: Array = []
	for raw: Variant in terms["marches"]:
		var row: Dictionary = raw
		var kind := StringName(str(row["kind"]))
		var count := _column_count(kind, DataConvert.to_int(row.get("men"), 1), percent, db)
		if count > MAX_SQUADS:
			return {}
		rows.append([DataConvert.to_int(row["at"]), str(row["from"]), String(kind), count])
	var out := {"marches": rows, "crowd": DataConvert.to_int(terms.get("crowd"), 1000)}
	for key: String in TERMS:
		if key != "crowd" and terms.has(key):
			out[key] = DataConvert.to_int(terms[key])
	if terms.has("goal"):
		out["goal"] = str(terms["goal"])
	return out


static func _column_count(kind: StringName, count: int, percent: int, db: GameDB) -> int:
	if kind in ENGINES:
		return count
	return maxi(1, roundi(count * percent / 100.0 / db.get_unit(kind).squad_size))


## Whether a scene's row describes a battle [method setting] can read at any challenge.
static func terms_valid(terms: Dictionary, db: GameDB) -> bool:
	var raw: Variant = terms.get("marches")
	if not raw is Array or (raw as Array).size() > MAX_MARCHES:
		return false
	if not _terms_problem(terms).is_empty() or DataConvert.to_int(terms.get("crowd"), 1000) < 100:
		return false
	var convoy := str(terms.get("goal", "stand")) == "convoy"
	if (
		(convoy and not StoryOpening.convoy_valid(terms.get("convoy")))
		or (not convoy and terms.has("convoy"))
	):
		return false
	var levels := db.rules.director.challenge_budget_percent
	var highest := 100
	for level: int in levels:
		highest = maxi(highest, level * 100 / levels[0])
	var known := DIRECTOR.kinds(false, db)
	var limit := StoryCatalog.TERM_LIMITS["clock"].y
	var last := 0
	for item: Variant in raw:
		if not item is Dictionary:
			return false
		var row: Dictionary = item
		if not _author_column_fits(row, last, limit, highest, known, db):
			return false
		last = DataConvert.to_int(row["at"])
	return true


static func _author_column_fits(
	row: Dictionary, last: int, limit: int, percent: int, known: Array[StringName], db: GameDB
) -> bool:
	var kind := StringName(str(row.get("kind", "")))
	if not _kind_fits(kind, known, db) or not _whole(row.get("at"), last, limit):
		return false
	var count: Variant = row.get("men", 1)
	var cap := MAX_SQUADS if kind in ENGINES else MAX_SQUADS * db.get_unit(kind).squad_size
	return (
		str(row.get("from", "")) in SIDES
		and _whole(count, 1, 1 if kind == &"general" else cap)
		and _column_count(kind, DataConvert.to_int(count), percent, db) <= MAX_SQUADS
	)


static func _whole(raw: Variant, low: int, high: int) -> bool:
	var n := DataConvert.to_float(raw, -1.0)
	return is_finite(n) and n >= low and n <= high and n == floorf(n)


static func _kind_fits(kind: StringName, known: Array[StringName], db: GameDB) -> bool:
	return kind in ENGINES or (kind in known and db.has_unit(kind))


## The same scalar checks hold for the authored terms and the compact replay setting.
static func _terms_problem(source: Dictionary) -> String:
	var aim := str(source.get("goal", "stand"))
	if aim not in GOALS:
		return "unknown goal"
	for key: String in TERMS:
		var bounds := TERMS[key]
		if source.has(key) and not _whole(source[key], bounds.x, bounds.y):
			return "%s is out of range" % key
	if aim != "stand" and DataConvert.to_int(source.get("exit_at")) > 0:
		return "a timed goal cannot also order evacuation"
	return ""


## Reject, rather than repair, an explicitly supplied replay payload.
static func setting_problem(raw: Variant, db: GameDB) -> String:
	if not raw is Dictionary or not (raw as Dictionary).get("marches") is Array:
		return "missing march array"
	var source: Dictionary = raw
	var rows: Array = source["marches"]
	if rows.size() > MAX_MARCHES:
		return "too many marches"
	var problem := _terms_problem(source)
	if not problem.is_empty():
		return problem
	if (
		source.has(StoryOperationCargo.KEY)
		and (
			DataConvert.to_int(source.get("exit_at")) <= 0
			or (
				StoryOperationCargo
				. read_load(
					source[StoryOperationCargo.KEY], DataConvert.to_int(source.get("residents"))
				)
				. is_empty()
			)
		)
	):
		return "invalid sealed evacuation cargo"
	var known := DIRECTOR.kinds(false, db)
	var last := 0
	for i in rows.size():
		var item: Variant = rows[i]
		var field := _replay_column_problem(item, last, known, db)
		if not field.is_empty():
			return "march %d: %s" % [i + 1, field]
		last = DataConvert.to_int((item as Array)[0])
	return ""


static func _replay_column_problem(
	item: Variant, last: int, known: Array[StringName], db: GameDB
) -> String:
	if not item is Array or (item as Array).size() != 4:
		return "expected [second, side, kind, squads]"
	var row: Array = item
	if not _whole(row[0], last, MAX_AT):
		return "second is out of range or not in order"
	var kind := StringName(str(row[2]))
	if str(row[1]) not in SIDES or not _kind_fits(kind, known, db):
		return "unknown side or kind"
	if not _whole(row[3], 1, 1 if kind == &"general" else MAX_SQUADS):
		return "squad count is out of range"
	return ""


## Reads a battle's setting; null without one or with a bad one.
static func read(raw: Variant, world: SimWorld) -> ScriptedBattle:
	if not setting_problem(raw, world.db).is_empty():
		return null
	var source: Dictionary = raw
	var result := ScriptedBattle.new()
	result.goal = GOALS.find(str(source.get("goal", "stand"))) as Goal
	if (result.goal == Goal.CONVOY) != (world.opening != null and world.opening.kind == "escort"):
		return null
	result.exit_point = Vector2(
		world.bounds.position.x + EXIT_MARGIN, world.siege.fortress.yard.get_center().y
	)
	if not world.bounds.has_point(result.exit_point):
		return null
	# The core consumes ordered rows and uses their original order to arbitrate equal ticks.
	for item: Variant in source["marches"]:
		var row: Array = item
		var kind := StringName(str(row[2]))
		var side := SIDES.find(str(row[1]))
		var squads := DataConvert.to_int(row[3])
		result.marches.append([DataConvert.to_int(row[0]) * SimWorld.TICK_RATE, side, kind, squads])
		result.gold += _price(world, kind, squads)
	result.exit_tick = DataConvert.to_int(source.get("exit_at")) * SimWorld.TICK_RATE
	result.share = DataConvert.to_int(source.get("share"))
	result.grace_ticks = DataConvert.to_int(source.get("grace")) * SimWorld.TICK_RATE
	result.crowd = DataConvert.to_int(source.get("crowd"), 1000)
	result.residents = DataConvert.to_int(source.get("residents"))
	if source.has(StoryOperationCargo.KEY):
		result.cargo = StoryOperationCargo.read_load(
			source[StoryOperationCargo.KEY], result.residents
		)
	result.patience_ticks = DataConvert.to_int(source.get("patience")) * SimWorld.TICK_RATE
	return result


static func _price(world: SimWorld, kind: StringName, squads: int) -> int:
	if world.db.has_unit(kind):
		return world.db.get_unit(kind).cost_gold * squads
	if kind == &"general":
		return world.db.get_unit(GENERAL).cost_gold
	var profile: SiegeProfile = world.siege.catalog.machines.get(kind)
	return profile.cost * squads if profile != null else 0


## Takes the owner's report (Core::script_record); false when it cannot be one.
func mirror(record: PackedInt64Array) -> bool:
	if record.size() != 10 or record[0] not in Outcome.values():
		return false
	if record[1] < 0 or record[1] > record[2] and record[2] > 0:
		return false
	outcome = record[0] as Outcome
	away = record[1]
	people = record[2]
	general_id = record[4]
	open = record[5] != 0
	resident_squads = record[7]
	plunder_ticks = record[9]
	return true


## A won battle's name in the story: the castle was held, or given up with its people saved.
## Where people had to leave, only the C++ owner's own word counts as "held": the fallback
## battle plays without the written columns.
func ending() -> String:
	if goal != Goal.STAND:
		return "won"
	if outcome == Outcome.AWAY or (exit_tick > 0 and outcome != Outcome.HELD):
		return "evacuated"
	return "held"


## Seconds left to do what the battle asks, or -1 while that is only to stand.
func seconds_left(world: SimWorld) -> int:
	return maxi(0, world.siege.assault_end - world.tick) / SimWorld.TICK_RATE if timed() else -1


## Whether the clock runs against the player.
func timed() -> bool:
	return open or goal != Goal.STAND


## Why a battle with a task of its own was lost.
func failure() -> String:
	if goal == Goal.CONVOY:
		return "The caravan is lost. Load a checkpoint to retry."
	return "The gang got away with the loot. Load a checkpoint to retry."


## How many people must get away for the evacuation to count.
func needed() -> int:
	return ceili(people * share / 100.0)
