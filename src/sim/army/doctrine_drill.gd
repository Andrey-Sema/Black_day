class_name DoctrineDrill
extends RefCounted
## What the campaign's doctrines do inside a battle (0.18.0, Doctrine, data/doctrine.json):
## the garrison's and the heroes' drill, the attackers' weaknesses (Science of Lies), and the
## fortress's sturdier towers and castle. The effects come from the battle's replay
## (BattleSupplies.doctrine), so a replay plays the same whatever the campaign does later.

## Effects whose whole battle part is [method equip]'s drill on a garrison squad at deployment
## (the C++ owner imports it with the roster, SiegeSession.Defense).
const AT_DEPLOYMENT: Array[String] = [
	"damage",
	"damage_percent",
	"armor",
	"crit",
	"health",
	"morale",
	"ranged_aim",
	"ranged_damage_percent",
	"hero_damage",
	"hero_health",
	"hero_armor",
	"hero_morale",
	"hero_crit",
]


## The doctrine's drill for a newly fielded [param squad]: the garrison's for ours, the
## Science of Lies for the attackers'.
static func equip(world: SimWorld, squad: SimSquad) -> void:
	if world.supplies == null or world.supplies.doctrine.is_empty():
		return
	var doctrine := world.supplies.doctrine
	if squad.team == 1:
		_weaken(squad, doctrine)
		return
	if squad.team != 0:
		return
	var drill := SquadDrill.ensure(squad)
	drill.flat_damage += Doctrine.amount(doctrine, "damage")
	drill.damage_percent += Doctrine.amount(doctrine, "damage_percent")
	drill.armor += Doctrine.amount(doctrine, "armor")
	drill.resolve += Doctrine.amount(doctrine, "morale")
	drill.crit += Doctrine.amount(doctrine, "crit")
	var health := Doctrine.amount(doctrine, "health")
	if squad.def.is_ranged():
		drill.aim_percent += Doctrine.amount(doctrine, "ranged_aim")
		drill.damage_percent += Doctrine.amount(doctrine, "ranged_damage_percent")
	if squad.def.branch == &"cavalry":
		drill.damage_percent += Doctrine.amount(doctrine, "cavalry_damage_percent")
	if squad.def.champion:
		drill.damage_percent += Doctrine.amount(doctrine, "hero_damage")
		drill.armor += Doctrine.amount(doctrine, "hero_armor")
		drill.resolve += Doctrine.amount(doctrine, "hero_morale")
		drill.crit += Doctrine.amount(doctrine, "hero_crit")
		health += squad.def.max_hp * Doctrine.amount(doctrine, "hero_health") / 100
	if health > 0:
		for unit in squad.members:
			unit.max_hp += health
			unit.hp += health


static func _weaken(squad: SimSquad, doctrine: Dictionary[String, int]) -> void:
	var keys: Array[String] = ["enemy_damage", "enemy_health", "enemy_aim", "enemy_morale"]
	var any := false
	for key in keys:
		any = any or Doctrine.amount(doctrine, key) > 0
	if not any:
		return
	var drill := SquadDrill.ensure(squad)
	drill.damage_percent -= Doctrine.amount(doctrine, "enemy_damage")
	drill.guard_percent -= Doctrine.amount(doctrine, "enemy_health")
	drill.aim_percent -= Doctrine.amount(doctrine, "enemy_aim")
	drill.resolve -= Doctrine.amount(doctrine, "enemy_morale")


## Sturdier towers (those standing and those built later) and castle.
static func fortify(world: SimWorld) -> void:
	if world.supplies == null or world.siege == null:
		return
	var doctrine := world.supplies.doctrine
	var siege := world.siege
	var health := Doctrine.amount(doctrine, "tower_health")
	siege.tower_health = health
	if health > 0:
		for site: int in siege.towers:
			siege.towers[site].toughen(health, siege.catalog)
		if siege.works != null:
			siege.works.tower_health = health
			for tower in siege.works.towers:
				tower.toughen(health, siege.catalog)
			for tower in siege.works.ring_towers:
				tower.toughen(health, siege.catalog)
	var keep := Doctrine.amount(doctrine, "keep_health")
	if keep > 0 and siege.keep.max_hp > 0:
		var extra := siege.keep.max_hp * keep / 100
		siege.keep.max_hp += extra
		siege.keep.hp += extra


## The castle's health without the doctrine's extra share (what the campaign stores).
static func plain_keep_hp(world: SimWorld) -> int:
	var keep := world.siege.keep
	var base := SiegeKeep.capacity(world.siege.catalog, keep.level)
	if keep.max_hp <= base or keep.hp <= 0:
		return mini(keep.hp, base)
	return clampi(keep.hp * base / keep.max_hp, 1, base)


## The Science of Lies before the assault: less gold for the attackers, fewer ladders.
static func deceive(world: SimWorld) -> void:
	if world.supplies == null or world.commander == null:
		return
	var doctrine := world.supplies.doctrine
	var cut := clampi(Doctrine.amount(doctrine, "enemy_budget"), 0, 60)
	if cut > 0:
		world.commander.budget -= world.commander.budget * cut / 100
	var ladders := Doctrine.amount(doctrine, "enemy_ladders")
	if ladders > 0:
		world.commander.extra_ladders = maxi(0, world.commander.extra_ladders - ladders)


## Tents and buildings the attackers' camp may not raise (Science of Lies).
static func camp_cut(world: SimWorld, key: String) -> int:
	if world.supplies == null:
		return 0
	return Doctrine.amount(world.supplies.doctrine, key)


## The defenders' extra resolve in a hero's command aura (Noble House).
static func aura(world: SimWorld, squad: SimSquad) -> int:
	if squad.team != 0 or world.supplies == null:
		return 0
	return Doctrine.amount(world.supplies.doctrine, "hero_aura")


## A hero ability's cooldown [param ticks] for [param hero] (Noble House shortens ours).
static func cooldown(world: SimWorld, hero: SimSquad, ticks: int) -> int:
	if hero.team != 0 or world.supplies == null:
		return ticks
	var cut := clampi(Doctrine.amount(world.supplies.doctrine, "hero_cooldown"), 0, 75)
	return maxi(1, ticks - ticks * cut / 100)


## More foes a champion of [param team] sweeps (Noble House).
static func cleave(world: SimWorld, team: int) -> int:
	if team != 0 or world.supplies == null:
		return 0
	return Doctrine.amount(world.supplies.doctrine, "hero_cleave")


## Experience for every hero of [param state]'s roster after a battle won (Noble House).
static func train_heroes(state: CampaignState, db: GameDB) -> void:
	var xp := Doctrine.value(state, "hero_xp")
	if xp <= 0:
		return
	for row in state.roster:
		var kind := StringName(str(row["kind"]))
		if db.has_unit(kind) and db.get_unit(kind).champion:
			row["xp"] = mini(HeroProgress.MAX_XP, DataConvert.to_int(row.get("xp")) + xp)
