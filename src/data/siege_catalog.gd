class_name SiegeCatalog
extends RefCounted
## Validated siege rules and statistics. No runtime dependencies on the simulation.

const PATH: String = "res://data/siege.json"
## The original 300-pixel extension stays available for existing battle recordings.
const WEST_MARCH_EXTRA: float = 600.0
## Short wall modules per authored section of the march field (SiegeFortress).
const MODULES_PER_LANE: int = 2
const RULES: Dictionary[String, Vector2] = {
	"wall_x": Vector2(1, 10000),
	"wall_half_width": Vector2(10, 100),
	"gate_half_opening": Vector2(20, 60),
	"wall_height": Vector2(20, 250),
	"wall_shooter_reach": Vector2(0, 200),
	"wall_places": Vector2(1, 4),
	"wall_spacing": Vector2(2, 3),
	"segments": Vector2(3, 15),
	"march_width": Vector2(3200, 6400),
	"march_rear": Vector2(0, 1024),
	"west_front_depth": Vector2(160, 600),
	"outside_post_reach": Vector2(160, 900),
	"march_sections": Vector2(7, 21),
	"march_wings": Vector2(0, 1536),
	"march_side_modules": Vector2(8, 40),
	"section_depth": Vector2(112, 192),
	"wall_hp": Vector2(100, 20000),
	"gate_hp": Vector2(100, 20000),
	"enemy_gate_hp": Vector2(100, 20000),
	"enemy_engine_hp_percent": Vector2(100, 250),
	"objective_x": Vector2(1, 10000),
	"keep_hp": Vector2(1, 100000),
	"keep_hp_rank_1": Vector2(0, 100000),
	"keep_hp_rank_2": Vector2(0, 100000),
	"keep_hold_seconds": Vector2(1, 600),
	"keep_arrows_per_tower": Vector2(1, 8),
	"keep_guard_range": Vector2(80, 400),
	"keep_relief_range": Vector2(0, 2000),
	"breach_relief_percent": Vector2(0, 100),
	"corner_archers": Vector2(0, 8),
	"ring_corner_hp": Vector2(1, 10000),
	"ring_gatehouse_hp": Vector2(1, 10000),
	"corner_archer_height": Vector2(0, 250),
	"corner_window_reach": Vector2(0, 80),
	"great_tower_damage_percent": Vector2(10, 500),
	"great_tower_period_percent": Vector2(20, 500),
	"small_tower_damage_percent": Vector2(10, 500),
	"small_tower_period_percent": Vector2(20, 500),
	"tower_crowd_percent": Vector2(0, 300),
	"tower_miss_percent": Vector2(0, 90),
	"second_line_reach_percent": Vector2(0, 100),
	"tower_aim_step": Vector2(5, 90),
	"tower_aim_limit": Vector2(0, 90),
	"tower_aim_seconds": Vector2(0, 10),
	"keep_radius": Vector2(10, 400),
	"assault_seconds": Vector2(10, 600),
	"night_seconds": Vector2(1, 60),
	"repair": Vector2(1, 1000),
	"fire_damage": Vector2(1, 1000),
	"fire_reach": Vector2(1, 500),
	"fire_seconds": Vector2(1, 120),
	"building_hp": Vector2(1, 1000),
	"powder_hp": Vector2(1, 10000),
	"powder_damage": Vector2(1, 1000),
	"powder_reach": Vector2(1, 500),
	"upgrade_power": Vector2(0.01, 1),
	"upgrade_range": Vector2(0.01, 1),
	"upgrade_range_power": Vector2(0, 1),
	"upgrade_hp": Vector2(0.01, 1),
	"climb_seconds": Vector2(0.1, 15),
	"access_spacing": Vector2(10, 250),
	# Support towers and traps (TowerSupport, SiegeHazards), 0.14.0.
	"watch_aura": Vector2(0, 2000),
	"watch_damage": Vector2(0, 2),
	"watch_reach": Vector2(0, 2),
	"countermine_factor": Vector2(0, 50),
	"sapper_trap_damage": Vector2(1, 10),
	"mine_crowd": Vector2(1, 30),
	"skewer_length": Vector2(0, 600),
	"skewer_width": Vector2(1, 80),
	"skewer_engine_factor": Vector2(0.1, 5),
	"catapult_engine_factor": Vector2(0.1, 5),
	"ram_bonus_percent": Vector2(0, 100),
	## Enemy stone- and bolt-throwers (EngineAim): they pick towers within their reach times
	## engine_aim_reach, and move at most engine_aim_moves times to bring one into reach.
	"engine_aim_reach": Vector2(1, 3),
	"engine_aim_moves": Vector2(0, 10),
	## A tower an engine hit cannot be repaired for this long (s): sappers cannot outpace fire.
	"engine_hit_repair_lock": Vector2(0, 60),
	## Damage multiplier of foot shooters' shots on siege engines (1.1 = +10%).
	"troop_engine_damage": Vector2(1, 3),
	## Damage multiplier of melee blows and riders' shots on siege engines (0.6 = -40%).
	"melee_engine_damage": Vector2(0.1, 1),
	"wall_strike_damage": Vector2(0, 1),
	"rider_wall_strike_damage": Vector2(0, 1),
	## Ladder crews (LadderCrew): flat armor and extra health share while carrying.
	"bearer_armor": Vector2(0, 20),
	"bearer_health_percent": Vector2(0, 200),
	## Works built anywhere on the field (FieldWorks): wall pieces, tower footprint, spacing.
	"wall_upgrade_hp": Vector2(1, 2000),
	"wall_tower_extra_cost": Vector2(0, 500),
	"field_wall_strike_damage": Vector2(0, 1),
	"tower_gap": Vector2(0, 100),
	"field_wall_hp": Vector2(10, 20000),
	"field_wall_length": Vector2(40, 400),
	"field_wall_thickness": Vector2(8, 80),
	## Height of a field wall's walk: soldiers posted on it stand this high (FieldRamparts).
	"field_wall_height": Vector2(10, 80),
	"field_tower_size": Vector2(20, 160),
	"work_gap": Vector2(0, 200),
	## Courtyard buildings: clear ground beside (x) and before/behind (y) another building.
	"building_room_x": Vector2(0, 200),
	"building_room_y": Vector2(0, 200),
	## Frost tower (SiegeWarfare): the speed share a hit leaves for frost_seconds, and the damage
	## factor against a soldier who is slowed already.
	"frost_slow": Vector2(0.1, 1),
	"frost_seconds": Vector2(0, 10),
	"frost_shatter": Vector2(1, 3),
}
const MODES: Dictionary[String, Array] = {
	"machines": ["access", "ram", "lob", "bolt", "ball", "gate_blast", "dig", "blast", "camp"],
	"towers":
	[
		"rapid",
		"pierce",
		"ball",
		"splash",
		"tar",
		"watch",
		"magic",
		"frost",
		"fire",
		"heal",
		"repair",
		"skewer",
		"catapult"
	],
	"traps": ["stakes", "caltrops", "tar", "mine", "moat", "ward"],
}
const REQUIRED: Dictionary[String, Array] = {
	"machines":
	[
		"ladder",
		"siege_tower",
		"ram",
		"catapult",
		"trebuchet",
		"ballista",
		"bombard",
		"petardier",
		"miner",
		"barrel_raider",
		"ogre_ram",
		"great_tower",
		"field_camp",
		"tent",
		"camp_works"
	],
	"towers":
	[
		"arrow",
		"crossbow",
		"arquebus",
		"cannon",
		"mortar",
		"ballista",
		"catapult",
		"tar",
		"watch",
		"arcane",
		"frost",
		"flame",
		"healing",
		"bombard",
		"trapper"
	],
	"traps": ["stakes", "caltrops", "tar_pit", "mine", "moat", "ward_rune"],
}

const RETIRED_FROST_TOWER := &"frost"
## Authored courtyard layouts: legacy foundations, or registered physical homes and facades.
const LEGACY_COURT_LAYOUT := 1
const REGISTERED_COURT_LAYOUT := 2

var legacy_frost: bool = false
var courtyard_layout_version: int = REGISTERED_COURT_LAYOUT
var machines: Dictionary[StringName, SiegeProfile] = {}
var towers: Dictionary[StringName, SiegeProfile] = {}
var traps: Dictionary[StringName, SiegeProfile] = {}
var rules: Dictionary[String, float] = {}
## The keep's rear curtain in each story act (CastleShape), by act.
var castles: Dictionary[int, CastleShape] = {}
var errors: PackedStringArray = []

var _source: String


static func load_default(tick_rate: int) -> SiegeCatalog:
	return parse(FileAccess.get_file_as_string(PATH), PATH, tick_rate)


static func parse(text: String, source: String, tick_rate: int) -> SiegeCatalog:
	var catalog := SiegeCatalog.new()
	catalog._source = source
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		catalog.errors.append(source + ": expected a siege JSON object")
		return catalog
	var root: Dictionary = raw
	catalog._read_rules(root)
	catalog._read_profiles(root, "machines", catalog.machines, tick_rate)
	catalog._read_profiles(root, "towers", catalog.towers, tick_rate)
	catalog._read_profiles(root, "traps", catalog.traps, tick_rate)
	catalog._read_castles(root.get("castles", {}))
	return catalog


## The blueprint still exists for restoring an older fort, but new construction cannot buy it.
func can_build_tower(kind: StringName) -> bool:
	return towers.has(kind) and (legacy_frost or kind != RETIRED_FROST_TOWER)


func for_legacy_frost() -> SiegeCatalog:
	var archive := _archive()
	archive.legacy_frost = true
	return archive


func for_legacy_court() -> SiegeCatalog:
	if courtyard_layout_version == LEGACY_COURT_LAYOUT:
		return self
	var archive := _archive()
	archive.courtyard_layout_version = LEGACY_COURT_LAYOUT
	return archive


func _archive() -> SiegeCatalog:
	var archive := SiegeCatalog.new()
	archive.legacy_frost = legacy_frost
	archive.courtyard_layout_version = courtyard_layout_version
	archive.machines = machines
	archive.towers = towers
	archive.traps = traps
	archive.rules = rules
	archive.castles = castles
	archive.errors = errors
	archive._source = _source
	return archive


## The castle shape of [param act] (null: the straight curtain with the usual gates).
func castle(act: int) -> CastleShape:
	return castles.get(act)


func _read_castles(raw: Variant) -> void:
	if not raw is Dictionary:
		errors.append(_source + ": castles must be an object")
		return
	var modules := roundi(number("march_sections")) * MODULES_PER_LANE
	for key: String in raw as Dictionary:
		if key.begins_with("_"):
			continue
		var act := key.to_int()
		if str(act) != key or act < 1:
			errors.append("%s: castles.%s is not an act" % [_source, key])
			continue
		var path := "%s: castles.%s" % [_source, key]
		var shape := CastleShape.parse((raw as Dictionary)[key], modules, path, errors)
		if shape != null:
			castles[act] = shape


func number(name: String) -> float:
	return rules.get(name, 0.0)


## Whether [param count] front modules are the castle's (a siege field without one has fewer).
func is_march(count: int) -> bool:
	return count == roundi(number("march_sections")) * MODULES_PER_LANE


func march_field(west_field: bool = false, west_march: bool = false) -> Rect2:
	# The castle's field runs on west of x = 0 by march_rear (room behind a deeper keep), so the
	# wall, the keep and every authored x keep their places.
	var rear := number("march_rear")
	if west_field:
		rear += number("west_front_depth") + (WEST_MARCH_EXTRA if west_march else 0.0)
	# North and south of the castle's front the field keeps room for the works that swell out
	# of the side walls (CastleShape.runs).
	var wings := number("march_wings")
	return Rect2(
		-rear,
		-wings,
		number("march_width") + rear,
		number("march_sections") * number("section_depth") + wings * 2.0
	)


func _read_rules(root: Dictionary) -> void:
	var raw: Variant = root.get("rules")
	var data: Dictionary = raw if raw is Dictionary else {}
	for name: String in RULES:
		rules[name] = _number(data, name, RULES[name], "rules")
	if rules["objective_x"] >= rules["wall_x"] - rules["wall_half_width"]:
		errors.append(_source + ": objective must be inside the wall")
	if (
		not is_equal_approx(number("march_sections"), roundf(number("march_sections")))
		or roundi(number("march_sections")) % 2 != 1
	):
		errors.append(_source + ": march_sections must be an odd integer")
	if not is_equal_approx(rules["segments"], floorf(rules["segments"])):
		errors.append(_source + ": segments must be an integer")


func _read_profiles(
	root: Dictionary,
	section: String,
	profiles: Dictionary[StringName, SiegeProfile],
	tick_rate: int
) -> void:
	var raw: Variant = root.get(section)
	var entries: Dictionary = raw if raw is Dictionary else {}
	for id: String in REQUIRED[section]:
		var entry: Variant = entries.get(id)
		if not entry is Dictionary:
			errors.append("%s: missing %s.%s" % [_source, section, id])
		else:
			var row: Dictionary = entry
			profiles[StringName(id)] = _profile(section, id, row, tick_rate)


func _profile(section: String, id: String, row: Dictionary, tick_rate: int) -> SiegeProfile:
	var profile := SiegeProfile.new()
	var path := section + "." + id
	profile.id = StringName(id)
	profile.title = str(row.get("name", ""))
	profile.mode = StringName(str(row.get("mode", "")))
	if profile.title.is_empty() or str(profile.mode) not in MODES[section]:
		errors.append("%s: invalid name or mode in %s" % [_source, path])
	profile.reach = _number(row, "reach", Vector2(1, 2000), path)
	profile.damage = roundi(_number(row, "damage", Vector2(0, 2000), path))
	profile.period = maxi(1, roundi(_number(row, "period", Vector2(0.1, 60), path) * tick_rate))
	if section in ["machines", "towers", "traps"]:
		profile.hp = roundi(_number(row, "hp", Vector2(1, 5000), path))
		if not row.get("wood") is bool:
			errors.append("%s: %s.wood must be a boolean" % [_source, path])
		profile.wood = DataConvert.to_bool(row.get("wood"))
	if section != "towers":
		var limit := 1.0 if section == "traps" else 300.0
		profile.speed = _number(row, "speed", Vector2(0.05, limit), path)
	if section == "machines":
		profile.cover = _number(row, "cover", Vector2(0.05, 1), path)
		profile.flight = roundi(_number(row, "flight", Vector2(0, 10), path) * tick_rate)
		profile.tower_damage = profile.damage
		if row.has("tower_damage"):
			profile.tower_damage = roundi(_number(row, "tower_damage", Vector2(0, 2000), path))
	if section == "towers":
		profile.splash = _number(row, "splash", Vector2(0, 300), path)
		profile.pierce = _number(row, "pierce", Vector2(0, 1), path)
		if row.has("in_wall"):
			if not row["in_wall"] is bool:
				errors.append("%s: %s.in_wall must be a boolean" % [_source, path])
			profile.in_wall = DataConvert.to_bool(row["in_wall"])
		if row.has("shock"):
			profile.shock = roundi(_number(row, "shock", Vector2(0, 60), path))
		if row.has("arc"):
			profile.arc = _number(row, "arc", Vector2(10, 360), path)
			if profile.arc >= 360.0:
				profile.arc = 0.0
			profile.arc_cos = cos(deg_to_rad(profile.arc * 0.5)) if profile.arc > 0.0 else -1.0
		var bonus: Variant = row.get("bonus", {})
		if not bonus is Dictionary:
			errors.append("%s: %s.bonus must be an object" % [_source, path])
		else:
			for tag: Variant in bonus as Dictionary:
				profile.bonus_vs[StringName(str(tag))] = _number(
					bonus as Dictionary, str(tag), Vector2(0.1, 5), path + ".bonus"
				)
	if section != "machines":
		profile.cost = roundi(_number(row, "cost", Vector2(1, 10000), path))
	return profile


func _number(data: Dictionary, key: String, limits: Vector2, section: String) -> float:
	var value := DataConvert.to_float(data.get(key), INF)
	if not is_finite(value) or value < limits.x or value > limits.y:
		errors.append("%s: %s.%s outside %s..%s" % [_source, section, key, limits.x, limits.y])
		return limits.x
	return value
