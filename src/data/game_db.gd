class_name GameDB
extends RefCounted
## Read-only registry of every loaded definition. Built once at startup and passed explicitly
## to whoever needs it (no global state, easy to build in tests).
## Loading never crashes: problems land in [member load_errors]; callers check is_valid().

const UNITS_PATH: String = "res://data/units.csv"
const FORMATIONS_PATH: String = "res://data/formations.csv"
const RETIRED_FROST_MAGE := &"frost_mage"

var units: Dictionary[StringName, UnitDef] = {}
var formations: Dictionary[int, FormationDef] = {}
var siege: SiegeCatalog
var rules: RulesCatalog = RulesCatalog.new()
var factions: FactionCatalog
var story: StoryCatalog
var talk: TalkCatalog
var voices: VoiceCatalog
var doctrine: DoctrineCatalog
var captain_equipment: PlayerCaptainEquipmentCatalog
var player_captains: PlayerCaptainCatalog
var load_errors: PackedStringArray = []
var legacy_patriarch: bool = false
var legacy_frost: bool = false


static func load_default(tick_rate: int) -> GameDB:
	var db := GameDB.new()
	var result := DataLoader.load_units_file(UNITS_PATH, tick_rate)
	db.units = result.defs
	db.load_errors = result.errors
	var formation_data := DataLoader.load_formations_file(FORMATIONS_PATH)
	db.formations = formation_data.defs
	db.load_errors.append_array(formation_data.errors)
	db.rules = RulesCatalog.load_default(tick_rate)
	db.load_errors.append_array(db.rules.errors)
	db.player_captains = PlayerCaptainCatalog.load_default(db.rules.player_captains)
	db.load_errors.append_array(db.player_captains.errors)
	db.captain_equipment = PlayerCaptainEquipmentCatalog.load_default()
	db.load_errors.append_array(db.captain_equipment.errors)
	db.hide_orders()
	if db.has_unit(PlayerCaptainDeployment.UNIT):
		db.get_unit(PlayerCaptainDeployment.UNIT).hidden = true
	db.siege = SiegeCatalog.load_default(tick_rate)
	db.load_errors.append_array(db.siege.errors)
	db.factions = FactionCatalog.load_default(db)
	db.load_errors.append_array(db.factions.errors)
	db.story = StoryCatalog.load_default(db)
	db.load_errors.append_array(db.story.errors)
	db.talk = TalkCatalog.load_default(db)
	db.load_errors.append_array(db.talk.errors)
	db.voices = VoiceCatalog.load_default(db.talk)
	db.load_errors.append_array(db.voices.errors)
	db.doctrine = DoctrineCatalog.load_default(db)
	db.load_errors.append_array(db.doctrine.errors)
	if db.units.is_empty() and db.load_errors.is_empty():
		db.load_errors.append("%s: no units defined" % UNITS_PATH)
	for message in db.load_errors:
		push_error("data: " + message)
	return db


## Hides closed holy orders and the retired frost unit from new offers, not old rosters.
func hide_orders() -> void:
	for def: UnitDef in units.values():
		def.hidden = (
			(def.has_tag(&"order") and rules.orders.open == 0)
			or (def.id == RETIRED_FROST_MAGE and not legacy_frost)
		)


## Isolate old recordings before deployment, including later hires. All other read-only
## catalogs and definitions are shared; neither the current game nor another replay changes.
func for_legacy_patriarch() -> GameDB:
	if legacy_patriarch or not has_unit(&"patriarch"):
		return self
	var archive := _archive()
	var old := get_unit(&"patriarch").scaled(100, 100, 100, 100)
	old.max_hp = rules.orders.legacy_patriarch_max_hp
	old.damage = rules.orders.legacy_patriarch_damage
	old.melee_damage = rules.orders.legacy_patriarch_melee_damage
	old.cost_gold = rules.orders.legacy_patriarch_cost_gold
	archive.units[&"patriarch"] = old
	archive.legacy_patriarch = true
	return archive


## Reconstructs old battle rules without exposing retired purchases in the current registry.
func for_legacy_frost() -> GameDB:
	if legacy_frost or not has_unit(RETIRED_FROST_MAGE):
		return self
	var archive := _archive()
	archive.legacy_frost = true
	var old := get_unit(RETIRED_FROST_MAGE).scaled(100, 100, 100, 100)
	old.hidden = false
	archive.units[RETIRED_FROST_MAGE] = old
	archive.siege = siege.for_legacy_frost() if siege != null else null
	return archive


## The same data with other story scenes: a chapter of the strategic campaign has its own.
func with_story(scenes: StoryCatalog) -> GameDB:
	var copy := _archive()
	copy.story = scenes
	return copy


func _archive() -> GameDB:
	var archive := GameDB.new()
	for property in get_property_list():
		if DataConvert.to_int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var name: String = property["name"]
			archive.set(name, get(name))
	archive.units = units.duplicate()
	return archive


func is_valid() -> bool:
	return load_errors.is_empty() and not units.is_empty()


func has_unit(id: StringName) -> bool:
	return units.has(id)


## Returns null (and logs) for an unknown id instead of crashing in release builds.
func get_unit(id: StringName) -> UnitDef:
	if units.has(id):
		return units[id]
	push_error("data: unknown unit id '%s'" % id)
	return null
