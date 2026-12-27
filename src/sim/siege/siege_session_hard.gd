extends RefCounted
## The story's veteran mornings under one contract with the core: whichever officer is rolled,
## any barn purse, any oath and any place on the route. It serves the story's Hard level (a
## scene one difficulty higher with both daytime oaths, on every morning and night) and the
## veteran scenes of the other levels, by whichever route the player reached them. A scene
## written for veterans becomes Oathbound by number only on Hard: the pair of sworn officers
## belongs to the Oathbound campaign, not to this level. authored() is the older contract of
## the mornings outside the story, with a fixed route.

## CampaignCamp.install writes the story's level here, one higher; -1 outside the story.
const VIGOR: int = 2


## Plain veteran outside the story: no frontier doctrine, field works, raid or
## opening. The day boundary separately requires the authored campaign route. A later
## veteran morning (not oathbound) carries yesterday's intel and the enemy camp. Only terms
## that a running battle keeps: the published world is asked the same question.
static func authored(w: SimWorld) -> bool:
	var d := w.commander
	var s := w.siege
	var later := d.camp_day >= 2 and d.difficulty == AssaultDirector.Difficulty.VETERAN
	var day_oaths := AssaultDirector.Oath.DOUBLE_FRONT if d.escalation in [8, 10] else 0
	return (
		w.front == null
		and w.opening == null
		and (d.camp_day == 1 or later)
		and not d.raid
		and (
			(
				d.difficulty == AssaultDirector.Difficulty.VETERAN
				and not d.hard
				and d.escalation in [5, 6, 7, 8, 9, 10, 11]
				# A raid-scheduling oath alone does not change this daylight contract.
				and (
					d.oaths == day_oaths
					or (day_oaths == 0 and d.oaths == AssaultDirector.Oath.NIGHT_RAIDS)
				)
			)
			or (
				d.difficulty == AssaultDirector.Difficulty.OATHBOUND
				and d.hard
				and d.escalation in [12, 13]
				and d.oaths == AssaultDirector.HARD_OATHS
			)
		)
		and (d.intel != null) == later
		and d.wave_count == 3
		and s.incidents != null
		and (
			not s.incidents.barn_bandits
			if later
			else (
				(s.incidents.barn_gold > 0 and not s.incidents.barn_bandits)
				if d.escalation in [6, 7, 8, 10, 12]
				else s.incidents.barn_gold == 0
			)
		)
		and w.morale.wounded_routes
	)


static func _sworn(d: AssaultDirector) -> bool:
	return (
		d.hard
		and (
			d.difficulty
			in [AssaultDirector.Difficulty.VETERAN, AssaultDirector.Difficulty.OATHBOUND]
		)
		and d.oaths & ~AssaultDirector.Oath.NIGHT_RAIDS == AssaultDirector.HARD_OATHS
		and not d.endless
	)


## A veteran scene of the story's other levels. Its route decides the oaths and the escalation.
static func _veteran_story(d: AssaultDirector) -> bool:
	return (
		not d.hard
		and not d.endless
		and d.difficulty == AssaultDirector.Difficulty.VETERAN
		and not d.oaths & AssaultDirector.Oath.DREAD
	)


## A night raid under this contract: the raid's own terms are SiegeSessionDefense._night's.
static func night(w: SimWorld) -> bool:
	return (
		w != null
		and w.commander != null
		and w.commander.raid
		and (_sworn(w.commander) or _veteran_story(w.commander))
	)


## The oath of dread puts wights into the raid's follow-up.
static func dread_night(w: SimWorld) -> bool:
	return night(w) and w.commander.oaths & AssaultDirector.Oath.DREAD != 0


static func fits(w: SimWorld) -> bool:
	if w == null or w.commander == null or w.siege == null:
		return false
	var d := w.commander
	return (
		(
			(
				_sworn(d)
				and (d.difficulty == AssaultDirector.Difficulty.VETERAN or d.vigor_level == VIGOR)
			)
			or (_veteran_story(d) and d.vigor_level >= 0)
		)
		and d.camp_day >= 1
		and not d.raid
		and d.wave_count in [1, 2, 3, 4, 5, 6]
		and w.front == null
		and w.supplies != null
		and w.supplies.town_forge_rules
		and w.siege.scripted == null
		and w.siege.incidents != null
		and (w.siege.incidents.barn_gold == 0 or w.opening == null)
		and (w.opening == null or w.opening.kind in ["reserve", "escort"])
	)
