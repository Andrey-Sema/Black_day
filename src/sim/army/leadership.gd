class_name Leadership
extends RefCounted
## Passive resolve from commanders: hero level perks, enemy bosses and faction doctrine.
## Stateless; numbers come from the "heroes", "bosses" and "traits" sections of rules.json.
##   veteran hero (heroes.veteran_level): the hero's own squad is steady;
##   legendary hero (heroes.legend_level): allied squads nearby gain resolve (does not stack);
##   inspiring path: the aura from the veteran level, a stronger one at the legend level
##   (heroes.inspiring_aura_resolve; before it a legend's aura was the same on both paths, so
##   "inspiring" only lost the steady bonus);
##   living boss: allied squads within bosses.command_range gain resolve (does not stack);
##   command aura (any hero, from level 1): squads within the aura range, the hero's own too,
##   gain heroes.command_resolve and deal heroes.command_damage_percent more melee damage.
##   Before it a hero had no aura until his third level and players found him useless.


static func resolve_bonus(world: SimWorld, squad: SimSquad) -> int:
	var heroes := world.db.rules.heroes
	var bonus := FactionDoctrine.resolve_bonus(world, squad)
	var inspiring := HeroProgress.Mastery.INSPIRING
	if (
		squad.def.has_tag(&"hero")
		and squad.hero_level >= heroes.veteran_level
		and squad.hero_mastery != inspiring
	):
		bonus += heroes.veteran_resolve
	var aura := -1  # -1: no hero in reach; 0 or more: the strongest level aura in reach
	var commanded := false
	# Only heroes and bosses lend resolve: their short list, not every squad on the field.
	for other in world.leader_squads:
		if other.team != squad.team or other.routed or other.members.is_empty():
			continue
		var distance := other.anchor.distance_squared_to(squad.anchor)
		if (
			other.def.has_tag(&"hero")
			and distance <= HeroProgress.aura_range(world.db.rules, other) ** 2
		):
			var paragon := HeroProgress.aura_bonus(world.db.rules.progress, other.hero_level)
			aura = maxi(aura, aura_of(heroes, other) + paragon)
		if (
			not commanded
			and other != squad
			and other.def.has_tag(&"boss")
			and distance <= world.db.rules.bosses.command_range ** 2
		):
			commanded = true
			bonus += world.db.rules.bosses.command_resolve
	if aura < 0:
		return bonus
	return bonus + aura + heroes.command_resolve + DoctrineDrill.aura(world, squad)


## Resolve the level aura of hero squad [param hero] lends to allies nearby (0: none yet);
## the command aura comes on top of it (resolve_bonus).
static func aura_of(heroes: RulesCatalog.Heroes, hero: SimSquad) -> int:
	var inspiring := hero.hero_mastery == HeroProgress.Mastery.INSPIRING
	if inspiring and hero.hero_level >= heroes.legend_level:
		return heroes.inspiring_aura_resolve
	var early := inspiring and hero.hero_level >= heroes.veteran_level
	return heroes.legend_aura_resolve if early or hero.hero_level >= heroes.legend_level else 0


## Whether a living hero of [param squad]'s side stands within his aura range of it (the hero's
## own squad included). BattleMorale stores it in SimSquad.led on every morale check.
static func led(world: SimWorld, squad: SimSquad) -> bool:
	for other in world.leader_squads:
		if (
			other.team == squad.team
			and other.def.has_tag(&"hero")
			and not other.routed
			and not other.members.is_empty()
			and (
				other.anchor.distance_squared_to(squad.anchor)
				<= HeroProgress.aura_range(world.db.rules, other) ** 2
			)
		):
			return true
	return false


## [param damage] of a melee blow by [param attacker], raised by the command aura when its
## squad is led (SimSquad.led).
static func command_damage(world: SimWorld, attacker: SimUnit, damage: int) -> int:
	var squad := world.get_squad(attacker.squad_id)
	if squad == null or not squad.led:
		return damage
	return damage * (100 + world.db.rules.heroes.command_damage_percent) / 100


## Names of the passive perks a hero of [param level] has unlocked (English, translated by UI);
## with [param progress], also the late perks of the long story (tactician, paragon).
static func perks(
	rules: RulesCatalog.Heroes,
	level: int,
	mastery: int = HeroProgress.Mastery.STEADY,
	progress: ProgressRules = null
) -> PackedStringArray:
	var names: PackedStringArray = []
	if level >= rules.veteran_level:
		names.append("Inspiring" if mastery == HeroProgress.Mastery.INSPIRING else "Steady")
	if level >= rules.legend_level:
		names.append("Legend")
	if progress != null and level >= progress.tactician_level:
		names.append("Tactician")
	if progress != null and level >= progress.paragon_level:
		names.append("Paragon")
	return names
