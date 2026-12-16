extends RefCounted


## No general courtyard admission: one real clinic and the old warehouse on day one only.
static func fits(w: SimWorld) -> bool:
	var rows := w.siege.works.buildings
	var buildings := w.supplies.buildings
	var stores_match := (
		buildings == PackedStringArray(["warehouse", "infirmary"])
		if w.commander.camp_day == 1
		else buildings == PackedStringArray(["infirmary"]) and w.siege.powder_hp == 0
	)
	return (
		w.siege.shared_ranged_wall_slots
		and not w.commander.raid
		and w.commander.camp_day in [1, 2]
		and not w.supplies.smithy_working
		and rows.size() == 1
		and rows[0].kind == "infirmary"
		and w.siege.incidents != null
		and w.siege.incidents.buildings == PackedStringArray(["infirmary"])
		and stores_match
		and rows[0].hp > 0
		and rows[0].hp <= rows[0].max_hp
		and rows[0].point.is_finite()
		and w.siege.fortress.courtyard_bounds().encloses(SiegeBuilding.footprint(rows[0].point))
	)
