class_name Leadership
extends RefCounted
## Passive resolve from commanders: hero level perks, enemy bosses and faction doctrine.
## Stateless; numbers come from the "heroes", "bosses" and "traits" sections of rules.json.
##   veteran hero (heroes.veteran_level): the hero's own squad is steady;
##   legendary hero (heroes.legend_level): allied squads nearby gain resolve (does not stack);
##   inspiring path: the aura from the veteran level, a stronger one at the legend level
##   (heroes.inspiring_aura_resolve; before it a legend's aura was the same on both paths, so
##   "inspiring" only lost the steady bonus);
##   living boss: allied squads within bosses.command_range gain resolve (does not stack).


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
	var aura := 0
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
	return bonus + aura


## Resolve the aura of hero squad [param hero] lends to allies nearby (0: no aura yet).
static func aura_of(heroes: RulesCatalog.Heroes, hero: SimSquad) -> int:
	var inspiring := hero.hero_mastery == HeroProgress.Mastery.INSPIRING
	if inspiring and hero.hero_level >= heroes.legend_level:
		return heroes.inspiring_aura_resolve
	var early := inspiring and hero.hero_level >= heroes.veteran_level
	return heroes.legend_aura_resolve if early or hero.hero_level >= heroes.legend_level else 0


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
