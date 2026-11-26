class_name Leadership
extends RefCounted
## Passive resolve from commanders: hero level perks, enemy bosses and faction doctrine.
## Stateless; numbers come from the "heroes", "bosses" and "traits" sections of rules.json.
##   veteran hero (heroes.veteran_level): the hero's own squad is steady;
##   legendary hero (heroes.legend_level): allied squads nearby gain resolve (does not stack);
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
	var legend := false
	var commanded := false
	for other in world.squads:
		if other.team != squad.team or other.routed or other.members.is_empty():
			continue
		var distance := other.anchor.distance_squared_to(squad.anchor)
		if (
			not legend
			and other.def.has_tag(&"hero")
			and (
				other.hero_level >= heroes.legend_level
				or (other.hero_level >= heroes.veteran_level and other.hero_mastery == inspiring)
			)
			and distance <= heroes.legend_aura_range ** 2
		):
			legend = true
			bonus += heroes.legend_aura_resolve
		if (
			not commanded
			and other != squad
			and other.def.has_tag(&"boss")
			and distance <= world.db.rules.bosses.command_range ** 2
		):
			commanded = true
			bonus += world.db.rules.bosses.command_resolve
	return bonus


## Names of the passive perks a hero of [param level] has unlocked (English, translated by UI).
static func perks(
	rules: RulesCatalog.Heroes, level: int, mastery: int = HeroProgress.Mastery.STEADY
) -> PackedStringArray:
	var names: PackedStringArray = []
	if level >= rules.veteran_level:
		names.append("Inspiring" if mastery == HeroProgress.Mastery.INSPIRING else "Steady")
	if level >= rules.legend_level:
		names.append("Legend")
	return names
