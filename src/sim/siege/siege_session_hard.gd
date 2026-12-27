extends RefCounted
## Hard challenge applied to a Recruit story becomes Veteran difficulty with
## both daytime oaths. This is not the Oathbound officer company. Its first
## morning may have an ordinary reserve objective or barn, without a faction front.


static func fits(w: SimWorld) -> bool:
	if w == null or w.commander == null or w.siege == null:
		return false
	var d := w.commander
	return (
		d.hard
		and d.difficulty == AssaultDirector.Difficulty.VETERAN
		and (
			d.oaths
			in [
				AssaultDirector.HARD_OATHS,
				AssaultDirector.HARD_OATHS | AssaultDirector.Oath.NIGHT_RAIDS
			]
		)
		and d.camp_day == 1
		and not d.raid
		and not d.endless
		and d.wave_count in [1, 2, 3, 4, 5, 6]
		and w.front == null
		and w.supplies != null
		and w.supplies.town_forge_rules
		and w.siege.scripted == null
		and w.siege.incidents != null
		and (w.siege.incidents.barn_gold == 0 or w.opening == null)
		and (w.opening == null or w.opening.kind == "reserve")
	)
