class_name ScriptedBattle
extends RefCounted
## A battle the campaign's author has written out by the clock (docs/tasks/PROLOGUE.md): which
## columns take the field, when and from where, and the order to give the castle up and lead
## everyone to a place in the field. The rules run in C++ only (native/src/battle_script.cpp);
## here are the data, the check and what the owner reports back.

enum Outcome { OPEN, HELD, AWAY, LOST }

const DIRECTOR = preload("res://src/sim/siege/siege_session_director.gd")
const KEY: String = "script"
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
var residents: int = 0
var gold: int = 0  ## what the written columns cost, shown with the enemy's purse
## The owner's report.
var outcome: Outcome = Outcome.OPEN
var away: int = 0
var people: int = 0
var general_id: int = -1
var open: bool = false
var resident_squads: int = 0


## The script of [param terms] (a scene's day) as a battle's setting: men become squads, the
## level's percent is applied. Data only, so a replay needs neither the scene nor the level.
static func setting(terms: Dictionary, percent: int, db: GameDB) -> Dictionary:
	var rows: Array = []
	for raw: Variant in terms.get("marches", []):
		var row: Dictionary = raw
		var kind := StringName(str(row["kind"]))
		var count := DataConvert.to_int(row.get("men"), 1)
		if kind == &"general":
			count = 1
		elif kind not in ENGINES:
			count = maxi(1, roundi(count * percent / 100.0 / db.get_unit(kind).squad_size))
		rows.append([DataConvert.to_int(row["at"]), str(row["from"]), String(kind), count])
	var out := {"marches": rows, "crowd": DataConvert.to_int(terms.get("crowd"), 1000)}
	for key: String in ["exit_at", "share", "grace", "residents"]:
		if terms.has(key):
			out[key] = DataConvert.to_int(terms[key])
	return out


## Whether a scene's row describes a battle [method setting] can read.
static func terms_valid(terms: Dictionary, db: GameDB) -> bool:
	var raw: Variant = terms.get("marches")
	if not raw is Array or (raw as Array).size() > MAX_MARCHES:
		return false
	var last := 0
	for item: Variant in raw:
		if not item is Dictionary:
			return false
		var row: Dictionary = item
		var kind := StringName(str(row.get("kind")))
		var at := DataConvert.to_int(row.get("at"), -1)
		if at < last or at > StoryCatalog.TERM_LIMITS["clock"].y:
			return false
		last = at
		if str(row.get("from")) not in SIDES or DataConvert.to_int(row.get("men"), 1) < 1:
			return false
		if kind not in ENGINES and not DIRECTOR.kinds(false, db).has(kind):
			return false
	return (
		DataConvert.to_int(terms.get("share")) in range(101)
		and DataConvert.to_int(terms.get("residents")) in range(MAX_RESIDENTS + 1)
		and DataConvert.to_int(terms.get("crowd"), 1000) in range(100, MAX_CROWD + 1)
	)


## Reads a battle's setting; null without one or with a bad one.
static func read(raw: Variant, world: SimWorld) -> ScriptedBattle:
	if not raw is Dictionary or not (raw as Dictionary).get("marches") is Array:
		return null
	var source: Dictionary = raw
	var result := ScriptedBattle.new()
	var rows: Array = source["marches"]
	for item: Variant in rows.slice(0, MAX_MARCHES):
		if not item is Array or (item as Array).size() != 4:
			return null
		var row: Array = item
		var kind := StringName(str(row[2]))
		var side := SIDES.find(str(row[1]))
		var squads := clampi(DataConvert.to_int(row[3]), 1, MAX_SQUADS)
		var known := kind in ENGINES or DIRECTOR.kinds(false, world.db).has(kind)
		if side < 0 or not known:
			return null
		result.marches.append(
			[maxi(0, DataConvert.to_int(row[0])) * SimWorld.TICK_RATE, side, kind, squads]
		)
		result.gold += _price(world, kind, squads)
	result.marches.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	result.exit_tick = maxi(0, DataConvert.to_int(source.get("exit_at"))) * SimWorld.TICK_RATE
	result.share = clampi(DataConvert.to_int(source.get("share")), 0, 100)
	result.grace_ticks = maxi(0, DataConvert.to_int(source.get("grace"))) * SimWorld.TICK_RATE
	result.crowd = clampi(DataConvert.to_int(source.get("crowd"), 1000), 1, MAX_CROWD)
	result.residents = clampi(DataConvert.to_int(source.get("residents")), 0, MAX_RESIDENTS)
	result.exit_point = Vector2(
		world.bounds.position.x + EXIT_MARGIN, world.siege.fortress.yard.get_center().y
	)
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
	if record.size() != 9 or record[0] not in Outcome.values():
		return false
	if record[1] < 0 or record[1] > record[2] and record[2] > 0:
		return false
	outcome = record[0] as Outcome
	away = record[1]
	people = record[2]
	general_id = record[4]
	open = record[5] != 0
	resident_squads = record[7]
	return true


## A won battle's name in the story: the castle was held, or given up with its people saved.
## Where people had to leave, only the C++ owner's own word counts as "held": the fallback
## battle plays without the written columns.
func ending() -> String:
	if outcome == Outcome.AWAY or (exit_tick > 0 and outcome != Outcome.HELD):
		return "evacuated"
	return "held"


## Seconds left to lead people out, or -1 when nobody has to leave yet.
func seconds_left(world: SimWorld) -> int:
	return maxi(0, world.siege.assault_end - world.tick) / SimWorld.TICK_RATE if open else -1


## How many people must get away for the evacuation to count.
func needed() -> int:
	return ceili(people * share / 100.0)
