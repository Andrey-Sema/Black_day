extends RefCounted
## Opt-in exact day-one courtyard. Legacy day-two packet and receipts are unchanged.

const ENVELOPE := -23301
const VERSION := 1
const SITES := ["market", "tenement", "smithy", "infirmary", "house", "barracks"]


static func first(w: SimWorld) -> bool:
	return w.commander.camp_day == 1 and not w.siege.works.buildings.is_empty()


static func campaign(state: CampaignState, w: SimWorld) -> bool:
	if state.story_id != "raven_keep" or state.day != 1 or state.challenge:
		return false
	var rows := w.siege.works.buildings
	if state.buildings.size() != rows.size() + 1 or state.building_count("warehouse") != 1:
		return false
	for row in rows:
		if row.kind not in SITES or state.building_count(row.kind) != 1:
			return false
	return (
		w.supplies.armor == (2 if CampaignSmithy.full(state) else 0)
		and w.supplies.smithy_working == CampaignSmithy.staffed(state)
	)


static func fits(w: SimWorld) -> bool:
	var d := w.commander
	var p := w.supplies
	var s := w.siege
	var rows := s.works.buildings
	var full := rows.size() == SITES.size()
	var stock := p.buildings.duplicate()
	stock.sort()
	if (
		not first(w)
		or d.raid
		or d.escalation
		or d.difficulty
		or d.oaths not in [0, AssaultDirector.Oath.NIGHT_RAIDS]
		or d.wave_count != 3
		or w.front != null
		or w.opening == null
		or w.opening.kind != "reserve"
		or w.squads.size() != 12
		or s.ring_turrets == null
		or s.ring_turrets.act_id != 1
		or s.powder_hp != 135
		or not p.town_forge_rules
		or (
			stock
			!= PackedStringArray(["barracks", "infirmary", "warehouse"] if full else ["warehouse"])
		)
		or (not full and (rows.size() != 1 or p.smithy_working))
		or (p.armor and not (full and p.armor == 2 and p.smithy_working))
		or s.incidents.buildings != PackedStringArray(SITES.slice(0, 4 if full else 1))
	):
		return false
	var expected := SITES.slice(0, rows.size())
	var boxes: Array[Rect2] = []
	var court := s.fortress.courtyard_bounds()
	var powder := SiegeBuilding.footprint(s.powder_position)
	var keep := SiegeBuilding.footprint(s.keep.point).grow(26.0)
	for b in rows:
		if b.kind not in expected or not b.point.is_finite() or b.hp != 160 or b.max_hp != b.hp:
			return false
		var plot := SiegeBuilding.footprint(b.point)
		if not court.encloses(plot) or plot.intersects(powder) or plot.intersects(keep):
			return false
		for other in boxes:
			if plot.intersects(other):
				return false
		expected.erase(b.kind)
		boxes.append(plot)
	return expected.is_empty()


## Shared feature gate for the full-town barracks interaction after the owner has booted.
static func full_court(w: SimWorld, kernel: Object) -> bool:
	return (
		fits(w)
		and w.siege.works.buildings.size() == SITES.size()
		and _version_matches(kernel)
		and kernel.has_method(&"courtyard_buildings_max_sites")
		and kernel.call(&"courtyard_buildings_max_sites") == SITES.size()
	)


static func _version_matches(kernel: Object) -> bool:
	return (
		kernel != null
		and kernel.has_method(&"courtyard_buildings_version")
		and kernel.call(&"courtyard_buildings_version") == VERSION
	)


static func pack(w: SimWorld, kernel: Object, legacy: PackedFloat64Array) -> PackedFloat64Array:
	if not first(w):
		return legacy
	var rows := w.siege.works.buildings
	var full := rows.size() == SITES.size()
	if (
		(full and not full_court(w, kernel))
		or (not full and (not fits(w) or not _version_matches(kernel)))
	):
		return PackedFloat64Array()
	var half := SiegeBuilding.SIZE * 0.5
	var record := PackedFloat64Array(
		[half.x, half.y, rows.size(), w.siege.incidents.buildings.size()]
	)
	if full:
		var rules := w.db.rules.buildings
		record.append_array(
			PackedFloat64Array(
				[
					w.supplies.armor,
					rules.barracks_rallies,
					rules.infirmary_heal,
					rules.infirmary_return_percent
				]
			)
		)
	# Keep physical order without substituting sabotage order.
	for b in rows:
		record.append_array(PackedFloat64Array([SITES.find(b.kind), b.point.x, b.point.y, b.hp]))
	return (
		PackedFloat64Array([ENVELOPE, VERSION, legacy.size()])
		+ legacy
		+ PackedFloat64Array([2 if full else 1, record.size()])
		+ record
	)


static func project(w: SimWorld, frame: Dictionary) -> bool:
	if not first(w):
		return not frame.has("yard_hp") and not frame.has("disabled_sites")
	if (
		not frame.get("yard_hp") is PackedInt64Array
		or not frame.get("disabled_sites") is PackedInt64Array
	):
		return false
	var hp: PackedInt64Array = frame.yard_hp
	var ids: PackedInt64Array = frame.disabled_sites
	var yard := w.siege.works.buildings
	var inc := w.siege.incidents
	if hp.size() != yard.size() or ids.size() < inc.sabotaged.size():
		return false
	var seen := PackedStringArray()
	for i in ids.size():
		var index := ids[i]
		if index < 0 or index >= inc.buildings.size() or inc.buildings[index] in seen:
			return false
		if i < inc.sabotaged.size() and inc.buildings[index] != inc.sabotaged[i]:
			return false
		seen.append(inc.buildings[index])
	for i in hp.size():
		if hp[i] < 0 or hp[i] > yard[i].hp:
			return false
	for i in hp.size():
		if yard[i].hp and not hp[i]:
			w.siege.message("%s was destroyed", [yard[i].kind.capitalize()])
		yard[i].hp = hp[i]
	for i in range(inc.sabotaged.size(), seen.size()):
		inc.sabotaged.append(seen[i])
		w.siege.message("Saboteurs! %s is out of action tomorrow", [seen[i].capitalize()])
	return true
