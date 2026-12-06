class_name DataLoader
extends RefCounted
## Parses and validates game data files. Every problem is reported as a readable error
## (file, row, column) instead of crashing later in the middle of a battle.

const UNIT_COLUMNS: PackedStringArray = [
	"id",
	"branch",
	"tier",
	"role",
	"max_hp",
	"armor",
	"speed",
	"radius",
	"damage",
	"damage_type",
	"armor_pierce",
	"attack_range",
	"attack_interval",
	"sight_range",
	"projectile",
	"projectile_speed",
	"spread",
	"melee_damage",
	"charge_bonus",
	"squad_size",
	"ranks",
	"cost_gold",
	"morale",
	"tags",
	"bonus_vs",
]
const PROJECTILES: Dictionary[String, UnitDef.Projectile] = {
	"none": UnitDef.Projectile.NONE,
	"arrow": UnitDef.Projectile.ARROW,
	"bolt": UnitDef.Projectile.BOLT,
	"bullet": UnitDef.Projectile.BULLET,
}


class UnitsResult:
	extends RefCounted
	var defs: Dictionary[StringName, UnitDef] = {}
	var errors: PackedStringArray = []


static func load_units_file(path: String, tick_rate: int) -> UnitsResult:
	if not FileAccess.file_exists(path):
		var missing := UnitsResult.new()
		missing.errors.append("%s: file not found" % path)
		return missing
	return parse_units_csv(FileAccess.get_file_as_string(path), path, tick_rate)


static func parse_units_csv(text: String, source: String, tick_rate: int) -> UnitsResult:
	var result := UnitsResult.new()
	var lines := text.replace("\r", "").split("\n")
	var header := PackedStringArray()
	var row_no := 0
	for raw_line in lines:
		row_no += 1
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var cells := line.split(",")
		if header.is_empty():
			header = cells
			for column in UNIT_COLUMNS:
				if not header.has(column):
					result.errors.append("%s: missing column '%s'" % [source, column])
			if not result.errors.is_empty():
				return result
			continue
		if cells.size() != header.size():
			result.errors.append(
				"%s:%d: expected %d cells, got %d" % [source, row_no, header.size(), cells.size()]
			)
			continue
		var row: Dictionary[String, String] = {}
		for i in header.size():
			row[header[i]] = cells[i].strip_edges()
		var ctx := RowContext.new("%s:%d" % [source, row_no], row, result.errors)
		var def := _parse_unit_row(ctx, tick_rate)
		if def == null:
			continue
		if result.defs.has(def.id):
			result.errors.append("%s: duplicate unit id '%s'" % [ctx.where, def.id])
			continue
		result.defs[def.id] = def
	return result


static func _parse_unit_row(ctx: RowContext, tick_rate: int) -> UnitDef:
	var errors_before := ctx.errors.size()
	var def := UnitDef.new()
	def.id = ctx.get_id("id")
	def.branch = ctx.get_enum("branch", UnitDef.BRANCHES)
	def.tier = ctx.get_int("tier", 1, 5)
	var role_name := ctx.get_text("role")
	match role_name:
		"melee":
			def.role = UnitDef.Role.MELEE
		"ranged":
			def.role = UnitDef.Role.RANGED
		_:
			ctx.fail("role", "must be 'melee' or 'ranged', got '%s'" % role_name)
	def.max_hp = ctx.get_int("max_hp", 1, 100000)
	def.armor = ctx.get_int("armor", 0, 1000)
	def.speed = ctx.get_float("speed", 0.0, 1000.0)
	if ctx.row.has("march_speed"):
		def.march_speed = ctx.get_float("march_speed", 1.0, 1000.0)
	def.radius = ctx.get_float("radius", 1.0, 200.0)
	def.damage = ctx.get_int("damage", 0, 100000)
	def.damage_type = ctx.get_enum("damage_type", UnitDef.DAMAGE_TYPES)
	def.armor_pierce = ctx.get_float("armor_pierce", 0.0, 1.0)
	def.attack_range = ctx.get_float("attack_range", 1.0, 5000.0)
	var interval_sec := ctx.get_float("attack_interval", 0.05, 60.0)
	def.attack_interval_ticks = maxi(1, roundi(interval_sec * tick_rate))
	def.sight_range = ctx.get_float("sight_range", 1.0, 10000.0)
	var projectile_name := ctx.get_text("projectile")
	if PROJECTILES.has(projectile_name):
		def.projectile = PROJECTILES[projectile_name]
	else:
		ctx.fail("projectile", "'%s' is not one of %s" % [projectile_name, PROJECTILES.keys()])
	def.projectile_speed = ctx.get_float("projectile_speed", 0.0, 20000.0)
	def.spread = ctx.get_float("spread", 0.0, 1000.0)
	def.melee_damage = ctx.get_int("melee_damage", 0, 100000)
	def.charge_bonus = ctx.get_float("charge_bonus", 0.0, 10.0)
	if ctx.row.has("crit_chance") or ctx.row.has("crit_mult"):  # optional: no column, no crits
		def.crit_chance = ctx.get_int("crit_chance", 0, 50)
		def.crit_mult = ctx.get_float("crit_mult", 1.0, 4.0)
	def.squad_size = ctx.get_int("squad_size", 1, 10)
	def.ranks = ctx.get_int("ranks", 1, 4)
	if def.ranks > def.squad_size:
		ctx.fail("ranks", "more ranks (%d) than soldiers (%d)" % [def.ranks, def.squad_size])
	def.cost_gold = ctx.get_int("cost_gold", 0, 1000000)
	def.morale = ctx.get_int("morale", 0, 1000)
	def.tags = ctx.get_tags("tags")
	def.bonus_vs = ctx.get_bonuses("bonus_vs")
	if def.is_ranged() and def.attack_range <= def.radius * 2.0:
		ctx.fail("attack_range", "ranged unit must reach beyond melee distance")
	if def.sight_range < def.attack_range:
		ctx.fail("sight_range", "must be >= attack_range")
	if def.is_ranged() != (def.projectile != UnitDef.Projectile.NONE):
		ctx.fail("projectile", "ranged units need a projectile, melee units must use 'none'")
	if def.projectile != UnitDef.Projectile.NONE and def.projectile_speed < 50.0:
		ctx.fail("projectile_speed", "projectile too slow (< 50 px/s)")
	if def.is_ranged() and def.melee_damage < 1:
		ctx.fail("melee_damage", "ranged units need a backup melee weapon (>= 1)")
	return def if ctx.errors.size() == errors_before else null


## Typed accessors for one CSV row; each failure appends a precise error message.
class RowContext:
	extends RefCounted
	var where: String
	var row: Dictionary[String, String]
	var errors: PackedStringArray

	func _init(
		p_where: String, p_row: Dictionary[String, String], p_errors: PackedStringArray
	) -> void:
		where = p_where
		row = p_row
		errors = p_errors

	func fail(column: String, message: String) -> void:
		errors.append("%s [%s]: %s" % [where, column, message])

	func get_text(column: String) -> String:
		return row.get(column, "")

	func get_id(column: String) -> StringName:
		var value := get_text(column)
		var regex := RegEx.create_from_string("^[a-z][a-z0-9_]*$")
		if regex.search(value) == null:
			fail(column, "id must be snake_case latin, got '%s'" % value)
		return StringName(value)

	func get_int(column: String, min_value: int, max_value: int) -> int:
		var value := get_text(column)
		if not value.is_valid_int():
			fail(column, "not an integer: '%s'" % value)
			return min_value
		var number := value.to_int()
		if number < min_value or number > max_value:
			fail(column, "%d out of range %d..%d" % [number, min_value, max_value])
		return number

	func get_float(column: String, min_value: float, max_value: float) -> float:
		var value := get_text(column)
		if not value.is_valid_float():
			fail(column, "not a number: '%s'" % value)
			return min_value
		var number := value.to_float()
		if number < min_value or number > max_value:
			fail(column, "%s out of range %s..%s" % [number, min_value, max_value])
		return number

	func get_enum(column: String, allowed: Array[StringName]) -> StringName:
		var value := StringName(get_text(column))
		if not allowed.has(value):
			fail(column, "'%s' is not one of %s" % [value, allowed])
		return value

	func get_tags(column: String) -> Array[StringName]:
		var out: Array[StringName] = []
		for part in get_text(column).split("|", false):
			out.append(StringName(part.strip_edges()))
		return out

	## Format: "cavalry:2.5|armored:1.3".
	func get_bonuses(column: String) -> Dictionary[StringName, float]:
		var out: Dictionary[StringName, float] = {}
		for part in get_text(column).split("|", false):
			var pair := part.split(":")
			if pair.size() != 2 or not pair[1].is_valid_float():
				fail(column, "bad bonus '%s', expected tag:multiplier" % part)
				continue
			var mult := pair[1].to_float()
			if mult <= 0.0 or mult > 10.0:
				fail(column, "bonus multiplier %s out of range" % mult)
				continue
			out[StringName(pair[0].strip_edges())] = mult
		return out


class FormationsResult:
	extends RefCounted
	var defs: Dictionary[int, FormationDef] = {}
	var errors: PackedStringArray = []


static func load_formations_file(path: String) -> FormationsResult:
	if not FileAccess.file_exists(path):
		var missing := FormationsResult.new()
		missing.errors.append("%s: file not found" % path)
		return missing
	return parse_formations_csv(FileAccess.get_file_as_string(path), path)


static func parse_formations_csv(text: String, source: String) -> FormationsResult:
	var result := FormationsResult.new()
	var lines := text.replace("\r", "").split("\n")
	var header_seen := false
	for i in lines.size():
		var line := lines[i].strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var where := "%s:%d" % [source, i + 1]
		if not header_seen:
			if line != "id,spacing,speed,projectile_damage":
				result.errors.append(
					"%s: expected id,spacing,speed,projectile_damage header" % where
				)
				return result
			header_seen = true
			continue
		_parse_formation_line(line.split(","), where, result)
	for kind in FormationDef.IDS.size():
		if not result.defs.has(kind):
			result.errors.append("%s: missing formation '%s'" % [source, FormationDef.IDS[kind]])
	return result


static func _parse_formation_line(
	cells: PackedStringArray, where: String, result: FormationsResult
) -> void:
	if cells.size() != 4:
		result.errors.append("%s: expected 4 cells, got %d" % [where, cells.size()])
		return
	var row: Dictionary[String, String] = {
		"id": cells[0].strip_edges(),
		"spacing": cells[1].strip_edges(),
		"speed": cells[2].strip_edges(),
		"projectile_damage": cells[3].strip_edges()
	}
	var ctx := RowContext.new(where, row, PackedStringArray())
	var kind := FormationDef.IDS.find(ctx.get_enum("id", FormationDef.IDS))
	var def := FormationDef.new()
	def.spacing = ctx.get_float("spacing", 1.0, 3.0)
	def.speed = ctx.get_float("speed", 0.1, 2.0)
	def.projectile_damage = ctx.get_float("projectile_damage", 0.1, 1.0)
	if kind >= 0 and result.defs.has(kind):
		ctx.fail("id", "duplicate formation '%s'" % row["id"])
	if kind >= 0 and ctx.errors.is_empty():
		result.defs[kind] = def
	result.errors.append_array(ctx.errors)
