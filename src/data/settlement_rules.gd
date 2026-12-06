class_name SettlementRules
extends RefCounted
## The keep's settlement (0.16.0): the "settlement" section of rules.json. Houses keep a
## reserve of townsfolk (reservists) who refill squads, work the quarry or earn a little gold;
## the tiltyard and the school of bow and powder drill chosen squads for the whole campaign.

const BOW_LIMITS: Dictionary[String, Vector2] = {
	"settlement.school_upgrade_cost": Vector2(1, 5000),
	"settlement.school_powder_save_percent": Vector2(0, 100),
	"settlement.school_stage_crit": Vector2(0, 100),
	"settlement.school_shot_percent": Vector2(0, 100),
	"settlement.school_hire_discount": Vector2(0, 90),
	"settlement.school_kill_gold": Vector2(0, 50),
	"settlement.school_master_drill": Vector2(0, 10),
	"settlement.school_extra_reach": Vector2(0, 100),
	"settlement.school_extra_hp": Vector2(0, 1000),
	"settlement.school_engine_percent": Vector2(0, 200),
}

## Houses (the "house" building, built up to three times: its levels). Building the first
## house brings [member house_first_reserve] townsfolk, every morning
## [member house_daily_reserve] more come (TownLife: faster with a market, fewer leave), at most
## [member house_caps] by house level 1..3.
var house_first_reserve: int
var house_daily_reserve: int
var house_caps: Array[int] = []
## The village outside the walls (0.20.0): [member village_folk] villagers by house level
## 0..6 (the village grows with the keep's houses), each paying [member village_tax] gold every
## morning; a morning after a night raid the plundered village pays
## [member village_raid_percent] percent less.
var village_folk: Array[int] = []
var village_tax: int
var village_raid_percent: int
## Price of the next house level on top of economy.building_cost.house.
var house_price_step: int
## One reservist refills this many soldiers of a squad of tier 2 or lower, else
## [member refill_high]. Squads up to tier (house level + 1) can be refilled.
var refill_low: int
var refill_high: int
## Quarry: [member quarry_base_crew] reservists keep it working (repairs between battles mend
## [member quarry_repair_bonus] percent more, keep buildings are mended whole every morning);
## every worker of its crew (at most [member quarry_crew_cap]) mends in battle
## [member quarry_wall_per_minute] hp of walls and towers, [member quarry_building_per_minute]
## of keep buildings, and puts out a fire every [member quarry_fire_ticks]. Before 0.20.0 only
## the workers beyond the base crew mended.
var quarry_base_crew: int
var quarry_crew_cap: int
var quarry_repair_bonus: int
var quarry_wall_per_minute: int
var quarry_building_per_minute: int
var quarry_fire_ticks: int
## Squads a tiltyard and a school drill (each, for the rest of the campaign).
var drilled_squads: int
## Tiltyard (foot or horse): damage, health (as damage taken) and morale in percent, and no
## fear of the undead.
var tiltyard_daily_squads: int
var tiltyard_daily_promotions: int
var tiltyard_price: int
var tiltyard_damage_percent: int
var tiltyard_health_percent: int
var tiltyard_morale_percent: int
## School of bow and powder (shooters): spread smaller by [member school_aim_percent], crit
## chance + [member school_crit], damage + [member school_damage], resolve +
## [member school_resolve]; every tower of the keep shoots [member school_tower_rate_percent]
## faster while the school stands.
var school_aim_percent: int
var school_crit: int
var school_damage: int
var school_resolve: int
var school_tower_rate_percent: int

## School of bow and powder research (0.24).
var school_upgrade_cost: int
var school_powder_save_percent: int
var school_stage_crit: int
var school_shot_percent: int
var school_hire_discount: int
var school_kill_gold: int
var school_master_drill: int
var school_extra_reach: int
var school_extra_hp: int
var school_engine_percent: int
