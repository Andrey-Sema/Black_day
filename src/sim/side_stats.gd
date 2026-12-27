class_name SideStats
extends RefCounted
## The two sides of a battle march and fight differently (0.20.0, a playtest: the enemy
## overran the walls before the towers could thin it). The player's soldiers march at
## combat.player_speed_percent of their speed; the enemy's march at enemy_speed_percent, and
## in return have enemy_health_percent of their health, enemy_armor_percent of their armor
## and enemy_damage_percent of their damage (data/rules.json). Every soldier gets its side's
## copy of its type (UnitDef.scaled) when it is spawned.

const ARMY_BALANCE: String = "army_balance_v1"
const TUNING_V2: String = "siege_tuning_v2"
const PLAYER_HEALTH: int = 115
const PLAYER_ATTACK: int = 107
const PLAYER_DEFENSE: int = 7
const GENERAL_HEALTH: int = 59
const GENERAL_RADIUS: float = 16.0


## The player's team in [param world]: the attackers in the assault practice, else team 0.
static func player_team(world: SimWorld) -> int:
	return 1 if world.attacker_controlled else 0


## Original clock/engine pacing, kept separate from the current infantry balance.
static func enemy_pace(world: SimWorld) -> float:
	return world.db.rules.combat.enemy_speed_percent / 100.0


## The current pace of hostile soldiers, including the fixed-speed formation march.
static func enemy_soldier_pace(world: SimWorld) -> float:
	var tune := world.db.rules.combat.tuned_enemy_speed_percent if world.siege_tuning else 100
	return enemy_pace(world) * tune / 100.0


## Share of their speed the attackers' engines roll at: their soldiers push them, so they are
## as slow as those soldiers (the player's in the assault practice).
static func engine_pace(world: SimWorld) -> float:
	if world.attacker_controlled:
		return world.db.rules.combat.player_speed_percent / 100.0
	return enemy_pace(world)


## [param ticks] of the enemy's assault (the gap between waves, the assault's deadline)
## stretched as its march is slowed: waves still meet the wall about when the next one sets
## out, and a wave's ruse still turns it before the next wave comes.
static func slow_clock(world: SimWorld, ticks: int) -> int:
	return ticks * 100 / world.db.rules.combat.enemy_speed_percent


## [param def] as the soldiers of [param team] have it (one copy per type and side).
static func def_for(world: SimWorld, def: UnitDef, team: int) -> UnitDef:
	var key := "%s/%d" % [def.id, 1 if team == player_team(world) else 0]
	var cached: UnitDef = world.side_defs.get(key)
	if cached != null:
		return cached
	var rules := world.db.rules.combat
	var copy: UnitDef
	var player := team == player_team(world)
	if player:
		copy = player_type(
			def,
			rules.player_speed_percent,
			world.army_balance,
			rules if world.siege_tuning else null
		)
	else:
		copy = def.scaled(
			rules.enemy_speed_percent,
			rules.enemy_health_percent,
			rules.enemy_armor_percent,
			rules.enemy_damage_percent
		)
	if world.army_balance and not player and def.march_speed > 0.0 and def.id != &"captain":
		copy.speed = def.march_speed * float(rules.enemy_speed_percent) / rules.player_speed_percent
	if world.siege_tuning and not player and not def.civilian:
		copy.speed *= rules.tuned_enemy_speed_percent / 100.0
		copy.max_hp = roundi(copy.max_hp * rules.tuned_enemy_health_percent / 100.0)
	if player:
		ArmyGear.apply(copy, world.army_gear)
	world.side_defs[key] = copy
	return copy


## The current player type, shared by battle and roster previews.
static func player_type(
	def: UnitDef, speed: int, balance: bool = true, tuning: RulesCatalog.Skirmish = null
) -> UnitDef:
	var boosted := balance and not def.civilian
	var health := PLAYER_HEALTH if boosted else 100
	var damage := PLAYER_ATTACK if boosted else 100
	var armor := 100
	if tuning != null and def.has_tag(&"cavalry"):
		health = health * tuning.player_cavalry_health_percent / 100
		armor = tuning.player_cavalry_armor_percent
		damage = damage * tuning.player_cavalry_damage_percent / 100
	var copy := def.scaled(speed, health, armor, damage)
	if balance and def.march_speed > 0.0:
		copy.speed = def.march_speed
	if boosted and def.id == &"captain":
		copy.max_hp = roundi((def.max_hp + GENERAL_HEALTH) * health / 100.0)
		copy.radius = GENERAL_RADIUS
		var mounted := def.tags.duplicate()
		mounted.erase(&"infantry")
		mounted.append(&"cavalry")
		copy.tags = mounted
	if tuning != null and not copy.civilian:
		if copy.damage > 0:
			copy.damage += tuning.tuned_player_damage_add
		if copy.melee_damage > 0:
			copy.melee_damage += tuning.tuned_player_damage_add
		var foot := copy.has_tag(&"infantry") and not copy.has_tag(&"cavalry")
		if (foot or copy.is_ranged()) and not copy.flyer:
			copy.speed *= tuning.tuned_player_foot_speed_percent / 100.0
	return copy


## Use the same effective defense as training, including lightly armoured fighters.
static func train(world: SimWorld, squad: SimSquad) -> void:
	if world.army_balance and squad.team == player_team(world) and not squad.def.civilian:
		SquadDrill.ensure(squad).guard_percent += PLAYER_DEFENSE


## A scripted edge approach keeps the same timing relative to wave spawn and decoys.
## Weight affects normal movement once the squad reaches the battlefield marker.
static func entry_march(world: SimWorld, squad: SimSquad, multiplier: float) -> float:
	if not world.army_balance or squad.def.march_speed <= 0.0 or squad.def.speed <= 0.0:
		return multiplier
	var pace := enemy_soldier_pace(world) if squad.team != player_team(world) else enemy_pace(world)
	var original := world.db.get_unit(squad.def.id).speed * pace
	return multiplier * original / squad.def.speed


## Gives every soldier its side's type again after the sides were swapped (the assault
## practice hands the attackers to the player once the battle is set up). Health keeps its
## share of the new maximum.
static func restyle(world: SimWorld) -> void:
	for squad in world.squads:
		var def := def_for(world, world.db.get_unit(squad.def.id), squad.team)
		if def == squad.def:
			continue
		squad.def = def
		for unit in squad.members:
			var share := float(unit.hp) / maxf(1.0, float(unit.max_hp))
			unit.max_hp = unit.max_hp * def.max_hp / maxi(1, unit.def.max_hp)
			unit.def = def
			unit.hp = clampi(roundi(unit.max_hp * share), 1, unit.max_hp)
