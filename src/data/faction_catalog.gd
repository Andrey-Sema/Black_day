class_name FactionCatalog
extends RefCounted

const PATH: String = "res://data/factions.json"
const IDS: Array[String] = ["barons", "empire", "horde", "undead", "beasts"]
const WEATHER: Array[String] = ["clear", "rain", "wind", "winter", "night", "fog"]
const MAPS: Array[String] = ["plain", "pass", "ford", "port"]
## Fortress layouts (see Battlefront.layout); a mission without one has the plain wall.
const LAYOUTS: Array[String] = ["plain", "hill", "river", "double"]
const OBJECTIVES: Array[String] = [
	"hold", "evacuate", "sortie", "gates", "boss", "well", "commander"
]

var factions: Dictionary[String, Dictionary] = {}
var errors: PackedStringArray = []


static func load_default(db: GameDB) -> FactionCatalog:
	return parse(FileAccess.get_file_as_string(PATH), db)


static func parse(text: String, db: GameDB) -> FactionCatalog:
	var result := FactionCatalog.new()
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		result.errors.append("factions: expected an object")
		return result
	var data: Dictionary = raw
	for id in IDS:
		var value: Variant = data.get(id)
		if not value is Dictionary or not _valid(value as Dictionary, db):
			result.errors.append("factions: invalid doctrine for " + id)
			continue
		result.factions[id] = value
	return result


static func _valid(row: Dictionary, db: GameDB) -> bool:
	for role: String in ["line", "screen", "brace", "special", "flank"]:
		if not db.has_unit(StringName(str(row.get(role, "")))):
			return false
	# Captains (0.15.0): the faction's escort squad and the captain types it fields.
	if not db.has_unit(StringName(str(row.get("retinue", "")))):
		return false
	var captains: Variant = row.get("captains")
	if not captains is Array or (captains as Array).is_empty():
		return false
	for kind: Variant in captains as Array:
		var id := StringName(str(kind))
		if not db.has_unit(id) or not db.get_unit(id).has_tag(&"captain"):
			return false
	var boss := StringName(str(row.get("boss", "")))
	var engine := StringName(str(row.get("engine", "")))
	return (
		db.siege.machines.has(engine)
		and (db.siege.machines.has(boss) or db.has_unit(boss))
		and DataConvert.to_int(row.get("palette"), -1) in range(4)
		and not str(row.get("name", "")).is_empty()
		and not str(row.get("tip", "")).is_empty()
	)


func mission_valid(row: Dictionary, siege: SiegeCatalog) -> bool:
	return (
		factions.has(str(row.get("faction", "")))
		and str(row.get("weather", "")) in WEATHER
		and str(row.get("terrain", "")) in MAPS
		and str(row.get("layout", "plain")) in LAYOUTS
		and str(row.get("objective", "")) in OBJECTIVES
		and row.get("boss", false) is bool
		and (not row.has("boss_id") or siege.machines.has(StringName(str(row["boss_id"]))))
	)
