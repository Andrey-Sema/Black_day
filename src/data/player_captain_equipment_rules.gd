class_name PlayerCaptainEquipmentRules
extends RefCounted
## Campaign economy and combined battle ceilings, independent of item affixes.

var market_rank_one_slots: int
var market_rank_two_slots: int
var forge_gold: int
var forge_metal: int
var forge_daily_limit: int
var forge_common_bps: int
var forge_rare_bps: int
var forge_legendary_bps: int
var honor_rare_bps_per_rank: int
var honor_legendary_bps_per_rank: int
var honor_recruit_bps_per_rank: int
var officer_hp_percent: int
var officer_attack_percent: int
var officer_armor: int
var officer_move_percent: int
var company_morale: int
var company_cohesion: int
var company_damage_percent: int
var company_guard_percent: int
## The most the pieces of all officers in the field lend together to one arm of the army
## (ArmyGear): foot, ranged or mounted.
var army_attack_percent: int
var army_armor: int
var army_move_percent: int
var army_health_percent: int


## The ceiling of bonus [param key]: "army_mounted_armor" has the army's ("army_armor").
func ceiling(key: StringName) -> int:
	var parts := String(key).split("_", true, 2)
	var field := "army_" + parts[2] if parts[0] == "army" else String(key)
	return DataConvert.to_int(get(field))


func forge_odds(honor_rank: int) -> Vector3i:
	var rare_shift := honor_rare_bps_per_rank * honor_rank
	var legendary_shift := honor_legendary_bps_per_rank * honor_rank
	return Vector3i(
		forge_common_bps - rare_shift - legendary_shift,
		forge_rare_bps + rare_shift,
		forge_legendary_bps + legendary_shift
	)


func forge_tier(roll: int, honor_rank: int) -> int:
	var weights := forge_odds(honor_rank)
	if roll < weights.x:
		return 1
	return 2 if roll < weights.x + weights.y else 3
