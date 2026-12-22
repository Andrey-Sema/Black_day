class_name PlayerCaptainCatalog
extends RefCounted
## Exactly one ordered, uniformly sampled pool. Names describe roles, not historical characters.

const PATH := "res://data/player_captains.csv"
const HEADER := "id,title,tier,cost,role,morale,cohesion,damage,guard,off_role_damage,ability"
const ROLES: Array[StringName] = [&"any", &"foot", &"ranged", &"mounted", &"engine"]
const ABILITIES: Array[StringName] = [
	&"shield_hold", &"opening_volley", &"machine_strike", &"first_charge", &"steady_fallback"
]
const COUNT: int = 15
const TIERS: int = 3


class Entry:
	extends RefCounted
	var id: StringName
	var title: String
	var tier: int
	var cost: int
	var role: StringName
	var morale: int
	var cohesion: int
	var damage: int
	var guard: int
	var off_role_damage: int
	var ability: StringName


var entries: Array[Entry] = []
var by_id: Dictionary[StringName, Entry] = {}
var errors: PackedStringArray = []


static func load_default(rules: PlayerCaptainRules) -> PlayerCaptainCatalog:
	return parse(FileAccess.get_file_as_string(PATH), rules)


static func parse(source: String, rules: PlayerCaptainRules) -> PlayerCaptainCatalog:
	var catalog := PlayerCaptainCatalog.new()
	var lines := source.strip_edges().split("\n")
	if lines.is_empty() or lines[0].strip_edges() != HEADER:
		catalog.errors.append("player_captains.csv: unexpected header")
		return catalog
	var tier_counts := PackedInt32Array([0, 0, 0])
	var abilities_seen: Array[StringName] = []
	var previous_cost := 0
	for i in range(1, lines.size()):
		var row := lines[i].strip_edges().split(",")
		if not _valid_row(row, rules):
			catalog.errors.append("player_captains.csv:%d: invalid row" % (i + 1))
			continue
		var entry := _entry(row)
		if (
			catalog.by_id.has(entry.id)
			or entry.cost <= previous_cost
			or (entry.ability != &"" and entry.ability in abilities_seen)
			or entry.tier < (1 if catalog.entries.is_empty() else catalog.entries.back().tier)
		):
			catalog.errors.append("player_captains.csv:%d: duplicate or unordered row" % (i + 1))
			continue
		catalog.entries.append(entry)
		catalog.by_id[entry.id] = entry
		previous_cost = entry.cost
		tier_counts[entry.tier - 1] += 1
		if entry.ability != &"":
			abilities_seen.append(entry.ability)
	if catalog.entries.size() != COUNT or tier_counts != PackedInt32Array([5, 5, 5]):
		catalog.errors.append("player_captains.csv: expected five officers per tier")
	return catalog


static func _valid_row(row: PackedStringArray, rules: PlayerCaptainRules) -> bool:
	if row.size() != 11 or not row[0].is_valid_identifier() or row[1].is_empty():
		return false
	for i: int in [2, 3, 5, 6, 7, 8, 9]:
		if not row[i].is_valid_int():
			return false
	var tier := row[2].to_int()
	return (
		tier >= 1
		and tier <= TIERS
		and row[3].to_int() >= rules.min_cost
		and row[3].to_int() <= rules.max_cost
		and StringName(row[4]) in ROLES
		and row[5].to_int() in range(0, 7)
		and row[6].to_int() in range(0, 8)
		and row[7].to_int() in range(0, 6)
		and row[8].to_int() in range(0, 5)
		and row[9].to_int() in range(-2, 1)
		and (StringName(row[10]) in ABILITIES if tier == TIERS else row[10].is_empty())
	)


static func _entry(row: PackedStringArray) -> Entry:
	var entry := Entry.new()
	entry.id = StringName(row[0])
	entry.title = row[1]
	entry.tier = row[2].to_int()
	entry.cost = row[3].to_int()
	entry.role = StringName(row[4])
	entry.morale = row[5].to_int()
	entry.cohesion = row[6].to_int()
	entry.damage = row[7].to_int()
	entry.guard = row[8].to_int()
	entry.off_role_damage = row[9].to_int()
	entry.ability = StringName(row[10])
	return entry


static func role_for(def: UnitDef) -> StringName:
	if def.has_tag(&"sapper") or def.has_tag(&"siege_engine"):
		return &"engine"
	if def.has_tag(&"cavalry"):
		return &"mounted"
	if def.is_ranged():
		return &"ranged"
	return &"foot"
