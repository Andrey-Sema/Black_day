class_name RulesCatalog
extends RefCounted
## Gameplay numbers outside unit rows (morale, magic, heroes, weather, commander, bosses,
## traits, economy, keep works), read from data/rules.json into typed sections. Every field is
## required and range-checked ([constant LIMITS]); [code]_ticks[/code] fields are seconds in JSON.

const PATH: String = "res://data/rules.json"
const TICKS_SUFFIX: String = "_ticks"
const SECONDS_SUFFIX: String = "_seconds"
## Largest share of a story mission's assault length a challenge may ask for (percent).
const MAX_DEADLINE_PERCENT: int = 300

## Allowed range of every number, keyed "section.json_key". Arrays and maps check each value.
const LIMITS: Dictionary[String, Vector2] = {
	"combat.shield_projectile_factor": Vector2(0.05, 1),
	"combat.guard_damage_factor": Vector2(0.05, 1),
	"combat.smoke_spread": Vector2(0, 200),
	"combat.wind_drift_max": Vector2(0, 200),
	"combat.wind_drift_share": Vector2(0, 1),
	"weather.rain_misfire_chance": Vector2(0, 0.95),
	"weather.low_visibility": Vector2(0.1, 1),
	"weather.ford_speed": Vector2(0.1, 1.5),
	"weather.pass_speed": Vector2(0.1, 1.5),
	"weather.port_speed": Vector2(0.1, 1.5),
	"morale.base": Vector2(0, 200),
	"morale.check_seconds": Vector2(0.05, 10),
	"morale.support_range": Vector2(10, 1000),
	"morale.wound_percent": Vector2(1, 99),
	"morale.loss_weight": Vector2(0, 200),
	"morale.wound_penalty": Vector2(0, 100),
	"morale.pressure_cap": Vector2(0, 200),
	"morale.support_cap": Vector2(0, 200),
	"morale.shock_decay": Vector2(0, 100),
	"morale.rout_resolve": Vector2(0, 200),
	"morale.rally_support": Vector2(0, 200),
	"morale.veteran_support": Vector2(0, 50),
	"morale.hero_support": Vector2(0, 100),
	"morale.banner_support": Vector2(0, 100),
	"morale.drum_support": Vector2(0, 100),
	"morale.flank_range": Vector2(10, 1000),
	"morale.flank_pressure": Vector2(0, 100),
	"morale.fear_pressure": Vector2(0, 100),
	"morale.medic_range": Vector2(10, 1000),
	"morale.medic_heal": Vector2(0, 100),
	"magic.ward_range": Vector2(10, 1000),
	"magic.ward_damage_factor": Vector2(0.05, 1),
	"magic.heal_range": Vector2(10, 1000),
	"magic.heal_amount": Vector2(1, 500),
	"magic.heal_mana": Vector2(0, 100),
	"magic.heal_interval_seconds": Vector2(0.05, 60),
	"magic.curse_seconds": Vector2(0.05, 60),
	"magic.curse_shock": Vector2(0, 100),
	"magic.curse_shock_cap": Vector2(0, 200),
	"magic.frost_slow": Vector2(0.05, 1),
	"magic.frost_seconds": Vector2(0.05, 60),
	"magic.fire_splash_radius": Vector2(1, 300),
	"magic.fire_splash_damage": Vector2(0, 500),
	"magic.fire_splash_warded": Vector2(0, 500),
	"magic.grenade_splash_radius": Vector2(1, 300),
	"magic.grenade_splash_damage": Vector2(0, 500),
	"heroes.level_damage": Vector2(0, 100),
	"heroes.reach": Vector2(10, 1000),
	"heroes.ability_cooldown_seconds": Vector2(1, 300),
	"heroes.seal_cooldown_seconds": Vector2(1, 300),
	"heroes.guard_seconds": Vector2(0.05, 60),
	"heroes.guard_per_level_seconds": Vector2(0, 10),
	"heroes.smite_damage": Vector2(0, 1000),
	"heroes.smite_per_level": Vector2(0, 100),
	"heroes.smite_warded_share": Vector2(0, 1),
	"heroes.gear_cost": Vector2(0, 5000),
	"heroes.vest_armor": Vector2(0, 100),
	"heroes.sword_damage": Vector2(0, 100),
	"heroes.veteran_level": Vector2(1, 20),
	"heroes.legend_level": Vector2(1, 20),
	"heroes.veteran_resolve": Vector2(0, 100),
	"heroes.legend_aura_range": Vector2(0, 1000),
	"heroes.legend_aura_resolve": Vector2(0, 100),
	"front.tunnel_seconds": Vector2(0.05, 120),
	"front.raise_limit": Vector2(0, 200),
	"front.raise_range": Vector2(10, 1000),
	"front.raise_cooldown_seconds": Vector2(0.05, 120),
	"front.evacuate_required": Vector2(1, 100),
	"front.well_radius": Vector2(10, 400),
	"front.well_poison_seconds": Vector2(1, 3600),
	"front.well_recover": Vector2(0, 100),
	"front.hill_slope": Vector2(50, 1000),
	"front.hill_speed": Vector2(0.1, 1),
	"front.river_near": Vector2(40, 1000),
	"front.river_far": Vector2(60, 1200),
	"front.river_speed": Vector2(0.1, 1),
	"front.causeway_half": Vector2(10, 400),
	"front.palisade_x": Vector2(60, 1000),
	"front.palisade_depth": Vector2(4, 200),
	"front.palisade_speed": Vector2(0.1, 1),
	"bosses.enrage_hp_percent": Vector2(1, 99),
	"bosses.enrage_attack_factor": Vector2(0.1, 1),
	"bosses.enrage_shock": Vector2(0, 100),
	"bosses.enrage_shock_range": Vector2(0, 1000),
	"bosses.command_range": Vector2(0, 1000),
	"bosses.command_resolve": Vector2(0, 100),
	"bosses.breath_seconds": Vector2(1, 120),
	"bosses.breath_range": Vector2(10, 1000),
	"bosses.breath_width": Vector2(1, 300),
	"bosses.breath_damage": Vector2(0, 500),
	"bosses.raise_burst": Vector2(0, 20),
	"traits.barons_pay_resolve": Vector2(0, 100),
	"traits.barons_pay_seconds": Vector2(0.05, 600),
	"traits.empire_drill_spread": Vector2(0.1, 1),
	"traits.horde_frenzy_hp_percent": Vector2(1, 99),
	"traits.horde_frenzy_speed": Vector2(1, 3),
	"traits.undead_raise_bonus": Vector2(0, 100),
	"traits.beasts_terror_pressure": Vector2(0, 100),
	"director.budget": Vector2(0, 100000),
	"director.waves": Vector2(1, 20),
	"director.raid_budget": Vector2(0, 100000),
	"director.wave_interval_seconds": Vector2(1, 600),
	"director.endless_unit_cap": Vector2(10, 2000),
	"director.smoke_radius": Vector2(1, 1000),
	"director.engine_cost": Vector2(1, 5000),
	"director.day_budget_step": Vector2(0, 10000),
	"director.challenge_budget_percent": Vector2(10, 500),
	"director.challenge_deadline_percent": Vector2(50, MAX_DEADLINE_PERCENT),
	"director.challenge_waves": Vector2(1, 6),
	"director.extra_squads": Vector2(0, 40),
	"director.challenge_extra_squads": Vector2(0, 40),
	"director.max_pressure": Vector2(800, 30000),
	"director.extra_squad_spacing": Vector2(10, 200),
	"director.extra_ladders": Vector2(0, 10),
	"director.challenge_extra_ladders": Vector2(0, 10),
	"director.approach_distance": Vector2(0, 3000),
	"director.march_speed": Vector2(1, 5),
	"director.approach_seconds": Vector2(0, 120),
	"director.wait_distance": Vector2(0, 1500),
	"economy.days": Vector2(1, 3),
	"economy.gold_limit": Vector2(1, 100000),
	"economy.start_gold": Vector2(0, 100000),
	"economy.start_powder": Vector2(0, 10000),
	"economy.start_mana": Vector2(0, 10000),
	"economy.squad_cap": Vector2(1, 100),
	"keep.rank_cost": Vector2(0, 20),
	"keep.wall_guard_percent": Vector2(0, 45),
	"keep.repair_bonus_percent": Vector2(0, 300),
	"keep.tower_damage_percent": Vector2(0, 100),
	"keep.tower_reach_percent": Vector2(0, 100),
	"keep.squad_slots": Vector2(0, 10),
	"keep.recruit_xp": Vector2(0, 120),
	"keep.armor": Vector2(0, 10),
	"economy.max_barracks": Vector2(1, 10),
	"economy.barracks_price_step": Vector2(0, 10000),
	"economy.barracks_squads": Vector2(0, 100),
	"economy.base_powder": Vector2(0, 10000),
	"economy.warehouse_powder": Vector2(0, 10000),
	"economy.base_mana": Vector2(0, 10000),
	"economy.guild_mana": Vector2(0, 10000),
	"economy.upkeep": Vector2(0, 1000),
	"economy.income": Vector2(0, 10000),
	"economy.market_income": Vector2(0, 10000),
	"economy.guildless_mage_fee": Vector2(0, 10000),
	"economy.powder_price": Vector2(1, 10000),
	"economy.market_powder_price": Vector2(1, 10000),
	"economy.mana_price": Vector2(1, 10000),
	"economy.market_mana_price": Vector2(1, 10000),
	"economy.powder_shipment": Vector2(1, 10000),
	"economy.mana_shipment": Vector2(1, 10000),
	"economy.warehouse_powder_daily": Vector2(0, 10000),
	"economy.guild_mana_daily": Vector2(0, 10000),
	"economy.ransom_per_prisoner": Vector2(0, 1000),
	"economy.building_cost": Vector2(1, 100000),
	"economy.repair_amount": Vector2(1, 10000),
	"economy.repair_cost": Vector2(1, 10000),
	"economy.tower_cost": Vector2(1, 10000),
	"economy.trap_cost": Vector2(1, 10000),
	"economy.upgrade_cost": Vector2(1, 10000),
	"economy.powder_per_shot": Vector2(0, 100),
	"economy.powder_per_cannon": Vector2(0, 100),
	"economy.powder_per_mine": Vector2(0, 100),
	"economy.mana_per_cast": Vector2(0, 100),
	"economy.assault_reward": Vector2(0, 10000),
	"economy.raid_reward": Vector2(0, 10000),
	"economy.loot_per_kill": Vector2(0, 1000),
	"economy.loot_cap": Vector2(0, 10000),
	"economy.story_base_gold": Vector2(0, 10000),
	"economy.story_gold_carry_divisor": Vector2(1, 100),
	"economy.relic_powder": Vector2(0, 10000),
	"economy.relic_mana": Vector2(0, 10000),
	"economy.relic_gold": Vector2(0, 10000),
	"economy.relic_training_xp": Vector2(0, 1000),
}

## Exact length of every list, keyed "section.json_key": one value per difficulty
## (recruit, veteran, oathbound), per campaign challenge (story, standard, hard) or per gear slot.
const LIST_LENGTHS: Dictionary[String, int] = {
	"heroes.gear_cost": 4,
	"director.budget": 3,
	"keep.rank_cost": 3,
	"director.waves": 3,
	"director.extra_squads": 3,
	"director.extra_ladders": 3,
	"director.challenge_budget_percent": 3,
	"director.challenge_deadline_percent": 3,
	"director.challenge_waves": 3,
	"director.challenge_extra_squads": 3,
	"director.challenge_extra_ladders": 3,
}


## Melee and missile modifiers applied on top of the unit table (section "combat").
class Skirmish:
	extends RefCounted
	var shield_projectile_factor: float
	var guard_damage_factor: float
	var smoke_spread: float
	var wind_drift_max: float
	var wind_drift_share: float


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
	var flank_range: float
	var flank_pressure: int
	var fear_pressure: int
	var medic_range: float
	var medic_heal: int


## Spells, wards and grenades.
class Magic:
	extends RefCounted
	var ward_range: float
	var ward_damage_factor: float
	var heal_range: float
	var heal_amount: int
	var heal_mana: int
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
	extends RefCounted
	## Per difficulty: recruit, veteran, oathbound.
	var budget: Array[int] = []
	var waves: Array[int] = []
	var raid_budget: int
	var wave_interval_ticks: int
	var endless_unit_cap: int
	var smoke_radius: float
	var engine_cost: Dictionary[String, int] = {}
	## Standalone campaign: extra enemy gold per day after the first.
	var day_budget_step: int
	## Story campaign, per challenge (story, standard, hard): share of the mission budget,
	## share of the mission's assault length and number of waves.
	var challenge_budget_percent: Array[int] = []
	var challenge_deadline_percent: Array[int] = []
	var challenge_waves: Array[int] = []
	## Ceiling of a story mission's enemy gold after the challenge share is applied.
	var max_pressure: int
	## Squads a wave may add from its leftover gold (per difficulty for sandbox and the
	## standalone campaign, per challenge for story missions), so the budget sets the size
	## of an assault instead of being left unspent.
	var extra_squads: Array[int] = []
	var challenge_extra_squads: Array[int] = []
	## Distance between rows of extra squads behind the wave (px).
	var extra_squad_spacing: float
	## Ladders a wave adds beside its main engine, on the main section and its neighbours,
	## so one burnt ram does not stop a whole assault (same per-difficulty/per-challenge split).
	var extra_ladders: Array[int] = []
	var challenge_extra_ladders: Array[int] = []
	## Waves form up this far beyond their battle positions (off screen, towards the field
	## edge) and force-march in at [member march_speed] times their pace, so attackers walk
	## onto the field instead of appearing under the wall. The assault deadline grows by
	## [member approach_ticks], about the time infantry needs to cover that distance.
	var approach_distance: float
	var march_speed: float
	var approach_ticks: int
	## Attackers with no way onto the wall (no ladder, breach or open gate) wait this far
	## from it, out of bow range, until one opens.
	var wait_distance: float

	## Value of [param values] for campaign challenge -1 (story), 0 (standard) or 1 (hard).
	func by_challenge(values: Array[int], challenge: int) -> int:
		return values[clampi(challenge + 1, 0, values.size() - 1)]


## Campaign resources, prices and daily flow.
class Economy:
	extends RefCounted
	## Length of a standalone campaign (story scenes set their own, at most MAX_DAYS).
	var days: int
	var gold_limit: int
	var start_gold: int
	var start_powder: int
	var start_mana: int
	var squad_cap: int
	var barracks_squads: int
	## Barracks a campaign may build; each adds barracks_squads and the next one costs
	## barracks_price_step more.
	var max_barracks: int
	var barracks_price_step: int
	var base_powder: int
	var warehouse_powder: int
	var base_mana: int
	var guild_mana: int
	var upkeep: int
	var income: int
	var market_income: int
	var guildless_mage_fee: int
	var powder_price: int
	var market_powder_price: int
	var mana_price: int
	var market_mana_price: int
	var powder_shipment: int
	var mana_shipment: int
	var warehouse_powder_daily: int
	var guild_mana_daily: int
	var ransom_per_prisoner: int
	var building_cost: Dictionary[String, int] = {}
	## Fortification work between battles.
	var repair_amount: int
	var repair_cost: int
	var tower_cost: int
	var trap_cost: int
	var upgrade_cost: int
	## Supplies spent during a battle.
	var powder_per_shot: int
	var powder_per_cannon: int
	var powder_per_mine: int
	var mana_per_cast: int
	## Gold after a repelled assault or raid, plus loot per enemy killed (capped).
	var assault_reward: int
	var raid_reward: int
	var loot_per_kill: int
	var loot_cap: int
	## Story mode: gold at the start of the next scene = base + previous gold / divisor.
	var story_base_gold: int
	var story_gold_carry_divisor: int
	## Story rewards between scenes.
	var relic_powder: int
	var relic_mana: int
	var relic_gold: int
	var relic_training_xp: int


var combat: Skirmish = Skirmish.new()
var weather: Weather = Weather.new()
var morale: Morale = Morale.new()
var magic: Magic = Magic.new()
var heroes: Heroes = Heroes.new()
var front: FrontRules = FrontRules.new()
var bosses: Bosses = Bosses.new()
var traits: Traits = Traits.new()
var director: Director = Director.new()
var economy: Economy = Economy.new()
var keep: KeepRules = KeepRules.new()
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
		errors.append("rules.%s: no length declared in RulesCatalog.LIST_LENGTHS" % path)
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
	if not LIMITS.has(key):
		errors.append("rules.%s: no range declared in RulesCatalog.LIMITS" % key)
		return false
	var value := DataConvert.to_float(raw)
	var limit := LIMITS[key]
	if value < limit.x or value > limit.y:
		errors.append("rules.%s: %s is outside %s..%s" % [path, raw, limit.x, limit.y])
		return false
	return true
