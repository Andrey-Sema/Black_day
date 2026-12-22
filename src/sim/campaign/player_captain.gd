class_name PlayerCaptain
extends RefCounted
## A persistent officer, not the unique general or an enemy wave captain.

const DISCIPLINES: Array[StringName] = [&"command", &"formation", &"drill"]
const STAT_BASIS: int = 10000
const STAT_DIVISOR: int = 1000000000000

var id: int
var kind: StringName
var origin_rank: int
var episcopal: bool
var squad_id: int
## Zero: ready. Exclusive local campaign day until which combat service is unavailable.
var rest_until: int
var active_doctrine: StringName
var learned: Dictionary[StringName, int] = {}
## A validated replay-only loadout; permanent ownership lives in PlayerCaptainEquipment.
var battle_equipment: Array = []


func resting(on_day: int) -> bool:
	return rest_until > on_day


func stats(db: GameDB) -> Vector2i:
	var profile: PlayerCaptainCatalog.Entry = db.player_captains.by_id[kind]
	var rules := db.rules.player_captains
	var price := STAT_BASIS + (profile.cost - rules.min_cost) * rules.price_bps_per_gold
	var rank := STAT_BASIS + (origin_rank - 1) * rules.rank_bps_per_step
	var tier := STAT_BASIS + (profile.tier - 1) * rules.tier_bps_per_step
	var scale := price * rank * tier
	var swordsman := db.get_unit(&"swordsman")
	return Vector2i(
		roundi(float(rules.base_hp * scale) / STAT_DIVISOR),
		roundi(float(swordsman.damage) * scale / STAT_DIVISOR)
	)


func write() -> Dictionary:
	return {
		"id": id,
		"kind": String(kind),
		"origin_rank": origin_rank,
		"episcopal": episcopal,
		"squad": squad_id,
		"rest_until": rest_until,
		"active_doctrine": String(active_doctrine),
		"learned": learned.duplicate()
	}


static func whole(value: Variant) -> int:
	var number := DataConvert.to_float(value, -1.0)
	return (
		int(number)
		if is_finite(number) and number == floorf(number) and number <= 2147483647
		else -1
	)


static func read(raw: Variant, db: GameDB, today: int) -> PlayerCaptain:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	var result := PlayerCaptain.new()
	result.id = whole(row.get("id"))
	result.kind = StringName(str(row.get("kind", "")))
	result.origin_rank = whole(row.get("origin_rank"))
	result.episcopal = DataConvert.to_bool(row.get("episcopal"))
	result.squad_id = whole(row.get("squad"))
	result.rest_until = whole(row.get("rest_until"))
	result.active_doctrine = StringName(str(row.get("active_doctrine", "")))
	if (
		result.id <= 0
		or not db.player_captains.by_id.has(result.kind)
		or result.origin_rank not in range(1, 6)
		or not row.get("episcopal") is bool
		or result.squad_id < 0
		or result.rest_until < 0
		or result.rest_until > today + 1 + db.rules.player_captains.doctor_rest_days
		or not row.get("learned") is Dictionary
	):
		return null
	var doctrines: Dictionary = row["learned"]
	for key: Variant in doctrines:
		var name := StringName(str(key))
		var level := whole(doctrines[key])
		if (
			name not in DISCIPLINES
			or level < 1
			or level > db.rules.player_captains.max_doctrine_rank
		):
			return null
		result.learned[name] = level
	if result.active_doctrine != &"" and not result.learned.has(result.active_doctrine):
		return null
	return result
