extends RefCounted
## Hero equipment at the deployment boundary. The owner, not this adapter,
## applies the incoming armor and the actual combat effects.


## Keep the ordinary cold wire byte-identical when no vest absorbs damage.
static func has_armor(world: SimWorld) -> bool:
	return (
		world.db.rules.heroes.vest_armor > 0
		and world.squads.any(
			func(s: SimSquad) -> bool: return s.hero_gear == HeroProgress.Gear.VEST
		)
	)


## The captain's sword travels in HERO_BONUS. His command seal changes only Rally's
## cooldown, and Town._append_rally carries that value for a single defending captain.
## The steel vest instead sends its incoming armor in the optional cold-start column.
## A different hero, an expedition or a non-town packet has neither contract.
static func fits(s: SimSquad, world: SimWorld) -> bool:
	if s.hero_gear == HeroProgress.Gear.NONE:
		return true
	if s.def.id != &"captain" or not s.def.has_tag(&"hero"):
		return false
	if s.hero_gear == HeroProgress.Gear.SWORD:
		return true
	if (
		s.hero_gear not in [HeroProgress.Gear.SEAL, HeroProgress.Gear.VEST]
		or s.team != 0
		or s.def.has_tag(&"hero_smite")
		or s.def.has_tag(&"hero_guard")
		or world.assault_player != null
		or world.commander == null
		or world.supplies == null
		or not SiegeSession.Defense.Town.first(world)
	):
		return false
	if (
		s.hero_gear == HeroProgress.Gear.VEST
		and (
			s.members.size() != 1
			or not s.def.has_tag(&"hero_rally")
			or not s.def.champion
			or not world.supplies.deployment.values().has(s.id)
			or world.db.rules.heroes.vest_armor < 0
			or world.db.rules.heroes.vest_armor > 100
		)
	):
		return false
	var captains := 0
	for squad in world.squads:
		if squad.team == 0 and squad.def.id == &"captain":
			captains += 1
	return captains == 1
