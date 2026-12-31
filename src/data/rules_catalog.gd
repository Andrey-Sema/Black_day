# gdlint: disable=max-file-lines
class_name RulesCatalog
extends RefCounted
## Gameplay numbers outside unit rows, read from data/rules.json into typed sections. Every
## field is required and range-checked ([constant LIMITS], [constant TOWN_LIMITS]); _ticks
## fields are seconds in JSON.

const PATH: String = "res://data/rules.json"
const TICKS_SUFFIX: String = "_ticks"
const SECONDS_SUFFIX: String = "_seconds"
## Largest share of a story mission's assault length a challenge may ask for (percent).
const MAX_DEADLINE_PERCENT: int = 450

const LIST_LENGTHS := RuleListLengths.LIST_LENGTHS
const LIMITS := RulesLimits.LIMITS
const TOWN_LIMITS := TownRuleLimits.LIMITS


## Melee and missile modifiers applied on top of the unit table (section "combat").
class Skirmish:
	extends RefCounted
	var shield_projectile_factor: float
	## Arrows (bows and bow towers) on a shield bearer or a heavily armoured soldier: one
	## passive factor, never twice (CombatRules.missile_factor).
	var arrow_ward_factor: float
	var guard_damage_factor: float
	var smoke_spread: float
	var wind_drift_max: float
	var wind_drift_share: float
	## Critical hits (Combat.critical): chance bonuses in percent points by situation.
	var crit_flank: int
	var crit_rear: int
	var crit_busy: int  ## the victim fights someone else
	var crit_broken: int  ## the victim's squad is routed or the victim falls back wounded
	var crit_aimed: int  ## a shooter who stood still crit_aim_ticks
	var crit_aim_ticks: int
	var crit_far_share: float  ## beyond this share of its range a shot's chance halves
	var crit_armor_guard: float  ## percent points of chance each armor point takes away
	var crit_elite_guard: int  ## elite, hero and boss victims
	var crit_cap: int
	var crit_armor_ignore: float  ## share of the (already pierced) armor a crit slips past
	var crit_shock: int  ## added to the victim squad's shock
	var crit_shock_cap: int
	## Shock a volley (fire mode VOLLEY, two or more shooters at once) adds to the squad it
	## targets, up to volley_shock_cap: the volley's trade for its slower rate of fire.
	var volley_shock: int
	var volley_shock_cap: int
	## Cavalry: shock of a connecting charge on the struck squad, and the share of foot melee
	## damage (no polearm) a rider takes.
	var charge_shock: int
	var charge_shock_cap: int
	var mounted_guard_factor: float
	## Defenders' shooters miss with miss_percent; against a moving target with
	## moving_miss_percent of that (130 = ×1.3). A miss lands miss_scatter px off its aim.
	var miss_percent: int
	var moving_miss_percent: int
	var miss_scatter: float
	## Riders take this share of the damage of arrows, bolts, bullets and tower shots.
	var cavalry_missile_factor: float
	## The two sides (SideStats, 0.20.0): the player's soldiers march at player_speed_percent
	## of their speed; the enemy's at enemy_speed_percent, with enemy_health_percent of their
	## health, enemy_armor_percent of their armor and enemy_damage_percent of their damage.
	var player_speed_percent: int
	var enemy_speed_percent: int
	var enemy_health_percent: int
	var enemy_armor_percent: int
	var enemy_damage_percent: int
	var tuned_enemy_speed_percent: int
	var tuned_enemy_health_percent: int
	var tuned_player_foot_speed_percent: int
	var tuned_player_damage_add: int
	## The player's mounted squads (not the enemy's): shares of their health, armor and damage.
	var player_cavalry_health_percent: int
	var player_cavalry_armor_percent: int
	var player_cavalry_damage_percent: int


## Weather and terrain of the battlefront.
class Weather:
	extends RefCounted
	var rain_misfire_chance: float
	var low_visibility: float
	var ford_speed: float
	var pass_speed: float
	var port_speed: float


## Resolve of squads: what breaks them and what holds them together.
class Morale:
	extends RefCounted
	var base: int
	var check_ticks: int
	var support_range: float
	var wound_percent: int
	var loss_weight: int
	var wound_penalty: int
	var pressure_cap: int
	var support_cap: int
	var shock_decay: int
	var rout_resolve: int
	var rally_support: int
	var veteran_support: int
	var hero_support: int
	var banner_support: int
	var drum_support: int
	## Drums carry: a drummer steadies squads this far off (support_range for the rest).
	var drum_range: float
	var flank_range: float
	var flank_pressure: int
	var fear_pressure: int
	## The undead dismay the living near them (squads drilled at a tiltyard excepted).
	var undead_fear_pressure: int
	## The attackers of a fortress hold on longer: their resolve before blows, in percent.
	var attacker_resolve_percent: int


## Spells, wards and grenades.
class Magic:
	extends RefCounted
	var ward_range: float
	var ward_damage_factor: float
	var heal_range: float
	var heal_amount: int
	var heal_interval_ticks: int
	var curse_ticks: int
	var curse_shock: int
	var curse_shock_cap: int
	var frost_slow: float
	var frost_ticks: int
	var fire_splash_radius: float
	var fire_splash_damage: int
	var fire_splash_warded: int
	var grenade_splash_radius: float
	var grenade_splash_damage: int
	## Small splash of frost and curse bolts (fire has its own).
	var mage_splash_radius: float
	var mage_splash_damage: int
	var mage_splash_warded: int
	## Surge: every surge_min..surge_max ticks (random) a mage squad fires surge_shots bolts a
	## shot (a life mage heals surge_shots soldiers) for surge_window ticks.
	var surge_min_ticks: int
	var surge_max_ticks: int
	var surge_window_ticks: int
	var surge_shots: int


## Hero levels, equipment, active abilities and level perks.
class Heroes:
	extends RefCounted
	var level_damage: int
	var reach: float
	var ability_cooldown_ticks: int
	var seal_cooldown_ticks: int
	var guard_ticks: int
	var guard_per_level_ticks: int
	var smite_damage: int
	var smite_per_level: int
	var smite_warded_share: float
	## Price per gear slot: none, steel vest, officer's sword, command seal.
	var gear_cost: Array[int] = []
	var vest_armor: int
	var sword_damage: int
	## Level that unlocks the passive "steady" perk: the hero's own squad resists breaking.
	var veteran_level: int
	## Level that unlocks the "legend" aura: nearby squads gain resolve.
	var legend_level: int
	var veteran_resolve: int
	var legend_aura_range: float
	var legend_aura_resolve: int
	## Aura of a legendary hero on the inspiring path (stronger than the plain legend aura).
	var inspiring_aura_resolve: int
	## Command aura from the first level: resolve and extra melee damage (%) for squads within
	## legend_aura_range of a hero, his own included.
	var command_resolve: int
	var command_damage_percent: int
	## Champions (tag "champion", the player's heroes, 0.18.0): share (%) of every blow and
	## shot they take, and their sweeping blows (src/sim/army/champion.gd).
	var champion_ward_percent: int
	var champion_cleave_targets: int
	var champion_cleave_percent: int
	var champion_cleave_reach: float


## Boss behaviour: enrage below a health threshold, command aura and the dragon's breath.
class Bosses:
	extends RefCounted
	var enrage_hp_percent: int
	var enrage_attack_factor: float
	var enrage_shock: int
	var enrage_shock_range: float
	var command_range: float
	var command_resolve: int
	var breath_ticks: int
	var breath_range: float
	var breath_width: float
	var breath_damage: int
	var raise_burst: int


## One doctrine trait per enemy faction (see FactionDoctrine).
class Traits:
	extends RefCounted
	## Barons: paid mercenaries hold firm early in the assault.
	var barons_pay_resolve: int
	var barons_pay_ticks: int
	## Empire: drilled shooters aim tighter (spread multiplier).
	var empire_drill_spread: float
	## Horde: wounded raiders surge forward.
	var horde_frenzy_hp_percent: int
	var horde_frenzy_speed: float
	## Undead: necromancers may raise more of the fallen.
	var undead_raise_bonus: int
	## Beasts: fearsome monsters press harder on morale.
	var beasts_terror_pressure: int


## Budgets and pacing of the enemy commander.
class Director:
	extends SideFrontRules
	## Per difficulty: recruit, veteran, oathbound.
	var budget: Array[int] = []
	var waves: Array[int] = []
	var raid_budget: int
	var wave_interval_ticks: int
	var endless_unit_cap: int
	var smoke_radius: float
	var engine_cost: Dictionary[String, int] = {}
	## Campaign: compound percentage increase in enemy gold per day after the first.
	var day_budget_growth: int
	## Story, per challenge: share of the mission budget and assault length, and waves.
	var challenge_budget_percent: Array[int] = []
	var story_daily_enemy_cap: int
	var west_front_bonus_percent: int
	var west_front_share_percent: int
	var story_assault_bonus: Array[int] = []
	var story_defense_grant: Array[int] = []
	var story_garrison_percent: int
	var story_garrison_squads: Array[int] = []
	## Story defense, per act: catapults the attackers bring in one siege (-1: any).
	var story_catapult_cap: Array[int] = []
	var expedition_towers: Array[int] = []
	var expedition_traps: Array[int] = []
	var expedition_sortie: Array[int] = []
	var expedition_rank: Array[int] = []
	var expedition_repairs: Array[int] = []
	var story_assault_min_seconds: int
	var story_assault_time_percent: int  ## the assault's term, stretched as the march is slowed
	var story_first_day_gold: Array[int] = []
	var story_last_day_gold: Array[int] = []
	## A campaign night raid's gold, percent per difficulty (recruit, veteran, oathbound): raids
	## come every even night since 0.19.0, so they are lighter than the oath's used to be.
	var raid_percent: Array[int] = []
	## The longest a siege lasts (seconds, march included; 0: the older terms).
	var siege_seconds: int
	var challenge_deadline_percent: Array[int] = []
	var challenge_waves: Array[int] = []
	## Ceiling of a story mission's enemy gold after the challenge share is applied.
	var max_pressure: int
	## Squads a wave may add from leftover gold (per difficulty, or per challenge in the story),
	## so the budget sets the size of an assault instead of being left unspent.
	var extra_squads: Array[int] = []
	var challenge_extra_squads: Array[int] = []
	## Distance between rows of extra squads behind the wave (px).
	var extra_squad_spacing: float
	## Ladders a wave adds beside its main engine, on the main section and its neighbours,
	## so one burnt ram does not stop a whole assault (same per-difficulty/per-challenge split).
	var extra_ladders: Array[int] = []
	var challenge_extra_ladders: Array[int] = []
	## Waves form up this far beyond their positions and force-march in at [member march_speed]
	## times their pace; the deadline grows by [member approach_ticks] to cover the walk.
	var approach_distance: float
	var march_speed: float
	var formation_pace: float
	var approach_ticks: int
	## Attackers with no way onto the wall wait this far from it, out of bow range.
	var wait_distance: float
	## Health of every attacking soldier the director brings in, in percent of its type's.
	var attacker_health_percent: int
	## A story scene of several days builds up to its climax: its first day's assault brings
	## scene_first_day_percent of the mission's gold and extra squads, its last day
	## scene_last_day_percent, slowly at first (a square curve; CampaignBattle.scene_share;
	## 0.19.0, when scenes grew from one day to 3-10 and the garrison wore down between them).
	var scene_first_day_percent: int
	var scene_last_day_percent: int
	## Riders with no way in ride back and forth this far from the wall (px), this far either
	## side of their lane (px), turning every decoy_seconds (CavalryDecoy).
	var decoy_distance: float
	var decoy_sweep: float
	var decoy_ticks: int
	## Extra enemy gold for every assault (not raids), on top of the budget or the mission's.
	var assault_bonus_gold: int
	## Extra attacker gold in every mode: each assault and raid, the endless siege's first wave.
	var enemy_bonus_gold: int
	## The story's first scene teaches the game (0.18.0, a playtest: a newcomer was crushed
	## there): its attackers get this share (%) of their gold and at most opening_extra_squads
	## extra squads a wave.
	var opening_percent: int
	var opening_extra_squads: int
	## Endless siege rounds: endless_round_waves waves in a row, then (once the field is clear,
	## or after endless_clear_ticks at most) a truce of endless_truce_ticks to repair and hire.
	var endless_round_waves: int
	var endless_truce_ticks: int
	var endless_clear_ticks: int
	## The garrison's endless war chest: gold at the start and for every round held (kills pay
	## economy.loot_per_kill + economy.kill_bounty on top).
	var endless_start_gold: int
	var endless_round_gold: int
	var endless_spoils_cap: int
	## Extra attacker gold per endless wave: endless_bonus_gold[i] for waves up to
	## endless_bonus_waves[i], the last value beyond the last threshold.
	var endless_bonus_waves: Array[int] = []
	var endless_bonus_gold: Array[int] = []

	## Extra attacker gold of endless wave [param wave] (1-based).
	func endless_bonus(wave: int) -> int:
		for i in endless_bonus_waves.size():
			if wave <= endless_bonus_waves[i]:
				return endless_bonus_gold[i]
		return endless_bonus_gold[endless_bonus_gold.size() - 1]

	## Value of [param values] for campaign challenge -1 (story), 0 (standard) or 1 (hard).
	func by_challenge(values: Array[int], challenge: int) -> int:
		return values[clampi(challenge + 1, 0, values.size() - 1)]


## Campaign resources, prices and daily flow.
class Economy:
	extends RefCounted
	const PURSE_STEP: int = 50
	## Length of a standalone campaign (story scenes set their own, at most MAX_DAYS).
	var days: int
	var gold_limit: int
	var start_gold: int
	## The player's share of start_gold and story_base_gold per challenge (easy, medium, hard).
	var challenge_gold_percent: Array[int] = []
	var start_powder: int
	var squad_cap: int
	## Squads the player may hire during a night raid (RaidHireCommand).
	var raid_hires: int
	var barracks_squads: int
	## Barracks to build; each adds barracks_squads, the next costs barracks_price_step more.
	var max_barracks: int
	## Highest level of a market, store, infirmary and smithy.
	var max_building_level: int
	## Tenements: how many the keep holds, gold per kill and per day from each one.
	var max_tenements: int
	var tenement_kill_gold: int
	var tenement_daily: int
	var barracks_price_step: int
	## A barracks raised to level 2 (once each) adds barracks_upgrade_squads more squads; the
	## first upgrade costs barracks_upgrade_cost, each next one barracks_upgrade_step more.
	var barracks_upgrade_squads: int
	var barracks_upgrade_cost: int
	var barracks_upgrade_step: int
	## The castle's second upgrade costs this much more than its first (building_cost.castle).
	var castle_price_step: int
	var base_powder: int
	## Baseline for isolated expedition camps and the enemy's powder store.
	var warehouse_powder: int
	var defender_powder: int  ## the store of the garrison the player storms
	var keep_powder_rank_one: int
	var keep_powder_rank_two: int
	var powder_forecast_margin_ticks: int
	var powder_forecast_tight_percent: int
	var powder_forecast_low_percent: int
	var upkeep: int
	var income: int
	var market_income: int
	var guildless_mage_fee: int
	var powder_price: int
	var market_powder_price: int
	var powder_shipment: int
	var market_powder_shipment: int  ## the same with a working market
	var warehouse_powder_daily: int
	var ransom_per_prisoner: int
	var building_cost: Dictionary[String, int] = {}
	## Fortification work: tower/trap prices in siege.json; power and range upgrade costs.
	var repair_amount: int
	## A paid repair restores this share (%) of a tower's full health.
	var tower_repair_percent: int
	var tower_rebuild_surcharge: int
	var tower_ruin_removal_cost: int
	var repair_cost: int
	var repair_discount_percent: int
	var wall_repair_discount_percent: int
	var gate_repair_multiplier: int
	## A length of wall built anywhere on the field (FieldWorks).
	var wall_upgrade_cost: int
	var field_wall_cost: int
	var upgrade_cost: int
	var range_upgrade_cost: int
	## Demolition refund share and loss penalty per percent of health missing.
	var demolish_refund_percent: int
	var demolish_damage_percent: int
	## Supplies spent during a battle.
	var powder_per_shot: int
	var powder_per_cannon: int
	var powder_per_mine: int
	## Gold after a repelled assault or raid, plus loot per enemy killed (no cap).
	var assault_reward: int
	var raid_reward: int
	var loot_per_kill: float
	var battle_kill_gold_add: int
	var salvage_bonus_percent: int
	var assault_salvage_cap: int
	var raid_salvage_cap: int
	## Story-only payout rate and final salvage ceilings, before victory bonuses.
	var story_salvage_percent: int
	var story_assault_salvage_cap: int
	var story_raid_salvage_cap: int
	var story_assault_salvage_per_act: int
	var story_raid_salvage_per_act: int
	## Extra gold per enemy killed by its tier (1..5): the stronger the fallen, the more it
	## pays. Added on top of the loot; neither has a cap per battle.
	var kill_bounty: Array[int] = []
	## Battle reward percent with no squad wiped out / at most light_loss_squads (rating).
	var flawless_reward_percent: int
	var light_loss_reward_percent: int
	var light_loss_squads: int
	## Story mode: gold at the start of the next scene = base + previous gold / divisor.
	var story_base_gold: int
	var story_expedition_opening_bonus: int
	## An assault's purse as a share of the gold its enemy would bring to a defense.
	var expedition_gold_percent: int
	var story_gold_carry_divisor: int
	## Story rewards between scenes.
	var relic_powder: int
	var relic_gold: int
	var relic_training_xp: int

	## [param base] gold as the player gets it on challenge -1 (easy), 0 (medium) or 1 (hard).
	func by_challenge(base: int, challenge: int) -> int:
		var level := clampi(challenge + 1, 0, challenge_gold_percent.size() - 1)
		return roundi(base * challenge_gold_percent[level] / 100.0 / PURSE_STEP) * PURSE_STEP

	func challenge_starts() -> Array[int]:
		var starts: Array[int] = []
		for challenge: int in [-1, 0, 1]:
			starts.append(by_challenge(start_gold, challenge))
		return starts


var combat: Skirmish = Skirmish.new()
var weather: Weather = Weather.new()
var morale: Morale = Morale.new()
var troops: TroopRules = TroopRules.new()
var events: EventRules = EventRules.new()
var magic: Magic = Magic.new()
var heroes: Heroes = Heroes.new()
var front: FrontRules = FrontRules.new()
var bosses: Bosses = Bosses.new()
var traits: Traits = Traits.new()
var tactics: TacticsRules = TacticsRules.new()
var captains: CaptainRules = CaptainRules.new()
var captain_equipment: PlayerCaptainEquipmentRules = PlayerCaptainEquipmentRules.new()
var player_captains: PlayerCaptainRules = PlayerCaptainRules.new()
var misfortune: MisfortuneRules = MisfortuneRules.new()
var stratagems: StratagemRules = StratagemRules.new()
var camp: CampRules = CampRules.new()
var settlement: SettlementRules = SettlementRules.new()
var town: TownRules = TownRules.new()
var buildings: BuildingRules = BuildingRules.new()
var talk: TalkRules = TalkRules.new()
var director: Director = Director.new()
var economy: Economy = Economy.new()
var keep: KeepRules = KeepRules.new()
var doctrine: DoctrineRules = DoctrineRules.new()
var progress: ProgressRules = ProgressRules.new()
var orders: OrderRules = OrderRules.new()
var act1_bot: ActOneBotRules = ActOneBotRules.new()
var errors: PackedStringArray = []

var _tick_rate: int = 20


static func load_default(tick_rate: int) -> RulesCatalog:
	var text := FileAccess.get_file_as_string(PATH)
	if text.is_empty():
		var missing := RulesCatalog.new()
		missing.errors.append("%s: file is missing or empty" % PATH)
		return missing
	return parse(text, tick_rate)


static func parse(text: String, tick_rate: int) -> RulesCatalog:
	var result := RulesCatalog.new()
	result._tick_rate = tick_rate
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		result.errors.append("rules: expected a JSON object")
		return result
	var data: Dictionary = raw
	var sections := result.section_names()
	for key: Variant in data.keys():
		if str(key) not in sections and not str(key).begins_with("_"):
			result.errors.append("rules: unknown section '%s'" % key)
	for name in sections:
		var value: Variant = data.get(name)
		if not value is Dictionary:
			result.errors.append("rules.%s: missing section" % name)
			continue
		var section: RefCounted = result.get(name)
		result._read_section(name, section, value as Dictionary)
	result.errors.append_array(result.progress.problems())
	return result


## Section names in declaration order (the typed vars of this class that hold sections).
func section_names() -> PackedStringArray:
	var names: PackedStringArray = []
	for prop: Dictionary in get_property_list():
		var usage: int = prop["usage"]
		if usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop["type"] == TYPE_OBJECT:
			names.append(str(prop["name"]))
	return names


## JSON keys of every field of [param section] ("_ticks" fields are read as "_seconds").
static func field_keys(section: RefCounted) -> PackedStringArray:
	var keys: PackedStringArray = []
	for prop: Dictionary in section.get_property_list():
		var usage: int = prop["usage"]
		if usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			keys.append(json_key(str(prop["name"])))
	return keys


static func json_key(field: String) -> String:
	if field.ends_with(TICKS_SUFFIX):
		return field.trim_suffix(TICKS_SUFFIX) + SECONDS_SUFFIX
	return field


func _read_section(name: String, section: RefCounted, data: Dictionary) -> void:
	var known := field_keys(section)
	for key: Variant in data.keys():
		if str(key) not in known and not str(key).begins_with("_"):
			errors.append("rules.%s: unknown key '%s'" % [name, key])
	for prop: Dictionary in section.get_property_list():
		var usage: int = prop["usage"]
		if not usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			continue
		var field := str(prop["name"])
		var key := json_key(field)
		var path := "%s.%s" % [name, key]
		if not data.has(key):
			errors.append("rules.%s: missing" % path)
			continue
		var type: int = prop["type"]
		match type:
			TYPE_INT, TYPE_FLOAT:
				_read_number(section, field, path, data[key], type)
			TYPE_ARRAY:
				_read_array(section, field, path, data[key])
			TYPE_DICTIONARY:
				_read_map(section, field, path, data[key])


func _read_number(
	section: RefCounted, field: String, path: String, raw: Variant, type: int
) -> void:
	if not _valid_number(path, raw):
		return
	var value := DataConvert.to_float(raw)
	if field.ends_with(TICKS_SUFFIX):
		section.set(field, maxi(1, roundi(value * _tick_rate)))
	elif type == TYPE_INT:
		if not is_equal_approx(value, roundf(value)):
			errors.append("rules.%s: expected a whole number, got %s" % [path, raw])
			return
		section.set(field, roundi(value))
	else:
		section.set(field, value)


func _read_array(section: RefCounted, field: String, path: String, raw: Variant) -> void:
	if not raw is Array or (raw as Array).is_empty():
		errors.append("rules.%s: expected a non-empty list" % path)
		return
	var expected: int = LIST_LENGTHS.get(path, -1)
	if expected < 0:
		errors.append("rules.%s: no length declared in RuleListLengths.LIST_LENGTHS" % path)
		return
	var count := (raw as Array).size()
	if count != expected:
		errors.append("rules.%s: expected %d values, got %d" % [path, expected, count])
		return
	var values: Array[int] = []
	for item: Variant in raw as Array:
		if not _valid_number(path, item):
			return
		values.append(DataConvert.to_int(item))
	var target: Array = section.get(field)
	target.assign(values)


func _read_map(section: RefCounted, field: String, path: String, raw: Variant) -> void:
	if not raw is Dictionary or (raw as Dictionary).is_empty():
		errors.append("rules.%s: expected a non-empty object" % path)
		return
	var values: Dictionary[String, int] = {}
	for key: Variant in (raw as Dictionary).keys():
		var item: Variant = (raw as Dictionary)[key]
		if not _valid_number("%s.%s" % [path, key], item, path):
			return
		values[str(key)] = DataConvert.to_int(item)
	var target: Dictionary = section.get(field)
	target.assign(values)


func _valid_number(path: String, raw: Variant, limit_key: String = "") -> bool:
	if not (raw is int or raw is float):
		errors.append("rules.%s: expected a number, got %s" % [path, raw])
		return false
	var key := path if limit_key.is_empty() else limit_key
	var ranges := LIMITS if LIMITS.has(key) else TOWN_LIMITS
	if not ranges.has(key):
		errors.append("rules.%s: no range declared in RulesLimits.LIMITS" % key)
		return false
	var value := DataConvert.to_float(raw)
	var limit: Vector2 = ranges[key]
	if value < limit.x or value > limit.y:
		errors.append("rules.%s: %s is outside %s..%s" % [path, raw, limit.x, limit.y])
		return false
	return true
